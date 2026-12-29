package stream.spytify.app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Matrix
import android.graphics.SurfaceTexture
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.Surface
import android.view.TextureView
import android.view.View
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import kotlin.concurrent.thread

/** Đầu kia của kênh `spytify/platform`, xem `lib/platform/phone_bridge.dart`. */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var pendingLink: String? = null
    private var dartReady = false
    private var pickResult: MethodChannel.Result? = null
    private var folderResult: MethodChannel.Result? = null
    private var pendingApk: File? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        NativeCore.prepare(this)
        if (savedInstanceState == null) pendingLink = linkOf(intent)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "spytify/canvas_video",
            SpyCanvasVideoViewFactory(),
        )
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spytify/platform")
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "nowPlaying" -> {
                    PlaybackService.update(this, call.arguments as? Map<*, *> ?: emptyMap<Any, Any>())
                    result.success(null)
                }
                "setMixWithOtherApps" -> {
                    val args = call.arguments as? Map<*, *>
                    val mix = if (args != null) args["mix"] == true else call.arguments == true
                    val duck = args?.get("duck") == true
                    PlaybackService.setMixWithOtherApps(this, mix, duck)
                    result.success(null)
                }
                "canvasVideoSync" -> {
                    val args = call.arguments as? Map<*, *>
                    val playing = args?.get("playing") == true
                    SpyCanvasVideoView.syncPlaying(playing)
                    result.success(null)
                }
                "openUrl" -> {
                    openUrl(call.arguments as? String)
                    result.success(null)
                }
                "ready" -> {
                    dartReady = true
                    result.success(pendingLink)
                    pendingLink = null
                }
                "pickImageFile" -> pickFile("image/*", result)
                "pickAudioFile" -> pickFile("audio/*", result)
                "pickFolder" -> pickMusicFolder(result)
                "installApk" -> installApk(call.arguments as? String, result)
                else -> result.notImplemented()
            }
        }
        this.channel = channel
        PlaybackService.onCommand = { method, argument -> channel.invokeMethod(method, argument) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val link = linkOf(intent) ?: return
        if (dartReady) channel?.invokeMethod("openLink", link) else pendingLink = link
    }

    /** Nút quay lại ở màn đầu chỉ ẩn app, để nhạc không bị ngắt. */
    override fun popSystemNavigator(): Boolean {
        moveTaskToBack(true)
        return true
    }

    override fun onResume() {
        super.onResume()
        PlaybackService.restoreFromDuck()
        val apk = pendingApk
        if (apk != null && packageManager.canRequestPackageInstalls()) {
            pendingApk = null
            launchApkInstaller(apk)
        }
    }

    override fun onDestroy() {
        PlaybackService.onCommand = null
        super.onDestroy()
    }

    private fun installApk(sourcePath: String?, result: MethodChannel.Result) {
        if (sourcePath.isNullOrBlank()) {
            result.error("invalid_apk", "Missing APK path", null)
            return
        }
        thread {
            try {
                val src = File(sourcePath)
                if (!src.exists()) {
                    runOnUiThread { result.error("missing_apk", "APK file not found", null) }
                    return@thread
                }
                val dir = File(cacheDir, "updates").apply { mkdirs() }
                val target = File(dir, "spytify-update.apk")
                if (src.canonicalPath != target.canonicalPath) {
                    src.copyTo(target, overwrite = true)
                }
                runOnUiThread {
                    if (!packageManager.canRequestPackageInstalls()) {
                        pendingApk = target
                        val settings = Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:$packageName"),
                        )
                        runCatching { startActivity(settings) }
                        result.success("permission_requested")
                    } else {
                        launchApkInstaller(target)
                        result.success("launched")
                    }
                }
            } catch (e: Exception) {
                runOnUiThread { result.error("install_failed", e.message, null) }
            }
        }
    }

    private fun launchApkInstaller(apkFile: File) {
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", apkFile)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        runCatching { startActivity(intent) }
    }

    private fun linkOf(intent: Intent?): String? =
        intent?.takeIf { it.action == Intent.ACTION_VIEW }?.dataString

    private fun openUrl(url: String?) {
        if (url == null) return
        runCatching { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
    }

    // MARK: - Chọn file

    private fun pickFile(type: String, result: MethodChannel.Result) {
        pickResult?.success(null)
        pickResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(type)
        try {
            startActivityForResult(intent, PICK_FILE)
        } catch (_: Exception) {
            pickResult = null
            result.success(null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_FOLDER) {
            val result = folderResult ?: return
            folderResult = null
            val treeUri = data?.data
            if (resultCode != Activity.RESULT_OK || treeUri == null) {
                result.success(null)
                return
            }
            thread {
                val resolved = resolveTreePath(treeUri)
                    ?.takeIf { File(it).canRead() }
                    ?: copyTreeAudioToApp(treeUri)
                    ?: musicFolder()
                runOnUiThread { result.success(resolved) }
            }
            return
        }
        if (requestCode != PICK_FILE) return
        val result = pickResult ?: return
        pickResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        thread {
            val path = runCatching { copyToApp(uri) }.getOrNull()
            runOnUiThread { result.success(path) }
        }
    }

    /** Lõi Rust chỉ đọc được đường dẫn thật, nên chép file đã chọn vào app. */
    private fun copyToApp(uri: Uri): String {
        val name = contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { if (it.moveToFirst()) it.getString(0) else null }
            ?.replace(Regex("[\\\\/:*?\"<>|]"), "_")
            ?.takeIf { it.isNotBlank() && it != "." && it != ".." }
            ?: "file"
        val dir = File(filesDir, "picked/${System.currentTimeMillis()}").apply { mkdirs() }
        val target = File(dir, name)
        contentResolver.openInputStream(uri)!!.use { input ->
            target.outputStream().use { input.copyTo(it) }
        }
        return target.path
    }

    /** Mở trình chọn thư mục trên Android sau khi được cấp quyền đọc nhạc. */
    private fun pickMusicFolder(result: MethodChannel.Result) {
        folderResult?.success(null)
        folderResult = result
        if (checkSelfPermission(audioPermission) == PackageManager.PERMISSION_GRANTED) {
            openFolderPicker()
            return
        }
        requestPermissions(arrayOf(audioPermission), READ_AUDIO)
    }

    private fun openFolderPicker() {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
        try {
            startActivityForResult(intent, PICK_FOLDER)
        } catch (_: Exception) {
            folderResult?.success(musicFolder())
            folderResult = null
        }
    }

    private fun resolveTreePath(treeUri: Uri): String? {
        val docId = runCatching { DocumentsContract.getTreeDocumentId(treeUri) }.getOrNull()
            ?: return null
        val parts = docId.split(":", limit = 2)
        if (parts.isEmpty()) return null
        val root = parts[0]
        val rel = if (parts.size > 1) parts[1].trimStart('/') else ""
        val base = if (root.equals("primary", ignoreCase = true)) {
            Environment.getExternalStorageDirectory().path
        } else {
            "/storage/$root"
        }
        val candidate = if (rel.isEmpty()) base else "$base/$rel"
        return if (File(candidate).exists()) candidate else null
    }

    /** Fallback cho Android 11+ khi thư mục nằm ngoài vùng đọc trực tiếp của Rust. */
    private fun copyTreeAudioToApp(treeUri: Uri): String? {
        val treeDocId = runCatching { DocumentsContract.getTreeDocumentId(treeUri) }.getOrNull()
            ?: return null
        val folderName = treeDocId.substringAfterLast('/').substringAfterLast(':')
            .replace(Regex("[\\\\/:*?\"<>|]"), "_")
            .ifBlank { "Imported" }
        val destDir = File(filesDir, "music/$folderName").apply { mkdirs() }
        val audioExts = setOf("mp3", "flac", "wav", "m4a", "aac", "ogg", "opus", "wma", "aiff")
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, treeDocId)
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_SIZE,
        )
        runCatching {
            contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
                while (cursor.moveToNext()) {
                    val docId = cursor.getString(0) ?: continue
                    val rawName = cursor.getString(1) ?: continue
                    val size = if (cursor.isNull(2)) -1L else cursor.getLong(2)
                    val ext = rawName.substringAfterLast('.', "").lowercase()
                    if (ext !in audioExts) continue
                    val safeName = rawName.replace(Regex("[\\\\/:*?\"<>|]"), "_")
                    val target = File(destDir, safeName)
                    if (target.exists() && size > 0L && target.length() == size) continue
                    val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                    runCatching {
                        contentResolver.openInputStream(docUri)?.use { input ->
                            target.outputStream().use { input.copyTo(it) }
                        }
                    }
                }
            }
        }
        return destDir.path
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != READ_AUDIO) return
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        if (granted) {
            openFolderPicker()
        } else {
            folderResult?.success(null)
            folderResult = null
        }
    }

    private val audioPermission
        get() = if (Build.VERSION.SDK_INT >= 33) {
            Manifest.permission.READ_MEDIA_AUDIO
        } else {
            Manifest.permission.READ_EXTERNAL_STORAGE
        }

    private fun musicFolder(): String =
        Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC).path

    private companion object {
        const val PICK_FILE = 41
        const val READ_AUDIO = 42
        const val PICK_FOLDER = 43
    }
}

