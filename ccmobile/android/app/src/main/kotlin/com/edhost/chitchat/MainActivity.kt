package com.edhost.chitchat

import android.app.PictureInPictureParams
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.util.Rational
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.core.content.IntentCompat
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    // Picture-in-picture during a video call.
    private var pipEnabled = false
    private var pipChannel: MethodChannel? = null

    // Share shortcut: when the user taps a suggested contact in the Sharesheet,
    // the intent carries the pre-selected chatId so we skip the picker entirely.
    private var shortcutChannel: MethodChannel? = null

    /** Extract shortcut target from an intent, or null. */
    private fun shortcutTarget(i: Intent?): Map<String, String>? {
        val chatId = i?.getStringExtra("shortcut_chat_id") ?: return null
        return mapOf(
            "chatId" to chatId,
            "uid"    to (i.getStringExtra("shortcut_uid")   ?: ""),
            "name"   to (i.getStringExtra("shortcut_name")  ?: ""),
        )
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Log.d("MainActivity", "========================================")
        Log.d("MainActivity", "onCreate called")
        logIntent(intent)
        Log.d("MainActivity", "========================================")
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        Log.d("MainActivity", "onNewIntent called - Received new intent!")
        logIntent(intent)
        setIntent(intent) // Important: update the intent so share_handler sees it.
        // Push the shortcut target to Dart if the new intent carries one.
        shortcutTarget(intent)?.let { target ->
            main.post { shortcutChannel?.invokeMethod("shortcutTarget", target) }
        }
    }

    private fun logIntent(intent: Intent?) {
        if (intent == null) { Log.d("MainActivity", "Intent is null"); return }
        Log.d("MainActivity", "Action: ${intent.action}")
        Log.d("MainActivity", "Type: ${intent.type}")
        intent.getStringExtra(Intent.EXTRA_TEXT)?.let { Log.d("MainActivity", "EXTRA_TEXT: $it") }
        IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)?.let {
            Log.d("MainActivity", "EXTRA_STREAM (multiple): ${it.size} items")
        }
        intent.clipData?.let { Log.d("MainActivity", "ClipData: ${it.itemCount} items") }
    }

    @androidx.annotation.RequiresApi(26)
    private fun pipParams(): PictureInPictureParams {
        val b = PictureInPictureParams.Builder().setAspectRatio(Rational(9, 16))
        if (Build.VERSION.SDK_INT >= 31) b.setAutoEnterEnabled(pipEnabled)
        return b.build()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (pipEnabled && Build.VERSION.SDK_INT in 26..30) {
            try { enterPictureInPictureMode(pipParams()) } catch (_: Exception) {}
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipChannel?.invokeMethod("changed", isInPictureInPictureMode)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Launcher icon: one activity-alias per icon, exactly one enabled.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "chitchat/app_icon").setMethodCallHandler { call, result ->
            val aliases = mapOf(
                "default" to "IconDefault", "dark" to "IconDark", "gradient" to "IconGradient",
                "mono" to "IconMono", "classic" to "IconClassic",
            )
            fun component(alias: String) = ComponentName(this, "com.edhost.chitchat.$alias")
            when (call.method) {
                "supported" -> result.success(true)
                "current" -> {
                    val on = aliases.entries.firstOrNull {
                        packageManager.getComponentEnabledSetting(component(it.value)) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                    }
                    result.success(on?.key ?: "default")
                }
                "set" -> {
                    val id = call.argument<String>("id")
                    if (id == null || !aliases.containsKey(id)) {
                        result.error("bad_args", "Unknown icon", null)
                    } else {
                        // Enable the new one first so there is always a launcher entry.
                        for ((key, alias) in aliases) {
                            if (key == id) packageManager.setComponentEnabledSetting(component(alias), PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
                        }
                        for ((key, alias) in aliases) {
                            if (key != id) packageManager.setComponentEnabledSetting(component(alias), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
                        }
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // ── Picture-in-picture ────────────────────────────────────────────────
        pipChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "chitchat/pip",
        ).also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "setEnabled" -> {
                        pipEnabled = call.arguments == true
                        if (Build.VERSION.SDK_INT >= 26) {
                            try { setPictureInPictureParams(pipParams()) } catch (_: Exception) {}
                        }
                        result.success(null)
                    }
                    // Dart calls this when it knows the user is leaving the app
                    // during a live video call (AppLifecycleState.paused).
                    // This guarantees PiP on all API levels without relying on
                    // the race-prone autoEnterEnabled path alone.
                    "enter" -> {
                        if (pipEnabled && Build.VERSION.SDK_INT >= 26) {
                            try { enterPictureInPictureMode(pipParams()) } catch (_: Exception) {}
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        // ── Screen sharing (MediaProjection foreground service) ───────────────
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "chitchat/screen_share",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "startService" -> ScreenShareService.start(applicationContext) { ok -> result.success(ok) }
                "stopService" -> { ScreenShareService.stop(applicationContext); result.success(null) }
                else -> result.notImplemented()
            }
        }

        // ── Video editing (thumbnails / trim / concatAudio) ───────────────────
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "chitchat/video_edit",
        ).setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            if (path == null) {
                result.error("bad_args", "path is required", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "concatAudio" -> {
                    val paths = call.argument<List<String>>("paths") ?: listOf(path)
                    worker.execute {
                        try {
                            val out = concatAudio(paths)
                            main.post { result.success(out) }
                        } catch (e: Exception) {
                            main.post { result.error("concat_failed", e.message ?: "Could not join", null) }
                        }
                    }
                }
                "thumbnails" -> {
                    val count = (call.argument<Int>("count") ?: 10).coerceAtLeast(1)
                    val height = (call.argument<Double>("height") ?: 120.0).toInt()
                    worker.execute {
                        try {
                            val frames = thumbnails(path, count, height)
                            main.post { result.success(frames) }
                        } catch (e: Exception) {
                            main.post { result.error("thumbs_failed", e.message, null) }
                        }
                    }
                }
                "compress" -> {
                    // Media3 Transformer must be started on the main thread (this one).
                    compressVideo(
                        path,
                        call.argument<Int>("height") ?: 720,
                        call.argument<Int>("bitrate") ?: 2_500_000,
                        result,
                    )
                }
                "trim" -> {
                    val start = (call.argument<Int>("startMs") ?: 0).toLong()
                    val end = (call.argument<Int>("endMs") ?: 0).toLong()
                    if (end <= start) {
                        result.error("bad_range", "Invalid trim range", null)
                        return@setMethodCallHandler
                    }
                    worker.execute {
                        try {
                            val out = trim(path, start * 1000, end * 1000, call.argument<Boolean>("mute") == true)
                            main.post { result.success(out) }
                        } catch (e: Exception) {
                            main.post { result.error("trim_failed", e.message ?: "Trim failed", null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

                // ── "Continue with <number>" across ChitChat and ChitChat Business ────
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "chitchat/shared_accounts").setMethodCallHandler { call, result ->
            when (call.method) {
                "publish" -> {
                    val numbers = (call.argument<List<*>>("numbers") ?: emptyList<Any>()).filterIsInstance<String>()
                    SharedAccounts.publish(applicationContext, numbers)
                    result.success(null)
                }
                "read" -> worker.execute {
                    val numbers = SharedAccounts.fromOtherApps(applicationContext)
                    main.post { result.success(numbers) }
                }
                else -> result.notImplemented()
            }
        }
        // ── Share Shortcuts (Android Direct Share / Sharing Shortcuts row) ────
        // Dart pushes ranked conversations so they appear in the Sharesheet.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "chitchat/shortcuts",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "push" -> {
                    @Suppress("UNCHECKED_CAST")
                    val list = call.arguments as? List<Map<String, Any?>> ?: emptyList()
                    worker.execute {
                        ShareShortcutsManager.push(applicationContext, list)
                        main.post { result.success(null) }
                    }
                }
                "clear" -> {
                    worker.execute {
                        ShareShortcutsManager.clear(applicationContext)
                        main.post { result.success(null) }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // ── Shortcut target channel ───────────────────────────────────────────
        // When the user taps a suggested contact shortcut in the Sharesheet,
        // this channel delivers the pre-selected chatId/uid/name to Dart so the
        // share sheet can send directly without the user tapping again.
        shortcutChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "chitchat/shortcut_target",
        ).also { ch ->
            // Dart calls getInitial() once on startup to pick up the target
            // that was present when the Flutter engine first started.
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitial" -> result.success(shortcutTarget(intent))
                    else -> result.notImplemented()
                }
            }
        }
    }

    // ── Private helpers ───────────────────────────────────────────────────────

    private fun thumbnails(path: String, count: Int, height: Int): List<ByteArray> {
        val r = MediaMetadataRetriever()
        try {
            r.setDataSource(path)
            val durationUs = (r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLong() ?: 0L) * 1000
            val out = ArrayList<ByteArray>()
            for (i in 0 until count) {
                val t = (durationUs * (i + 0.5) / count).toLong()
                val frame = r.getFrameAtTime(t, MediaMetadataRetriever.OPTION_CLOSEST_SYNC) ?: continue
                val w = (frame.width * height.toFloat() / frame.height).toInt().coerceAtLeast(1)
                val scaled = Bitmap.createScaledBitmap(frame, w, height, true)
                val bytes = ByteArrayOutputStream()
                scaled.compress(Bitmap.CompressFormat.JPEG, 60, bytes)
                out.add(bytes.toByteArray())
                if (scaled != frame) scaled.recycle()
                frame.recycle()
            }
            return out
        } finally {
            r.release()
        }
    }

    /** AAC segments appended without re-encoding into one MPEG-4 file. */
    private fun concatAudio(paths: List<String>): String {
        val outFile = File(cacheDir, "voice_${UUID.randomUUID()}.m4a")
        val muxer = MediaMuxer(outFile.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var track = -1
        var offsetUs = 0L
        val buffer = ByteBuffer.allocate(1 shl 20)
        val info = MediaCodec.BufferInfo()
        try {
            for (p in paths) {
                val extractor = MediaExtractor()
                try {
                    extractor.setDataSource(p)
                    val index = (0 until extractor.trackCount).firstOrNull {
                        extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)
                            ?.startsWith("audio/") == true
                    } ?: continue
                    val format = extractor.getTrackFormat(index)
                    extractor.selectTrack(index)
                    if (track < 0) {
                        track = muxer.addTrack(format)
                        muxer.start()
                    }
                    val rate = if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE))
                        format.getInteger(MediaFormat.KEY_SAMPLE_RATE) else 22050
                    val frameUs = 1024L * 1_000_000L / rate
                    var lastUs = -frameUs
                    while (true) {
                        info.offset = 0
                        info.size = extractor.readSampleData(buffer, 0)
                        if (info.size < 0) break
                        lastUs = extractor.sampleTime
                        info.presentationTimeUs = offsetUs + lastUs
                        info.flags = MediaCodec.BUFFER_FLAG_KEY_FRAME
                        muxer.writeSampleData(track, buffer, info)
                        extractor.advance()
                    }
                    offsetUs += lastUs + frameUs
                } finally {
                    extractor.release()
                }
            }
            if (track < 0) throw IllegalStateException("No audio in the recording")
            muxer.stop()
            return outFile.path
        } finally {
            try { muxer.release() } catch (_: Exception) {}
        }
    }

    /**
     * Smaller copy for uploading (Settings > Storage and data): short edge
     * [height] px, H.264 at [bitrate], AAC audio. A video already at or under
     * that size is returned as the same path. Answers on the main thread.
     */
    @androidx.annotation.OptIn(markerClass = [UnstableApi::class])
    private fun compressVideo(path: String, height: Int, bitrate: Int, result: MethodChannel.Result) {
        val out = File(cacheDir, "cmp_${UUID.randomUUID()}.mp4")
        try {
            var w = 0
            var h = 0
            var rotation = 0
            val r = MediaMetadataRetriever()
            try {
                r.setDataSource(path)
                w = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toInt() ?: 0
                h = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toInt() ?: 0
                rotation = r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toInt() ?: 0
            } finally {
                r.release()
            }
            if (rotation == 90 || rotation == 270) { val t = w; w = h; h = t }
            val shortEdge = minOf(w, h)
            if (shortEdge <= 0 || shortEdge <= height) {
                result.success(path)
                return
            }
            val scale = height.toDouble() / shortEdge
            // Even sizes: H.264 encoders need them.
            val outW = ((w * scale).toInt() / 2) * 2
            val outH = ((h * scale).toInt() / 2) * 2
            val encoder = DefaultEncoderFactory.Builder(this)
                .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(bitrate).build())
                .build()
            val transformer = Transformer.Builder(this)
                .setVideoMimeType(MimeTypes.VIDEO_H264)
                .setAudioMimeType(MimeTypes.AUDIO_AAC)
                .setEncoderFactory(encoder)
                .addListener(object : Transformer.Listener {
                    override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                        result.success(out.path)
                    }
                    override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                        out.delete()
                        result.error("compress_failed", exportException.message ?: "Could not compress the video", null)
                    }
                })
                .build()
            val item = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(File(path))))
                .setEffects(Effects(emptyList(), listOf(Presentation.createForWidthAndHeight(outW, outH, Presentation.LAYOUT_SCALE_TO_FIT))))
                .build()
            transformer.start(item, out.path)
        } catch (e: Exception) {
            out.delete()
            result.error("compress_failed", e.message ?: "Could not compress the video", null)
        }
    }

    /** No re-encode passthrough trim using MediaExtractor + MediaMuxer. */
    private fun trim(path: String, startUs: Long, endUs: Long, mute: Boolean = false): String {
        val outFile = File(cacheDir, "trim_${UUID.randomUUID()}.mp4")
        val extractor = MediaExtractor()
        extractor.setDataSource(path)
        val muxer = MediaMuxer(outFile.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        try {
            val trackMap = HashMap<Int, Int>()
            var maxInput = 1 shl 20
            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                val mime = format.getString(MediaFormat.KEY_MIME) ?: continue
                if (!mime.startsWith("video/") && !(mime.startsWith("audio/") && !mute)) continue
                extractor.selectTrack(i)
                trackMap[i] = muxer.addTrack(format)
                if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                    maxInput = maxOf(maxInput, format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE))
                }
            }
            if (trackMap.isEmpty()) throw IllegalStateException("No audio or video track")
            val retriever = MediaMetadataRetriever()
            try {
                retriever.setDataSource(path)
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
                    ?.toIntOrNull()?.let { muxer.setOrientationHint(it) }
            } finally {
                retriever.release()
            }
            muxer.start()
            extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            val buffer = ByteBuffer.allocate(maxInput)
            val info = MediaCodec.BufferInfo()
            var firstUs = -1L
            while (true) {
                info.offset = 0
                info.size = extractor.readSampleData(buffer, 0)
                if (info.size < 0) break
                val t = extractor.sampleTime
                if (t > endUs) break
                if (firstUs < 0) firstUs = t
                val track = trackMap[extractor.sampleTrackIndex]
                if (track != null) {
                    info.presentationTimeUs = maxOf(0L, t - firstUs)
                    info.flags = if ((extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0)
                        MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
                    muxer.writeSampleData(track, buffer, info)
                }
                extractor.advance()
            }
            muxer.stop()
            return outFile.path
        } finally {
            try { muxer.release() } catch (_: Exception) {}
            extractor.release()
        }
    }
}
