import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../models/look.dart';
import '../../models/speed_curve.dart';
import '../../models/timeline_clip.dart';
import '../../models/title_clip.dart';
import '../../state/playback_controller.dart';
import '../../state/workspace_controller.dart';
import '../../core/format.dart';
import '../widgets/common.dart';
import '../widgets/title_layer.dart';

/// Sol panel: CapCut tarzı kütüphane. Sekmeler: Medya, Yazı, Geçiş, Filtre.
class LibraryPanel extends StatefulWidget {
  const LibraryPanel({super.key, required this.controller, required this.playback, required this.media});

  final WorkspaceController controller;
  final PlaybackController playback;
  final Widget media;

  @override
  State<LibraryPanel> createState() => _LibraryPanelState();
}

class _LibraryPanelState extends State<LibraryPanel> {
  int _tab = 0;

  static const _tabs = <(IconData, String)>[
    (Icons.video_library_outlined, 'Medya'),
    (Icons.text_fields, 'Yazı'),
    (Icons.auto_awesome_motion_outlined, 'Geçiş'),
    (Icons.palette_outlined, 'Filtre'),
    (Icons.graphic_eq, 'Ses'),
    (Icons.speed, 'Hız'),
    (Icons.layers_clear_outlined, 'Kroma'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final p = widget.playback;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: 56,
          margin: const EdgeInsets.only(right: 4),
          decoration: BoxDecoration(
            color: AppColors.panel,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: AppColors.border),
          ),
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              for (var i = 0; i < _tabs.length; i++)
                _RailButton(
                  icon: _tabs[i].$1,
                  label: _tabs[i].$2,
                  active: _tab == i,
                  onTap: () => setState(() => _tab = i),
                ),
            ],
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: _tab,
            sizing: StackFit.expand,
            children: [
              widget.media,
              _TextLibrary(controller: c, playback: p),
              _TransitionLibrary(controller: c, playback: p),
              _FilterLibrary(controller: c, playback: p),
              _AudioTools(controller: c, playback: p),
              _SpeedLibrary(controller: c, playback: p),
              _ChromaPanel(controller: c, playback: p),
            ],
          ),
        ),
      ],
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({required this.icon, required this.label, required this.active, required this.onTap});

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 60,
        margin: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: active ? AppColors.activeBg : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 20, color: active ? AppColors.textPrimary : AppColors.textSecondary),
            const SizedBox(height: 4),
            Text(label,
                style: TextStyle(fontSize: 10.5, color: active ? AppColors.textPrimary : AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}

Widget _hintBar(String text, {Color color = AppColors.textSecondary}) => Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Text(text, style: TextStyle(fontSize: 11, color: color, height: 1.35)),
    );

// ------------------------------------------------------------------ Yazı

class _TextLibrary extends StatefulWidget {
  const _TextLibrary({required this.controller, required this.playback});

  final WorkspaceController controller;
  final PlaybackController playback;

  @override
  State<_TextLibrary> createState() => _TextLibraryState();
}

class _TextLibraryState extends State<_TextLibrary> {
  String _group = kTitleGroups.first;
  final Map<String, TitleClip> _samples = {
    for (final t in kTitleTemplates) t.key: TitleClip.template(t.key, id: 'ornek-${t.key}', startMs: 0),
  };

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final selected = c.selectedTitle;
    final items = kTitleTemplates.where((t) => t.group == _group).toList();
    return Panel(
      title: 'Yazı şablonları',
      icon: Icons.text_fields,
      subtitle: '${kTitleTemplates.length}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _hintBar(
            selected != null
                ? 'Seçili yazıya uygulanır: "${selected.firstLine}". Yeni yazı eklemek için Esc ile seçimi kaldır.'
                : 'Dokun: oynatma kafasına ekler. Metni ve ayarları sağdaki Denetçi panelinden değiştir.',
            color: selected != null ? AppColors.warn : AppColors.textSecondary,
          ),
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              children: [
                for (final g in kTitleGroups)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(g, style: const TextStyle(fontSize: 11.5)),
                      selected: g == _group,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _group = g),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 190,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 16 / 11,
              ),
              itemCount: items.length,
              itemBuilder: (context, i) {
                final tpl = items[i];
                return _Tile(
                  label: tpl.name,
                  onTap: () {
                    widget.playback.pause();
                    if (selected != null) {
                      c.editTitle((t) => t.applyStyle(tpl), record: true, save: true);
                    } else {
                      c.addTitle(tpl.key);
                    }
                  },
                  child: LayoutBuilder(builder: (context, box) {
                    final frame = Size(box.maxWidth, box.maxHeight);
                    final sample = _samples[tpl.key]!;
                    return Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF3A4150), Color(0xFF1B1E24)],
                        ),
                      ),
                      child: IgnorePointer(
                        child: Align(
                          alignment: Alignment(sample.x * 2 - 1, sample.y * 2 - 1),
                          child: TitleView(title: sample, frame: frame),
                        ),
                      ),
                    );
                  }),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Geçiş