/** Native muted vertical-crop MediaPlayer TextureView for Canvas mode on Android. */
private class SpyCanvasVideoViewFactory :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val map = args as? Map<*, *> ?: emptyMap<Any, Any>()
        return SpyCanvasVideoView(context, map)
    }
}

private class SpyCanvasVideoView(
    context: Context,
    args: Map<*, *>,
) : PlatformView, TextureView.SurfaceTextureListener {
    private val textureView = TextureView(context).apply {
        surfaceTextureListener = this@SpyCanvasVideoView
    }
    private val url = args["url"] as? String ?: ""
    private val startMs = (((args["startSec"] as? Number)?.toDouble() ?: 0.0) * 1000).toInt()
    private var shouldPlay = args["playing"] != false
    private var player: MediaPlayer? = null
    private var surface: Surface? = null
    private var videoW = 0
    private var videoH = 0

    init {
        active = this
    }

    override fun getView(): View = textureView

    override fun onSurfaceTextureAvailable(st: SurfaceTexture, width: Int, height: Int) {
        if (url.isBlank()) return
        val s = Surface(st)
        surface = s
        try {
            val mp = MediaPlayer().apply {
                setDataSource(url)
                setSurface(s)
                setVolume(0f, 0f)
                isLooping = true
                setOnVideoSizeChangedListener { _, w, h ->
                    videoW = w
                    videoH = h
                    applyCenterCrop(textureView.width, textureView.height)
                }
                setOnPreparedListener { p ->
                    if (startMs > 500) {
                        runCatching { p.seekTo(startMs) }
                    }
                    if (shouldPlay) p.start()
                }
                setOnErrorListener { _, _, _ -> true }
                prepareAsync()
            }
            player = mp
        } catch (_: Throwable) {}
    }

    override fun onSurfaceTextureSizeChanged(st: SurfaceTexture, width: Int, height: Int) {
        applyCenterCrop(width, height)
    }

    override fun onSurfaceTextureDestroyed(st: SurfaceTexture): Boolean {
        releasePlayer()
        return true
    }

    override fun onSurfaceTextureUpdated(st: SurfaceTexture) {}

    private fun applyCenterCrop(viewW: Int, viewH: Int) {
        if (viewW <= 0 || viewH <= 0 || videoW <= 0 || videoH <= 0) return
        val viewRatio = viewW.toFloat() / viewH.toFloat()
        val videoRatio = videoW.toFloat() / videoH.toFloat()
        var scaleX = 1f
        var scaleY = 1f
        if (videoRatio > viewRatio) {
            scaleX = videoRatio / viewRatio
        } else {
            scaleY = viewRatio / videoRatio
        }
        val matrix = Matrix()
        matrix.setScale(scaleX, scaleY, viewW / 2f, viewH / 2f)
        textureView.setTransform(matrix)
    }

    fun setPlaying(playing: Boolean) {
        shouldPlay = playing
        val mp = player ?: return
        runCatching {
            if (playing && !mp.isPlaying) mp.start()
            else if (!playing && mp.isPlaying) mp.pause()
        }
    }

    private fun releasePlayer() {
        runCatching { player?.stop() }
        runCatching { player?.release() }
        player = null
        runCatching { surface?.release() }
        surface = null
    }

    override fun dispose() {
        if (active === this) active = null
        releasePlayer()
    }

    companion object {
        @Volatile
        private var active: SpyCanvasVideoView? = null

        fun syncPlaying(playing: Boolean) {
            active?.setPlaying(playing)
        }
    }
}
