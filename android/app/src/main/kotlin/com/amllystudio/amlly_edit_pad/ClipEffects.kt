package com.amllystudio.amlly_edit_pad

import android.graphics.Matrix
import androidx.annotation.OptIn
import androidx.media3.common.Effect
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.MatrixTransformation
import androidx.media3.effect.RgbMatrix
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/**
 * Klip başına geçiş (ölçek, kaydırma, siyah/beyaz geçiş) ve renk efektleri.
 * Formüller lib/models/look.dart'taki lookAt ve colorMatrixFor ile birebir aynıdır.
 *
 * Media3 her klibin karelerine dizideki konumu kadar kayma eklediği için yerel zaman,
 * bu efektin gördüğü ilk karenin zamanından ölçülür (kendi kendini ayarlar).
 */
@OptIn(markerClass = [UnstableApi::class])
object ClipEffects {

    class Spec(
        val localStartMs: Double,
        val durationMs: Double,
        val inType: String?,
        val inMs: Double,
        val outType: String?,
        val outMs: Double,
    )

    /** Dart'tan gelen 'look' ve 'color' alanlarından efekt listesi. */
    /** Resim içinde resim: ölçek ve kare merkezinden kayma (kare oranı, aşağı +). */
    class Pip(val scale: Double, val x: Double, val y: Double)

    /**
     * [singleLayer]: tek katmanlı dışa aktarmada saydamlık, siyah zemine karışım olarak (renk karartma) uygulanır;
     * çok katmanlıda saydamlığı birleştirici uygular.
     */
    fun build(seg: Map<String, Any?>, singleLayer: Boolean): List<Effect> {
        @Suppress("UNCHECKED_CAST")
        val look = seg["look"] as? Map<String, Any?>
        @Suppress("UNCHECKED_CAST")
        var color = (seg["color"] as? List<Number>)?.map { it.toFloat() }?.takeIf { it.size == 20 }
        @Suppress("UNCHECKED_CAST")
        val pipMap = seg["pip"] as? Map<String, Any?>
        val pip = pipMap?.let {
            Pip(
                (it["scale"] as? Number)?.toDouble() ?: 1.0,
                (it["x"] as? Number)?.toDouble() ?: 0.0,
                (it["y"] as? Number)?.toDouble() ?: 0.0,
            )
        }
        val opacity = (seg["opacity"] as? Number)?.toFloat() ?: 1f
        if (singleLayer && opacity < 0.999f) {
            val base = color ?: listOf(1f, 0f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 0f, 1f, 0f)
            color = base.mapIndexed { i, v -> if (i < 15) v * opacity else v }
        }
        @Suppress("UNCHECKED_CAST")
        val keys = (seg["keys"] as? List<List<Number>>)?.map { k -> DoubleArray(5) { k[it].toDouble() } }
            ?.takeIf { it.isNotEmpty() }
        val localStart = (seg["localStartMs"] as? Number)?.toDouble() ?: 0.0
        if (keys != null) {
            val out = mutableListOf<Effect>()
            out.add(AnimTransform(specOf(look), null, keys, localStart))
            out.add(AnimColor(specOf(look), color, if (singleLayer) keys else null, localStart))
            return out
        }
        if (look == null && color == null && pip == null) return emptyList()
        val spec = specOf(look)
        val out = mutableListOf<Effect>()
        val motion = spec != null && (isMotion(spec.inType.orEmpty()) || isMotion(spec.outType.orEmpty()))
        if (motion || pip != null) out.add(AnimTransform(spec, pip, null, localStart))
        if (spec != null || color != null) out.add(AnimColor(spec, color, null, localStart))
        return out
    }

    private fun specOf(look: Map<String, Any?>?): Spec? =
        look?.let {
            Spec(
                localStartMs = (it["localStartMs"] as? Number)?.toDouble() ?: 0.0,
                durationMs = (it["durationMs"] as? Number)?.toDouble() ?: 0.0,
                inType = it["inType"] as? String,
                inMs = (it["inMs"] as? Number)?.toDouble() ?: 0.0,
                outType = it["outType"] as? String,
                outMs = (it["outMs"] as? Number)?.toDouble() ?: 0.0,
            )
        }

    /** Anahtar karelerden [ölçek, x, y, saydamlık] (doğrusal; look.dart/timeline_clip.dart ile aynı). */
    fun keyAt(keys: List<DoubleArray>, localMs: Double): DoubleArray {
        val first = keys.first()
        val last = keys.last()
        var a = first
        var b = first
        if (localMs >= last[0]) {
            a = last
            b = last
        } else if (localMs > first[0]) {
            for (i in 0 until keys.size - 1) {
                if (localMs >= keys[i][0] && localMs <= keys[i + 1][0]) {
                    a = keys[i]
                    b = keys[i + 1]
                    break
                }
            }
        }
        val span = b[0] - a[0]
        val p = if (span <= 0) 0.0 else (localMs - a[0]) / span
        return DoubleArray(4) { a[it + 1] + (b[it + 1] - a[it + 1]) * p }
    }