const Map<String, IconData> _transitionIcons = {
  'dissolve': Icons.blur_on,
  'fade_black': Icons.brightness_3_outlined,
  'fade_white': Icons.wb_sunny_outlined,
  'flash': Icons.flash_on,
  'zoom_in': Icons.zoom_in,
  'zoom_out': Icons.zoom_out,
  'slide_left': Icons.arrow_back,
  'slide_right': Icons.arrow_forward,
  'slide_up': Icons.arrow_upward,
  'slide_down': Icons.arrow_downward,
};

class _TransitionLibrary extends StatefulWidget {
  const _TransitionLibrary({required this.controller, required this.playback});

  final WorkspaceController controller;
  final PlaybackController playback;

  @override
  State<_TransitionLibrary> createState() => _TransitionLibraryState();
}

class _TransitionLibraryState extends State<_TransitionLibrary> with SingleTickerProviderStateMixin {
  late final AnimationController _anim =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat();
  String _where = 'end';
  int _duration = 500;
  String? _last;

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final targets = c.transitionTargets;
    final target = targets.isEmpty ? null : targets.first;
    final info = target == null
        ? 'Önce zaman çizelgesinde bir video klibi seç ya da oynatma kafasını bir klibin üstüne getir.'
        : 'Hedef: ${targets.length > 1 ? '${targets.length} klip' : 'seçili klip'}  ·  '
            'başlangıç: ${transitionName(target.inAnim)}, bitiş: ${transitionName(target.outAnim)}';
    return Panel(
      title: 'Geçişler',
      icon: Icons.auto_awesome_motion_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _hintBar(info, color: target == null ? AppColors.warn : AppColors.textSecondary),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final w in const [('end', 'Kesime (sona)'), ('start', 'Başa'), ('both', 'İki uca')])
                ChoiceChip(
                  label: Text(w.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: _where == w.$1,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _where = w.$1),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final d in const [300, 500, 800, 1200])
                ChoiceChip(
                  label: Text('${(d / 1000).toString().replaceAll('.', ',')} sn', style: const TextStyle(fontSize: 11.5)),
                  selected: _duration == d,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _duration = d),
                ),
            ]),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 150,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 16 / 12,
              ),
              itemCount: kTransitions.length,
              itemBuilder: (context, i) {
                final t = kTransitions[i];
                return _Tile(
                  label: t.name,
                  onTap: () {
                    widget.playback.pause();
                    final n = c.applyTransition(t.key, where: _where, durationMs: _duration);
                    setState(() => _last = t.key);
                    if (n == 0) {
                      _toast('Önce bir video klibi seç');
                    } else if (t.key == 'dissolve' && c.dissolveFallbacks > 0) {
                      _toast('Çapraz geçiş için kliplerden birinde fazladan görüntü gerekir; bu kesimde siyaha kararma kullanıldı. '
                          'Klibi kenarından biraz kısaltırsan çapraz geçiş mümkün olur.');
                    } else {
                      _toast('${t.name} uygulandı');
                    }
                  },
                  child: _TransitionPreview(type: t.key, animation: _anim, icon: _transitionIcons[t.key]),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _last == null
                      ? null
                      : () {
                          final n = c.applyTransitionToAllCuts(_last, durationMs: _duration);
                          _toast('$n kesime ${transitionName(_last)} uygulandı');
                        },
                  child: const Text('Tüm kesimlere', style: TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton(
                  onPressed: target == null ? null : () => c.applyTransition(null, where: 'both'),
                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                  child: const Text('Kaldır', style: TextStyle(fontSize: 12)),
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

/// İki renkli kareyle geçişin canlı önizlemesi (önizleme/dışa aktarma formülüyle aynı).
class _TransitionPreview extends StatelessWidget {
  const _TransitionPreview({required this.type, required this.animation, this.icon});

  final String type;
  final Animation<double> animation;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = animation.value;
        if (type == 'dissolve') {
          // İki görüntü birbirine karışır.
          final mix = (t < 0.25 ? 0.0 : (t > 0.75 ? 1.0 : (t - 0.25) * 2)).toDouble();
          return Stack(fit: StackFit.expand, children: [
            const DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF4C6A8A), Color(0xFF2B3E55)])),
            ),
            Opacity(
              opacity: mix,
              child: const DecoratedBox(
                decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFC79A5B), Color(0xFF7D5A30)])),
              ),
            ),
            Center(child: Icon(icon, color: Colors.white70, size: 22)),
          ]);
        }
        final first = t < 0.5;
        final look = first
            ? lookAt(localMs: 500 + (t * 1000).round(), durationMs: 1000, outType: type, outMs: 500)
            : lookAt(localMs: ((t - 0.5) * 1000).round(), durationMs: 1000, inType: type, inMs: 500);
        return LayoutBuilder(builder: (context, box) {
          final card = Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: first
                    ? const [Color(0xFF4C6A8A), Color(0xFF2B3E55)]
                    : const [Color(0xFFC79A5B), Color(0xFF7D5A30)],
              ),
            ),
            child: Center(child: Icon(icon, color: Colors.white70, size: 22)),
          );
          return ClipRect(
            child: Stack(fit: StackFit.expand, children: [
              const ColoredBox(color: Colors.black),
              Transform.translate(
                offset: Offset(look.dx * box.maxWidth, look.dy * box.maxHeight),
                child: Transform.scale(scale: look.scale, child: card),
              ),
              if (look.white > 0) ColoredBox(color: Colors.white.withValues(alpha: look.white)),
              if (look.black > 0) ColoredBox(color: Colors.black.withValues(alpha: look.black)),
            ]),
          );
        });
      },
    );
  }
}

