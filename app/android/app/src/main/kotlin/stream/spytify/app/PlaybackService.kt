package stream.spytify.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.graphics.drawable.Icon
import android.util.Base64
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import java.net.URL
import kotlin.concurrent.thread

/**
 * Giữ nhạc chạy khi tắt màn hình, hiện trình phát ở thông báo và màn hình khóa,
 * và nhường tiếng khi có cuộc gọi. Nhạc vẫn do lõi Rust phát.
 */
class PlaybackService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private lateinit var session: MediaSession
    private lateinit var audio: AudioManager
    private lateinit var focus: AudioFocusRequest
    private lateinit var wakeLock: PowerManager.WakeLock
    private var hasFocus = false
    private var resumeOnFocus = false
    private var artworkSource = ""
    private var artwork: Bitmap? = null

    private val unplugged = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = command("pause")
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        running = this
        val prefs = getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
        mixWithOtherApps = prefs.getBoolean(KEY_MIX_WITH_OTHERS, false)
        duckWithOtherApps = prefs.getBoolean(KEY_DUCK_WITH_OTHERS, false)
        audio = getSystemService(AudioManager::class.java)
        focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build(),
            )
            .setWillPauseWhenDucked(false)
            .setOnAudioFocusChangeListener(::onFocusChange, main)
            .build()
        wakeLock = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "spytify:playback")
            .apply { setReferenceCounted(false) }
        session = MediaSession(this, "Spytify").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() = command("play")
                override fun onPause() = command("pause")
                override fun onSkipToNext() = command("next")
                override fun onSkipToPrevious() = command("prev")
                override fun onSeekTo(pos: Long) = command("seek", pos / 1000.0)
            })
            isActive = true
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, "Playback", NotificationManager.IMPORTANCE_LOW)
                .apply { setShowBadge(false) },
        )
        // Rút tai nghe thì tạm dừng, không chuyển sang loa ngoài.
        registerReceiver(unplugged, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        intent?.action?.let { command(it) }
        refresh()
        return START_NOT_STICKY
    }

    /** Vuốt bỏ app khỏi danh sách gần đây thì tắt hẳn, kể cả nhạc. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
        Process.killProcess(Process.myPid())
    }

    override fun onDestroy() {
        running = null
        unregisterReceiver(unplugged)
        audio.abandonAudioFocusRequest(focus)
        if (wakeLock.isHeld) wakeLock.release()
        session.release()
        super.onDestroy()
    }

    private fun command(method: String, argument: Any? = null) {
        if (method == "pause") resumeOnFocus = false
        onCommand?.invoke(method, argument)
    }

    private fun onFocusChange(change: Int) {
        if (mixWithOtherApps && !duckWithOtherApps) return
        if (mixWithOtherApps && duckWithOtherApps) {
            when (change) {
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK,
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT,
                AudioManager.AUDIOFOCUS_LOSS -> {
                    if (change == AudioManager.AUDIOFOCUS_LOSS) hasFocus = false
                    command("duck", 0.25)
                }
                AudioManager.AUDIOFOCUS_GAIN -> {
                    hasFocus = true
                    command("unduck")
                }
            }
            return
        }
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS -> {
                hasFocus = false
                command("pause")
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                val playing = state.playing
                command("pause")
                resumeOnFocus = playing
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                command("duck", 0.25)
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                hasFocus = true
                command("unduck")
                if (resumeOnFocus) command("play")
                resumeOnFocus = false
            }
        }
    }

    private fun refresh() {
        val now = state
        if (now.playing) {
            if (mixWithOtherApps && !duckWithOtherApps) {
                if (hasFocus) {
                    audio.abandonAudioFocusRequest(focus)
                    hasFocus = false
                }
            } else if (!hasFocus) {
                hasFocus = audio.requestAudioFocus(focus) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
            }
            wakeLock.acquire(WAKE_LIMIT_MS)
        } else if (wakeLock.isHeld) {
            wakeLock.release()
        }
        loadArtwork(now.artwork)
        val artBitmap = artwork ?: fallbackArtwork()
        session.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, now.title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, now.artist)
                .putString(
                    MediaMetadata.METADATA_KEY_ALBUM,
                    now.album.ifBlank { "Spytify" },
                )
                .putLong(MediaMetadata.METADATA_KEY_DURATION, now.durationMs)
                .putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, artBitmap)
                .build(),
        )
        session.setPlaybackState(
            PlaybackState.Builder()
                .setActions(
                    PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
                        PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SEEK_TO or
                        PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS,
                )
                .setState(
                    if (now.playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                    now.positionMs,
                    if (now.playing) now.speed else 0f,
                )
                .build(),
        )
        val notification = notification(now)
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTIFICATION, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(NOTIFICATION, notification)
        }
    }

    private fun notification(now: State): Notification {
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(now.title)
            .setContentText(now.artist)
            .setSubText(now.album.ifBlank { "Spytify" })
            .setLargeIcon(artwork ?: fallbackArtwork())
            .setColor(0xFFFF4163.toInt())
            .setColorized(true)
            .setContentIntent(open)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOngoing(now.playing)
            .addAction(action(android.R.drawable.ic_media_previous, "Previous", "prev"))
            .addAction(
                if (now.playing) {
                    action(android.R.drawable.ic_media_pause, "Pause", "pause")
                } else {
                    action(android.R.drawable.ic_media_play, "Play", "play")
                },
            )
            .addAction(action(android.R.drawable.ic_media_next, "Next", "next"))
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(session.sessionToken)
                    .setShowActionsInCompactView(0, 1, 2),
            )
            .build()
    }

    private fun action(icon: Int, title: String, method: String): Notification.Action {
        val intent = PendingIntent.getService(
            this, 0,
            Intent(this, PlaybackService::class.java).setAction(method),
            PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Action.Builder(Icon.createWithResource(this, icon), title, intent).build()
    }

    private fun fallbackArtwork(): Bitmap {
        val size = 512
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val bg = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = LinearGradient(
                0f, 0f, size.toFloat(), size.toFloat(),
                0xFF0F121C.toInt(), 0xFF24101F.toInt(),
                Shader.TileMode.CLAMP,
            )
        }
        canvas.drawRect(0f, 0f, size.toFloat(), size.toFloat(), bg)
        val glow = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0x2EFF4163 }
        canvas.drawCircle(size / 2f, size / 2f - 18f, 130f, glow)
        val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xE6FFFFFF.toInt()
            textSize = 46f
            textAlign = Paint.Align.CENTER
            isFakeBoldText = true
            letterSpacing = 0.14f
        }
        canvas.drawText("SPYTIFY", size / 2f, size - 78f, text)
        return bmp
    }

    private fun download(url: String): ByteArray =
        URL(url).openConnection().apply {
            connectTimeout = 8000
            readTimeout = 8000
        }.getInputStream().use { it.readBytes() }

    /** `hqdefault.jpg` cắt dải đen xong chỉ còn cao 270 px. Video không có ảnh lớn thì trả 404. */
    private fun sharperYouTubeFrame(source: String): String? =
        Regex("^https://i\\.ytimg\\.com/vi/([^/]+)/").find(source)
            ?.let { "https://i.ytimg.com/vi/${it.groupValues[1]}/maxresdefault.jpg" }

    /** Lấy ô vuông ở giữa. Ảnh 4:3 của YouTube còn có dải đen trên và dưới khung 16:9. */
    private fun squareCover(image: Bitmap, fromYouTube: Boolean): Bitmap {
        val framed = fromYouTube && image.width * 3 == image.height * 4
        val side = minOf(image.width, if (framed) image.width * 9 / 16 else image.height)
        return Bitmap.createBitmap(
            image, (image.width - side) / 2, (image.height - side) / 2, side, side,
        )
    }

    private fun loadArtwork(source: String) {
        if (source == artworkSource) return
        artworkSource = source
        artwork = null
        if (!source.startsWith("https://") &&
            !source.startsWith("http://") &&
            !source.startsWith("/") &&
            !source.startsWith("data:image/")
        ) {
            return
        }
        thread {
            val image = runCatching {
                val bytes = when {
                    source.startsWith("data:image/") -> {
                        val comma = source.indexOf(',')
                        if (comma <= 0) return@runCatching null
                        Base64.decode(source.substring(comma + 1), Base64.DEFAULT)
                    }
                    source.startsWith("/") -> java.io.File(source).readBytes()
                    else -> sharperYouTubeFrame(source)
                        ?.let { runCatching { download(it) }.getOrNull() }
                        ?: download(source)
                }
                val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, size)
                val scale = maxOf(1, minOf(size.outWidth, size.outHeight) / 768)
                BitmapFactory.decodeByteArray(
                    bytes, 0, bytes.size,
                    BitmapFactory.Options().apply { inSampleSize = scale },
                )?.let { squareCover(it, fromYouTube = "://i.ytimg.com/" in source) }
            }.getOrNull() ?: return@thread
            main.post {
                if (artworkSource != source || running !== this) return@post
                artwork = image
                refresh()
            }
        }
    }

    private class State(
        val title: String = "",
        val artist: String = "",
        val album: String = "",
        val artwork: String = "",
        val durationMs: Long = 0,
        val positionMs: Long = 0,
        val speed: Float = 1f,
        val playing: Boolean = false,
    )

    companion object {
        private const val CHANNEL = "playback"
        private const val NOTIFICATION = 1
        private const val PREFS_NAME = "spytify_audio_prefs"
        private const val KEY_MIX_WITH_OTHERS = "mix_with_other_apps"
        private const val KEY_DUCK_WITH_OTHERS = "duck_with_other_apps"

        /** Được gia hạn mỗi lần đổi bài, nên không giữ máy thức mãi. */
        private const val WAKE_LIMIT_MS = 6 * 60 * 60 * 1000L

        /** Gửi nút bấm về Dart. */
        var onCommand: ((String, Any?) -> Unit)? = null

        @Volatile
        private var mixWithOtherApps = false
        @Volatile
        private var duckWithOtherApps = false

        private var state = State()
        private var running: PlaybackService? = null

        fun setMixWithOtherApps(context: Context, enabled: Boolean, duck: Boolean = false) {
            mixWithOtherApps = enabled
            duckWithOtherApps = duck
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .putBoolean(KEY_MIX_WITH_OTHERS, enabled)
                .putBoolean(KEY_DUCK_WITH_OTHERS, duck)
                .apply()
            if (!duck) onCommand?.invoke("unduck", null)
            running?.refresh()
        }

        fun restoreFromDuck() {
            if (duckWithOtherApps) {
                onCommand?.invoke("unduck", null)
                running?.refresh()
            }
        }

        fun update(context: Context, args: Map<*, *>) {
            val service = running
            if (args["hasTrack"] != true) {
                service?.stopSelf()
                return
            }
            fun ms(key: String) = (((args[key] as? Number)?.toDouble() ?: 0.0) * 1000).toLong()
            state = State(
                title = args["title"] as? String ?: "",
                artist = args["artist"] as? String ?: "",
                album = args["album"] as? String ?: "",
                artwork = args["artwork"] as? String ?: "",
                durationMs = ms("duration"),
                positionMs = ms("position"),
                speed = (args["speed"] as? Number)?.toFloat() ?: 1f,
                playing = args["isPlaying"] == true,
            )
            if (service != null) {
                service.refresh()
            } else if (state.playing) {
                // Android không cho mở dịch vụ khi app đang ẩn, lần sau sẽ thử lại.
                runCatching { context.startForegroundService(Intent(context, PlaybackService::class.java)) }
            }
        }
    }
}
