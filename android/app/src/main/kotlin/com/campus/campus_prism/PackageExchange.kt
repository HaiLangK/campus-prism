package com.campus.campus_prism

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel.Result
import java.io.File

@Suppress("DEPRECATION")
class PackageExchange(private val host: Activity) {
    companion object {
        const val PICK = 9521
        private const val MIME = "application/vnd.android.package-archive"
        fun shareable(c: Context) = c.assets.list("")?.let { "shared.bin" !in it } == true
    }
    private var pending: Result? = null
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
        Store.worker.execute {
            val dir = File(host.cacheDir,"exchange95")
            val file = File(dir, if(source==null) "CampusPrism-0.9.6.apk" else "update.apk")
            try {
                dir.mkdirs()
                if(source==null) {
                    check(shareable(host))
                    File(host.applicationInfo.sourceDir).copyTo(file,overwrite=true)
                } else {
                    requireNotNull(host.contentResolver.openInputStream(source)).use { input ->
                        file.outputStream().use { output ->
                            val buffer = ByteArray(65536)
                            var total = 0L
                            while(true) {
                                val n = input.read(buffer)
                                if(n<0) break
                                total += n
                                require(total<=256L*1024*1024) { "安装包超过 256 MB" }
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
                }
                val intent = if(source==null) Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                    type = MIME
                    putExtra(Intent.EXTRA_STREAM,uri(file))
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                },"分享安装包") else Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri(file),MIME)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                Store.main.post { launch(intent,reply) }
            } catch(e: Exception) {
                file.delete()
                val msg = e.message?.takeIf { e is IllegalArgumentException && it.firstOrNull() in '一'..'龥' }
                Store.main.post { reply.error("apk",msg ?: "无法处理安装包，请检查文件和可用空间",null) }
            }
        }
    }
}
