import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/format.dart';
import '../../models/media_asset.dart';
import '../../state/workspace_controller.dart';
import '../widgets/common.dart';
import '../../models/title_clip.dart';
import '../../models/timeline_clip.dart';
import '../../core/fonts.dart';

class InspectorPanel extends StatelessWidget {
  const InspectorPanel({
    super.key,
    required this.controller,
    required this.onRemove,
    required this.onRelink,
    required this.onAddToTimeline,
  });

  final void Function(String id) onAddToTimeline;

  final WorkspaceController controller;
  final void Function(String id) onRemove;
  final Future<void> Function(String id) onRelink;

  @override
  Widget build(BuildContext context) {
    final title = controller.focus == FocusArea.timeline ? controller.selectedTitle : null;
    if (title != null) {
      return Panel(
        title: 'Yazı',
        icon: Icons.text_fields,
        child: _TitleEditor(key: ValueKey(title.id), controller: controller, title: title),
      );
    }
    final asset = controller.inspected;
    return Panel(
      title: 'Denetçi',
      icon: Icons.tune,
      child: asset == null ? const _NoSelection() : _details(context, asset),
    );
  }

  Widget _details(BuildContext context, MediaAsset a) {
    final w = a.displayWidth;
    final h = a.displayHeight;
    final resolution = (w != null && h != null) ? '$w × $h' : '—';
    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: AspectRatio(
            aspectRatio: 16 / 9,
            child: ColoredBox(
              color: AppColors.thumbBg,
              child: MediaThumb(asset: a, path: controller.thumbPathFor(a), fit: BoxFit.contain),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(a.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Row(
          children: [
            Icon(Icons.circle, size: 8, color: a.offline ? AppColors.danger : AppColors.ok),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                a.offline ? 'Bağlantı yok: dosya taşınmış ya da silinmiş olabilir' : 'Bağlı: tabletteki dosyaya erişiliyor',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
        if (controller.focus == FocusArea.timeline && controller.selectedClip != null)
          _Section('Klip', [
            _Row('Başlangıç', formatTimecode(controller.selectedClip!.startMs, fps: a.frameRate ?? 30)),
            _Row('Süre', formatTimecode(controller.selectedClip!.durationMs, fps: a.frameRate ?? 30)),
            _Row('Kaynak giriş', formatTimecode(controller.selectedClip!.inMs, fps: a.frameRate ?? 30)),
            _Row('Kaynak çıkış', formatTimecode(controller.selectedClip!.outMs, fps: a.frameRate ?? 30)),
          ]),
        if (controller.focus == FocusArea.timeline && controller.selectedClip != null)
          _ClipControls(controller: controller),
        if (controller.focus == FocusArea.timeline &&
            controller.selectedClip != null &&
            controller.selectedClip!.onVideoTrack)
          _TransformControls(controller: controller),
        _Section('Dosya', [
          _Row('Tür', mediaKindLabel(a.kind)),
          _Row('Boyut', formatBytes(a.sizeBytes)),
          _Row('Biçim', a.mime ?? '—'),
          _Row('Eklenme', formatDate(a.importedAt)),
        ]),
        if (a.kind != MediaKind.audio)
          _Section(a.kind == MediaKind.image ? 'Görüntü' : 'Video', [
            _Row('Çözünürlük', resolution),
            _Row('En-boy', formatAspect(w, h)),
            if (a.kind == MediaKind.video) ...[
              _Row('Süre', formatDuration(a.durationMs)),
              _Row('Kare hızı', formatFrameRate(a.frameRate)),
              _Row('Codec', codecLabel(a.videoCodec)),
              _Row('Bit hızı', formatBitrate(a.bitrate)),
            ],
            if (a.rotation != 0) _Row('Döndürme', '${a.rotation}°'),
          ]),
        if (a.hasAudio || a.kind == MediaKind.audio)
          _Section('Ses', [
            if (a.kind == MediaKind.audio) _Row('Süre', formatDuration(a.durationMs)),
            _Row('Codec', codecLabel(a.audioCodec)),
            _Row('Örnekleme', formatSampleRate(a.sampleRate)),
            _Row('Kanal', formatChannels(a.channels)),
          ]),
        const SizedBox(height: 14),
        FilledButton.tonalIcon(
          onPressed: a.offline ? null : () => onAddToTimeline(a.id),
          icon: const Icon(Icons.add_box_outlined, size: 16),
          label: const Text('Zaman çizelgesine ekle'),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => onRelink(a.id),
                icon: const Icon(Icons.link, size: 16),
                label: const Text('Yeniden bağla'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => onRemove(a.id),
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('Kaldır'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _NoSelection extends StatelessWidget {
  const _NoSelection();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'Ayrıntıları görmek için medya havuzundan bir dosya seç.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.rows);

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title.toUpperCase(),
              style: const TextStyle(
                  fontSize: 10.5, letterSpacing: 0.8, color: AppColors.textDisabled, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          ...rows,
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontSize: 12, color: AppColors.textPrimary)),
          ),
        ],
      ),
    );
  }
}


const List<double> _speeds = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2, 3, 4];

String speedLabel(double v) {
  final text = v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
  return '${text.replaceAll('.', ',')}x';
}

/// Seçili klip(ler) için ses seviyesi, sessiz ve hız ayarları.
class _ClipControls extends StatelessWidget {
  const _ClipControls({required this.controller});

  final WorkspaceController controller;

  @override
  Widget build(BuildContext context) {
    final clip = controller.selectedClip!;
    final count = controller.selectedClipIds.length;
    final volumePct = (clip.muted ? 0 : clip.volume * 100).round();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(count > 1 ? 'SES VE HIZ  ($count klip)' : 'SES VE HIZ',
              style: const TextStyle(
                  fontSize: 10.5, letterSpacing: 0.8, color: AppColors.textDisabled, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Row(
            children: [
              IconButton(
                tooltip: clip.muted ? 'Sesi aç' : 'Sesi kapat',
                visualDensity: VisualDensity.compact,
                onPressed: () => controller.setClipMuted(!clip.muted),
                icon: Icon(
                  clip.muted || clip.volume == 0 ? Icons.volume_off : Icons.volume_up,
                  size: 18,
                  color: clip.muted ? AppColors.danger : AppColors.textSecondary,
                ),
              ),
              Expanded(
                child: Slider(
                  value: clip.muted ? 0 : clip.volume.clamp(0.0, 2.0).toDouble(),
                  max: 2,
                  divisions: 40,
                  onChangeStart: (_) => controller.beginClipEdit(),
                  onChanged: (v) => controller.setClipVolume(v),
                  onChangeEnd: (_) => controller.endClipEdit(),
                ),
              ),
              SizedBox(
                width: 44,
                child: Text('%$volumePct',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                        fontSize: 12, color: volumePct > 100 ? AppColors.warn : AppColors.textPrimary)),
              ),
            ],
          ),
          if (volumePct > 100)
            const Padding(
              padding: EdgeInsets.only(left: 8, bottom: 4),
              child: Text('Önizleme en fazla %100 çalar; yükseltme dışa aktarmada uygulanır.',
                  style: TextStyle(fontSize: 10.5, color: AppColors.textDisabled)),
            ),
          for (final f in [('Yumuşak açılış', clip.fadeInMs, true), ('Yumuşak kapanış', clip.fadeOutMs, false)])
            Row(children: [
              SizedBox(
                width: 96,
                child: Text(f.$1, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ),
              Expanded(
                child: Slider(
                  value: (f.$2 / 1000).clamp(0.0, 5.0).toDouble(),
                  max: 5,
                  divisions: 50,
                  onChangeStart: (_) => controller.beginClipEdit(),
                  onChanged: (v) => f.$3
                      ? controller.setFades(fadeIn: (v * 1000).round())
                      : controller.setFades(fadeOut: (v * 1000).round()),
                  onChangeEnd: (_) => controller.endClipEdit(),
                ),
              ),
              SizedBox(
                width: 40,
                child: Text('${(f.$2 / 1000).toStringAsFixed(1).replaceAll('.', ',')} sn',
                    textAlign: TextAlign.right, style: const TextStyle(fontSize: 11.5)),
              ),
            ]),
          const SizedBox(height: 6),
          const Text('Hız', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final v in _speeds)
                ChoiceChip(
                  label: Text(speedLabel(v), style: const TextStyle(fontSize: 11.5)),
                  selected: (clip.speed - v).abs() < 0.001,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => controller.setClipSpeed(v),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Hız değişince klibin süresi değişir; sonraki klipler kendiliğinden kayar. Yavaş çekimde ses de yavaşlar.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}


const List<int> _swatches = [
  0xFFFFFFFF, 0xFF111111, 0xFFF3E3C3, 0xFFE8C35A, 0xFFE57373, 0xFF81C784, 0xFF64B5F6, 0xFFBA68C8,
];

/// Seçili yazının metni, boyutu, rengi, kutusu, yazı tipi ve konumu.
class _TitleEditor extends StatefulWidget {
  const _TitleEditor({super.key, required this.controller, required this.title});

  final WorkspaceController controller;
  final TitleClip title;

  @override
  State<_TitleEditor> createState() => _TitleEditorState();
}

class _TitleEditorState extends State<_TitleEditor> {
  late final TextEditingController _text = TextEditingController(text: widget.title.text);
  final FocusNode _focus = FocusNode();

  WorkspaceController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) {
        c.beginClipEdit();
      } else {
        c.endClipEdit();
      }
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _set(void Function(TitleClip t) change) => c.editTitle(change, record: true, save: true);

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 6),
        child: Text(text.toUpperCase(),
            style: const TextStyle(fontSize: 10.5, letterSpacing: 0.8, color: AppColors.textDisabled, fontWeight: FontWeight.w600)),
      );

  @override
  Widget build(BuildContext context) {
    final t = widget.title;
    final hasBg = (t.bgColor >> 24) != 0;
    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        TextField(
          controller: _text,
          focusNode: _focus,
          minLines: 2,
          maxLines: 5,
          style: const TextStyle(fontSize: 13),
          decoration: const InputDecoration(isDense: true, border: OutlineInputBorder(), hintText: 'Yazını gir'),
          onChanged: (v) => c.editTitle((t) => t.text = v),
        ),
        _label('Boyut'),
        Slider(
          value: t.size.clamp(0.02, 0.25).toDouble(),
          min: 0.02,
          max: 0.25,
          onChangeStart: (_) => c.beginClipEdit(),
          onChanged: (v) => c.editTitle((t) => t.size = v),
          onChangeEnd: (_) => c.endClipEdit(),
        ),
        _label('Renk'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final col in _swatches)
            GestureDetector(
              onTap: () => _set((t) => t.color = col),
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: Color(col),
                  shape: BoxShape.circle,
                  border: Border.all(color: t.color == col ? AppColors.accent : AppColors.border, width: t.color == col ? 2.5 : 1),
                ),
              ),
            ),
        ]),
        _label('Stil'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          FilterChip(
            label: const Text('Kalın', style: TextStyle(fontSize: 12)),
            selected: t.bold,
            onSelected: (v) => _set((t) => t.bold = v),
          ),
          FilterChip(
            label: const Text('Gölge', style: TextStyle(fontSize: 12)),
            selected: t.shadow,
            onSelected: (v) => _set((t) => t.shadow = v),
          ),
          FilterChip(
            label: const Text('Kutu', style: TextStyle(fontSize: 12)),
            selected: hasBg,
            onSelected: (v) => _set((t) => t.bgColor = v ? 0xB3000000 : 0),
          ),
        ]),
        _label('Yazı tipi'),
        DropdownButton<String>(
          isExpanded: true,
          value: kFonts.any((f) => f.family == t.font) ? t.font : null,
          hint: Text(fontLabel(t.font), style: const TextStyle(fontSize: 13)),
          dropdownColor: AppColors.raised,
          items: [
            for (final f in kFonts)
              DropdownMenuItem(
                value: f.family,
                child: Text('${f.label}  ·  ${f.group}',
                    style: TextStyle(fontFamily: f.family, fontSize: 15), overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            if (v != null) _set((t) => t.font = v);
          },
        ),
        Wrap(spacing: 6, runSpacing: 6, children: [
          FilterChip(
            label: const Text('BÜYÜK HARF', style: TextStyle(fontSize: 12)),
            selected: t.uppercase,
            onSelected: (v) => _set((t) => t.uppercase = v),
          ),
        ]),
        _label('Kontur'),
        Row(children: [
          Expanded(
            child: Slider(
              value: t.strokeWidth.clamp(0.0, 0.2).toDouble(),
              max: 0.2,
              onChangeStart: (_) => c.beginClipEdit(),
              onChanged: (v) => c.editTitle((t) => t.strokeWidth = v),
              onChangeEnd: (_) => c.endClipEdit(),
            ),
          ),
          for (final col in const [0xFF000000, 0xFFFFFFFF, 0xFFE84A8A])
            GestureDetector(
              onTap: () => _set((t) {
                t.strokeColor = col;
                if (t.strokeWidth == 0) t.strokeWidth = 0.08;
              }),
              child: Container(
                width: 22,
                height: 22,
                margin: const EdgeInsets.only(left: 4),
                decoration: BoxDecoration(
                  color: Color(col),
                  shape: BoxShape.circle,
                  border: Border.all(color: t.strokeColor == col ? AppColors.accent : AppColors.border, width: 2),
                ),
              ),
            ),
        ]),
        _label('Harf aralığı'),
        Slider(
          value: t.letterSpacing.clamp(-0.05, 0.5).toDouble(),
          min: -0.05,
          max: 0.5,
          onChangeStart: (_) => c.beginClipEdit(),
          onChanged: (v) => c.editTitle((t) => t.letterSpacing = v),
          onChangeEnd: (_) => c.endClipEdit(),
        ),
        _label('Hizalama'),
        Wrap(spacing: 6, children: [
          for (final a in const [('left', Icons.format_align_left), ('center', Icons.format_align_center), ('right', Icons.format_align_right)])
            ChoiceChip(
              label: Icon(a.$2, size: 16),
              selected: t.align == a.$1,
              showCheckmark: false,
              onSelected: (_) => _set((t) => t.align = a.$1),
            ),
        ]),
        _label('Konum'),
        const Text('Önizlemede yazıyı parmağınla sürükleyebilir ya da aşağıdan hızlı konum seçebilirsin.',
            style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        const SizedBox(height: 8),
        SizedBox(
          width: 150,
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: 1.6,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final py in const [0.06, 0.5, 0.92])
                for (final px in const [0.05, 0.5, 0.95])
                  GestureDetector(
                    onTap: () => _set((t) {
                      t.x = px;
                      t.y = py;
                    }),
                    child: Container(
                      decoration: BoxDecoration(
                        color: (t.x - px).abs() < 0.02 && (t.y - py).abs() < 0.02 ? AppColors.activeBg : AppColors.raised,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(color: AppColors.border),
                      ),
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: c.duplicateSelectedTitle,
              icon: const Icon(Icons.control_point_duplicate, size: 16),
              label: const Text('Çoğalt'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: c.deleteSelectedTitle,
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              icon: const Icon(Icons.delete_outline, size: 16),
              label: const Text('Sil'),
            ),
          ),
        ]),
      ],
    );
  }
}


