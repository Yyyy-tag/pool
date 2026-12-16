package cn.edu.hbwe.hbwe_jwxt

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.SoundPool
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.webkit.CookieManager
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    private val reqWebViewFilePicker = 49102
    private var pendingFilePickerResult: MethodChannel.Result? = null
    private val oiiaLock = Any()
    @Volatile private var soundPool: SoundPool? = null
    @Volatile private var wuSoundId: Int = 0
    @Volatile private var wuLoaded: Boolean = false
    @Volatile private var pendingWuPlay: Boolean = false
    private var loopPlayer: MediaPlayer? = null
    @Volatile private var cachedLoopFile: File? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "cn.edu.hbwe.shuichi/launcher"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openExternalUrl" -> {
                    val url = call.argument<String>("url")
                    if (!url.isNullOrBlank()) {
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }
                "getAnonymousDeviceId" -> {
                    result.success(computeAnonymousDeviceId())
                }
                "pickWebViewFiles" -> {
                    val acceptTypes = call.argument<List<String>>("acceptTypes") ?: emptyList()
                    val allowMultiple = call.argument<Boolean>("allowMultiple") ?: false
                    launchWebViewFilePicker(acceptTypes, allowMultiple, result)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "cn.edu.hbwe.shuichi/pdf"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "renderPdfToImage" -> {
                    val pdfPath = call.argument<String>("pdfPath") ?: ""
                    val outPath = call.argument<String>("outputImagePath") ?: ""
                    val maxWidth = call.argument<Int>("maxWidth") ?: 1600
                    if (pdfPath.isBlank() || outPath.isBlank()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val ok = renderPdfFirstPage(pdfPath, outPath, maxWidth.coerceIn(600, 2400))
                        runOnUiThread { result.success(ok) }
                    }.start()
                }
                "openLocalFile" -> {
                    val filePath = call.argument<String>("filePath") ?: ""
                    val mimeType = call.argument<String>("mimeType") ?: "*/*"
                    result.success(openLocalFileWithProvider(filePath, mimeType))
                }
                "saveToDownloads" -> {
                    val filePath = call.argument<String>("filePath") ?: ""
                    val displayName = call.argument<String>("displayName") ?: "cet_report.pdf"
                    val mimeType = call.argument<String>("mimeType") ?: "application/pdf"
                    Thread {
                        val ok = exportToDownloads(filePath, displayName, mimeType)
                        runOnUiThread { result.success(ok) }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "cn.edu.hbwe.shuichi/cookies"
        ).setMethodCallHandler { call, result ->
            val cm = CookieManager.getInstance()
            when (call.method) {
                "getCookies" -> {
                    val url = call.argument<String>("url") ?: ""
                    if (url.isBlank()) {
                        result.success("")
                    } else {
                        try {
                            cm.flush()
                            result.success(cm.getCookie(url) ?: "")
                        } catch (_: Exception) {
                            result.success("")
                        }
                    }
                }
                "setCookies" -> {
                    val url = call.argument<String>("url") ?: ""
                    val cookies = call.argument<List<String>>("cookies") ?: emptyList()
                    val clearFirst = call.argument<Boolean>("clearFirst") ?: false
                    if (url.isBlank()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    fun applyAndFlush() {
                        try {
                            cm.setAcceptCookie(true)
                            for (header in cookies) {
                                if (header.isNotBlank()) {
                                    cm.setCookie(url, header)
                                }
                            }
                            cm.flush()
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    if (clearFirst) {
                        cm.removeAllCookies { applyAndFlush() }
                    } else {
                        applyAndFlush()
                    }
                }
                "clearAllCookies" -> {
                    try {
                        cm.removeAllCookies {
                            try { cm.flush() } catch (_: Exception) {}
                            result.success(true)
                        }
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "cn.edu.hbwe.shuichi/oiia"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "preload" -> {
                    Thread { ensureOiiaLoaded() }.start()
                    result.success(true)
                }
                "playWu" -> {
                    vibrateOneShot(24L, 175)
                    playWuSound()
                    result.success(true)
                }
                "startLoop" -> {
                    vibrateOneShot(38L, 215)
                    startOiiaLoop()
                    result.success(true)
                }
                "stopLoop" -> {
                    stopOiiaLoop()
                    result.success(true)
                }
                "tickVibrate" -> {
                    vibrateOneShot(12L, 95)
                    result.success(true)
                }
                "refreshVibrate" -> {
                    vibrateOneShot(24L, 185)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "cn.edu.hbwe.shuichi/updater"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "canRequestPackageInstalls" -> {
                    result.success(canInstallUnknownApps())
                }
                "openInstallPermissionSettings" -> {
                    result.success(openInstallUnknownAppsSettings())
                }
                "installApk" -> {
                    val filePath = call.argument<String>("filePath") ?: ""
                    result.success(installApkFile(filePath))
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "cn.edu.hbwe.shuichi/vault"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "write" -> {
                    val key = call.argument<String>("key") ?: ""
                    val value = call.argument<String>("value") ?: ""
                    if (key.isBlank()) {
                        result.success(false)
                    } else {
                        result.success(vaultWrite(key, value))
                    }
                }
                "read" -> {
                    val key = call.argument<String>("key") ?: ""
                    result.success(if (key.isBlank()) null else vaultRead(key))
                }
                "readMany" -> {
                    val keys = call.argument<List<String>>("keys") ?: emptyList()
                    val out = HashMap<String, String?>(keys.size)
                    for (k in keys) {
                        out[k] = if (k.isBlank()) null else vaultRead(k)
                    }
                    result.success(out)
                }
                "delete" -> {
                    val key = call.argument<String>("key") ?: ""
                    if (key.isBlank()) {
                        result.success(false)
                    } else {
                        result.success(vaultDelete(key))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun getOrCreateVaultSecretKey(): SecretKey {
        val alias = "shuichi_vault_aes_key_v1"
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = ks.getKey(alias, null) as? SecretKey
        if (existing != null) return existing

        val keyGen = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            "AndroidKeyStore"
        )
        val spec = KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        keyGen.init(spec)
        return keyGen.generateKey()
    }

    private fun vaultPrefs() =
        applicationContext.getSharedPreferences("shuichi_secure_vault_v1", Context.MODE_PRIVATE)

    private fun vaultWrite(key: String, plaintext: String): Boolean {
        return try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, getOrCreateVaultSecretKey())
            val iv = cipher.iv
            val encrypted = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
            val combined = ByteArray(iv.size + encrypted.size)
            System.arraycopy(iv, 0, combined, 0, iv.size)
            System.arraycopy(encrypted, 0, combined, iv.size, encrypted.size)
            val encoded = "v1:" + Base64.encodeToString(combined, Base64.NO_WRAP)
            vaultPrefs().edit().putString(key, encoded).apply()
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun vaultRead(key: String): String? {
        return try {
            val raw = vaultPrefs().getString(key, null) ?: return null
            if (!raw.startsWith("v1:")) return null
            val combined = Base64.decode(raw.substring(3), Base64.NO_WRAP)
            if (combined.size <= 12) return null
            val iv = combined.copyOfRange(0, 12)
            val ciphertext = combined.copyOfRange(12, combined.size)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(
                Cipher.DECRYPT_MODE,
                getOrCreateVaultSecretKey(),
                GCMParameterSpec(128, iv)
            )
            String(cipher.doFinal(ciphertext), Charsets.UTF_8)
        } catch (_: Exception) {
            null
        }
    }

    private fun vaultDelete(key: String): Boolean {
        return try {
            vaultPrefs().edit().remove(key).apply()
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun computeAnonymousDeviceId(): String {
        return try {
            val raw = Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID)
            if (raw.isNullOrBlank() || raw == "9774d56d682e549c") return ""
            val bytes = MessageDigest.getInstance("SHA-256")
                .digest("shuichi-pool-device-v1:$raw".toByteArray(Charsets.UTF_8))
            bytes.take(16).joinToString("") { "%02x".format(it) }
        } catch (_: Exception) {
            ""
        }
    }

    private fun canInstallUnknownApps(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                packageManager.canRequestPackageInstalls()
            } catch (_: Exception) {
                true
            }
        } else {
            true
        }
    }

    private fun openInstallUnknownAppsSettings(): Boolean {
        return try {
            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName")
                )
            } else {
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName")
                )
            }
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (_: Exception) {
            try {
                val fallback = Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName")
                )
                fallback.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(fallback)
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun hasZipMagicHeader(file: File): Boolean {
        return try {
            FileInputStream(file).use { fis ->
                val header = ByteArray(4)
                val read = fis.read(header)
                read == 4 &&
                    header[0] == 0x50.toByte() &&
                    header[1] == 0x4B.toByte() &&
                    header[2] == 0x03.toByte() &&
                    header[3] == 0x04.toByte()
            }
        } catch (_: Exception) {
            false
        }
    }

    @Suppress("DEPRECATION")
    private fun installApkFile(filePath: String): Map<String, Any> {
        if (filePath.isBlank()) {
            return mapOf("status" to "invalid_file", "message" to "安装包路径为空")
        }
        val file = File(filePath)
        if (!file.exists() || file.length() < 100_000L || !hasZipMagicHeader(file)) {
            return mapOf(
                "status" to "invalid_file",
                "message" to "安装包文件不完整或已损坏，请重新下载"
            )
        }
        if (!canInstallUnknownApps()) {
            return mapOf(
                "status" to "permission_required",
                "message" to "请先允许「水池」安装应用更新"
            )
        }
        return try {
            val apkUri = FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.fileprovider",
                file
            )
            val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(apkUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            try {
                startActivity(viewIntent)
            } catch (_: ActivityNotFoundException) {
                val installIntent = Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
                    data = apkUri
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(installIntent)
            }
            mapOf("status" to "launched", "message" to "")
        } catch (e: Exception) {
            mapOf(
                "status" to "error",
                "message" to ("拉起系统安装器失败：${e.message ?: "未知错误"}")
            )
        }
    }

    private fun renderPdfFirstPage(pdfPath: String, outPath: String, maxWidth: Int): Boolean {
        var pfd: ParcelFileDescriptor? = null
        var renderer: PdfRenderer? = null
        var page: PdfRenderer.Page? = null
        var bitmap: Bitmap? = null
        return try {
            val pdfFile = File(pdfPath)
            if (!pdfFile.exists() || pdfFile.length() < 100L) return false
            pfd = ParcelFileDescriptor.open(pdfFile, ParcelFileDescriptor.MODE_READ_ONLY)
            renderer = PdfRenderer(pfd)
            if (renderer.pageCount <= 0) return false
            page = renderer.openPage(0)
            val srcW = page.width.coerceAtLeast(1)
            val srcH = page.height.coerceAtLeast(1)
            val scale = maxWidth.toFloat() / srcW.toFloat()
            val outW = (srcW * scale).toInt().coerceAtLeast(1)
            val outH = (srcH * scale).toInt().coerceAtLeast(1)
            bitmap = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            canvas.drawColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)

            val outFile = File(outPath)
            outFile.parentFile?.mkdirs()
            val isJpeg = outPath.endsWith(".jpg", ignoreCase = true) ||
                outPath.endsWith(".jpeg", ignoreCase = true)
            FileOutputStream(outFile).use { fos ->
                if (isJpeg) {
                    bitmap.compress(Bitmap.CompressFormat.JPEG, 88, fos)
                } else {
                    bitmap.compress(Bitmap.CompressFormat.PNG, 92, fos)
                }
                fos.flush()
            }
            outFile.exists() && outFile.length() > 1000L
        } catch (_: Exception) {
            false
        } finally {
            try { bitmap?.recycle() } catch (_: Exception) {}
            try { page?.close() } catch (_: Exception) {}
            try { renderer?.close() } catch (_: Exception) {}
            try { pfd?.close() } catch (_: Exception) {}
        }
    }

    private fun openLocalFileWithProvider(filePath: String, mimeType: String): Boolean {
        return try {
            val file = File(filePath)
            if (!file.exists()) return false
            val uri = FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.fileprovider",
                file
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, mimeType)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(Intent.createChooser(intent, "打开文件"))
            true
        } catch (_: Exception) {
            false
        }
    }

    @Suppress("DEPRECATION")
    private fun exportToDownloads(filePath: String, displayName: String, mimeType: String): Boolean {
        return try {
            val src = File(filePath)
            if (!src.exists()) return false
            val safeName = displayName.replace(Regex("[\\\\/:*?\"<>|]"), "_")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                    put(MediaStore.Downloads.MIME_TYPE, mimeType)
                    put(MediaStore.Downloads.RELATIVE_PATH, "${Environment.DIRECTORY_DOWNLOADS}/水池")
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }
                val resolver = applicationContext.contentResolver
                val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    ?: return false
                resolver.openOutputStream(uri)?.use { out ->
                    src.inputStream().use { input -> input.copyTo(out) }
                } ?: return false
                val done = ContentValues().apply {
                    put(MediaStore.Downloads.IS_PENDING, 0)
                }
                resolver.update(uri, done, null, null)
                true
            } else {
                val dlDir = File(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                    "水池"
                )
                dlDir.mkdirs()
                val dest = File(dlDir, safeName)
                src.copyTo(dest, overwrite = true)
                dest.exists()
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun extractFlutterAssetToCache(assetRelativePath: String, cacheName: String): File? {
        return try {
            val outFile = File(cacheDir, cacheName)
            val fullAssetPath = "flutter_assets/$assetRelativePath"
            assets.open(fullAssetPath).use { input ->
                val bytes = input.readBytes()
                if (!outFile.exists() || outFile.length() != bytes.size.toLong()) {
                    FileOutputStream(outFile).use { it.write(bytes) }
                }
            }
            outFile
        } catch (_: Exception) {
            null
        }
    }

    private fun ensureOiiaLoaded() {
        synchronized(oiiaLock) {
            if (cachedLoopFile == null || cachedLoopFile?.exists() != true) {
                cachedLoopFile = extractFlutterAssetToCache(
                    "assets/easter_egg/oiia_loop.ogg",
                    "oiia_loop.ogg"
                )
            }
            if (soundPool != null) return

            val wuFile = extractFlutterAssetToCache(
                "assets/easter_egg/oiia_wu.wav",
                "oiia_wu.wav"
            ) ?: return

            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()

            val sp = SoundPool.Builder()
                .setMaxStreams(6)
                .setAudioAttributes(attrs)
                .build()

            sp.setOnLoadCompleteListener { pool, sampleId, status ->
                if (status == 0 && sampleId == wuSoundId) {
                    wuLoaded = true
                    if (pendingWuPlay) {
                        pendingWuPlay = false
                        pool.play(wuSoundId, 1.0f, 1.0f, 1, 0, 1.0f)
                    }
                }
            }

            soundPool = sp
            wuLoaded = false
            wuSoundId = sp.load(wuFile.absolutePath, 1)
        }
    }

    private fun playWuSound() {
        ensureOiiaLoaded()
        val sp = soundPool ?: return
        if (wuLoaded && wuSoundId != 0) {
            sp.play(wuSoundId, 1.0f, 1.0f, 1, 0, 1.0f)
        } else {
            pendingWuPlay = true
        }
    }

    private fun startOiiaLoop() {
        ensureOiiaLoaded()
        stopOiiaLoop()
        val loopFile = cachedLoopFile ?: return
        try {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val player = MediaPlayer().apply {
                setAudioAttributes(attrs)
                setDataSource(loopFile.absolutePath)
                isLooping = true
                prepare()
                start()
            }
            loopPlayer = player
        } catch (_: Exception) {
            stopOiiaLoop()
        }
    }

    private fun stopOiiaLoop() {
        val player = loopPlayer ?: return
        loopPlayer = null
        try {
            if (player.isPlaying) {
                player.stop()
            }
        } catch (_: Exception) {
        }
        try {
            player.release()
        } catch (_: Exception) {
        }
    }

    @Suppress("DEPRECATION")
    private fun vibrateOneShot(durationMs: Long, amplitude: Int) {
        try {
            val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val mgr = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                mgr?.defaultVibrator
            } else {
                getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
            if (vibrator == null || !vibrator.hasVibrator()) return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val amp = amplitude.coerceIn(1, 255)
                vibrator.vibrate(VibrationEffect.createOneShot(durationMs, amp))
            } else {
                vibrator.vibrate(durationMs)
            }
        } catch (_: Exception) {
        }
    }

    private fun normalizeAcceptMimeTypes(rawTypes: List<String>): List<String> {
        val out = LinkedHashSet<String>()
        val mimeMap = MimeTypeMap.getSingleton()
        for (raw in rawTypes) {
            for (token in raw.split(',')) {
                val item = token.trim().lowercase()
                if (item.isEmpty() || item == "*/*") continue
                if (item.contains('/')) {
                    out.add(item)
                } else if (item.startsWith('.') && item.length > 1) {
                    val ext = item.substring(1)
                    val mapped = mimeMap.getMimeTypeFromExtension(ext)
                    if (!mapped.isNullOrBlank()) {
                        out.add(mapped)
                    }
                }
            }
        }
        return out.toList()
    }

    @Suppress("DEPRECATION")
    private fun launchWebViewFilePicker(
        acceptTypes: List<String>,
        allowMultiple: Boolean,
        result: MethodChannel.Result
    ) {
        // Resolve any stale in-flight picker so WebView's filePathCallback never hangs.
        pendingFilePickerResult?.let { prev ->
            pendingFilePickerResult = null
            try {
                prev.success(emptyList<String>())
            } catch (_: Exception) {
            }
        }

        val mimeTypes = normalizeAcceptMimeTypes(acceptTypes)
        fun configureIntent(action: String): Intent {
            return Intent(action).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, allowMultiple)
                if (mimeTypes.isEmpty()) {
                    type = "*/*"
                } else if (mimeTypes.size == 1) {
                    type = mimeTypes[0]
                } else if (mimeTypes.all { it.startsWith("image/") }) {
                    type = "image/*"
                    putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toTypedArray())
                } else {
                    type = "*/*"
                    putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toTypedArray())
                }
            }
        }

        pendingFilePickerResult = result
        try {
            startActivityForResult(
                configureIntent(Intent.ACTION_OPEN_DOCUMENT),
                reqWebViewFilePicker
            )
        } catch (_: ActivityNotFoundException) {
            try {
                startActivityForResult(
                    Intent.createChooser(
                        configureIntent(Intent.ACTION_GET_CONTENT),
                        "选择证明材料"
                    ),
                    reqWebViewFilePicker
                )
            } catch (_: Exception) {
                pendingFilePickerResult = null
                result.success(emptyList<String>())
            }
        } catch (_: Exception) {
            pendingFilePickerResult = null
            result.success(emptyList<String>())
        }
    }

    private fun resolvePickedDisplayName(uri: Uri, index: Int): String {
        var name: String? = null
        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val col = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (col >= 0) name = cursor.getString(col)
                }
            }
        } catch (_: Exception) {
        }
        val clean = (name ?: "")
            .trim()
            .replace(Regex("[\\\\/:*?\"<>|\\s]+"), "_")
        if (clean.isNotEmpty() && clean.contains('.')) {
            return clean
        }
        val mime = try {
            contentResolver.getType(uri)
        } catch (_: Exception) {
            null
        }
        val ext = if (!mime.isNullOrBlank()) {
            MimeTypeMap.getSingleton().getExtensionFromMimeType(mime) ?: "bin"
        } else {
            "jpg"
        }
        val base = if (clean.isNotEmpty()) clean else "upload_${System.currentTimeMillis()}_$index"
        return "$base.$ext"
    }

    private fun copyPickedUriToCache(uri: Uri, index: Int): String {
        return try {
            val uploadDir = File(cacheDir, "webview_uploads")
            if (!uploadDir.exists()) uploadDir.mkdirs()
            val cutoff = System.currentTimeMillis() - 2L * 60L * 60L * 1000L
            uploadDir.listFiles()?.forEach { old ->
                if (old.isFile && old.lastModified() < cutoff) {
                    try {
                        old.delete()
                    } catch (_: Exception) {
                    }
                }
            }
            val displayName = resolvePickedDisplayName(uri, index)
            val target = File(uploadDir, "${System.currentTimeMillis()}_${index}_$displayName")
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(target).use { output ->
                    input.copyTo(output)
                    output.flush()
                }
            } ?: return uri.toString()
            if (target.exists() && target.length() > 0L) {
                Uri.fromFile(target).toString()
            } else {
                uri.toString()
            }
        } catch (_: Exception) {
            uri.toString()
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != reqWebViewFilePicker) return

        val pending = pendingFilePickerResult ?: return
        pendingFilePickerResult = null

        if (resultCode != Activity.RESULT_OK || data == null) {
            pending.success(emptyList<String>())
            return
        }

        val pickedUris = ArrayList<Uri>()
        val clip = data.clipData
        if (clip != null && clip.itemCount > 0) {
            for (i in 0 until clip.itemCount) {
                clip.getItemAt(i)?.uri?.let { pickedUris.add(it) }
            }
        } else {
            data.data?.let { pickedUris.add(it) }
        }

        if (pickedUris.isEmpty()) {
            pending.success(emptyList<String>())
            return
        }

        Thread {
            val resolved = pickedUris.mapIndexed { idx, uri ->
                copyPickedUriToCache(uri, idx)
            }
            runOnUiThread {
                try {
                    pending.success(resolved)
                } catch (_: Exception) {
                }
            }
        }.start()
    }

    override fun onPause() {
        stopOiiaLoop()
        super.onPause()
    }

    override fun onDestroy() {
        stopOiiaLoop()
        try {
            soundPool?.release()
        } catch (_: Exception) {
        }
        soundPool = null
        wuLoaded = false
        wuSoundId = 0
        super.onDestroy()
    }
}