    private fun isMotion(type: String) = type.startsWith("zoom") || type.startsWith("slide")

    private fun ease(p: Double) = if (p < 0.5) 4 * p * p * p else 1 - (-2 * p + 2).pow(3) / 2

    /** [scale, dx, dy, black, white] */
    fun lookAt(localMs: Double, s: Spec): DoubleArray {
        var scale = 1.0
        var dx = 0.0
        var dy = 0.0
        var black = 0.0
        var white = 0.0
        fun apply(type: String, p: Double, entering: Boolean) {
            when (type) {
                "fade_black" -> black = max(black, p)
                "fade_white", "flash" -> white = max(white, p)
                "zoom_in" -> scale *= 1 + 0.6 * p
                "zoom_out" -> scale *= 1 - 0.4 * p
                "slide_left" -> dx += if (entering) p else -p
                "slide_right" -> dx += if (entering) -p else p
                "slide_up" -> dy += if (entering) p else -p
                "slide_down" -> dy += if (entering) -p else p
            }
        }
        if (s.inType != null && s.inMs > 0 && localMs < s.inMs) apply(s.inType, ease(1 - localMs / s.inMs), true)
        val left = s.durationMs - localMs
        if (s.outType != null && s.outMs > 0 && left < s.outMs) apply(s.outType, ease(1 - left / s.outMs), false)
        return doubleArrayOf(scale, dx, dy, black, white)
    }

    /** İlk görülen karenin zamanını sıfır kabul eden yerel saat. */
    private class LocalClock(private val startMs: Double) {
        @Volatile private var firstUs = Long.MAX_VALUE
        fun localMs(ptsUs: Long): Double {
            if (ptsUs < firstUs) firstUs = ptsUs
            return startMs + (ptsUs - firstUs) / 1000.0
        }
    }

    private class AnimTransform(
        private val spec: Spec?,
        private val pip: Pip?,
        private val keys: List<DoubleArray>?,
        localStartMs: Double,
    ) : MatrixTransformation {
        private val clock = LocalClock(spec?.localStartMs ?: localStartMs)
        override fun getMatrix(presentationTimeUs: Long): Matrix {
            val m = Matrix()
            val local = clock.localMs(presentationTimeUs)
            if (spec != null) {
                val l = lookAt(local, spec)
                m.postScale(l[0].toFloat(), l[0].toFloat())
                // Normalleştirilmiş koordinatlar: kare genişliği 2 birim, y yukarı doğru.
                m.postTranslate((2 * l[1]).toFloat(), (-2 * l[2]).toFloat())
            }
            if (keys != null) {
                val k = keyAt(keys, local)
                m.postScale(k[0].toFloat(), k[0].toFloat())
                m.postTranslate((2 * k[1]).toFloat(), (-2 * k[2]).toFloat())
            } else if (pip != null) {
                m.postScale(pip.scale.toFloat(), pip.scale.toFloat())
                m.postTranslate((2 * pip.x).toFloat(), (-2 * pip.y).toFloat())
            }
            return m
        }
    }

    private class AnimColor(
        private val spec: Spec?,
        color: List<Float>?,
        private val opacityKeys: List<DoubleArray>?,
        localStartMs: Double,
    ) : RgbMatrix {
        private val clock = LocalClock(spec?.localStartMs ?: localStartMs)
        private val base: FloatArray = toGl(color)

        override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray {
            if (spec == null && opacityKeys == null) return base
            val local = clock.localMs(presentationTimeUs)
            val l = if (spec != null) lookAt(local, spec) else doubleArrayOf(1.0, 0.0, 0.0, 0.0, 0.0)
            // Tek katmanda anahtar kare saydamlığı: siyah zemine karışım.
            val keyOpacity = opacityKeys?.let { keyAt(it, local)[3].toFloat().coerceIn(0f, 1f) } ?: 1f
            val black = 1 - (1 - l[3].toFloat()) * keyOpacity
            val white = l[4].toFloat()
            if (black <= 0f && white <= 0f) return base
            // rgb' = (base · rgb) × (1 − siyah) × (1 − beyaz) + beyaz
            val keep = (1 - black) * (1 - white)
            val m = base.copyOf()
            for (col in 0..3) {
                for (row in 0..2) m[col * 4 + row] *= keep
            }
            for (row in 0..2) m[12 + row] += white
            return m
        }

        companion object {
            /** Flutter 4x5 satır düzeni (ofset 0–255) → GL 4x4 sütun düzeni (ofset 0–1, 4. sütun). */
            fun toGl(c: List<Float>?): FloatArray {
                val m = floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f)
                if (c == null) return m
                for (row in 0..2) {
                    for (col in 0..2) m[col * 4 + row] = c[row * 5 + col]
                    m[12 + row] = min(1f, max(-1f, c[row * 5 + 4] / 255f))
                }
                // Saydamlık satırı (kroma): girişte alfa 1 olduğundan alfa katsayısı ofsete eklenir.
                for (col in 0..2) m[col * 4 + 3] = c[15 + col]
                m[15] = c[18] + c[19] / 255f
                return m
            }
        }
    }
}
