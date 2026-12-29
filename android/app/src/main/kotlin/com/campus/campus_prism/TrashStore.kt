package com.campus.campus_prism

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteConstraintException
import android.database.sqlite.SQLiteDatabase
import org.json.JSONArray
import org.json.JSONObject

internal object TrashStore {
    const val TABLE = "trash"
    const val RETENTION_MS = 30L * 24L * 60L * 60L * 1000L

    @Volatile private var initializedDb: SQLiteDatabase? = null
    private val dbLock = Any()

    internal fun ensureTable(db: SQLiteDatabase, force: Boolean = false) {
        if (!force && initializedDb === db && db.isOpen) return
        synchronized(dbLock) {
            if (!force && initializedDb === db && db.isOpen) return
            db.execSQL(
                "CREATE TABLE IF NOT EXISTS $TABLE(" +
                    "id TEXT PRIMARY KEY, data TEXT NOT NULL, deleted_at INTEGER NOT NULL)"
            )
            db.execSQL("CREATE INDEX IF NOT EXISTS idx_trash_deleted_at ON $TABLE(deleted_at)")
            initializedDb = db
        }
    }

    private fun decodeItem(text: String): JSONObject? = runCatching { JSONObject(text) }.getOrNull()
        ?.takeIf { it.optString("id").isNotBlank() && it.optLong("at", 0L) in 0..253402300799999L }

    private fun itemExists(db: SQLiteDatabase, id: String): Boolean {
        db.rawQuery("SELECT 1 FROM items WHERE id=? LIMIT 1", arrayOf(id)).use {
            return it.moveToFirst()
        }
    }

    internal fun moveInTx(db: SQLiteDatabase, id: String, item: JSONObject) {
        val cv = ContentValues().apply {
            put("id", id)
            put("data", item.toString())
            put("deleted_at", System.currentTimeMillis())
        }
        try {
            db.insertOrThrow(TABLE, null, cv)
        } catch (e: SQLiteConstraintException) {
            throw IllegalArgumentException("回收站已保留同编号记录，请先处理旧记录", e)
        }
    }

    internal fun referencedImages(c: Context): Set<String> {
        val db = Store.db(c)
        ensureTable(db)
        val cutoff = System.currentTimeMillis() - RETENTION_MS
        val refs = mutableSetOf<String>()
        db.rawQuery("SELECT data FROM $TABLE WHERE deleted_at > ?", arrayOf(cutoff.toString())).use { cursor ->
            while (cursor.moveToNext()) {
                decodeItem(cursor.getString(0))?.let { refs.addAll(Store.imageList(it)) }
            }
        }
        return refs
    }