// ------------------------------------------------------------------ Filtre

class _FilterLibrary extends StatelessWidget {
  const _FilterLibrary({required this.controller, required this.playback});

  final WorkspaceController controller;
  final PlaybackController playback;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final targets = c.colorTargets;
    final target = targets.isEmpty ? null : targets.first;
    final asset = target == null ? null : c.assetById(target.assetId);
    Widget sample(String? key) {
      final probe = TimelineClip(id: 'p', assetId: '', track: 0, startMs: 0, inMs: 0, outMs: 1, filter: key);
      final m = colorMatrixFor(probe);
      final base = asset == null
          ? const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xFFE0A86E), Color(0xFF4F7FA8), Color(0xFF6FA36A)]),
              ),
            )
          : MediaThumb(asset: asset, path: c.thumbPathFor(asset));
      return m == null ? base : ColorFiltered(colorFilter: ColorFilter.matrix(m), child: base);
    }

    Widget slider(String label, double value, void Function(TimelineClip c, double v) set,
        {double min = -1, double max = 1}) {
      return Row(children: [
        SizedBox(width: 74, child: Text(label, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary))),
        Expanded(
          child: Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            onChangeStart: target == null ? null : (_) => c.beginClipEdit(),
            onChanged: target == null ? null : (v) => c.setColor((clip) => set(clip, v)),
            onChangeEnd: target == null ? null : (_) => c.endClipEdit(),
          ),
        ),
        SizedBox(
          width: 34,
          child: Text('${(value * 100).round()}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 11)),
        ),
      ]);
    }

    return Panel(
      title: 'Filtreler ve renk',
      icon: Icons.palette_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _hintBar(
            target == null
                ? 'Önce zaman çizelgesinde bir video klibi seç ya da oynatma kafasını bir klibin üstüne getir.'
                : 'Hedef: ${targets.length > 1 ? '${targets.length} klip' : 'seçili klip'}  ·  filtre: ${filterName(target.filter)}',
            color: target == null ? AppColors.warn : AppColors.textSecondary,
          ),
          Expanded(
            child: CustomScrollView(slivers: [
              SliverPadding(
                padding: const EdgeInsets.all(8),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 120,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) {
                      final key = i == 0 ? null : kFilters[i - 1].key;
                      final active = target != null && target.filter == key;
                      return _Tile(
                        label: i == 0 ? 'Orijinal' : kFilters[i - 1].name,
                        active: active,
                        onTap: target == null
                            ? null
                            : () {
                                playback.pause();
                                c.applyFilter(key);
                              },
                        child: sample(key),
                      );
                    },
                    childCount: kFilters.length + 1,
                  ),
                ),
              ),
              if (target != null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  sliver: SliverList.list(children: [
                    const Text('İNCE AYAR',
                        style: TextStyle(
                            fontSize: 10.5, letterSpacing: 0.8, color: AppColors.textDisabled, fontWeight: FontWeight.w600)),
                    if (target.filter != null)
                      slider('Yoğunluk', target.filterAmount, (clip, v) => clip.filterAmount = v, min: 0, max: 1),
                    slider('Parlaklık', target.brightness, (clip, v) => clip.brightness = v),
                    slider('Kontrast', target.contrast, (clip, v) => clip.contrast = v),
                    slider('Doygunluk', target.saturation, (clip, v) => clip.saturation = v),
                    slider('Sıcaklık', target.temperature, (clip, v) => clip.temperature = v),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: c.resetColor,
                        icon: const Icon(Icons.restart_alt, size: 16),
                        label: const Text('Sıfırla'),
                      ),
                    ),
                  ]),
                ),
            ]),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Ortak kutu

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.child, this.onTap, this.active = false});

  final String label;
  final Widget child;
  final VoidCallback? onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? 0.55 : 1,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.raised,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: active ? AppColors.accent : AppColors.border, width: active ? 2 : 1),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: ClipRect(child: child)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.textPrimary)),
            ),
          ]),
        ),
      ),
    );
  }
}


