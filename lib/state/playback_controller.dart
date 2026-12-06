import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import '../models/media_asset.dart';
import '../models/render_plan.dart';
import '../models/timeline_clip.dart';
import 'workspace_controller.dart';

/// Kaynak: havuzda seçili dosyayı tek başına izler. Program: zaman çizelgesinin kurgusunu oynatır.
enum PreviewMode { source, program }

class _Slot {
  String? clipId;
  VideoPlayerController? ctrl;
}

class PlaybackController extends ChangeNotifier {
  PlaybackController(this.w) {
    w.addListener(_onWorkspace);
    w.playhead.addListener(_onPlayhead);
    _lastFocus = w.focus;
    _onWorkspace();
  }

  final WorkspaceController w;

  PreviewMode _mode = PreviewMode.program;
  bool _playing = false;
  double _rate = 1;
  bool _disposed = false;
  Timer? _timer;
  DateTime _last = DateTime.now();

  final Map<String, VideoPlayerController> _cache = <String, VideoPlayerController>{};
  final Map<String, Future<VideoPlayerController?>> _loading = <String, Future<VideoPlayerController?>>{};
  final List<String> _lru = <String>[];
  final Map<String, _Slot> _slots = <String, _Slot>{};
  List<PlanLayer> _plan = const [];
  int _planRevision = -1;
  bool _syncing = false;
  VideoPlayerController? _leadCtrl;
  int _waitedMs = 0;
  bool _syncAgain = false;

  /// Bu cihazda çalıştığı görülen görüntü yolu; sonraki açılışlarda önce o denenir.
  static VideoViewType _preferredView = VideoViewType.textureView;
  String? _lastError;
  String? sourceError;
  String? programError;

  String? _sourceAssetId;
  VideoPlayerController? _sourceCtrl;
  final ValueNotifier<int> sourcePosition = ValueNotifier<int>(0);
  String? _lastSelected;
  FocusArea? _lastFocus;

  PreviewMode get mode => _mode;
  bool get playing => _playing;

  /// Oynatma hızı: 1 normal, 2/4/8 hızlı ileri, eksi değerler geri.
  double get rate => _rate;
  /// Güncel çizim planı (zaman çizelgesi değişince yeniden kurulur).
  List<PlanLayer> get plan {
    final rev = w.timelineRevision;
    if (rev != _planRevision) {
      _plan = buildPlan(w.clips, w.assetById);
      _planRevision = rev;
    }
    return _plan;
  }

  /// Katmanın şu anki oynatıcısı (görüntü yoksa ya da yükleniyorsa null).
  VideoPlayerController? controllerFor(String layerKey) => _slots[layerKey]?.ctrl;

  VideoPlayerController? get programVideo => controllerFor('v0');
  VideoPlayerController? get sourceVideo => _sourceCtrl;
  MediaAsset? get sourceAsset => _sourceAssetId == null ? null : w.assetById(_sourceAssetId!);

  /// Programda oynatma kafasının altındaki görüntü klibi.
  TimelineClip? get programClip => w.clipAt(TimelineClip.videoTrack, w.playhead.value);

  int get sourceDurationMs {
    final c = _sourceCtrl;
    if (c != null && c.value.isInitialized) return c.value.duration.inMilliseconds;
    return sourceAsset?.durationMs ?? 0;
  }

  double get frameMs {
    final fps = (_mode == PreviewMode.source ? sourceAsset : _programAsset)?.frameRate ?? 30;
    return 1000 / (fps <= 0 ? 30 : fps);
  }

  MediaAsset? get _programAsset {
    final clip = programClip;
    return clip == null ? null : w.assetById(clip.assetId);
  }

  // ---------------- Mod ve seçim takibi ----------------

  void _onWorkspace() {
    final focus = w.focus;
    final selected = w.selectedId;
    if (focus == FocusArea.media && selected != null && (selected != _lastSelected || focus != _lastFocus)) {
      _lastSelected = selected;
      _lastFocus = focus;
      unawaited(_openSource(selected));
    } else if (focus == FocusArea.timeline && _lastFocus != FocusArea.timeline) {
      _lastFocus = focus;
      setMode(PreviewMode.program);
    } else {
      _lastFocus = focus;
      _lastSelected = selected;
    }
  }

  /// Durgunken oynatma kafası nereden değişirse değişsin (anahtar kare atlama, işaretçi vb.) görüntüyü eşitler.
  void _onPlayhead() {
    if (!_playing && _mode == PreviewMode.program) unawaited(_syncProgram());
  }

  void setMode(PreviewMode mode) {
    if (_mode == mode) return;
    pause();
    _mode = mode;
    _notify();
    if (mode == PreviewMode.program) unawaited(_syncProgram());
  }

