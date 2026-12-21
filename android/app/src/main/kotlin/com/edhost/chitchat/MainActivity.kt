package com.edhost.chitchat

import android.app.PictureInPictureParams
import android.content.res.Configuration
import android.graphics.Bitmap
import android.os.Build
import android.util.Rational
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaMuxer
import android.os.Handler
import android.os.Looper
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

    // Picture-in-picture during a video call (lib/features/calls/widgets/
    // floating_call.dart CallPip): leaving the app keeps the call in a small
    // window over other apps.
    private var pipEnabled = false
    private var pipChannel: MethodChannel? = null

    @androidx.annotation.RequiresApi(26)
    private fun pipParams(): PictureInPictureParams {
        val b = PictureInPictureParams.Builder().setAspectRatio(Rational(9, 16))
        if (Build.VERSION.SDK_INT >= 31) b.setAutoEnterEnabled(pipEnabled)
        return b.build()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // Android 12+ enters by itself (setAutoEnterEnabled).
        if (pipEnabled && Build.VERSION.SDK_INT in 26..30) {
            try { enterPictureInPictureMode(pipParams()) } catch (_: Exception) {}
        }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipChannel?.invokeMethod("changed", isInPictureInPictureMode)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "chitchat/pip").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "setEnabled" -> {
                        pipEnabled = call.arguments == true
                        if (Build.VERSION.SDK_INT >= 26) {
                            try { setPictureInPictureParams(pipParams()) } catch (_: Exception) {}
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        // Screen sharing (see ScreenShareService): CallController starts the
        // mediaProjection foreground service after the user accepts the capture
        // prompt and before it publishes the screen; startService answers true
        // once the service is in the foreground.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "chitchat/screen_share"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "startService" -> ScreenShareService.start(applicationContext) { ok -> result.success(ok) }
                "stopService" -> {
                    ScreenShareService.stop(applicationContext)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        // Status video trimming, same contract as the iOS VideoEditChannel
        // (AppDelegate.swift): thumbnails(path, count, height), trim(path, startMs, endMs).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "chitchat/video_edit").setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            if (path == null) {
                result.error("bad_args", "path is required", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                // Voice note recorded with pauses: one .m4a from its segments.
                "concatAudio" -> {
                    val paths = call.argument<List<String>>("paths") ?: listOf(path)
                    worker.execute {
                        try {
                            val out = concatAudio(paths)
                            main.post { result.success(out) }
                        } catch (e: Exception) {
                            main.post { result.error("concat_failed", e.message ?: "Could not join the recording", null) }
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
                "trim" -> {
                    val start = (call.argument<Int>("startMs") ?: 0).toLong()
                    val end = (call.argument<Int>("endMs") ?: 0).toLong()
                    if (end <= start) {
                        result.error("bad_range", "Invalid trim range", null)
                        return@setMethodCallHandler
                    }
                    worker.execute {
                        try {
                            val out = trim(path, start * 1000, end * 1000)
                            main.post { result.success(out) }
                        } catch (e: Exception) {
                            main.post { result.error("trim_failed", e.message ?: "Trim failed", null) }
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun thumbnails(path: String, count: Int, height: Int): List<ByteArray> {
        val r = MediaMetadataRetriever()
        try {
            r.setDataSource(path)
            val durationUs = (r.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLong() ?: 0L) * 1000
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

    /**
     * Copies the samples between [startUs] and [endUs] into a new MP4 with
     * MediaExtractor + MediaMuxer: no re-encode, so it is fast and keeps the
     * quality. The cut starts at the key frame at or before [startUs].
     */
    /// AAC segments (same recorder settings) appended into one MPEG-4 file,
    /// without re-encoding. Each segment starts one AAC frame after the last.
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
                        extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
                    } ?: continue
                    val format = extractor.getTrackFormat(index)
                    extractor.selectTrack(index)
                    if (track < 0) {
                        track = muxer.addTrack(format)
                        muxer.start()
                    }
                    val rate = if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) format.getInteger(MediaFormat.KEY_SAMPLE_RATE) else 22050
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

    private fun trim(path: String, startUs: Long, endUs: Long): String {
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
                if (!mime.startsWith("video/") && !mime.startsWith("audio/")) continue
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
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull()?.let { muxer.setOrientationHint(it) }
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
                    info.flags = if ((extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0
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
