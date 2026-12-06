package com.amllystudio.amlly_edit_pad

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import io.flutter.FlutterInjector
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
class TitleRenderer(private val context: Context, private val width: Int, private val height: Int) {
    private val cache = HashMap<String, Bitmap>()
    private val typefaces = HashMap<String, Typeface>()

    private val fontFiles = mapOf(
        "Poppins" to "Poppins-Regular", "BebasNeue" to "BebasNeue-Regular", "Anton" to "Anton-Regular",
        "ArchivoBlack" to "ArchivoBlack-Regular", "Righteous" to "Righteous-Regular",
        "DMSerifDisplay" to "DMSerifDisplay-Regular", "CinzelDecorative" to "CinzelDecorative-Regular",
        "AbrilFatface" to "AbrilFatface-Regular", "GreatVibes" to "GreatVibes-Regular", "Allura" to "Allura-Regular",
        "AlexBrush" to "AlexBrush-Regular", "Parisienne" to "Parisienne-Regular", "Sacramento" to "Sacramento-Regular",
        "KaushanScript" to "KaushanScript-Regular", "Pacifico" to "Pacifico-Regular", "Lobster" to "Lobster-Regular",
        "Bangers" to "Bangers-Regular", "Monoton" to "Monoton-Regular", "SpecialElite" to "SpecialElite-Regular",
    )
    private val boldFiles = mapOf("Poppins" to "Poppins-Bold", "CinzelDecorative" to "CinzelDecorative-Bold")

    /** Flutter'a gömülü yazı tipini APK içinden yükler; bulunamazsa sistem yazı tipine düşer. Dönen ikinci değer: gerçek kalın dosyası mı. */
    private fun typefaceFor(font: String, bold: Boolean): Pair<Typeface, Boolean> {
        when (font) {
            "sans" -> return Pair(Typeface.create(Typeface.SANS_SERIF, if (bold) Typeface.BOLD else Typeface.NORMAL), true)
            "serif" -> return Pair(Typeface.create(Typeface.SERIF, if (bold) Typeface.BOLD else Typeface.NORMAL), true)
            "mono" -> return Pair(Typeface.create(Typeface.MONOSPACE, if (bold) Typeface.BOLD else Typeface.NORMAL), true)
        }
        val boldFile = if (bold) boldFiles[font] else null
        val file = boldFile ?: fontFiles[font] ?: return Pair(Typeface.DEFAULT, false)
        val tf = typefaces.getOrPut(file) {
            try {
                val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/fonts/$file.ttf")
                Typeface.createFromAsset(context.assets, key)
            } catch (e: Exception) {
                Typeface.DEFAULT
            }
        }
        return Pair(tf, boldFile != null)
    }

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
        val (face, realBold) = typefaceFor(t["font"] as? String ?: "Poppins", bold)
        val strokeWidth = ((t["strokeWidth"] as? Number)?.toFloat() ?: 0f) * fs * 2
        val strokeColor = (t["strokeColor"] as? Number)?.toLong()?.toInt() ?: 0xFF000000.toInt()
        val spacing = (t["letterSpacing"] as? Number)?.toFloat() ?: 0f

        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = fs
            this.color = color
            typeface = face
            isFakeBoldText = bold && !realBold
            letterSpacing = spacing
            if (shadow && strokeWidth <= 0f) setShadowLayer(max(1f, fs * 0.08f), 0f, fs * 0.03f, 0xAA000000.toInt())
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
        if (strokeWidth > 0f) {
            val fillColor = paint.color
            paint.style = Paint.Style.STROKE
            paint.strokeJoin = Paint.Join.ROUND
            paint.strokeWidth = strokeWidth
            paint.color = strokeColor
            if (shadow) paint.setShadowLayer(max(1f, fs * 0.08f), 0f, fs * 0.03f, 0xAA000000.toInt())
            layout.draw(canvas)
            paint.clearShadowLayer()
            paint.style = Paint.Style.FILL
            paint.color = fillColor
        }
        layout.draw(canvas)
        canvas.restore()
    }
}
