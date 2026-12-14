import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/theme.dart';
import '../core/format.dart';
import '../services/export_service.dart';
import '../state/workspace_controller.dart';

enum _Phase { settings, running, done, failed }

/// Dışa aktarma: ayarlar → ilerleme → sonuç (aç / paylaş).
class ExportDialog extends StatefulWidget {
  const ExportDialog({super.key, required this.controller});

  final WorkspaceController controller;

  @override
  State<ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<ExportDialog> {
  final ExportService _service = ExportService();
  late final TextEditingController _name;
  _Phase _phase = _Phase.settings;
  int _shortSide = 1080;
  double _fps = 30;
  int _quality = 1;
  bool _onlyMarked = false;
  bool _skipLeadingGap = true;
  ExportResultInfo? _result;
  String? _error;
  final Stopwatch _clock = Stopwatch();

  WorkspaceController get c => widget.controller;

  bool get _hasMarks => c.programIn != null && c.programOut != null && c.programOut! > c.programIn!;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final stamp = '${now.year}${twoDigits(now.month)}${twoDigits(now.day)}_${twoDigits(now.hour)}${twoDigits(now.minute)}';
    _name = TextEditingController(text: '${c.project.name.replaceAll(' ', '_')}_$stamp');
    _onlyMarked = _hasMarks;
    final fps = c.clips
        .map((clip) => c.assetById(clip.assetId)?.frameRate)
        .whereType<double>()
        .fold<double>(0, (a, b) => b > a ? b : a);
    if (fps >= 49) {
      _fps = fps >= 59 ? 60 : 50;
    } else if (fps >= 24 && fps < 26) {
      _fps = fps < 24.5 ? 24 : 25;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _service.dispose();
    super.dispose();
  }

  /// Zaman çizelgesindeki ilk içeriğin (klip ya da yazı) başladığı an.
  int get _firstContentMs {
    var first = c.timelineEndMs;
    for (final clip in c.clips) {
      if (clip.startMs < first) first = clip.startMs;
    }
    for (final t in c.titles) {
      if (t.startMs < first) first = t.startMs;
    }
    return first;
  }

  (int, int) get _range {
    if (_onlyMarked && _hasMarks) return (c.programIn!, c.programOut!);
    final start = _skipLeadingGap ? _firstContentMs : 0;
    return (start, c.timelineEndMs);
  }

  int get _bitrate {
    final (w, h) = outputSize(c.project.aspect, _shortSide);
    final perPixel = const [0.06, 0.1, 0.16][_quality];
    return (w * h * _fps * perPixel).round().clamp(1500000, 80000000).toInt();
  }

  int get _estimatedBytes {
    final (a, b) = _range;
    return ((_bitrate + 192000) / 8 * (b - a) / 1000).round();
  }

  Future<void> _start() async {
    final (w, h) = outputSize(c.project.aspect, _shortSide);
    final (from, to) = _range;
    setState(() {
      _phase = _Phase.running;
      _error = null;
    });
    _clock
      ..reset()
      ..start();
    try {
      final result = await _service.run(
        settings: ExportSettings(
          width: w,
          height: h,
          fps: _fps,
          bitrate: _bitrate,
          fileName: _name.text.trim(),
          fromMs: from,
          toMs: to,
        ),
        clips: c.clips,
        assetOf: c.assetById,
        titles: c.titles,
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _phase = _Phase.done;
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (e.code == 'CANCELLED') {
        setState(() => _phase = _Phase.settings);
      } else {
        setState(() {
          _error = e.message ?? e.code;
          _phase = _Phase.failed;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _phase = _Phase.failed;
      });
    } finally {
      _clock.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _phase != _Phase.running,
      child: AlertDialog(
        backgroundColor: AppColors.panel,
        titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
        contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
        title: Row(children: [
          const Icon(Icons.ios_share, size: 18, color: AppColors.textSecondary),
          const SizedBox(width: 8),
          Text(switch (_phase) {
            _Phase.settings => 'Dışa aktar',
            _Phase.running => 'Dışa aktarılıyor…',
            _Phase.done => 'Video hazır',
            _Phase.failed => 'Dışa aktarma başarısız',
          }, style: const TextStyle(fontSize: 16)),
        ]),
        content: SizedBox(width: 460, child: _body()),
        actions: _actions(),
      ),
    );
  }

  Widget _body() {
    switch (_phase) {
      case _Phase.settings:
        return _settings();
      case _Phase.running:
        return ValueListenableBuilder<int>(
          valueListenable: _service.progress,
          builder: (context, value, child) {
            final elapsed = _clock.elapsedMilliseconds;
            final remaining = value > 3 ? (elapsed * (100 - value) / value).round() : null;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                LinearProgressIndicator(value: value / 100, minHeight: 6, borderRadius: BorderRadius.circular(3)),
                const SizedBox(height: 10),
                Text(
                  '%$value${remaining == null ? '' : '  ·  kalan yaklaşık ${formatDuration(remaining)}'}',
                  style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Ekran açık tutuluyor. Dışa aktarma sürerken uygulamayı kapatma.',
                  style: TextStyle(fontSize: 12, color: AppColors.textDisabled),
                ),
              ],
            );
          },
        );
      case _Phase.done:
        final r = _result!;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(children: [
              Icon(Icons.check_circle, color: AppColors.ok, size: 20),
              SizedBox(width: 8),
              Expanded(child: Text('Galeri > Filmler > AmllyEdit klasörüne kaydedildi.')),
            ]),
            const SizedBox(height: 10),
            Text(r.name, style: const TextStyle(fontSize: 13, color: AppColors.textPrimary)),
            const SizedBox(height: 4),
            Text(
              [
                if (r.sizeBytes != null && r.sizeBytes! > 0) formatBytes(r.sizeBytes),
                if (r.durationMs != null && r.durationMs! > 0) formatDuration(r.durationMs),
                'süre: ${formatDuration(_clock.elapsedMilliseconds)}',
              ].join('  ·  '),
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        );
      case _Phase.failed:
        return ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: SingleChildScrollView(
            child: SelectableText(
              _error ?? 'Bilinmeyen hata',
              style: const TextStyle(fontSize: 12, color: AppColors.danger, height: 1.35),
            ),
          ),
        );
    }
  }