// ------------------------------------------------------------------ Ses araçları

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));
}

class _ToolCard extends StatelessWidget {
  const _ToolCard({required this.icon, required this.title, required this.text, required this.children});

  final IconData icon;
  final String title;
  final String text;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.raised,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(icon, size: 18, color: AppColors.accent),
          const SizedBox(width: 8),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
        ]),
        const SizedBox(height: 4),
        Text(text, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.35)),
        const SizedBox(height: 6),
        ...children,
      ]),
    );
  }
}

class _AudioTools extends StatefulWidget {
  const _AudioTools({required this.controller, required this.playback});

  final WorkspaceController controller;
  final PlaybackController playback;

  @override
  State<_AudioTools> createState() => _AudioToolsState();
}

class _AudioToolsState extends State<_AudioTools> {
  double _duckLevel = 0.25;
  int _silenceMode = 1;
  double _minSilence = 0.5;
  bool _busy = false;

  WorkspaceController get c => widget.controller;

  Future<void> _run(Future<String> Function() job) async {
    if (_busy) return;
    widget.playback.pause();
    setState(() => _busy = true);
    try {
      final message = await job();
      if (mounted) _snack(context, message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = c.selectedClipIds.length;
    return Panel(
      title: 'Ses araçları',
      icon: Icons.graphic_eq,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: ListView(padding: const EdgeInsets.only(bottom: 10), children: [
            _ToolCard(
              icon: Icons.music_off_outlined,
              title: 'Otomatik ses kısma',
              text: 'Görüntü kanallarında konuşma ya da ses olan yerlerde, ses kanallarındaki müziği kendiliğinden kısar. '
                  'Seçili ses kliplerine; seçim yoksa bütün ses kanallarına uygulanır.',
              children: [
                Row(children: [
                  const Text('Müzik seviyesi', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  Expanded(
                    child: Slider(
                      value: _duckLevel,
                      min: 0.05,
                      max: 0.6,
                      onChanged: (v) => setState(() => _duckLevel = v),
                    ),
                  ),
                  Text('%${(_duckLevel * 100).round()}', style: const TextStyle(fontSize: 12)),
                ]),
                Row(children: [
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: _busy
                          ? null
                          : () => _run(() async {
                                final n = await c.autoDuck(level: _duckLevel);
                                return n == 0
                                    ? 'Ses kanalında müzik ya da görüntü kanalında sesli klip yok'
                                    : '$n müzik klibine otomatik ses kısma uygulandı';
                              }),
                      child: const Text('Uygula'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton(onPressed: _busy ? null : c.clearDucking, child: const Text('Kaldır')),
                ]),
              ],
            ),
            _ToolCard(
              icon: Icons.content_cut,
              title: 'Sessizlikleri sil',
              text: 'Seçili kliplerdeki sessiz bölümleri kesip çıkarır ve boşlukları kapatır; konuşma videoları için. '
                  '${selected == 0 ? 'Önce zaman çizelgesinde klip seç.' : '$selected klip seçili.'} Ctrl+Z ile geri alınır.',
              children: [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final m in const [(0, 'Hassas'), (1, 'Normal'), (2, 'Sert')])
                    ChoiceChip(
                      label: Text(m.$2, style: const TextStyle(fontSize: 11.5)),
                      selected: _silenceMode == m.$1,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _silenceMode = m.$1),
                    ),
                ]),
                Row(children: [
                  const Text('En kısa sessizlik', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                  Expanded(
                    child: Slider(
                      value: _minSilence,
                      min: 0.2,
                      max: 2,
                      divisions: 18,
                      onChanged: (v) => setState(() => _minSilence = v),
                    ),
                  ),
                  Text('${_minSilence.toStringAsFixed(1).replaceAll('.', ',')} sn', style: const TextStyle(fontSize: 12)),
                ]),
                FilledButton.tonal(
                  onPressed: _busy || selected == 0
                      ? null
                      : () => _run(() async {
                            final (parts, saved) = await c.removeSilences(
                              threshold: const [0.05, 0.08, 0.13][_silenceMode],
                              minSilenceMs: (_minSilence * 1000).round(),
                            );
                            return parts == 0
                                ? 'Silinecek uzun sessizlik bulunamadı'
                                : '$parts sessiz bölüm silindi, ${formatDuration(saved)} kısaldı';
                          }),
                  child: const Text('Sessizlikleri sil'),
                ),
              ],
            ),
            _ToolCard(
              icon: Icons.equalizer,
              title: 'Sesi dengele',
              text: 'Kliplerin ses yüksekliğini birbirine eşitler (çok kısık olanı yükseltir, bağıranı kısar). '
                  'Seçili kliplere; seçim yoksa bütün kliplere uygulanır. Ölçüm tepe değerlerinden yaklaşıktır.',
              children: [
                FilledButton.tonal(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                            final n = await c.normalizeAudio();
                            return n == 0 ? 'Dengelenecek sesli klip yok' : '$n klibin sesi dengelendi';
                          }),
                  child: const Text('Dengele'),
                ),
              ],
            ),
          ]),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ Eğri hız

class _SpeedLibrary extends StatelessWidget {
  const _SpeedLibrary({required this.controller, required this.playback});

  final WorkspaceController controller;
  final PlaybackController playback;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final target = c.selectedClip;
    final active = target?.speedCurve;
    return Panel(
      title: 'Hız şablonları',
      icon: Icons.speed,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _hintBar(
          target == null
              ? 'Önce zaman çizelgesinde bir video klibi seç.'
              : 'Eğri hız klibin süresini değiştirir; sonraki klipler kendiliğinden kayar. Sabit hız için Denetçi\'deki hız düğmeleri.',
          color: target == null ? AppColors.warn : AppColors.textSecondary,
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(8),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 150,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 16 / 12,
            ),
            itemCount: kSpeedCurves.length + 1,
            itemBuilder: (context, i) {
              final preset = i == 0 ? null : kSpeedCurves[i - 1];
              return _Tile(
                label: preset?.name ?? 'Normal',
                active: target != null && active == preset?.key,
                onTap: target == null
                    ? null
                    : () {
                        playback.pause();
                        c.applySpeedCurve(preset?.key);
                      },
                child: CustomPaint(painter: _CurvePainter(preset?.points ?? const [(0, 1), (1, 1)])),
              );
            },
          ),
        ),
      ]),
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.points);

  final List<(double, double)> points;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF1B1E24));
    double y(double s) => size.height * (1 - (s.clamp(0.1, 5.0) - 0.1) / 4.9) * 0.8 + size.height * 0.1;
    final grid = Paint()
      ..color = const Color(0x33FFFFFF)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, y(1)), Offset(size.width, y(1)), grid);
    final path = Path();
    for (var k = 0; k <= 60; k++) {
      final u = k / 60;
      final p = Offset(u * size.width, y(curveSpeedAt(points, u)));
      k == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.warn
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(covariant _CurvePainter old) => old.points != points;
}

