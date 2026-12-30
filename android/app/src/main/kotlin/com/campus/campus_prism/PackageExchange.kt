package com.campus.campus_prism

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel.Result
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.zip.ZipFile
import org.json.JSONObject

@Suppress("DEPRECATION")
class PackageExchange(private val host: Activity) {
    companion object {
        const val PICK = 9521
        // A slow document provider must not block reminder delivery on Store.worker.
        private val io = Executors.newSingleThreadExecutor()
        private const val MIME = "application/vnd.android.package-archive"
        fun shareable(c: Context) = c.assets.list("")?.let { "shared.bin" !in it } == true
    }
    private var pending: Result? = null
    private var candidate: File? = null
    init {
        val cache = host.applicationContext
        io.execute {
            File(cache.cacheDir,"prism-download.part").delete()
            val cutoff = System.currentTimeMillis() - 86400000L
            File(cache.cacheDir,"exchange95").listFiles()?.forEach {
                if (it.isFile && it.name.endsWith(".apk") && it.lastModified() < cutoff) it.delete()
            }
        }
    }
    private fun uri(f: File) = FileProvider.getUriForFile(host, host.packageName + ".exchange", f)
    private fun launch(intent: Intent, reply: Result) {
        try {
            host.startActivity(intent)
            reply.success("{}")
        } catch (_: Exception) {
            reply.error("launch","系统无法打开，请检查可用应用和安装权限",null)
        }
    }
    fun handle(method: String, text: String?, reply: Result): Boolean {
        when(method) {
            "downloadPath" -> reply.success(JSONObject().put("path",File(host.cacheDir,"prism-download.part").path).toString())
            "verifyDownload" -> {
                val file = File(host.cacheDir, "prism-download.part")
                if (!file.isFile) reply.error("missing","下载文件不存在，请重新下载",null)
                else prepare(Uri.fromFile(file),reply)
            }
            "openLatest" -> launch(Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/HaiLangK/campus-prism/releases/latest")),reply)
            "installUpdate", "discardUpdate" -> {
                val file = candidate
                if (file == null || file.name != text || !file.isFile) {
                    reply.error("expired","安装包已过期，请重新选择",null)
                } else if (method == "discardUpdate") {
                    candidate = null
                    io.execute { file.delete() }
                    reply.success("{}")
                } else {
                    launch(Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri(file),MIME)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    },reply)
                }
            }
            "shareText" -> launch(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT,text)
            },"分享"),reply)
            "openReleases" -> launch(Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/HaiLangK/campus-prism/releases")),reply)
            "shareApk" -> {
                if (!shareable(host)) reply.error("private","自用版无法分享安装包",null)
                else prepare(null,reply)
            }
            "pickUpdate" -> {
                if (pending != null) reply.error("busy","请完成上次选择",null)
                else try {
                    pending = reply
                    host.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        type = MIME
                        addCategory(Intent.CATEGORY_OPENABLE)
                    },PICK)
                } catch (_: Exception) {
                    pending = null
                    reply.error("picker","无法打开文件选择器",null)
                }
            }
            else -> return false
        }
        return true
    }
    fun picked(source: Uri?) {
        val reply = pending ?: return
        pending = null
        if (source == null) reply.success("{}")
        else if(source.scheme != "content") reply.error("source","请选择本地 APK",null)
        else prepare(source,reply)
    }

    private fun prepare(source: Uri?, reply: Result) {
        io.execute {
            val dir = File(host.cacheDir,"exchange95")
            var staging: File? = null
            try {
                dir.mkdirs()
                val file = if (source == null) {
                    val info = host.packageManager.getPackageInfo(host.packageName, 0)
                    File(dir, "CampusPrism-${info.versionName ?: info.versionCode}-share.apk")
                } else File.createTempFile("update-", ".apk", dir)
                staging = file
                if(source==null) {
                    check(shareable(host))
                    File(host.applicationInfo.sourceDir).copyTo(file,overwrite=true)
                } else {
                    val digest = MessageDigest.getInstance("SHA-256")
                    requireNotNull(host.contentResolver.openInputStream(source)).use { input ->
                        file.outputStream().use { output ->
                            val buffer = ByteArray(65536)
                            var total = 0L
                            while(true) {
                                val n = input.read(buffer)
                                if(n<0) break
                                total += n
                                require(total<=256L*1024*1024) { "安装包超过 256 MB" }
                                digest.update(buffer,0,n)
                                output.write(buffer,0,n)
                            }
                        }
                    }
                    val pm = host.packageManager
                    val current = pm.getPackageInfo(host.packageName,PackageManager.GET_SIGNATURES)
                    val apk = pm.getPackageArchiveInfo(file.path,PackageManager.GET_SIGNATURES)
                    require(apk!=null && apk.packageName==host.packageName) { "请选择校园待办的有效安装包" }
                    require(!current.signatures.isNullOrEmpty() && current.signatures.contentEquals(apk.signatures)) { "安装包签名不一致" }
                    require(apk.versionCode>current.versionCode) { "安装包版本必须高于当前版本" }
                    val share = ZipFile(file).use { it.getEntry("assets/shared.bin") == null }
                    val result = JSONObject().put("token",file.name).put("size",file.length())
                        .put("version",apk.versionName ?: apk.versionCode.toString()).put("shareable",share)
                        .put("digest",digest.digest().joinToString("") { "%02x".format(it) })
                    Store.main.post {
                        if(host.isDestroyed || host.isFinishing) {
                            io.execute { file.delete() }
                        } else {
                            val old = candidate
                            candidate = file
                            if(old!=null) io.execute { old.delete() }
                            reply.success(result.toString())
                        }
                    }
                    return@execute
                }
                val intent = Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                    type = MIME
                    putExtra(Intent.EXTRA_STREAM,uri(file))
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                },"分享安装包")
                Store.main.post { launch(intent,reply) }
            } catch(e: Exception) {
                staging?.delete()
                val msg = e.message?.takeIf { e is IllegalArgumentException && it.firstOrNull() in '一'..'龥' }
                Store.main.post { reply.error("apk",msg ?: "无法处理安装包，请检查文件和可用空间",null) }
            }
        }
    }
}
