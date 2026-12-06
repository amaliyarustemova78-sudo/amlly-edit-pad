package com.amllystudio.amlly_edit_pad

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/**
 * Yazıları çıkış karesi boyutunda şeffaf bir görüntüye çizer.
 * Ölçüler Flutter önizlemesindeki TitleView ile aynıdır:
 * yazı boyu = size × kare yüksekliği, kutu kenar boşluğu 0,35 / 0,18 × yazı boyu,
 * kutunun sol üstü = (kare − kutu) × (x, y).
 * Aynı yazı kümesi tekrar istenirse önbellekten verilir.
 */
class TitleRenderer(private val width: Int, private val height: Int) {
    private val cache = HashMap<String, Bitmap>()

    fun render(titles: List<Map<String, Any?>>): Bitmap {
        val key = titles.toString()
        cache[key]?.let { return it }
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        for (t in titles) drawTitle(canvas, t)
        cache[key] = bitmap
        return bitmap
    }

    private fun drawTitle(canvas: Canvas, t: Map<String, Any?>) {
        val text = (t["text"] as? String).orEmpty()
        if (text.isBlank()) return
        val fs = ((t["size"] as? Number)?.toFloat() ?: 0.08f) * height
        val color = (t["color"] as? Number)?.toLong()?.toInt() ?: -1
        val bg = (t["bg"] as? Number)?.toLong()?.toInt() ?: 0
        val x = (t["x"] as? Number)?.toFloat() ?: 0.5f
        val y = (t["y"] as? Number)?.toFloat() ?: 0.5f
        val bold = t["bold"] == true
        val shadow = t["shadow"] == true
        val alignment = when (t["align"]) {
            "left" -> Layout.Alignment.ALIGN_NORMAL
            "right" -> Layout.Alignment.ALIGN_OPPOSITE
            else -> Layout.Alignment.ALIGN_CENTER
        }
        val family = when (t["font"]) {
            "serif" -> Typeface.SERIF
            "mono" -> Typeface.MONOSPACE
            else -> Typeface.SANS_SERIF
        }

        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = fs
            this.color = color
            typeface = Typeface.create(family, if (bold) Typeface.BOLD else Typeface.NORMAL)
            if (shadow) setShadowLayer(max(1f, fs * 0.08f), 0f, fs * 0.03f, 0xAA000000.toInt())
        }
        val hasBg = (bg ushr 24) != 0
        val padX = if (hasBg) fs * 0.35f else 0f
        val padY = if (hasBg) fs * 0.18f else 0f
        val maxText = width * 0.9f - padX * 2
        val natural = text.split('\n').maxOf { paint.measureText(it) }
        val layoutWidth = max(1, ceil(min(natural, maxText)).toInt())
        val layout = StaticLayout.Builder.obtain(text, 0, text.length, paint, layoutWidth)
            .setAlignment(alignment)
            .setIncludePad(false)
            .setLineSpacing(0f, 1.2f * fs / max(1f, paint.fontSpacing))
            .build()

        val boxW = layoutWidth + padX * 2
        val boxH = layout.height + padY * 2
        val left = (width - boxW) * x
        val top = (height - boxH) * y

        if (hasBg) {
            val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { this.color = bg }
            canvas.drawRoundRect(RectF(left, top, left + boxW, top + boxH), fs * 0.15f, fs * 0.15f, bgPaint)
        }
        canvas.save()
        canvas.translate(left + padX, top + padY)
        layout.draw(canvas)
        canvas.restore()
    }
}