/// Resim içinde resim: ölçek, konum ve saydamlık. Üst kanallarda (V2, V3) alttaki görüntünün üstünde durur.
class _TransformControls extends StatelessWidget {
  const _TransformControls({required this.controller});

  final WorkspaceController controller;

  static const _presets = <(String, double, double, double)>[
    ('Tam ekran', 1, 0, 0),
    ('Sağ üst', 0.35, 0.3, -0.3),
    ('Sol üst', 0.35, -0.3, -0.3),
    ('Sağ alt', 0.35, 0.3, 0.3),
    ('Sol alt', 0.35, -0.3, 0.3),
    ('Yarım boy', 0.5, 0, 0),
  ];

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final clip = c.selectedClip!;
    final local = c.playheadInSelectedClip;
    final v = clip.transformAt(local ?? 0);
    final hasKeys = clip.keyframes.isNotEmpty;
    final onKey = local != null && clip.keyframes.any((k) => (k.t - local).abs() <= 40);
    final editable = !hasKeys || local != null;

    Widget slider(String label, double value, double min, double max,
        void Function(double v) set, {String Function(double v)? fmt}) {
      return Row(children: [
        SizedBox(width: 70, child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary))),
        Expanded(
          child: Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            onChangeStart: editable ? (_) => c.beginClipEdit() : null,
            onChanged: editable ? set : null,
            onChangeEnd: editable ? (_) => c.endClipEdit() : null,
          ),
        ),
        SizedBox(
          width: 40,
          child: Text(fmt == null ? '${(value * 100).round()}' : fmt(value),
              textAlign: TextAlign.right, style: const TextStyle(fontSize: 11.5)),
        ),
      ]);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('DÖNÜŞTÜR VE ANİMASYON',
            style: TextStyle(fontSize: 10.5, letterSpacing: 0.8, color: AppColors.textDisabled, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          clip.track == TimelineClip.videoTrack
              ? 'Resim içinde resim için klibi V2 kanalına taşı (klibe uzun bas → V2 kanalına taşı).'
              : '${TimelineClip.label(clip.track)} kanalı: alttaki görüntünün üstünde görünür.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Row(children: [
          IconButton(
            tooltip: 'Önceki anahtar kare',
            visualDensity: VisualDensity.compact,
            onPressed: hasKeys
                ? () {
                    final ms = c.neighbourKeyframe(forward: false);
                    if (ms != null) c.setPlayhead(ms);
                  }
                : null,
            icon: const Icon(Icons.chevron_left, size: 20),
          ),
          Expanded(
            child: FilledButton.tonalIcon(
              onPressed: local == null ? null : c.toggleKeyframe,
              icon: Icon(onKey ? Icons.remove_circle_outline : Icons.diamond_outlined, size: 16),
              label: Text(onKey ? 'Anahtar kareyi kaldır' : 'Anahtar kare ekle', style: const TextStyle(fontSize: 12)),
            ),
          ),
          IconButton(
            tooltip: 'Sonraki anahtar kare',
            visualDensity: VisualDensity.compact,
            onPressed: hasKeys
                ? () {
                    final ms = c.neighbourKeyframe(forward: true);
                    if (ms != null) c.setPlayhead(ms);
                  }
                : null,
            icon: const Icon(Icons.chevron_right, size: 20),
          ),
        ]),
        Text(
          local == null
              ? 'Anahtar kare için oynatma kafasını bu klibin üstüne getir.'
              : hasKeys
                  ? '${clip.keyframes.length} anahtar kare. Kaydırıcıları değiştirince oynatma kafasına anahtar kare eklenir; '
                      'aradaki anlar yumuşakça dolar.'
                  : 'Animasyon için: başta bir anahtar kare ekle, oynatma kafasını ilerlet, değerleri değiştir.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (hasKeys)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: c.clearKeyframes, child: const Text('Animasyonu kaldır', style: TextStyle(fontSize: 12))),
          ),
        const SizedBox(height: 6),
        Wrap(spacing: 5, runSpacing: 5, children: [
          for (final p in _presets)
            ActionChip(
              label: Text(p.$1, style: const TextStyle(fontSize: 11.5)),
              visualDensity: VisualDensity.compact,
              onPressed: !editable
                  ? null
                  : () {
                      c.beginClipEdit();
                      c.editTransform(scale: p.$2, x: p.$3, y: p.$4);
                      c.endClipEdit();
                    },
            ),
        ]),
        slider('Ölçek', v.scale, 0.1, 2, (x) => c.editTransform(scale: x), fmt: (x) => '%${(x * 100).round()}'),
        slider('Yatay', v.x, -1, 1, (x) => c.editTransform(x: x)),
        slider('Dikey', v.y, -1, 1, (x) => c.editTransform(y: x)),
        slider('Saydamlık', v.opacity, 0, 1, (x) => c.editTransform(opacity: x), fmt: (x) => '%${(x * 100).round()}'),
      ]),
    );
  }
}