    private fun pruneExpiredRowsInTx(db: SQLiteDatabase, now: Long): Pair<Int, List<String>> {
        val cutoff = now - RETENTION_MS
        val expiredIds = mutableListOf<String>()
        val expiredImages = mutableListOf<String>()
        db.rawQuery("SELECT id, data FROM $TABLE WHERE deleted_at <= ?", arrayOf(cutoff.toString())).use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getString(0)
                expiredIds.add(id)
                decodeItem(cursor.getString(1))?.let { expiredImages.addAll(Store.imageList(it)) }
            }
        }
        for (id in expiredIds) {
            db.delete(TABLE, "id=?", arrayOf(id))
        }
        return expiredIds.size to expiredImages
    }

    internal fun pruneExpired(c: Context, now: Long = System.currentTimeMillis()): List<String> {
        val db = Store.db(c)
        ensureTable(db)
        var removedCount = 0
        var expiredImages = emptyList<String>()
        db.beginTransaction()
        try {
            val res = pruneExpiredRowsInTx(db, now)
            removedCount = res.first
            expiredImages = res.second
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        if (removedCount > 0 && expiredImages.isNotEmpty()) {
            cleanupUnreferenced(c, expiredImages, runOrphans = true)
        }
        return expiredImages
    }

    private fun cleanupUnreferenced(
        c: Context,
        candidates: Collection<String>,
        runOrphans: Boolean = false
    ) {
        if (candidates.isEmpty() && !runOrphans) return
        val referenced = Store.allReferencedImages(c)
        val pending = Store.pendingImages(c)
        if (candidates.isNotEmpty()) {
            NoticeMediaStore.deleteUnreferenced(c, candidates, referenced + pending)
        }
        if (runOrphans) {
            NoticeMediaStore.cleanupOrphans(c, referenced, pending)
        }
    }

    fun list(c: Context): JSONArray {
        val db = Store.db(c)
        ensureTable(db)
        pruneExpired(c)
        val out = JSONArray()
        db.rawQuery("SELECT id, data, deleted_at FROM $TABLE ORDER BY deleted_at DESC, rowid DESC", null).use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getString(0)
                val item = decodeItem(cursor.getString(1)) ?: continue
                item.put("id", id)
                item.put("deletedAt", cursor.getLong(2))
                out.put(item)
            }
        }
        return out
    }

    fun restore(c: Context, id: String) {
        require(id.isNotBlank()) { "无效的记录编号" }
        val db = Store.db(c)
        ensureTable(db)
        val now = System.currentTimeMillis()
        pruneExpired(c, now)
        val restored: JSONObject
        db.beginTransaction()
        try {
            var raw: String? = null
            var deletedAt = 0L
            db.rawQuery("SELECT data, deleted_at FROM $TABLE WHERE id=?", arrayOf(id)).use { cursor ->
                if (cursor.moveToFirst()) {
                    raw = cursor.getString(0)
                    deletedAt = cursor.getLong(1)
                }
            }
            val rawText = raw ?: throw IllegalArgumentException("回收站记录已不存在或已过期")
            if (deletedAt <= now - RETENTION_MS) {
                throw IllegalArgumentException("回收站记录已过期")
            }
            val item = decodeItem(rawText) ?: throw IllegalArgumentException("回收站记录已损坏，无法恢复")
            if (itemExists(db, id)) {
                throw IllegalArgumentException("已有同编号记录，无法覆盖恢复")
            }
            item.remove("deletedAt")
            item.put("id", id)
            Store.sanitizeImages(c, item)
            Store.applyStepsLinkState(c, item, alwaysBumpRev = false)
            val cv = ContentValues().apply {
                put("id", id)
                put("data", item.toString())
            }
            try {
                db.insertOrThrow("items", null, cv)
            } catch (e: SQLiteConstraintException) {
                throw IllegalArgumentException("已有同编号记录，无法覆盖恢复", e)
            }
            db.delete(TABLE, "id=?", arrayOf(id))
            val parent = item.optString("parent").orEmpty()
            if (parent.isNotBlank()) {
                Store.syncParentState(c, db, parent)
            }
            restored = item
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        PrismWidgets.refresh(c)
        val item = restored
        if (item.optBoolean("active")) {
            ReminderScheduler.syncTask(c, item)
        }
    }

    fun purge(c: Context, id: String) {
        val db = Store.db(c)
        ensureTable(db)
        val now = System.currentTimeMillis()
        val candidates = mutableListOf<String>()
        db.beginTransaction()
        try {
            val (_, expiredImages) = pruneExpiredRowsInTx(db, now)
            candidates.addAll(expiredImages)
            if (id.isNotBlank()) {
                db.rawQuery("SELECT data FROM $TABLE WHERE id=?", arrayOf(id)).use { cursor ->
                    if (cursor.moveToFirst()) {
                        decodeItem(cursor.getString(0))?.let { candidates.addAll(Store.imageList(it)) }
                    }
                }
                db.delete(TABLE, "id=?", arrayOf(id))
            }
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        if (candidates.isNotEmpty()) {
            cleanupUnreferenced(c, candidates, runOrphans = true)
        }
    }

    fun clear(c: Context) {
        val db = Store.db(c)
        ensureTable(db)
        val candidates = mutableListOf<String>()
        db.beginTransaction()
        try {
            db.rawQuery("SELECT data FROM $TABLE", null).use { cursor ->
                while (cursor.moveToNext()) {
                    decodeItem(cursor.getString(0))?.let { candidates.addAll(Store.imageList(it)) }
                }
            }
            db.delete(TABLE, null, null)
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
        cleanupUnreferenced(c, candidates, runOrphans = true)
    }

    fun ids(c: Context): Set<String> {
        val db = Store.db(c)
        ensureTable(db)
        val out = LinkedHashSet<String>()
        db.rawQuery("SELECT id FROM $TABLE ORDER BY deleted_at DESC, rowid DESC", null).use { cursor ->
            while (cursor.moveToNext()) {
                val id = cursor.getString(0)
                if (id.isNotBlank()) out.add(id)
            }
        }
        return out
    }
}
