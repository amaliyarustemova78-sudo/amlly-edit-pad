package com.amllystudio.amlly_edit_pad

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.Effect
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.OverlaySettings
import androidx.media3.common.VideoCompositorSettings
import androidx.media3.common.util.Size
import androidx.media3.effect.StaticOverlaySettings
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.SpeedProvider
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BitmapOverlay
import androidx.media3.effect.FrameDropEffect
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.DefaultEncoderFactory
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import androidx.media3.transformer.VideoEncoderSettings
import java.io.File
import java.io.FileOutputStream

/**
 * Zaman çizelgesini Media3 Transformer ile H.264/AAC MP4 dosyasına dönüştürür
 * ve sonucu Galeri > Filmler/AmllyEdit klasörüne kaydeder.
 *
 * Görüntü kanalı (V1) tek dizi olur; boşluklar siyah kareyle doldurulur.
 * Ses kanalı (A1) ikinci, yalnızca sesli bir dizi olarak karıştırılır.
 */
@OptIn(markerClass = [UnstableApi::class])
class TimelineExporter(
    private val context: Context,
    private val onProgress: (Int) -> Unit,
    private val onDone: (Map<String, Any?>) -> Unit,
    private val onFail: (String) -> Unit,
) {
    private val handler = Handler(Looper.getMainLooper())
    private var transformer: Transformer? = null
    private var outFile: File? = null
    private var fileName = "AmllyEdit.mp4"
    private var cancelled = false

    val isRunning: Boolean get() = transformer != null

    fun start(spec: Map<String, Any?>) {
        cancelled = false
        val width = (spec["width"] as Number).toInt()
        val height = (spec["height"] as Number).toInt()
        val fps = (spec["fps"] as Number).toFloat()
        val bitrate = (spec["bitrate"] as Number).toInt()
        fileName = sanitize(spec["fileName"] as? String ?: "AmllyEdit") + ".mp4"

        @Suppress("UNCHECKED_CAST")
        val layers = spec["layers"] as List<Map<String, Any?>>
        @Suppress("UNCHECKED_CAST")
        val audioLayers = (spec["audio"] as? List<List<Map<String, Any?>>>) ?: emptyList()
        @Suppress("UNCHECKED_CAST")
        val titles = (spec["titles"] as? List<Map<String, Any?>>) ?: emptyList()
        if (layers.isEmpty()) {
            onFail("Görüntü kanalında klip yok")
            return
        }
        val singleLayer = layers.size == 1

        val baseEffects: List<Effect> = listOf(
            Presentation.createForWidthAndHeight(width, height, Presentation.LAYOUT_SCALE_TO_FIT),
            FrameDropEffect.createDefaultFrameDropEffect(fps),
        )
        val black = blackFrame()

        fun videoSequence(layer: Map<String, Any?>): EditedMediaItemSequence {
            @Suppress("UNCHECKED_CAST")
            val segments = layer["segments"] as List<Map<String, Any?>>
            val withAudio = layer["audio"] != false
            val items = segments.map { seg ->
                val itemEffects = baseEffects + ClipEffects.build(seg, singleLayer)
                val effects = Effects(emptyList<AudioProcessor>(), itemEffects)
                when (seg["type"]) {
                    "gap" -> imageItem(Uri.fromFile(black), "image/png", seg.long("durationMs"), fps, effects)
                    "image" -> imageItem(Uri.parse(seg["uri"] as String), seg["mime"] as? String ?: "image/jpeg",
                        seg.long("durationMs"), fps, effects)
                    else -> editedClip(if (withAudio) seg else seg + ("muted" to true), itemEffects, removeVideo = false)
                }
            }
            val types = if (withAudio) setOf(C.TRACK_TYPE_AUDIO, C.TRACK_TYPE_VIDEO) else setOf(C.TRACK_TYPE_VIDEO)
            return EditedMediaItemSequence.Builder(types).addItems(items).build()
        }

        // Birleştiricide ilk dizi en üstte çizilir: katmanlar üstten alta sıralanır.
        val ordered = layers.reversed()
        val sequences = ordered.map { videoSequence(it) }.toMutableList()
        for (audio in audioLayers) {
            val builder = EditedMediaItemSequence.Builder(setOf(C.TRACK_TYPE_AUDIO))
            for (seg in audio) {
                if (seg["type"] == "gap") {
                    builder.addGap(seg.long("durationMs") * 1000L)
                } else {
                    builder.addItem(editedClip(seg, emptyList(), removeVideo = true))
                }
            }
            sequences.add(builder.build())
        }

        val compositionBuilder = Composition.Builder(sequences)
        if (!singleLayer) {
            @Suppress("UNCHECKED_CAST")
            val schedules = ordered.map { (it["schedule"] as? List<Map<String, Any?>>) ?: emptyList() }
            compositionBuilder.setVideoCompositorSettings(LayerCompositor(width, height, schedules))
        }
        if (titles.isNotEmpty()) {
            val overlay = TitleTrackOverlay(TitleRenderer(context, width, height), titles)
            compositionBuilder.setEffects(Effects(emptyList<AudioProcessor>(), listOf<Effect>(OverlayEffect(listOf(overlay)))))
        }
        val composition = compositionBuilder.build()

        val encoder = DefaultEncoderFactory.Builder(context)
            .setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(bitrate).build())
            .setEnableFallback(true)
            .build()

        val target = File(context.cacheDir, "disa_aktarim_${System.currentTimeMillis()}.mp4")
        outFile = target
        val t = Transformer.Builder(context)
            .setVideoMimeType(MimeTypes.VIDEO_H264)
            .setAudioMimeType(MimeTypes.AUDIO_AAC)
            .setEncoderFactory(encoder)
            // Varsayılan 10 sn; tablet ağır bir bölümü (4K, çok katman, eğri hız) kodlarken yanlışlıkla kesilmesin.
            .setMaxDelayBetweenMuxerSamplesMs(60_000)
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                    finishSuccess(target, exportResult)
                }

                override fun onError(
                    composition: Composition,
                    exportResult: ExportResult,
                    exportException: ExportException,
                ) {
                    stopPolling()
                    transformer = null
                    target.delete()
                    if (!cancelled) {
                        // Media3'ün iç ayrıntısı (DebugTrace dahil) teşhis için ekrana taşınır.
                        val detail = generateSequence<Throwable>(exportException.cause) { it.cause }
                            .mapNotNull { it.message }
                            .firstOrNull()
                            ?.take(1200)
                        val head = "${exportException.errorCodeName}: ${exportException.message ?: ""}".trim()
                        onFail(if (detail.isNullOrBlank()) head else "$head\n\n$detail")
                    }
                }
            })
            .build()
        transformer = t
        t.start(composition, target.absolutePath)
        poll()
    }

    fun cancel() {
        cancelled = true
        transformer?.cancel()
        transformer = null
        stopPolling()
        outFile?.delete()
    }

    private val progressHolder = ProgressHolder()
    private val pollTask = object : Runnable {
        override fun run() {
            val t = transformer ?: return
            if (t.getProgress(progressHolder) == Transformer.PROGRESS_STATE_AVAILABLE) {
                onProgress(progressHolder.progress)
            }
            handler.postDelayed(this, 300)
        }
    }

    private fun poll() {
        handler.removeCallbacks(pollTask)
        handler.postDelayed(pollTask, 300)
    }

    private fun stopPolling() = handler.removeCallbacks(pollTask)

    private fun finishSuccess(file: File, result: ExportResult) {
        stopPolling()
        transformer = null
        onProgress(100)
        Thread {
            try {
                val saved = saveToGallery(file)
                handler.post {
                    onDone(
                        hashMapOf(
                            "uri" to saved.toString(),
                            "name" to fileName,
                            "sizeBytes" to result.fileSizeBytes,
                            "durationMs" to result.approximateDurationMs,
                        )
                    )
                }
            } catch (e: Exception) {
                handler.post { onFail("Kaydedilemedi: ${e.message}") }
            } finally {
                file.delete()
            }
        }.start()
    }

    private fun saveToGallery(file: File): Uri {
        if (Build.VERSION.SDK_INT >= 29) {
            val resolver = context.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Video.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                put(MediaStore.Video.Media.RELATIVE_PATH, Environment.DIRECTORY_MOVIES + "/AmllyEdit")
                put(MediaStore.Video.Media.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
                ?: throw IllegalStateException("Galeri kaydı oluşturulamadı")
            resolver.openOutputStream(uri).use { out ->
                requireNotNull(out) { "Galeri dosyası açılamadı" }
                file.inputStream().use { it.copyTo(out) }
            }
            values.clear()
            values.put(MediaStore.Video.Media.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return uri
        }
        val dir = File(context.getExternalFilesDir(Environment.DIRECTORY_MOVIES), "AmllyEdit").apply { mkdirs() }
        val dest = File(dir, fileName)
        file.copyTo(dest, overwrite = true)
        return Uri.fromFile(dest)
    }

    private fun clipItem(seg: Map<String, Any?>): MediaItem {
        val builder = MediaItem.Builder().setUri(Uri.parse(seg["uri"] as String))
        (seg["mime"] as? String)?.let { if (it.isNotEmpty()) builder.setMimeType(it) }
        builder.setClippingConfiguration(
            MediaItem.ClippingConfiguration.Builder()
                .setStartPositionMs(seg.long("inMs"))
                .setEndPositionMs(seg.long("outMs"))
                .build()
        )
        return builder.build()
    }

    /** Klibe hız, ses seviyesi ve sessizlik ayarlarını uygular. */
    private fun editedClip(seg: Map<String, Any?>, videoEffects: List<Effect>, removeVideo: Boolean): EditedMediaItem {
        val speed = (seg["speed"] as? Number)?.toFloat() ?: 1f
        val volume = (seg["volume"] as? Number)?.toFloat() ?: 1f
        val muted = seg["muted"] == true
        val audioProcessors = mutableListOf<AudioProcessor>()
        val fadeIn = (seg["fadeInMs"] as? Number)?.toDouble() ?: 0.0
        val fadeOut = (seg["fadeOutMs"] as? Number)?.toDouble() ?: 0.0
        if (!muted && (kotlin.math.abs(volume - 1f) > 0.01f || fadeIn > 0 || fadeOut > 0 || seg["duck"] != null)) {
            @Suppress("UNCHECKED_CAST")
            val duck = (seg["duck"] as? List<List<Number>>)?.map { Pair(it[0].toDouble(), it[1].toFloat()) }
            audioProcessors.add(
                GainRamp(
                    duck = duck,
                    volume = volume,
                    localStartMs = (seg["localStartMs"] as? Number)?.toDouble() ?: 0.0,
                    clipDurationMs = (seg["clipDurationMs"] as? Number)?.toDouble() ?: Double.MAX_VALUE,
                    fadeInMs = fadeIn,
                    fadeOutMs = fadeOut,
                )
            )
        }
        val builder = EditedMediaItem.Builder(clipItem(seg))
            .setEffects(Effects(audioProcessors, videoEffects))
        if (removeVideo) builder.setRemoveVideo(true)
        if (muted && !removeVideo) builder.setRemoveAudio(true)
        @Suppress("UNCHECKED_CAST")
        val steps = (seg["speedSteps"] as? List<List<Number>>)?.map { Pair(it[0].toLong() * 1000L, it[1].toFloat()) }
        if (!steps.isNullOrEmpty()) {
            builder.setSpeed(StepSpeed(steps))
        } else if (kotlin.math.abs(speed - 1f) > 0.001f) {
            builder.setSpeed(ConstantSpeed(speed))
        }
        return builder.build()
    }

    /** Basamaklı hız: (kaynak zamanı µs, hız) listesi; zaman klibin kesilmiş başlangıcından ölçülür. */
    private class StepSpeed(private val steps: List<Pair<Long, Float>>) : SpeedProvider {
        override fun getSpeed(timeUs: Long): Float {
            var s = steps.first().second
            for (step in steps) {
                if (step.first <= timeUs) s = step.second else break
            }
            return s
        }

        override fun getNextSpeedChangeTimeUs(timeUs: Long): Long {
            for (step in steps) {
                if (step.first > timeUs) return step.first
            }
            return C.TIME_UNSET
        }
    }

    private class ConstantSpeed(private val speed: Float) : SpeedProvider {
        override fun getSpeed(timeUs: Long): Float = speed
        override fun getNextSpeedChangeTimeUs(timeUs: Long): Long = C.TIME_UNSET
    }

    private fun imageItem(uri: Uri, mime: String, durationMs: Long, fps: Float, effects: Effects): EditedMediaItem {
        val item = MediaItem.Builder()
            .setUri(uri)
            .setMimeType(mime)
            .setImageDurationMs(maxOf(1L, durationMs))
            .build()
        return EditedMediaItem.Builder(item)
            .setFrameRate(maxOf(1, fps.toInt()))
            .setEffects(effects)
            .build()
    }

    private fun blackFrame(): File {
        val file = File(context.cacheDir, "siyah_kare.png")
        if (file.exists()) return file
        val bitmap = Bitmap.createBitmap(64, 64, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(Color.BLACK)
        FileOutputStream(file).use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        bitmap.recycle()
        return file
    }

    private fun sanitize(name: String): String {
        val cleaned = name.replace(Regex("[\\\\/:*?\"<>|]"), "_").trim()
        return if (cleaned.isEmpty()) "AmllyEdit" else cleaned.take(80)
    }

    private fun Map<String, Any?>.long(key: String): Long = (this[key] as? Number)?.toLong() ?: 0L
}

/** Katmanların birleştirilmesi: çıkış boyutu sabit, saydamlık çizelgeden (parça dışında 0). */
@OptIn(markerClass = [UnstableApi::class])
private class LayerCompositor(
    private val width: Int,
    private val height: Int,
    private val schedules: List<List<Map<String, Any?>>>,
) : VideoCompositorSettings {
    override fun getOutputSize(inputSizes: List<Size>): Size = Size(width, height)

    override fun getOverlaySettings(inputId: Int, presentationTimeUs: Long): OverlaySettings {
        val ms = presentationTimeUs / 1000.0
        val schedule = schedules.getOrNull(inputId) ?: return StaticOverlaySettings.Builder().build()
        var alpha = 0f
        for (e in schedule) {
            val start = (e["start"] as Number).toDouble()
            val end = (e["end"] as Number).toDouble()
            if (ms >= start && ms < end) {
                val a0 = (e["a0"] as Number).toDouble()
                val a1 = (e["a1"] as Number).toDouble()
                val p = if (end > start) (ms - start) / (end - start) else 1.0
                alpha = (a0 + (a1 - a0) * p).toFloat().coerceIn(0f, 1f)
            }
        }
        return StaticOverlaySettings.Builder().setAlphaScale(alpha).build()
    }
}

/** Yazı kanalı: birleştirmeden sonra, o anda ekranda olan yazıları kareye basar. */
@OptIn(markerClass = [UnstableApi::class])
private class TitleTrackOverlay(
    private val renderer: TitleRenderer,
    private val titles: List<Map<String, Any?>>,
) : BitmapOverlay() {
    override fun getBitmap(presentationTimeUs: Long): Bitmap {
        val ms = presentationTimeUs / 1000.0
        @Suppress("UNCHECKED_CAST")
        val active = titles.filter {
            ms >= (it["start"] as Number).toDouble() && ms < (it["end"] as Number).toDouble()
        }.map { it["spec"] as Map<String, Any?> }
        return renderer.render(active)
    }
}
