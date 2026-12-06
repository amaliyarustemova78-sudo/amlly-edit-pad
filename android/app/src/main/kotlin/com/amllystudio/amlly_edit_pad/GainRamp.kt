package com.amllystudio.amlly_edit_pad

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max
import kotlin.math.min

/**
 * Klip sesine ses seviyesi ve yumuşak açılma/kapanma uygular.
 * Kazanç = seviye × min(1, t / açılış) × min(1, (süre − t) / kapanış); t klibin başından geçen süre.
 * 16 bit ve kayan noktalı PCM, her kanal sayısı desteklenir.
 */
@OptIn(markerClass = [UnstableApi::class])
class GainRamp(
    private val duck: List<Pair<Double, Float>>?,
    private val volume: Float,
    private val localStartMs: Double,
    private val clipDurationMs: Double,
    private val fadeInMs: Double,
    private val fadeOutMs: Double,
) : BaseAudioProcessor() {
    private var format: AudioProcessor.AudioFormat = AudioProcessor.AudioFormat.NOT_SET
    private var framesDone = 0L

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT && inputAudioFormat.encoding != C.ENCODING_PCM_FLOAT) {
            throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
        }
        format = inputAudioFormat
        return inputAudioFormat
    }

    private fun gainAt(frame: Long): Float {
        val t = localStartMs + frame * 1000.0 / format.sampleRate
        var g = volume.toDouble()
        if (fadeInMs > 0) g *= min(1.0, max(0.0, t / fadeInMs))
        if (fadeOutMs > 0) g *= min(1.0, max(0.0, (clipDurationMs - t) / fadeOutMs))
        if (!duck.isNullOrEmpty()) g *= duckAt(t)
        return g.toFloat()
    }

    /** Otomatik ses kısma zarfı (timeline_clip.dart duckGainAt ile aynı). */
    private fun duckAt(t: Double): Double {
        val d = duck!!
        if (t <= d.first().first) return d.first().second.toDouble()
        for (i in 0 until d.size - 1) {
            val a = d[i]
            val b = d[i + 1]
            if (t <= b.first) {
                val span = b.first - a.first
                return if (span <= 0) b.second.toDouble() else a.second + (b.second - a.second) * (t - a.first) / span
            }
        }
        return d.last().second.toDouble()
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val remaining = inputBuffer.remaining()
        if (remaining == 0) return
        val out = replaceOutputBuffer(remaining)
        val channels = format.channelCount
        val input = inputBuffer.order(ByteOrder.nativeOrder())
        if (format.encoding == C.ENCODING_PCM_FLOAT) {
            val frames = remaining / (4 * channels)
            for (f in 0 until frames) {
                val g = gainAt(framesDone + f)
                for (c in 0 until channels) out.putFloat(input.float * g)
            }
            framesDone += frames
        } else {
            val frames = remaining / (2 * channels)
            for (f in 0 until frames) {
                val g = gainAt(framesDone + f)
                for (c in 0 until channels) {
                    val v = (input.short * g).toInt().coerceIn(Short.MIN_VALUE.toInt(), Short.MAX_VALUE.toInt())
                    out.putShort(v.toShort())
                }
            }
            framesDone += frames
        }
        // Tam kareye bölünmeyen artık baytlar olduğu gibi aktarılır.
        while (input.hasRemaining()) out.put(input.get())
        out.flip()
    }

    @Deprecated("Media3 eski çağrı")
    override fun onFlush() {
        framesDone = 0
    }

    override fun onReset() {
        framesDone = 0
        format = AudioProcessor.AudioFormat.NOT_SET
    }
}
