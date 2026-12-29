package com.campus.campus_prism

import android.content.Context
import com.campus.noticetodo.service.*
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

// Entries are snapshots of received notifications, not inferred chat history.
internal object Timeline {
    private fun part(sender: String, body: String, time: Long, paths: List<String>) =
        JSONObject().put("sender", sender).put("body", body).put("received", time)
            .put("images", JSONArray(paths))

    fun incoming(b: NoticeBatch): List<JSONObject> = b.parts.map {
        part(it.sender, it.body, it.received, listOfNotNull(it.image))
    }.ifEmpty {
        listOf(part(b.senderName, b.textSnippets.joinToString("\n").ifBlank { "[图片]" },
            b.firstTimestamp, b.imagePaths).put("legacy", true))
    }

    fun encode(b: NoticeBatch) = JSONArray(incoming(b))

    fun decode(array: JSONArray?): List<NoticePart> = List(array?.length() ?: 0) { i ->
        val j = array!!.getJSONObject(i)
        NoticePart(j.optString("sender"), j.optString("body"), j.getLong("received"),
            Store.imageList(j).firstOrNull())
    }

    fun entries(j: JSONObject): List<JSONObject> {
        val a = j.optJSONArray("timeline")
        if (a != null && a.length() > 0) return List(a.length()) { a.getJSONObject(it) }
        return listOf(part(j.optString("sender"), j.optString("raw").ifBlank { j.optString("name") },
            j.optLong("created"), Store.imageList(j)).put("legacy", true))
    }

    fun attach(j: JSONObject, rows: List<JSONObject>) {
        val valid = Store.imageList(j).toMutableSet()
        val copies = rows.map {
            val paths = Store.imageList(it).filter(valid::remove)
            part(it.optString("sender"), it.optString("body"), it.optLong("received"), paths)
                .put("legacy", it.optBoolean("legacy"))
        }
        if (valid.isNotEmpty()) {
            val last = copies.last()
            last.put("images", JSONArray(Store.imageList(last) + valid))
        }
        j.put("timeline", JSONArray(copies)).put("threadRev", UUID.randomUUID().toString())
    }

    private fun rebuild(group: String, rows: List<JSONObject>, keep: JSONObject? = null): JSONObject {
        val images = rows.flatMap(Store::imageList).distinct()
        val text = rows.map { it.getString("body") }.sortedBy {
            when { it == "[图片]" -> 2; NoticeAttachmentFilter.isGroupFile(it) -> 1; else -> 0 }
        }.joinToString("\n").trim()
        require(rows.size <= 64 && images.size <= 9 && text.length in 1..32000) { "合并内容过多，请分开保留" }
        val item = if (keep?.optBoolean("active") == true) keep else Store.parse(text).put("active", false)
        if (keep != null) item.put("id", keep.getString("id"))
        if (!item.optBoolean("active")) {
            item.put("name", TopicMatcher.pickBestTitle(text, item.optString("name")))
        }
        for (key in listOf("forwardOf", "forwardRev", "forwardExact")) item.remove(key)
        item.put("raw", text).put("images", JSONArray(images)).put("inbox", true)
            .put("group", group).put("sender", rows.map { it.optString("sender") }.distinct().singleOrNull().orEmpty())
            .put("created", rows.first().optLong("received")).put("updated", rows.last().optLong("received"))
            .put("arranged", true).put("manualArrange", true)
        attach(item, rows)
        return item
    }

    fun arrange(c: Context, request: JSONObject) {
        val db = Store.db(c)
        fun read(key: String): JSONObject {
            val item = Store.findItem(c, request.getString(key))
            require(item != null && item.optBoolean("inbox") &&
                item.optString("threadRev") == request.getString(key + "Rev")) { "通知已变化，请重新选择" }
            return item
        }
        fun write(item: JSONObject) {
            if (!item.optBoolean("active")) NoticePlan.describe(item)
            Store.sanitizeImages(c, item)
            db.execSQL("INSERT OR REPLACE INTO items VALUES(?,?)", arrayOf(item.getString("id"), item.toString()))
        }
        db.beginTransaction()
        try {
            val main = read("id")
            require(!main.optBoolean("linked") && !main.has("resolved")) {"已关联任务的通知不可拆分"}
            val group = main.getString("group")
            val rows = entries(main)
            when (request.getString("operation")) {
                "join" -> {
                    val other = read("other")
                    val id = other.getString("id")
                    require(id != main.getString("id") && other.getString("group") == group &&
                        !other.optBoolean("linked") && !other.has("resolved") && !other.optBoolean("active") && !other.optBoolean("done")) { "只能合并同群未加入待办的其他通知" }
                    write(rebuild(group, (rows + entries(other)).sortedBy { it.optLong("received") }, main))
                    db.execSQL("UPDATE dedup_log SET item_id=? WHERE item_id=?", arrayOf(main.getString("id"), id))
                    db.delete("items", "id=?", arrayOf(id))
                }
                "split" -> {
                    val index = request.getInt("index")
                    require(index in rows.indices && rows.size > 1) { "请选择一条要拆出的消息" }
                    write(rebuild(group, rows.filterIndexed { i, _ -> i != index }, main))
                    write(rebuild(group, listOf(rows[index])))
                }
                else -> error("未知操作")
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        PrismWidgets.refresh(c)
        Store.signal()
    }
}
