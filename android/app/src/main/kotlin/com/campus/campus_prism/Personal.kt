package com.campus.campus_prism

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.io.File
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

internal object Personal {
    const val ENDPOINT="https://open.bigmodel.cn/api/paas/v4"
    const val MODEL="glm-4.7-flash"
    private const val ALIAS="campus.ai.v1"
    private fun key(): SecretKey {
        val ks=KeyStore.getInstance("AndroidKeyStore").apply{load(null)}
        (ks.getKey(ALIAS,null) as? SecretKey)?.let {return it}
        val gen=KeyGenerator.getInstance("AES","AndroidKeyStore")
        gen.init(KeyGenParameterSpec.Builder(ALIAS,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        return gen.generateKey()
    }
    fun seal(text:String):String {
        if(text.isEmpty())return ""
        val c=Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE,key())
        return Base64.encodeToString(c.iv+c.doFinal(text.toByteArray()),Base64.NO_WRAP)
    }
    private fun open(bytes:ByteArray, secret:SecretKey):String {
        val c=Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE,secret,GCMParameterSpec(128,bytes.copyOf(12)))
        return String(c.doFinal(bytes,12,bytes.size-12),Charsets.UTF_8)
    }
    fun read(c:Context):String {
        val prefs=Store.prefs(c)
        val old=prefs.getString("apiKey","").orEmpty()
        if(old.isNotEmpty()){
            runCatching {prefs.edit().putString("protectedKey",seal(old)).remove("apiKey").commit()}
            return old
        }
        val token=prefs.getString("protectedKey","").orEmpty()
        return if(token.isEmpty()) "" else runCatching {open(Base64.decode(token,Base64.NO_WRAP),key())}.getOrDefault("")
    }
    fun available(c:Context) = c.assets.list("")?.contains("shared.bin") == true

    fun shared(c:Context):Boolean {
        val p=Store.prefs(c)
        return !p.contains("protectedKey") && p.getString("apiKey","").isNullOrEmpty() &&
            p.getString("endpoint",ENDPOINT)==ENDPOINT && p.getString("model",MODEL)==MODEL && available(c)
    }

    // Offline convenience only. Anyone with this APK can recover the shared credential.
    fun sharedToken(c:Context):String {
        if (!shared(c)) return ""
        return runCatching {
            val blob=c.assets.open("shared.bin").use { it.readBytes() }
            open(blob.copyOfRange(32,blob.size),SecretKeySpec(blob.copyOfRange(0,32),"AES"))
        }.getOrDefault("")
    }

    private const val SAVED_ENDPOINT = "savedCustomEndpoint"
    private const val SAVED_MODEL = "savedCustomModel"
    private const val SAVED_KEY = "savedCustomProtectedKey"

    fun hasSavedCustom(c: Context): Boolean {
        val p = Store.prefs(c)
        return !p.getString(SAVED_KEY, "").isNullOrEmpty()
    }

    fun savedCustomModel(c: Context): String {
        val p = Store.prefs(c)
        return if (hasSavedCustom(c)) p.getString(SAVED_MODEL, "").orEmpty() else ""
    }

    fun clearSavedCustom(edit: android.content.SharedPreferences.Editor) {
        edit.remove(SAVED_ENDPOINT).remove(SAVED_MODEL).remove(SAVED_KEY)
    }

    fun useShared(c:Context) {
        check(available(c))
        val p=Store.prefs(c)
        val edit=p.edit()
        val activeKey=read(c)
        if(activeKey.isNotEmpty()) {
            val sealed=p.getString("protectedKey","").orEmpty().ifEmpty { seal(activeKey) }
            if(sealed.isNotEmpty()) {
                edit.putString(SAVED_ENDPOINT,p.getString("endpoint",ENDPOINT)?:ENDPOINT)
                    .putString(SAVED_MODEL,p.getString("model",MODEL)?:MODEL)
                    .putString(SAVED_KEY,sealed)
            }
        }
        check(edit.remove("endpoint").remove("model")
            .remove("apiKey").remove("protectedKey").commit())
    }

    fun restoreCustom(c: Context) {
        val p = Store.prefs(c)
        val sealed = p.getString(SAVED_KEY, "").orEmpty()
        require(sealed.isNotEmpty()) { "未找到可恢复的个人 AI 配置" }
        val decrypted = runCatching { open(Base64.decode(sealed, Base64.NO_WRAP), key()) }.getOrDefault("")
        require(decrypted.isNotEmpty()) { "已暂存的个人密钥无法恢复，请重新填写" }
        val ep = p.getString(SAVED_ENDPOINT, ENDPOINT).orEmpty().ifEmpty { ENDPOINT }
        val mdl = p.getString(SAVED_MODEL, MODEL).orEmpty().ifEmpty { MODEL }
        check(
            p.edit()
                .putString("endpoint", ep)
                .putString("model", mdl)
                .putString("protectedKey", sealed)
                .remove("apiKey")
                .remove(SAVED_ENDPOINT)
                .remove(SAVED_MODEL)
                .remove(SAVED_KEY)
                .commit()
        )
    }