  Future<void> _openSource(String assetId) async {
    pause();
    _mode = PreviewMode.source;
    final asset = w.assetById(assetId);
    if (_sourceAssetId == assetId && _sourceCtrl != null) {
      _notify();
      return;
    }
    _sourceCtrl?.removeListener(_onSourceTick);
    _sourceCtrl = null;
    _sourceAssetId = assetId;
    sourceError = null;
    sourcePosition.value = 0;
    _notify();
    if (asset == null || asset.offline || asset.kind == MediaKind.image) return;
    final ctrl = await _controllerFor('s', asset);
    if (_sourceAssetId != assetId) return;
    if (ctrl == null) {
      sourceError = _lastError ?? 'Bilinmeyen hata';
      _notify();
      return;
    }
    _sourceCtrl = ctrl;
    ctrl.addListener(_onSourceTick);
    await ctrl.seekTo(Duration.zero);
    _notify();
  }

  void _onSourceTick() {
    final c = _sourceCtrl;
    if (c == null) return;
    sourcePosition.value = c.value.position.inMilliseconds;
    if (_playing && _mode == PreviewMode.source && !c.value.isPlaying) {
      final end = c.value.duration.inMilliseconds;
      if (end > 0 && c.value.position.inMilliseconds >= end - 60) {
        _playing = false;
        _notify();
      }
    }
  }

  // ---------------- Oynatma ----------------

  void togglePlay() => _playing ? pause() : play();

  /// L: ileri (tekrar basınca 2x, 4x, 8x). J: geri (tekrar basınca hızlanır). K: durdur.
  void shuttle(int direction) {
    double next;
    if (direction > 0) {
      next = (_playing && _rate > 0) ? (_rate * 2).clamp(1, 8).toDouble() : 1;
    } else {
      next = (_playing && _rate < 0) ? (_rate * 2).clamp(-8, -1).toDouble() : -1;
    }
    if (_playing) pause();
    _start(next);
  }

  void play() {
    if (_playing) return;
    _start(1);
  }

