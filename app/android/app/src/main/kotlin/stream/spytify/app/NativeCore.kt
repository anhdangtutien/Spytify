package stream.spytify.app

import android.content.Context
import android.system.Os
import java.io.File

/** Lõi Rust, xem `core/src/android_support.rs`. */
object NativeCore {
    private var ready = false

    /**
     * Phải chạy trước khi Flutter mở lõi: đặt các thư mục ghi được, rồi đưa
     * Context cho phần phát nhạc.
     */
    fun prepare(context: Context) {
        if (ready) return
        val app = context.applicationContext
        val userFiles = app.getExternalFilesDir(null) ?: app.filesDir
        Os.setenv("HOME", app.filesDir.path, true)
        Os.setenv("TMPDIR", app.cacheDir.path, true)
        Os.setenv("SPYTIFY_USER_FILES", File(userFiles, "Spytify").apply { mkdirs() }.path, true)
        System.loadLibrary("ferrum_core")
        MasterKey.load(app)?.let(::provideMasterKey)
        init(app)
        ready = true
    }

    private external fun init(context: Context)

    private external fun provideMasterKey(key: ByteArray)
}