  Widget _settings() {
    final (w, h) = outputSize(c.project.aspect, _shortSide);
    final (from, to) = _range;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Dosya adı', suffixText: '.mp4', isDense: true),
          ),
          const SizedBox(height: 16),
          _label('Çözünürlük'),
          _chips<int>(
            values: const [720, 1080, 1440, 2160],
            labels: const ['720p', '1080p', '2K', '4K'],
            selected: _shortSide,
            onSelected: (v) => setState(() => _shortSide = v),
          ),
          _label('Kare hızı'),
          _chips<double>(
            values: const [24, 25, 30, 50, 60],
            labels: const ['24', '25', '30', '50', '60'],
            selected: _fps,
            onSelected: (v) => setState(() => _fps = v),
          ),
          _label('Kalite'),
          _chips<int>(
            values: const [0, 1, 2],
            labels: const ['Küçük dosya', 'Dengeli', 'Yüksek'],
            selected: _quality,
            onSelected: (v) => setState(() => _quality = v),
          ),
          if (_firstContentMs >= 500 && !(_onlyMarked && _hasMarks))
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _skipLeadingGap,
              onChanged: (v) => setState(() => _skipLeadingGap = v),
              title: Text(
                'Baştaki boşluğu çıkar (${formatDuration(_firstContentMs)} siyah ekran)',
                style: const TextStyle(fontSize: 13),
              ),
            ),
          if (_hasMarks)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _onlyMarked,
              onChanged: (v) => setState(() => _onlyMarked = v),
              title: const Text('Yalnızca giriş-çıkış aralığı (I/O)', style: TextStyle(fontSize: 13)),
            ),
          const SizedBox(height: 10),
          Text(
            '$w × $h  ·  ${_fps.toStringAsFixed(0)} fps  ·  H.264 + AAC  ·  ${formatBitrate(_bitrate)}\n'
            'Süre ${formatDuration(to - from)}  ·  tahmini ${formatBytes(_estimatedBytes)}',
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Text(text, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
      );

  Widget _chips<T>({
    required List<T> values,
    required List<String> labels,
    required T selected,
    required ValueChanged<T> onSelected,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(spacing: 6, runSpacing: 6, children: [
        for (var i = 0; i < values.length; i++)
          ChoiceChip(
            label: Text(labels[i], style: const TextStyle(fontSize: 12)),
            selected: values[i] == selected,
            onSelected: (_) => onSelected(values[i]),
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
          ),
      ]),
    );
  }

  List<Widget> _actions() {
    switch (_phase) {
      case _Phase.settings:
        return [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
          FilledButton.icon(
            onPressed: c.timelineEndMs <= 0 ? null : _start,
            icon: const Icon(Icons.movie_creation_outlined, size: 18),
            label: const Text('Dışa aktar'),
          ),
        ];
      case _Phase.running:
        return [
          TextButton(
            onPressed: () => _service.cancel(),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('İptal'),
          ),
        ];
      case _Phase.done:
        final uri = _result!.uri;
        return [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kapat')),
          OutlinedButton.icon(
            onPressed: () => _service.share(uri),
            icon: const Icon(Icons.share_outlined, size: 16),
            label: const Text('Paylaş'),
          ),
          FilledButton.icon(
            onPressed: () => _service.open(uri),
            icon: const Icon(Icons.play_circle_outline, size: 18),
            label: const Text('Aç'),
          ),
        ];
      case _Phase.failed:
        return [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kapat')),
          FilledButton(onPressed: () => setState(() => _phase = _Phase.settings), child: const Text('Ayarlara dön')),
        ];
    }
  }
}