// ------------------------------------------------------------------ Kroma (yeşil ekran)

class _ChromaPanel extends StatelessWidget {
  const _ChromaPanel({required this.controller, required this.playback});

  final WorkspaceController controller;
  final PlaybackController playback;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final clip = c.selectedClip;
    final ok = clip != null && clip.onVideoTrack;
    return Panel(
      title: 'Yeşil / mavi ekran',
      icon: Icons.layers_clear_outlined,
      child: ListView(padding: const EdgeInsets.only(bottom: 10), children: [
        _hintBar(
          !ok
              ? 'Önce zaman çizelgesinde yeşil ya da mavi perde önünde çekilmiş bir video klibi seç.'
              : 'İpucu: arka planı silinecek klibi V2 kanalına, yeni arka planı V1 kanalına koy.',
          color: ok ? AppColors.textSecondary : AppColors.warn,
        ),
        _ToolCard(
          icon: Icons.format_color_reset_outlined,
          title: 'Arka planı sil',
          text: 'Seçili renkteki perdeyi saydam yapar. Benzerlik hangi tonların silineceğini, yumuşaklık kenar geçişini ayarlar.',
          children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final m in const [(null, 'Kapalı'), ('green', 'Yeşil perde'), ('blue', 'Mavi perde')])
                ChoiceChip(
                  label: Text(m.$2, style: const TextStyle(fontSize: 11.5)),
                  selected: ok && clip?.chroma == m.$1,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  onSelected: !ok ? null : (_) => c.setChroma((t) => t.chroma = m.$1, record: true, save: true),
                ),
            ]),
            if (ok && clip?.chroma != null) ...[
              Row(children: [
                const SizedBox(
                  width: 80,
                  child: Text('Benzerlik', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ),
                Expanded(
                  child: Slider(
                    value: clip!.chromaSimilarity.clamp(-0.1, 0.5).toDouble(),
                    min: -0.1,
                    max: 0.5,
                    onChangeStart: (_) => c.beginClipEdit(),
                    onChanged: (v) => c.setChroma((t) => t.chromaSimilarity = v),
                    onChangeEnd: (_) => c.endClipEdit(),
                  ),
                ),
              ]),
              Row(children: [
                const SizedBox(
                  width: 80,
                  child: Text('Yumuşaklık', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ),
                Expanded(
                  child: Slider(
                    value: (14 - clip!.chromaSoftness).clamp(1.0, 12.0).toDouble(),
                    min: 1,
                    max: 12,
                    onChangeStart: (_) => c.beginClipEdit(),
                    onChanged: (v) => c.setChroma((t) => t.chromaSoftness = 14 - v),
                    onChangeEnd: (_) => c.endClipEdit(),
                  ),
                ),
              ]),
            ],
          ],
        ),
      ]),
    );
  }
}