    fun stageBackground(c:Context, uri:Uri):String = storePhoto(c,uri,false)
    fun widgetBackground(c:Context, uri:Uri):String = storePhoto(c,uri,true)

    fun scheduleImage(c:Context, uri:Uri) = storePhoto(c,uri,false,true)

    private fun storePhoto(c:Context, uri:Uri, widget:Boolean, schedule:Boolean=false):String {
        val resolver=c.contentResolver
        fun stream()=requireNotNull(resolver.openInputStream(uri))
        val opts=BitmapFactory.Options().apply {inJustDecodeBounds=true}
        stream().use { BitmapFactory.decodeStream(it,null,opts) }
        require(opts.outWidth in 1..40000 && opts.outHeight in 1..40000)
        opts.inJustDecodeBounds=false
        val edge = if (widget) 1024 else 2048
        while(maxOf(opts.outWidth,opts.outHeight)/opts.inSampleSize.coerceAtLeast(1)>edge)
            opts.inSampleSize=opts.inSampleSize.coerceAtLeast(1)*2
        val rotation=runCatching {stream().use {when (ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION,1)) {6->90;3->180;8->270;else->0}}}.getOrDefault(0)
        val bmp=requireNotNull(stream().use {BitmapFactory.decodeStream(it,null,opts)})
        val image=if(rotation==0)bmp else Bitmap.createBitmap(bmp,0,0,bmp.width,bmp.height,Matrix().apply{postRotate(rotation.toFloat())},true)
        if (schedule) {
            try {
                val out=java.io.ByteArrayOutputStream()
                check(image.compress(Bitmap.CompressFormat.JPEG,92,out))
                require(out.size() <= 4*1024*1024)
                return android.util.Base64.encodeToString(out.toByteArray(),android.util.Base64.NO_WRAP)
            } finally {image.recycle(); if(image!==bmp)bmp.recycle()}
        }
        val prefix=if(widget) "widget" else "wall"
        val file=File(c.filesDir,"$prefix-${UUID.randomUUID()}.jpg")
        try {
            file.outputStream().use {check(image.compress(Bitmap.CompressFormat.JPEG,88,it))}
            val prefs=Store.prefs(c)
            if (widget) {
                val previous = prefs.getString("widgetPhoto", "").orEmpty()
                check(prefs.edit().putString("widgetPhoto",file.path).putString("widgetStyle","photo").commit())
                WidgetSettings.discard(c,previous)
                return file.path
            }
            removeWall(c,prefs.getString("pendingWall","").orEmpty())
            check(prefs.edit().putString("pendingWall",file.path).commit())
            return file.path
        } catch(e:Exception) {file.delete();throw e}
        finally {image.recycle(); if(image!==bmp)bmp.recycle()}
    }
    private fun removeWall(c:Context,path:String){
        val file=File(path)
        if(file.parentFile==c.filesDir && file.name.startsWith("wall-") && file.name.endsWith(".jpg")) file.delete()
    }
    fun discard(c:Context,path:String){
        val prefs=Store.prefs(c)
        if(path.isNotBlank() && prefs.getString("pendingWall","")==path && path!=prefs.getString("wallPath","")){
            prefs.edit().remove("pendingWall").apply()
            removeWall(c,path)
        }
    }
    fun applyWall(c:Context,path:String,x:Double,y:Double,zoom:Double) {
        val prefs=Store.prefs(c)
        val old=prefs.getString("wallPath","").orEmpty()
        require(path.isNotBlank() && (path==old || path==prefs.getString("pendingWall","")) && File(path).isFile) {"图片已失效，请重新选择"}
        require(x in 0.0..1.0 && y in 0.0..1.0 && zoom in 1.0..6.0) {"取景范围无效"}
        val edit=prefs.edit().putString("wallPath",path).putString("wall","custom")
            .putFloat("wallX",x.toFloat()).putFloat("wallY",y.toFloat()).putFloat("wallZoom",zoom.toFloat())
        if(path!=old)edit.remove("pendingWall")
        check(edit.commit())
        if(path!=old)removeWall(c,old)
    }
}
