import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/fonts.dart';
import '../../models/title_clip.dart';

TextAlign titleTextAlign(String align) => switch (align) {
      'left' => TextAlign.left,
      'right' => TextAlign.right,
      _ => TextAlign.center,
    };


/// Bir yazının kare içindeki görünümü. Boyutlar kare yüksekliğine oranlıdır;
/// dışa aktarmadaki Kotlin çizimiyle aynı ölçüleri kullanır.
class TitleView extends StatelessWidget {
  const TitleView({super.key, required this.title, required this.frame, this.selected = false});

  final TitleClip title;
  final Size frame;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final fs = title.size * frame.height;
    final hasBg = (title.bgColor >> 24) != 0;
    return Container(
      constraints: BoxConstraints(maxWidth: frame.width * 0.9),
      padding: hasBg ? EdgeInsets.symmetric(horizontal: fs * 0.35, vertical: fs * 0.18) : EdgeInsets.zero,
      decoration: BoxDecoration(
        color: hasBg ? Color(title.bgColor) : null,
        borderRadius: hasBg ? BorderRadius.circular(fs * 0.15) : null,
        border: selected ? Border.all(color: AppColors.accent, width: 1.5) : null,
      ),
      child: _text(fs),
    );
  }

  Widget _text(double fs) {
    final text = title.displayText.isEmpty ? ' ' : title.displayText;
    final base = TextStyle(
      fontSize: fs,
      height: 1.2,
      letterSpacing: title.letterSpacing * fs,
      fontWeight: title.bold ? FontWeight.w700 : FontWeight.w400,
      fontFamily: fontFamilyFor(title.font),
    );
    final fill = Text(
      text,
      textAlign: titleTextAlign(title.align),
      textScaler: TextScaler.noScaling,
      style: base.copyWith(
        color: Color(title.color),
        shadows: title.shadow && title.strokeWidth <= 0
            ? [Shadow(color: const Color(0xAA000000), blurRadius: fs * 0.08, offset: Offset(0, fs * 0.03))]
            : null,
      ),
    );
    if (title.strokeWidth <= 0) return fill;
    final stroke = Text(
      text,
      textAlign: titleTextAlign(title.align),
      textScaler: TextScaler.noScaling,
      style: base.copyWith(
        foreground: Paint()
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = title.strokeWidth * fs * 2
          ..color = Color(title.strokeColor),
        shadows: title.shadow
            ? [Shadow(color: const Color(0xAA000000), blurRadius: fs * 0.08, offset: Offset(0, fs * 0.03))]
            : null,
      ),
    );
    return Stack(children: [stroke, fill]);
  }
}

/// Program monitöründe o anda görünen yazılar. Seçili yazı sürüklenerek taşınabilir.
class TitleLayer extends StatelessWidget {
  const TitleLayer({
    super.key,
    required this.titles,
    required this.selectedId,
    required this.onSelect,
    required this.onDragStart,
    required this.onDrag,
    required this.onDragEnd,
  });

  final List<TitleClip> titles;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final VoidCallback onDragStart;
  final void Function(double dx, double dy) onDrag;
  final VoidCallback onDragEnd;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final frame = Size(constraints.maxWidth, constraints.maxHeight);
      return Stack(
        fit: StackFit.expand,
        children: [
          for (final t in titles)
            Align(
              alignment: Alignment(t.x * 2 - 1, t.y * 2 - 1),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelect(t.id),
                onPanStart: (_) {
                  if (t.id != selectedId) onSelect(t.id);
                  onDragStart();
                },
                onPanUpdate: (d) => onDrag(d.delta.dx / (frame.width * 0.8), d.delta.dy / (frame.height * 0.8)),
                onPanEnd: (_) => onDragEnd(),
                child: TitleView(title: t, frame: frame, selected: t.id == selectedId),
              ),
            ),
        ],
      );
    });
  }
}