  void _start(double rate) {
    _rate = rate;
    if (_mode == PreviewMode.source) {
      final c = _sourceCtrl;
      if (c == null || !c.value.isInitialized) return;
      final end = c.value.duration.inMilliseconds;
      if (rate > 0 && c.value.position.inMilliseconds >= end - 60) unawaited(c.seekTo(Duration.zero));
      if (rate < 0 && c.value.position.inMilliseconds <= 0) return;
      _playing = true;
      if (rate > 0) {
        unawaited(c.setPlaybackSpeed(rate));
        unawaited(c.play());
      } else {
        unawaited(c.pause());
        _last = DateTime.now();
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(milliseconds: 80), (_) => _reverseSourceTick());
      }
      _notify();
      return;
    }
    final end = w.timelineEndMs;
    if (end <= 0) return;
    if (rate > 0 && w.playhead.value >= end - 20) w.setPlayhead(0);
    if (rate < 0 && w.playhead.value <= 0) return;
    _playing = true;
    _waitedMs = 0;
    _last = DateTime.now();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 33), (_) => _tick());
    _notify();
    unawaited(_syncProgram());
  }

  void _reverseSourceTick() {
    final c = _sourceCtrl;
    if (c == null) return;
    final now = DateTime.now();
    final dt = now.difference(_last).inMilliseconds;
    _last = now;
    final next = sourcePosition.value + (dt * _rate).round();
    if (next <= 0) {
      seekSource(0);
      pause();
      return;
    }
    seekSource(next);
  }

  void pause() {
    final wasPlaying = _playing;
    _playing = false;
    if (_rate != 1) {
      for (final slot in _slots.values) {
        unawaited(slot.ctrl?.setPlaybackSpeed(1));
      }
      unawaited(_sourceCtrl?.setPlaybackSpeed(1));
    }
    _rate = 1;
    _timer?.cancel();
    _timer = null;
    for (final slot in _slots.values) {
      unawaited(slot.ctrl?.pause());
    }
    unawaited(_sourceCtrl?.pause());
    if (wasPlaying) {
      if (_mode == PreviewMode.program) {
        w.persistPlayhead();
        unawaited(_syncProgram());
      }
      _notify();
    }
  }

  /// Programda bir anı göster (oynatmayı durdurmaz).
  void seekProgram(int ms) {
    final end = w.timelineEndMs;
    w.setPlayhead(ms.clamp(0, end < 0 ? 0 : end).toInt());
    unawaited(_syncProgram());
  }

  void seekSource(int ms) {
    final c = _sourceCtrl;
    if (c == null || !c.value.isInitialized) return;
    final target = ms.clamp(0, c.value.duration.inMilliseconds).toInt();
    sourcePosition.value = target;
    unawaited(c.seekTo(Duration(milliseconds: target)));
  }

  void seek(int ms) => _mode == PreviewMode.source ? seekSource(ms) : seekProgram(ms);

  int get position => _mode == PreviewMode.source ? sourcePosition.value : w.playhead.value;

  int get duration => _mode == PreviewMode.source ? sourceDurationMs : w.timelineEndMs;

  void stepFrames(int frames) {
    pause();
    seek(position + (frames * frameMs).round());
  }

  void jumpBy(int ms) => seek(position + ms);

  void toStart() => seek(0);

  void toEnd() {
    pause();
    seek(duration);
  }

  void _tick() {
    final now = DateTime.now();
    final dt = now.difference(_last).inMilliseconds;
    _last = now;
    var ph = w.playhead.value;
    if (_rate < 0) {
      ph += (dt * _rate).round();
      if (ph <= 0) {
        w.setPlayhead(0);
        pause();
        return;
      }
      w.setPlayhead(ph);
      unawaited(_syncProgram());
      return;
    }
    // Saat, oynatma kafasındaki ilk görüntü klibinin oynatıcısını izler. O oynatıcı henüz açılıyor ya da
    // dolduruluyorsa saat BEKLER: ileri koşup videoyu sürekli öne sardırmak sonsuz yükleme döngüsü yaratır.
    PlanItem? lead;
    VideoPlayerController? c;
    var waiting = false;
    for (final layer in plan) {
      if (!layer.video || layer.dissolve) continue;
      final item = layer.at(ph);
      if (item == null) continue;
      final asset = w.assetById(item.clip.assetId);
      if (asset == null || asset.offline || asset.kind == MediaKind.image) continue;
      final ctrl = _slots[layer.key]?.ctrl;
      if (ctrl == null || !ctrl.value.isInitialized) {
        waiting = true;
      } else {
        lead = item;
        c = ctrl;
      }
      break;
    }
    _leadCtrl = c;
    if (lead != null && c != null) {
      final pos = c.value.position.inMilliseconds;
      if (c.value.isPlaying && !c.value.isBuffering) {
        _waitedMs = 0;
        ph = lead.timelineAt(pos);
        if (pos >= lead.clip.outMs - 15) ph = lead.endMs;
      } else if (pos >= lead.clip.outMs - 150 && c.value.position >= c.value.duration - const Duration(milliseconds: 150)) {
        // Dosyanın sonuna gelen oynatıcı durur: klibin sonuna geç.
        ph = lead.endMs;
      } else {
        waiting = true;
      }
    }
    if (waiting) {
      // Oynatıcı 4 saniyeden uzun yanıt vermezse (bozuk dosya vb.) saat yine ilerler, takılı kalınmaz.
      _waitedMs += dt;
      if (_waitedMs > 4000) ph += (dt * _rate).round();
    } else if (lead == null) {
      _waitedMs = 0;
      ph += (dt * _rate).round();
    }
    final end = w.timelineEndMs;
    if (ph >= end) {
      w.setPlayhead(end);
      pause();
      return;
    }
    w.setPlayhead(ph);
    unawaited(_syncProgram());
  }

  Future<void> _syncProgram() async {
    if (_syncing) {
      _syncAgain = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _syncAgain = false;
        if (_mode != PreviewMode.program) break;
        final layers = plan;
        final live = <String>{};
        for (final layer in layers) {
          live.add(layer.key);
          await _syncLayer(layer);
        }
        for (final key in _slots.keys.toList()) {
          if (!live.contains(key)) {
            await _slots.remove(key)?.ctrl?.pause();
            _notify();
          }
        }
      } while (_syncAgain && !_disposed);
    } catch (_) {
      // Oynatıcı hatası oynatmayı durdurmamalı; bir sonraki karede tekrar denenir.
    } finally {
      _syncing = false;
    }
  }

  Future<void> _syncLayer(PlanLayer layer) async {
    final ph = w.playhead.value;
    final item = layer.at(ph);
    final slot = _slots.putIfAbsent(layer.key, _Slot.new);
    final clip = item?.clip;
    final asset = clip == null ? null : w.assetById(clip.assetId);
    if (item == null || clip == null || asset == null || asset.offline || asset.kind == MediaKind.image) {
      final changed = slot.clipId != clip?.id || slot.ctrl != null;
      final old = slot.ctrl;
      slot.clipId = clip?.id;
      slot.ctrl = null;
      if (old != null) await old.pause();
      if (changed) _notify();
      return;
    }
    final ctrl = await _controllerFor('p${layer.key}', asset);
    if (_disposed) return;
    if (ctrl == null) {
      if (layer.key == 'v0' && programError == null) {
        programError = _lastError ?? 'Bilinmeyen hata';
        _notify();
      }
      return;
    }
    if (layer.key == 'v0' && programError != null) {
      programError = null;
      _notify();
    }
    final target = item.sourceAt(w.playhead.value);
    final speed = ((_rate > 0 ? _rate : 1) * item.speedAt(w.playhead.value)).clamp(0.1, 16.0).toDouble();
    final local = w.playhead.value - clip.startMs;
    final fade = clip.fadeGainAt(local) * clip.duckGainAt(local);
    final volume = (!item.withAudio || clip.muted) ? 0.0 : (clip.volume * fade).clamp(0.0, 1.0).toDouble();
    if ((ctrl.value.volume - volume).abs() > 0.01) await ctrl.setVolume(volume);
    final slotKey = '${clip.id}@${item.startMs}';
    if (slot.clipId != slotKey || !identical(slot.ctrl, ctrl)) {
      final old = slot.ctrl;
      if (old != null && !identical(old, ctrl)) await old.pause();
      slot.clipId = slotKey;
      slot.ctrl = ctrl;
      await ctrl.seekTo(Duration(milliseconds: target));
      if (_playing && _rate > 0) {
        await ctrl.setPlaybackSpeed(speed);
        await ctrl.play();
      } else {
        await ctrl.pause();
      }
      _notify();
      return;
    }
    final pos = ctrl.value.position.inMilliseconds;
    if (_playing && _rate > 0) {
      if ((ctrl.value.playbackSpeed - speed).abs() > 0.04) await ctrl.setPlaybackSpeed(speed);
      if (!ctrl.value.isPlaying) await ctrl.play();
      // Saati yöneten oynatıcı asla zorla sarılmaz (zaman ondan okunur); diğer katmanlar 0,6 sn'den fazla kayarsa hizalanır.
      if (!identical(ctrl, _leadCtrl) && (pos - target).abs() > 600 * speed && !ctrl.value.isBuffering) {
        await ctrl.seekTo(Duration(milliseconds: target));
      }
    } else {
      if (ctrl.value.isPlaying) await ctrl.pause();
      if ((pos - target).abs() > 30) await ctrl.seekTo(Duration(milliseconds: target));
    }
  }

  // ---------------- Oynatıcı önbelleği ----------------

  Future<VideoPlayerController?> _controllerFor(String role, MediaAsset asset) {
    final key = '$role|${asset.id}|${asset.uri}';
    final cached = _cache[key];
    if (cached != null) {
      _lru
        ..remove(key)
        ..add(key);
      return Future.value(cached);
    }
    return _loading.putIfAbsent(key, () async {
      final order = <VideoViewType>[
        _preferredView,
        if (_preferredView == VideoViewType.textureView) VideoViewType.platformView else VideoViewType.textureView,
      ];
      VideoPlayerController? ctrl;
      for (final view in order) {
        final attempt = VideoPlayerController.contentUri(Uri.parse(asset.uri), viewType: view);
        try {
          await attempt.initialize().timeout(const Duration(seconds: 12));
          await attempt.setLooping(false);
          _preferredView = view;
          ctrl = attempt;
          break;
        } on TimeoutException {
          _lastError = 'Oynatıcı 12 saniyede yanıt vermedi (${view.name})';
        } catch (e) {
          _lastError = '${view.name}: $e';
        }
        unawaited(attempt.dispose());
      }
      _loading.remove(key);
      if (ctrl == null) return null;
      if (_disposed) {
        await ctrl.dispose();
        return null;
      }
      _cache[key] = ctrl;
      _lru.add(key);
      _evict();
      return ctrl;
    });
  }

  void _evict() {
    while (_lru.length > 8) {
      String? victim;
      for (final key in _lru) {
        final c = _cache[key];
        final inUse = identical(c, _sourceCtrl) || _slots.values.any((s) => identical(s.ctrl, c));
        if (!inUse) {
          victim = key;
          break;
        }
      }
      if (victim == null) return;
      _lru.remove(victim);
      final c = _cache.remove(victim);
      unawaited(c?.dispose());
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    w.removeListener(_onWorkspace);
    w.playhead.removeListener(_onPlayhead);
    _sourceCtrl?.removeListener(_onSourceTick);
    for (final c in _cache.values) {
      unawaited(c.dispose());
    }
    _cache.clear();
    sourcePosition.dispose();
    super.dispose();
  }
}
