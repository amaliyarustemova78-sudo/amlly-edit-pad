import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../core/native_media.dart';
import '../models/media_asset.dart';
import '../models/project_doc.dart';
import '../models/render_plan.dart';
import '../models/timeline_clip.dart';
import '../models/title_clip.dart';
import '../services/project_store.dart';

enum SaveState { saved, pending, saving, failed }

/// Klavye kısayollarının (ör. Delete) hangi bölgeye uygulanacağını belirler.
enum FocusArea { media, timeline }

class ImportReport {
  const ImportReport({this.added = 0, this.duplicates = 0, this.failed = 0});

  final int added;
  final int duplicates;
  final int failed;
}

class RemovedMedia {
  RemovedMedia(this.asset, this.index, this.clips);

  final MediaAsset asset;
  final int index;
  final List<TimelineClip> clips;
}

/// Çalışma alanının tek durum kaynağı: medya havuzu, seçim, düzen ve otomatik kayıt.
class WorkspaceController extends ChangeNotifier {
  WorkspaceController._(this._store, this._doc) : playhead = ValueNotifier<int>(_doc.playheadMs) {
    _doc.clips.removeWhere((c) => !_doc.media.any((m) => m.id == c.assetId) || c.durationMs <= 0);
  }

  /// Oynatma kafası ayrı bildirilir; böylece oynatırken bütün ekran yeniden çizilmez.
  final ValueNotifier<int> playhead;

  static Future<WorkspaceController> open(ProjectStore store, String projectId) async {
    await store.ensureDirs();
    final doc = await store.load(projectId);
    if (doc == null) throw StateError('Proje dosyası okunamadı');
    final controller = WorkspaceController._(store, doc);
    unawaited(controller._verifyMedia());
    return controller;
  }

  void renameProject(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == _doc.name) return;
    _doc.name = trimmed;
    _changed();
  }

  // ---------------- Ses dalgası ----------------

  final Map<String, Uint8List?> _waves = <String, Uint8List?>{};
  final List<String> _waveQueue = <String>[];
  bool _waveBusy = false;

  /// Saniyede 50 tepe değeri (0–255). Henüz hazır değilse null döner ve arka planda hazırlanır.
  static const int wavePerSecond = 50;

  Uint8List? waveFor(String assetId) {
    if (_waves.containsKey(assetId)) return _waves[assetId];
    if (!_waveQueue.contains(assetId)) {
      _waveQueue.add(assetId);
      unawaited(_pumpWaves());
    }
    return null;
  }

  Future<Uint8List?> _loadWave(String id) async {
    final asset = _find(id);
    if (asset == null || asset.offline || !(asset.hasAudio || asset.kind == MediaKind.audio)) return null;
    final file = File(_store.wavePathFor(id));
    try {
      if (await file.exists()) return await file.readAsBytes();
      final data = await NativeMedia.waveform(asset.uri, perSecond: wavePerSecond);
      if (data != null && data.isNotEmpty) await file.writeAsBytes(data, flush: true);
      return data;
    } catch (_) {
      return null;
    }
  }

  /// Ses araçları için dalgayı bekleyerek getirir.
  Future<Uint8List?> waveNow(String assetId) async {
    if (_waves.containsKey(assetId)) return _waves[assetId];
    final data = await _loadWave(assetId);
    _waves[assetId] = data;
    return data;
  }

  Future<void> _pumpWaves() async {
    if (_waveBusy) return;
    _waveBusy = true;
    // Çizim sırasında çağrılabilir; bildirim bir sonraki tura bırakılır.
    await Future<void>.delayed(Duration.zero);
    try {
      while (_waveQueue.isNotEmpty && !_disposed) {
        final id = _waveQueue.removeAt(0);
        if (_waves.containsKey(id)) continue;
        _waves[id] = await _loadWave(id);
        _notify();
      }
    } finally {
      _waveBusy = false;
    }
  }

  final ProjectStore _store;
  final ProjectDoc _doc;
  final math.Random _random = math.Random();

  String? _selectedId;
  String? _selectedClipId;
  String? _selectedTitleId;
  int _titleStart = 0;
  int _titleEnd = 0;
  final Set<String> _clipSel = <String>{};
  final List<TimelineClip> _clipboard = <TimelineClip>[];
  final Map<String, (int?, int?)> _sourceMarks = <String, (int?, int?)>{};
  int? _programIn;
  int? _programOut;
  int _trimStart = 0;
  int _trimIn = 0;
  int _trimOut = 0;
  double _trimSpeed = 1;
  FocusArea _focus = FocusArea.media;
  final List<String> _undo = <String>[];
  final List<String> _redo = <String>[];
  int _dragMin = 0;
  int? _dragMax;
  bool _importing = false;
  int _importTotal = 0;
  int _importDone = 0;
  SaveState _saveState = SaveState.saved;
  Timer? _saveTimer;
  bool _saveRunning = false;
  bool _saveAgain = false;
  bool _disposed = false;
  int _layoutEpoch = 0;

  ProjectDoc get project => _doc;
  List<MediaAsset> get media => List.unmodifiable(_doc.media);
  String? get selectedId => _selectedId;
  MediaAsset? get selected {
    final id = _selectedId;
    return id == null ? null : _find(id);
  }

  FocusArea get focus => _focus;
  List<TimelineClip> get clips => List.unmodifiable(_doc.clips);
  String? get selectedClipId => _selectedClipId;
  TimelineClip? get selectedClip {
    final id = _selectedClipId;
    return id == null ? null : clipById(id);
  }

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  double get pxPerSecond => _doc.pxPerSecond;

  int get timelineEndMs {
    var end = 0;
    for (final c in _doc.clips) {
      if (c.endMs > end) end = c.endMs;
    }
    for (final t in _doc.titles) {
      if (t.endMs > end) end = t.endMs;
    }
    return end;
  }

  /// Denetçide gösterilecek medya: zaman çizelgesi odaklıysa seçili klibin medyası.
  MediaAsset? get inspected {
    if (_focus == FocusArea.timeline) {
      final clip = selectedClip;
      if (clip != null) return assetById(clip.assetId);
    }
    return selected;
  }

  bool get importing => _importing;
  double? get importProgress => _importTotal == 0 ? null : _importDone / _importTotal;
  SaveState get saveState => _saveState;
  int get layoutEpoch => _layoutEpoch;
  int get offlineCount => _doc.media.where((m) => m.offline).length;

  String thumbPathFor(MediaAsset asset) => _store.thumbPathFor(asset.id);

  // ---------------- Düzen ----------------

  double layoutValue(String key, double fallback) => _doc.layout[key] ?? fallback;

  void setLayoutValue(String key, double value) {
    _doc.layout[key] = value;
    _scheduleSave();
  }

  void resetLayout() {
    _doc.layout.clear();
    _layoutEpoch++;
    _changed();
  }

  void setAspect(String aspect) {
    if (_doc.aspect == aspect) return;
    _doc.aspect = aspect;
    _changed();
  }

  void toggleSafeArea() {
    _doc.showSafeArea = !_doc.showSafeArea;
    _changed();
  }

  // ---------------- Seçim ----------------

  void select(String? id) {
    if (_selectedId == id && _focus == FocusArea.media) return;
    _selectedId = id;
    _focus = FocusArea.media;
    _notify();
  }

  Set<String> get selectedClipIds => Set.unmodifiable(_clipSel);
  bool isClipSelected(String id) => _clipSel.contains(id);

  /// [additive]: Ctrl/Shift ile çoklu seçim (seçiliyse çıkarır).
  void selectClip(String? id, {bool additive = false}) {
    _selectedTitleId = null;
    if (id == null) {
      _clipSel.clear();
      _selectedClipId = null;
    } else if (additive) {
      if (!_clipSel.remove(id)) _clipSel.add(id);
      _selectedClipId = _clipSel.contains(id) ? id : (_clipSel.isEmpty ? null : _clipSel.last);
    } else {
      _clipSel
        ..clear()
        ..add(id);
      _selectedClipId = id;
    }
    _focus = FocusArea.timeline;
    _notify();
  }

  void _selectOnly(String id) {
    _selectedTitleId = null;
    _clipSel
      ..clear()
      ..add(id);
    _selectedClipId = id;
    _focus = FocusArea.timeline;
  }

  void selectAllClips() {
    _selectedTitleId = null;
    _clipSel
      ..clear()
      ..addAll(_doc.clips.map((c) => c.id));
    _selectedClipId = _doc.clips.isEmpty ? null : _doc.clips.last.id;
    _focus = FocusArea.timeline;
    _notify();
  }

  void clearSelection() {
    _selectedId = null;
    _selectedClipId = null;
    _selectedTitleId = null;
    _clipSel.clear();
    _notify();
  }

  // ---------------- Zaman çizelgesi ----------------

  MediaAsset? assetById(String id) => _find(id);

  TimelineClip? clipById(String id) {
    for (final c in _doc.clips) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Belirtilen kanalda [ms] anını kapsayan klip (üst üste binerse sonuncusu).
  TimelineClip? clipAt(int track, int ms) {
    TimelineClip? found;
    for (final c in _doc.clips) {
      if (c.track == track && c.contains(ms)) found = c;
    }
    return found;
  }

  int trackEnd(int track) {
    var end = 0;
    for (final c in _doc.clips) {
      if (c.track == track && c.endMs > end) end = c.endMs;
    }
    return end;
  }

  /// [atMs] verilirse o noktaya (çakışma varsa ilk boş yere) bırakır; verilmezse kanalın sonuna ekler.
  bool addToTimeline(String assetId, {int? atMs, int? track}) {
    final asset = _find(assetId);
    if (asset == null) return false;
    final defaultTrack = asset.kind == MediaKind.audio ? TimelineClip.audioTrack : TimelineClip.videoTrack;
    var lane = track ?? defaultTrack;
    // Ses dosyası görüntü kanalına bırakılırsa A1'e gider; fotoğraf ses kanalına bırakılırsa V1'e.
    if (asset.kind == MediaKind.audio && TimelineClip.isVideo(lane)) lane = TimelineClip.audioTrack;
    if (asset.kind == MediaKind.image && !TimelineClip.isVideo(lane)) lane = TimelineClip.videoTrack;
    track = lane;
    final range = _sourceRange(asset);
    if (range == null) return false;
    final length = range.$2 - range.$1;
    _record();
    final clip = TimelineClip(
      id: 'k${_newId()}',
      assetId: asset.id,
      track: track,
      startMs: atMs == null ? trackEnd(track) : _freeSlot(track, math.max(0, atMs), length),
      inMs: range.$1,
      outMs: range.$2,
    );
    _doc.clips.add(clip);
    _selectOnly(clip.id);
    _changed();
    return true;
  }

  int _freeSlot(int track, int from, int length) {
    final lane = _doc.clips.where((c) => c.track == track).toList()..sort((a, b) => a.startMs.compareTo(b.startMs));
    var start = from;
    for (final c in lane) {
      if (c.endMs > start && c.startMs < start + length) start = c.endMs;
    }
    return start;
  }

  void deleteClip(String id) {
    final index = _doc.clips.indexWhere((c) => c.id == id);
    if (index < 0) return;
    _record();
    _doc.clips.removeAt(index);
    _clipSel.remove(id);
    if (_selectedClipId == id) _selectedClipId = null;
    _changed();
  }

  /// Oynatma kafasındaki klibi ikiye böler (önce seçili klip denenir).
  bool splitAtPlayhead() {
    final ms = playhead.value;
    TimelineClip? target;
    final sel = selectedClip;
    if (sel != null && ms > sel.startMs && ms < sel.endMs) {
      target = sel;
    } else {
      target = clipAt(TimelineClip.videoTrack, ms) ?? clipAt(TimelineClip.audioTrack, ms);
    }
    if (target == null || ms - target.startMs < 40 || target.endMs - ms < 40) return false;
    _record();
    final cut = target.sourceAt(ms);
    final curved = _curveSpeeds(target, ms, cut);
    final second = target.copyWith(id: 'k${_newId()}', startMs: ms, inMs: cut)..inAnim = null;
    if (curved != null) {
      target
        ..speedCurve = null
        ..speed = curved.$1;
      second
        ..speedCurve = null
        ..speed = curved.$2;
    }
    _shiftKeyframes(second, ms - target.startMs);
    target
      ..outMs = cut
      ..outAnim = null;
    _doc.clips.insert(_doc.clips.indexOf(target) + 1, second);
    _selectOnly(second.id);
    _changed();
    return true;
  }

  void beginMove(String id) {
    final clip = clipById(id);
    if (clip == null) return;
    _record();
    _dragMin = 0;
    _dragMax = null;
    for (final other in _doc.clips) {
      if (identical(other, clip) || other.track != clip.track) continue;
      if (other.startMs < clip.startMs) {
        if (other.endMs > _dragMin) _dragMin = other.endMs;
      } else {
        final limit = other.startMs - clip.durationMs;
        if (_dragMax == null || limit < _dragMax!) _dragMax = limit;
      }
    }
    if (_dragMax != null && _dragMax! < _dragMin) _dragMax = _dragMin;
  }

  void updateMove(String id, int newStart) {
    final clip = clipById(id);
    if (clip == null) return;
    var snapped = _snapEdge(newStart, clip);
    if (snapped == newStart) snapped = _snapEdge(newStart + clip.durationMs, clip) - clip.durationMs;
    var start = math.max(_dragMin, snapped);
    final max = _dragMax;
    if (max != null) start = math.min(max, start);
    if (start == clip.startMs) return;
    clip.startMs = start;
    _notify();
  }

  /// Sürükleme bitişi. [track] verilirse klip o kanala (aynı türse) taşınır; doluysa ilk boş yere.
  void endMove([String? id, int? track]) {
    final clip = id == null ? null : clipById(id);
    if (clip != null && track != null && track != clip.track && TimelineClip.isVideo(track) == clip.onVideoTrack) {
      clip.startMs = _freeSlot(track, clip.startMs, clip.durationMs);
      clip.track = track;
    }
    _changed();
  }

  // ---------------- Kanallar ----------------

  int get videoTrackCount => math.max(_doc.videoTracks, _usedCount(true));
  int get audioTrackCount => math.max(_doc.audioTracks, _usedCount(false));

  int _usedCount(bool video) {
    var n = 1;
    for (final c in _doc.clips) {
      if (c.onVideoTrack == video) n = math.max(n, c.track ~/ 2 + 1);
    }
    return n;
  }

  /// Zaman çizelgesindeki kanal sırası (üstten alta): V3, V2, V1, A1, A2, A3.
  List<int> get trackOrder => [
        for (var i = videoTrackCount - 1; i >= 0; i--) i * 2,
        for (var i = 0; i < audioTrackCount; i++) i * 2 + 1,
      ];

  bool addTrack({required bool video}) {
    if (video) {
      if (videoTrackCount >= TimelineClip.maxTracksPerKind) return false;
      _doc.videoTracks = videoTrackCount + 1;
    } else {
      if (audioTrackCount >= TimelineClip.maxTracksPerKind) return false;
      _doc.audioTracks = audioTrackCount + 1;
    }
    _changed();
    return true;
  }

  /// En üstteki boş kanalı kaldırır.
  bool removeTrack({required bool video}) {
    if (video) {
      if (videoTrackCount <= 1 || _usedCount(true) >= videoTrackCount) return false;
      _doc.videoTracks = videoTrackCount - 1;
    } else {
      if (audioTrackCount <= 1 || _usedCount(false) >= audioTrackCount) return false;
      _doc.audioTracks = audioTrackCount - 1;
    }
    _changed();
    return true;
  }

  /// Seçili klip(ler)i başka kanala taşır (V1 ↔ V2 vb.).
  int moveSelectionToTrack(int track) {
    final targets = _editTargets.where((c) => c.onVideoTrack == TimelineClip.isVideo(track) && c.track != track).toList();
    if (targets.isEmpty) return 0;
    _record();
    for (final c in targets) {
      c.startMs = _freeSlot(track, c.startMs, c.durationMs);
      c.track = track;
    }
    if (TimelineClip.isVideo(track)) {
      _doc.videoTracks = math.max(_doc.videoTracks, track ~/ 2 + 1);
    } else {
      _doc.audioTracks = math.max(_doc.audioTracks, track ~/ 2 + 1);
    }
    _changed();
    return targets.length;
  }

  /// Eğri hızlı klip bölünürken iki yarı, süreleri korunacak şekilde sabit ortalama hıza çevrilir.
  (double, double)? _curveSpeeds(TimelineClip c, int ms, int cut) {
    if (c.speedCurve == null) return null;
    final d1 = math.max(1, ms - c.startMs);
    final d2 = math.max(1, c.endMs - ms);
    return ((cut - c.inMs) / d1, (c.outMs - cut) / d2);
  }

  /// Bölmede ikinci yarının anahtar karelerini yeni başlangıca göre kaydırır.
  TimelineClip _shiftKeyframes(TimelineClip c, int byMs) {
    if (c.keyframes.isEmpty) return c;
    final value = c.transformAt(byMs);
    for (final k in c.keyframes) {
      k.t -= byMs;
    }
    c.keyframes.removeWhere((k) => k.t < 0);
    if (c.keyframes.isEmpty || c.keyframes.first.t > 0) {
      c.keyframes.insert(0, Keyframe(t: 0, scale: value.scale, x: value.x, y: value.y, opacity: value.opacity));
    }
    return c;
  }

  // ---------------- Dönüştür (resim içinde resim) ----------------

  /// Oynatma kafasının seçili klip içindeki yeri (klip dışındaysa null).
  int? get playheadInSelectedClip {
    final c = selectedClip;
    if (c == null) return null;
    final local = playhead.value - c.startMs;
    return (local >= 0 && local <= c.durationMs) ? local : null;
  }

  /// Oynatma kafasında anahtar kare varsa kaldırır, yoksa o anki değerle ekler.
  bool toggleKeyframe() {
    final c = selectedClip;
    final local = playheadInSelectedClip;
    if (c == null || local == null || !c.onVideoTrack) return false;
    _record();
    final i = c.keyframes.indexWhere((k) => (k.t - local).abs() <= 40);
    if (i >= 0) {
      final removed = c.keyframes.removeAt(i);
      if (c.keyframes.isEmpty) {
        c
          ..tScale = removed.scale
          ..tX = removed.x
          ..tY = removed.y
          ..opacity = removed.opacity;
      }
    } else {
      final v = c.transformAt(local);
      c.keyframes
        ..add(Keyframe(t: local, scale: v.scale, x: v.x, y: v.y, opacity: v.opacity))
        ..sort((a, b) => a.t.compareTo(b.t));
    }
    _changed();
    return true;
  }

  /// Dönüştürme değerini değiştirir. Anahtar kare varsa oynatma kafasındaki kareyi (yoksa yeni kare) düzenler.
  void editTransform({double? scale, double? x, double? y, double? opacity}) {
    final c = selectedClip;
    if (c == null || !c.onVideoTrack) return;
    if (c.keyframes.isEmpty) {
      if (scale != null) c.tScale = scale;
      if (x != null) c.tX = x;
      if (y != null) c.tY = y;
      if (opacity != null) c.opacity = opacity;
    } else {
      final local = playheadInSelectedClip;
      if (local == null) return;
      var k = c.keyframes.where((k) => (k.t - local).abs() <= 40).firstOrNull;
      if (k == null) {
        final v = c.transformAt(local);
        k = Keyframe(t: local, scale: v.scale, x: v.x, y: v.y, opacity: v.opacity);
        c.keyframes
          ..add(k)
          ..sort((a, b) => a.t.compareTo(b.t));
      }
      if (scale != null) k.scale = scale;
      if (x != null) k.x = x;
      if (y != null) k.y = y;
      if (opacity != null) k.opacity = opacity;
    }
    _notify();
  }

  void clearKeyframes() {
    final c = selectedClip;
    if (c == null || c.keyframes.isEmpty) return;
    _record();
    final local = playheadInSelectedClip ?? 0;
    final v = c.transformAt(local);
    c.keyframes.clear();
    c
      ..tScale = v.scale
      ..tX = v.x
      ..tY = v.y
      ..opacity = v.opacity;
    _changed();
  }

  /// Seçili klipteki bir önceki / sonraki anahtar kare (çizelge ms).
  int? neighbourKeyframe({required bool forward}) {
    final c = selectedClip;
    if (c == null || c.keyframes.isEmpty) return null;
    return _neighbour([for (final k in c.keyframes) c.startMs + k.t], forward);
  }

  void setFades({int? fadeIn, int? fadeOut}) {
    for (final c in _editTargets) {
      if (fadeIn != null) c.fadeInMs = fadeIn.clamp(0, c.durationMs).toInt();
      if (fadeOut != null) c.fadeOutMs = fadeOut.clamp(0, c.durationMs).toInt();
    }
    _notify();
  }

  void setTransform(void Function(TimelineClip c) change, {bool record = false, bool save = false}) {
    final targets = _editTargets.where((c) => c.onVideoTrack).toList();
    if (targets.isEmpty) return;
    if (record) _record();
    for (final c in targets) {
      change(c);
    }
    save ? _changed() : _notify();
  }

  void setPlayhead(int ms) {
    final value = math.max(0, ms);
    _doc.playheadMs = value;
    playhead.value = value;
  }

  void persistPlayhead() => _scheduleSave();

  void zoom(double factor) {
    final next = (_doc.pxPerSecond * factor).clamp(4.0, 400.0).toDouble();
    if (next == _doc.pxPerSecond) return;
    _doc.pxPerSecond = next;
    _changed();
  }

  // ---------------- Giriş / çıkış noktaları ----------------

  (int?, int?) sourceMarks(String assetId) => _sourceMarks[assetId] ?? (null, null);
  int? get programIn => _programIn;
  int? get programOut => _programOut;

  void setSourceIn(String assetId, int ms) {
    final m = sourceMarks(assetId);
    _sourceMarks[assetId] = (ms, (m.$2 != null && m.$2! <= ms) ? null : m.$2);
    _notify();
  }

  void setSourceOut(String assetId, int ms) {
    final m = sourceMarks(assetId);
    _sourceMarks[assetId] = ((m.$1 != null && m.$1! >= ms) ? null : m.$1, ms);
    _notify();
  }

  void clearSourceMarks(String assetId) {
    _sourceMarks.remove(assetId);
    _notify();
  }

  void setProgramIn(int ms) {
    _programIn = ms;
    if (_programOut != null && _programOut! <= ms) _programOut = null;
    _notify();
  }

  void setProgramOut(int ms) {
    _programOut = ms;
    if (_programIn != null && _programIn! >= ms) _programIn = null;
    _notify();
  }

  void clearProgramMarks() {
    _programIn = null;
    _programOut = null;
    _notify();
  }

  /// X: oynatma kafasının altındaki klibi giriş/çıkış olarak işaretler.
  bool markClipAtPlayhead() {
    final clip = selectedClip ?? clipAt(TimelineClip.videoTrack, playhead.value) ?? clipAt(TimelineClip.audioTrack, playhead.value);
    if (clip == null) return false;
    _programIn = clip.startMs;
    _programOut = clip.endMs;
    _notify();
    return true;
  }

  /// Kaynak giriş/çıkışına göre eklenecek aralık; işaret yoksa dosyanın tamamı.
  (int, int)? _sourceRange(MediaAsset asset) {
    if (asset.kind == MediaKind.image) {
      return (0, 5000);
    }
    final total = asset.durationMs ?? 0;
    if (total <= 0) return null;
    final m = sourceMarks(asset.id);
    final a = (m.$1 ?? 0).clamp(0, total).toInt();
    final b = (m.$2 ?? total).clamp(0, total).toInt();
    if (b - a < 40) return null;
    return (a, b);
  }

  // ---------------- Ekle / üzerine yaz ----------------

  /// Virgül (,): oynatma kafasına ekler, sağdaki klipleri iter.
  /// Nokta (.): oynatma kafasına yazar, altındakileri ezer.
  bool placeAtPlayhead(String assetId, {required bool overwrite}) {
    final asset = _find(assetId);
    if (asset == null) return false;
    final range = _sourceRange(asset);
    if (range == null) return false;
    final track = asset.kind == MediaKind.audio ? TimelineClip.audioTrack : TimelineClip.videoTrack;
    final at = playhead.value;
    final length = range.$2 - range.$1;
    _record();
    if (overwrite) {
      _cutRange(track, at, at + length, ripple: false);
    } else {
      _splitTrackAt(track, at);
      for (final c in _doc.clips) {
        if (c.track == track && c.startMs >= at) c.startMs += length;
      }
    }
    final clip = TimelineClip(
      id: 'k${_newId()}',
      assetId: asset.id,
      track: track,
      startMs: at,
      inMs: range.$1,
      outMs: range.$2,
    );
    _doc.clips.add(clip);
    _selectOnly(clip.id);
    _changed();
    return true;
  }

  // ---------------- Silme ----------------

  /// Seçili klipleri siler. [ripple] ise kalan boşluk kapanır (Shift+Delete).
  int deleteSelectedClips({bool ripple = false}) {
    final ids = _clipSel.isNotEmpty ? Set<String>.of(_clipSel) : <String>{if (_selectedClipId != null) _selectedClipId!};
    final removed = _doc.clips.where((c) => ids.contains(c.id)).toList();
    if (removed.isEmpty) return 0;
    _record();
    _doc.clips.removeWhere((c) => ids.contains(c.id));
    if (ripple) {
      removed.sort((a, b) => b.startMs.compareTo(a.startMs));
      for (final r in removed) {
        for (final c in _doc.clips) {
          if (c.track == r.track && c.startMs >= r.startMs) c.startMs -= r.durationMs;
        }
      }
    }
    _clipSel.clear();
    _selectedClipId = null;
    _changed();
    return removed.length;
  }

  /// ; (kaldır) ve ' (çıkar): program giriş/çıkış aralığını tüm kanallardan siler.
  bool removeMarkedRange({required bool ripple}) {
    final a = _programIn;
    final b = _programOut;
    if (a == null || b == null || b <= a) return false;
    _record();
    for (final track in _doc.clips.map((c) => c.track).toSet().toList()) {
      _cutRange(track, a, b, ripple: ripple);
    }
    _programIn = null;
    _programOut = null;
    setPlayhead(a);
    _changed();
    return true;
  }

  void _splitTrackAt(int track, int ms) {
    final target = clipAt(track, ms);
    if (target == null || ms <= target.startMs || ms >= target.endMs) return;
    final cut = target.sourceAt(ms);
    final curved = _curveSpeeds(target, ms, cut);
    final second =
        _shiftKeyframes(target.copyWith(id: 'k${_newId()}', startMs: ms, inMs: cut)..inAnim = null, ms - target.startMs);
    if (curved != null) {
      target
        ..speedCurve = null
        ..speed = curved.$1;
      second
        ..speedCurve = null
        ..speed = curved.$2;
    }
    _doc.clips.insert(_doc.clips.indexOf(target) + 1, second);
    target
      ..outMs = cut
      ..outAnim = null;
  }

  void _cutRange(int track, int from, int to, {required bool ripple}) {
    _splitTrackAt(track, from);
    _splitTrackAt(track, to);
    _doc.clips.removeWhere((c) => c.track == track && c.startMs >= from && c.endMs <= to);
    if (ripple) {
      for (final c in _doc.clips) {
        if (c.track == track && c.startMs >= to) c.startMs -= to - from;
      }
    }
  }

  /// Ctrl+Shift+K: oynatma kafasından bütün kanalları böler.
  bool splitAllAtPlayhead() {
    final ms = playhead.value;
    final hits = _doc.clips.where((c) => ms - c.startMs >= 40 && c.endMs - ms >= 40).toList();
    if (hits.isEmpty) return false;
    _record();
    for (final track in _doc.clips.map((c) => c.track).toSet()) {
      _splitTrackAt(track, ms);
    }
    _changed();
    return true;
  }

  /// Q: klibin başını oynatma kafasına kadar kırpar; W: sonunu. İkisi de boşluğu kapatır.
  bool rippleTrimToPlayhead({required bool head}) {
    final ms = playhead.value;
    final sel = selectedClip;
    final clip = (sel != null && sel.contains(ms)) ? sel : (clipAt(TimelineClip.videoTrack, ms) ?? clipAt(TimelineClip.audioTrack, ms));
    if (clip == null || ms <= clip.startMs || ms >= clip.endMs) return false;
    _record();
    final oldEnd = clip.endMs;
    final int delta;
    if (head) {
      delta = ms - clip.startMs;
      clip.inMs = clip.sourceAt(ms);
    } else {
      delta = clip.endMs - ms;
      clip.outMs = clip.sourceAt(ms);
    }
    for (final c in _doc.clips) {
      if (!identical(c, clip) && c.track == clip.track && c.startMs >= oldEnd) c.startMs -= delta;
    }
    if (head) setPlayhead(clip.startMs);
    _selectOnly(clip.id);
    _changed();
    return true;
  }

  // ---------------- Ses ve hız ----------------

  /// Denetçideki ayarların uygulanacağı klipler: seçim, yoksa birincil seçili klip.
  List<TimelineClip> get _editTargets {
    final ids = _clipSel.isNotEmpty ? _clipSel : <String>{if (_selectedClipId != null) _selectedClipId!};
    return _doc.clips.where((c) => ids.contains(c.id)).toList();
  }

  /// Kaydırıcı sürüklenmeye başlarken bir kez çağrılır (geri al için tek adım).
  void beginClipEdit() => _record();

  void setClipVolume(double volume, {bool record = false}) {
    final targets = _editTargets;
    if (targets.isEmpty) return;
    if (record) _record();
    for (final c in targets) {
      c.volume = volume.clamp(0.0, 2.0).toDouble();
      if (volume > 0) c.muted = false;
    }
    _notify();
  }

  void endClipEdit() => _changed();

  void setClipMuted(bool muted) {
    final targets = _editTargets;
    if (targets.isEmpty) return;
    _record();
    for (final c in targets) {
      c.muted = muted;
    }
    _changed();
  }

  /// Hızı değiştirir; klip uzayıp kısalınca aynı kanaldaki sonraki klipler kaydırılır (ripple).
  void setClipSpeed(double speed) {
    final targets = _editTargets..sort((a, b) => b.startMs.compareTo(a.startMs));
    if (targets.isEmpty) return;
    _record();
    for (final c in targets) {
      final oldEnd = c.endMs;
      c.speed = speed.clamp(0.1, 16.0).toDouble();
      final delta = c.endMs - oldEnd;
      if (delta == 0) continue;
      for (final other in _doc.clips) {
        if (!identical(other, c) && other.track == c.track && other.startMs >= oldEnd) other.startMs += delta;
      }
    }
    _changed();
  }

  /// Klibin sesini A1'e ayrı bir ses klibi olarak çıkarır ve görüntüdeki sesi kapatır.
  bool detachAudio() {
    final targets = _editTargets.where((c) => c.onVideoTrack).toList();
    final usable = targets.where((c) => _find(c.assetId)?.hasAudio ?? false).toList();
    if (usable.isEmpty) return false;
    _record();
    for (final c in usable) {
      final copy = c.copyWith(id: 'k${_newId()}');
      copy.track = TimelineClip.audioTrack;
      copy.startMs = _freeSlot(TimelineClip.audioTrack, c.startMs, c.durationMs);
      _doc.clips.add(copy);
      c.muted = true;
    }
    _changed();
    return true;
  }

  // ---------------- Yazılar (T1) ----------------

  List<TitleClip> get titles => List.unmodifiable(_doc.titles);
  String? get selectedTitleId => _selectedTitleId;
  TitleClip? get selectedTitle => _selectedTitleId == null ? null : titleById(_selectedTitleId!);

  TitleClip? titleById(String id) {
    for (final t in _doc.titles) {
      if (t.id == id) return t;
    }
    return null;
  }

  /// [ms] anında ekranda olan yazılar (çizim sırasıyla).
  List<TitleClip> titlesAt(int ms) => _doc.titles.where((t) => t.contains(ms)).toList();

  void selectTitle(String? id) {
    _selectedTitleId = id;
    _clipSel.clear();
    _selectedClipId = null;
    _focus = FocusArea.timeline;
    _notify();
  }

  void addTitle(String template, {int? atMs}) {
    _record();
    final t = TitleClip.template(template, id: 't${_newId()}', startMs: math.max(0, atMs ?? playhead.value));
    _doc.titles.add(t);
    selectTitle(t.id);
    _changed();
  }

  /// Seçili yazıyı değiştirir. Kaydırıcı ve yazım için [beginClipEdit] / [endClipEdit] ile sarılır.
  void editTitle(void Function(TitleClip t) change, {bool record = false, bool save = false}) {
    final t = selectedTitle;
    if (t == null) return;
    if (record) _record();
    change(t);
    if (save) {
      _changed();
    } else {
      _notify();
    }
  }

  bool deleteSelectedTitle() {
    final t = selectedTitle;
    if (t == null) return false;
    _record();
    _doc.titles.remove(t);
    _selectedTitleId = null;
    _changed();
    return true;
  }

  bool duplicateSelectedTitle() {
    final t = selectedTitle;
    if (t == null) return false;
    _record();
    final copy = t.copyWith(id: 't${_newId()}', startMs: t.endMs);
    _doc.titles.add(copy);
    _selectedTitleId = copy.id;
    _changed();
    return true;
  }

  void beginTitleMove(String id) {
    final t = titleById(id);
    if (t == null) return;
    _record();
    _titleStart = t.startMs;
    _titleEnd = t.endMs;
  }

  void updateTitleMove(String id, int deltaMs) {
    final t = titleById(id);
    if (t == null) return;
    var start = _snapEdge(_titleStart + deltaMs, t);
    if (start == _titleStart + deltaMs) start = _snapEdge(_titleEnd + deltaMs, t) - t.durationMs;
    t.startMs = math.max(0, start);
    _notify();
  }

  void updateTitleTrim(String id, {required bool head, required int deltaMs}) {
    final t = titleById(id);
    if (t == null) return;
    if (head) {
      final start = _snapEdge(_titleStart + deltaMs, t).clamp(0, _titleEnd - 100).toInt();
      t
        ..startMs = start
        ..durationMs = _titleEnd - start;
    } else {
      final end = math.max(_titleStart + 100, _snapEdge(_titleEnd + deltaMs, t));
      t.durationMs = end - t.startMs;
    }
    _notify();
  }

  void endTitleEdit() => _changed();

  // ---------------- Geçişler ve renk ----------------

  /// Klibin hemen ardından (40 ms içinde) başlayan klip.
  TimelineClip? nextAdjacent(TimelineClip c) {
    TimelineClip? best;
    for (final o in _doc.clips) {
      if (identical(o, c) || o.track != c.track) continue;
      if ((o.startMs - c.endMs).abs() <= 40 && (best == null || o.startMs < best.startMs)) best = o;
    }
    return best;
  }

  TimelineClip? prevAdjacent(TimelineClip c) {
    for (final o in _doc.clips) {
      if (!identical(o, c) && o.track == c.track && (c.startMs - o.endMs).abs() <= 40) return o;
    }
    return null;
  }

  /// Geçişin uygulanacağı görüntü klipleri: seçim, yoksa oynatma kafasındaki klip.
  List<TimelineClip> get _transitionTargets {
    final picked = _editTargets.where((c) => c.onVideoTrack).toList();
    if (picked.isNotEmpty) return picked;
    final at = clipAt(TimelineClip.videoTrack, playhead.value);
    return at == null ? const [] : [at];
  }

  /// [where]: 'end' klibin sonu ve sonraki klibin başı (kesim), 'start' yalnız başı, 'both' iki uç.
  /// [type] null ise geçiş kaldırılır.
  int applyTransition(String? type, {required String where, int durationMs = 500}) {
    final targets = _transitionTargets;
    if (targets.isEmpty) return 0;
    _record();
    void setIn(TimelineClip c) {
      c.inAnim = type;
      c.inAnimMs = type == null ? 0 : math.min(durationMs, c.durationMs ~/ 2);
    }

    void setOut(TimelineClip c) {
      c.outAnim = type;
      c.outAnimMs = type == null ? 0 : math.min(durationMs, c.durationMs ~/ 2);
    }

    _fallbacks = 0;
    for (final c in targets) {
      if (where == 'start' || where == 'both') {
        setIn(c);
        final prev = prevAdjacent(c);
        if (prev != null && where == 'start') setOut(prev);
      }
      if (where == 'end' || where == 'both') {
        setOut(c);
        final next = nextAdjacent(c);
        if (next != null) setIn(next);
      }
    }
    if (type == 'dissolve') _fixDissolves();
    _changed();
    return targets.length;
  }

  int _fallbacks = 0;

  /// Son geçiş uygulamasında dosyada yeterli fazla kısım olmadığı için kararmaya çevrilen kesim sayısı.
  int get dissolveFallbacks => _fallbacks;

  /// Çapraz geçiş için iki klipten birinde fazladan görüntü gerekir; yoksa siyaha kararma kullanılır.
  void _fixDissolves() {
    for (final b in _doc.clips) {
      if (b.inAnim != 'dissolve') continue;
      final a = prevAdjacent(b);
      if (a == null) {
        b.inAnim = 'fade_black';
        continue;
      }
      if (!dissolveFeasible(a, b, _find)) {
        b.inAnim = 'fade_black';
        if (a.outAnim == 'dissolve') a.outAnim = 'fade_black';
        _fallbacks++;
      }
    }
    for (final a in _doc.clips) {
      if (a.outAnim == 'dissolve' && nextAdjacent(a)?.inAnim != 'dissolve') a.outAnim = null;
    }
  }

  /// Bütün kesimlere aynı geçiş.
  int applyTransitionToAllCuts(String? type, {int durationMs = 500}) {
    final lane = _doc.clips.where((c) => c.onVideoTrack).toList();
    var count = 0;
    _record();
    for (final c in lane) {
      final next = nextAdjacent(c);
      if (next == null) continue;
      c
        ..outAnim = type
        ..outAnimMs = type == null ? 0 : math.min(durationMs, c.durationMs ~/ 2);
      next
        ..inAnim = type
        ..inAnimMs = type == null ? 0 : math.min(durationMs, next.durationMs ~/ 2);
      count++;
    }
    _fallbacks = 0;
    if (type == 'dissolve') _fixDissolves();
    _changed();
    return count;
  }

  /// Filtre ve renk ayarları seçili kliplere (yoksa oynatma kafasındakine) uygulanır.
  List<TimelineClip> get _colorTargets {
    final picked = _editTargets.where((c) => c.onVideoTrack).toList();
    if (picked.isNotEmpty) return picked;
    final at = clipAt(TimelineClip.videoTrack, playhead.value);
    return at == null ? const [] : [at];
  }

  List<TimelineClip> get colorTargets => _colorTargets;
  List<TimelineClip> get transitionTargets => _transitionTargets;

  int applyFilter(String? key, {bool record = true}) {
    final targets = _colorTargets;
    if (targets.isEmpty) return 0;
    if (record) _record();
    for (final c in targets) {
      c.filter = key;
      c.filterAmount = 1;
    }
    _changed();
    return targets.length;
  }

  void setColor(void Function(TimelineClip c) change) {
    for (final c in _colorTargets) {
      change(c);
    }
    _notify();
  }

  void resetColor() {
    final targets = _colorTargets;
    if (targets.isEmpty) return;
    _record();
    for (final c in targets) {
      c
        ..filter = null
        ..filterAmount = 1
        ..brightness = 0
        ..contrast = 0
        ..saturation = 0
        ..temperature = 0;
    }
    _changed();
  }

  // ---------------- Ses araçları ----------------

  /// Bir klibin çizelge anındaki ses tepe değeri (0–1); dalga yoksa null.
  double? _peakAt(TimelineClip c, Uint8List wave, int timelineMs) {
    final src = c.sourceAt(timelineMs);
    final i = (src * wavePerSecond / 1000).floor();
    if (i < 0 || i >= wave.length) return null;
    return wave[i] / 255 * (c.muted ? 0 : c.volume.clamp(0.0, 1.0));
  }

  /// Otomatik ses kısma: görüntü kanallarındaki konuşma/ses sürerken müzik kliplerini [level] seviyesine indirir.
  /// Hedef: seçili ses klipleri, yoksa ses kanallarındaki bütün klipler. Dönen değer: işlenen klip sayısı.
  Future<int> autoDuck({double level = 0.25, double sensitivity = 0.12}) async {
    var targets = _editTargets.where((c) => !c.onVideoTrack).toList();
    if (targets.isEmpty) targets = _doc.clips.where((c) => !c.onVideoTrack).toList();
    final voices = _doc.clips.where((c) => c.onVideoTrack && !c.muted).toList();
    if (targets.isEmpty || voices.isEmpty) return 0;
    final waves = <String, Uint8List?>{};
    for (final v in voices) {
      waves[v.assetId] ??= await waveNow(v.assetId);
    }
    const step = 20;
    final end = timelineEndMs;
    final active = List<bool>.filled(end ~/ step + 1, false);
    for (var i = 0; i < active.length; i++) {
      final t = i * step;
      for (final v in voices) {
        final w = waves[v.assetId];
        if (w == null || !v.contains(t)) continue;
        final p = _peakAt(v, w, t);
        if (p != null && p >= sensitivity) {
          active[i] = true;
          break;
        }
      }
    }
    // Kısa duraklamaları doldur (400 ms) ve kenarları genişlet (250 ms): müzik kelime aralarında zıplamasın.
    final filled = List<bool>.of(active);
    var lastOn = -100000;
    for (var i = 0; i < active.length; i++) {
      if (active[i]) {
        if ((i - lastOn) * step <= 400) {
          for (var k = lastOn + 1; k < i; k++) {
            filled[k] = true;
          }
        }
        lastOn = i;
      }
    }
    final mask = List<bool>.filled(filled.length, false);
    const pad = 250 ~/ step;
    for (var i = 0; i < filled.length; i++) {
      if (!filled[i]) continue;
      for (var k = math.max(0, i - pad); k <= math.min(filled.length - 1, i + pad); k++) {
        mask[k] = true;
      }
    }
    _record();
    const ramp = 200;
    for (final c in targets) {
      final pts = <(int, double)>[];
      bool on(int localMs) {
        final i = (c.startMs + localMs) ~/ step;
        return i >= 0 && i < mask.length && mask[i];
      }

      var state = on(0);
      pts.add((0, state ? level : 1.0));
      for (var t = step; t <= c.durationMs; t += step) {
        final now = on(t);
        if (now != state) {
          final from = state ? level : 1.0;
          final to = now ? level : 1.0;
          final a = math.max(pts.last.$1, t - ramp ~/ 2);
          pts.add((a, from));
          pts.add((a + ramp, to));
          state = now;
        }
      }
      c.duck
        ..clear()
        ..addAll(pts.length <= 1 && pts.first.$2 == 1 ? const [] : pts);
    }
    _changed();
    return targets.length;
  }

  void clearDucking() {
    final targets = _doc.clips.where((c) => c.duck.isNotEmpty).toList();
    if (targets.isEmpty) return;
    _record();
    for (final c in targets) {
      c.duck.clear();
    }
    _changed();
  }

  /// Sessizlikleri sil: seçili kliplerde [minSilenceMs]'den uzun sessiz bölümleri çıkarır, boşluğu kapatır.
  /// Dönen değer: (silinen bölüm sayısı, kazanılan süre ms).
  Future<(int, int)> removeSilences({double threshold = 0.08, int minSilenceMs = 500, int paddingMs = 120}) async {
    final targets = _editTargets.where((c) {
      final a = _find(c.assetId);
      return a != null && a.kind != MediaKind.image && (a.hasAudio || a.kind == MediaKind.audio);
    }).toList()
      ..sort((a, b) => b.startMs.compareTo(a.startMs));
    if (targets.isEmpty) return (0, 0);
    final plans = <TimelineClip, List<(int, int)>>{};
    for (final c in targets) {
      final w = await waveNow(c.assetId);
      if (w == null) continue;
      const bucket = 1000 ~/ wavePerSecond;
      final keep = <(int, int)>[];
      var silenceStart = -1;
      var segStart = c.inMs;
      for (var src = c.inMs; src <= c.outMs; src += bucket) {
        final i = (src * wavePerSecond / 1000).floor();
        final loud = i >= 0 && i < w.length && w[i] / 255 >= threshold;
        if (!loud && silenceStart < 0) silenceStart = src;
        if ((loud || src + bucket > c.outMs) && silenceStart >= 0) {
          final silenceEnd = loud ? src : c.outMs;
          if (silenceEnd - silenceStart >= minSilenceMs) {
            final a = segStart;
            final b = math.min(c.outMs, silenceStart + paddingMs);
            if (b - a >= 80) keep.add((a, b));
            segStart = loud ? math.max(c.inMs, silenceEnd - paddingMs) : c.outMs;
          }
          silenceStart = -1;
        }
      }
      if (c.outMs - segStart >= 80) keep.add((segStart, c.outMs));
      if (keep.length == 1 && keep.first.$1 == c.inMs && keep.first.$2 == c.outMs) continue;
      plans[c] = keep;
    }
    if (plans.isEmpty) return (0, 0);
    _record();
    var removedParts = 0;
    var saved = 0;
    for (final entry in plans.entries) {
      final c = entry.key;
      final keep = entry.value;
      final oldEnd = c.endMs;
      final speed = c.speedCurve == null ? c.speed : c.sourceLengthMs / math.max(1, c.durationMs);
      final index = _doc.clips.indexOf(c);
      _doc.clips.remove(c);
      var cursor = c.startMs;
      final pieces = <TimelineClip>[];
      for (var k = 0; k < keep.length; k++) {
        final piece = c.copyWith(id: 'k${_newId()}', startMs: cursor, inMs: keep[k].$1, outMs: keep[k].$2)
          ..speedCurve = null
          ..speed = speed
          ..inAnim = k == 0 ? c.inAnim : null
          ..outAnim = k == keep.length - 1 ? c.outAnim : null;
        piece.keyframes.clear();
        piece.duck.clear();
        pieces.add(piece);
        cursor = piece.endMs;
      }
      _doc.clips.insertAll(math.min(index, _doc.clips.length), pieces);
      final delta = oldEnd - cursor;
      for (final o in _doc.clips) {
        if (o.track == c.track && !pieces.contains(o) && o.startMs >= oldEnd) o.startMs -= delta;
      }
      removedParts += math.max(0, keep.length - 1) + (keep.isEmpty ? 1 : 0);
      saved += delta;
    }
    _clipSel.clear();
    _selectedClipId = null;
    _changed();
    return (removedParts, saved);
  }

  /// Ses dengeleme: kliplerin ortalama yüksekliğini aynı hedefe getirir (yaklaşık, tepe değerlerinden).
  Future<int> normalizeAudio({double target = 0.5}) async {
    var targets = _editTargets;
    if (targets.isEmpty) targets = _doc.clips;
    targets = targets.where((c) {
      final a = _find(c.assetId);
      return a != null && (a.hasAudio || a.kind == MediaKind.audio);
    }).toList();
    final levels = <TimelineClip, double>{};
    for (final c in targets) {
      final w = await waveNow(c.assetId);
      if (w == null) continue;
      final from = (c.inMs * wavePerSecond / 1000).floor().clamp(0, w.length);
      final to = (c.outMs * wavePerSecond / 1000).ceil().clamp(0, w.length);
      if (to - from < 5) continue;
      final peaks = [for (var i = from; i < to; i++) w[i] / 255]..sort();
      final top = peaks.sublist((peaks.length * 0.7).floor());
      final level = top.reduce((a, b) => a + b) / top.length;
      if (level > 0.01) levels[c] = level;
    }
    if (levels.isEmpty) return 0;
    _record();
    levels.forEach((c, level) {
      c.volume = (target / level).clamp(0.2, 2.0).toDouble();
      c.muted = false;
    });
    _changed();
    return levels.length;
  }

  // ---------------- Eğri hız ve kroma ----------------

  int applySpeedCurve(String? key) {
    final targets = _editTargets.where((c) => _find(c.assetId)?.kind != MediaKind.image).toList()
      ..sort((a, b) => b.startMs.compareTo(a.startMs));
    if (targets.isEmpty) return 0;
    _record();
    for (final c in targets) {
      final oldEnd = c.endMs;
      c.speedCurve = key;
      final delta = c.endMs - oldEnd;
      if (delta == 0) continue;
      for (final o in _doc.clips) {
        if (!identical(o, c) && o.track == c.track && o.startMs >= oldEnd) o.startMs += delta;
      }
    }
    _changed();
    return targets.length;
  }

  void setChroma(void Function(TimelineClip c) change, {bool record = false, bool save = false}) {
    final targets = _editTargets.where((c) => c.onVideoTrack).toList();
    if (targets.isEmpty) return;
    if (record) _record();
    for (final c in targets) {
      change(c);
    }
    save ? _changed() : _notify();
  }

  // ---------------- Pano ----------------

  int copySelection() {
    final picked = _doc.clips.where((c) => _clipSel.contains(c.id)).toList();
    if (picked.isEmpty) return 0;
    final base = picked.map((c) => c.startMs).reduce(math.min);
    _clipboard
      ..clear()
      ..addAll(picked.map((c) => c.copyWith(id: c.id, startMs: c.startMs - base)));
    return picked.length;
  }

  int cutSelection() {
    final n = copySelection();
    if (n > 0) deleteSelectedClips();
    return n;
  }

  int paste({int? atMs}) {
    if (_clipboard.isEmpty) return 0;
    final at = atMs ?? playhead.value;
    _record();
    final added = <String>[];
    for (final c in _clipboard) {
      if (_find(c.assetId) == null) continue;
      final start = _freeSlot(c.track, at + c.startMs, c.durationMs);
      final copy = c.copyWith(id: 'k${_newId()}', startMs: start);
      _doc.clips.add(copy);
      added.add(copy.id);
    }
    _clipSel
      ..clear()
      ..addAll(added);
    _selectedClipId = added.isEmpty ? null : added.last;
    _focus = FocusArea.timeline;
    _changed();
    return added.length;
  }

  /// Ctrl+D: seçimi hemen arkasına çoğaltır.
  int duplicateSelection() {
    final picked = _doc.clips.where((c) => _clipSel.contains(c.id)).toList();
    if (picked.isEmpty) return 0;
    final end = picked.map((c) => c.endMs).reduce(math.max);
    copySelection();
    return paste(atMs: end);
  }

  // ---------------- Kırpma tutamaçları ----------------

  void beginTrim(String id) {
    final clip = clipById(id);
    if (clip == null) return;
    _record();
    _trimStart = clip.startMs;
    _trimIn = clip.inMs;
    _trimOut = clip.outMs;
    _trimSpeed = clip.durationMs <= 0 ? clip.speed : clip.sourceLengthMs / clip.durationMs;
    _dragMin = 0;
    _dragMax = null;
    for (final other in _doc.clips) {
      if (identical(other, clip) || other.track != clip.track) continue;
      if (other.endMs <= clip.startMs) {
        if (other.endMs > _dragMin) _dragMin = other.endMs;
      } else if (other.startMs >= clip.endMs) {
        if (_dragMax == null || other.startMs < _dragMax!) _dragMax = other.startMs;
      }
    }
  }

  void updateTrim(String id, {required bool head, required int deltaMs}) {
    final clip = clipById(id);
    if (clip == null) return;
    final asset = _find(clip.assetId);
    final sourceMax = asset == null || asset.kind == MediaKind.image ? 1 << 30 : (asset.durationMs ?? _trimOut);
    final sp = _trimSpeed;
    final minSource = (100 * sp).round();
    if (head) {
      final start = _snapEdge(_trimStart + deltaMs, clip);
      var newIn = _trimIn + ((start - _trimStart) * sp).round();
      final lowest = math.max(0, _trimIn - ((_trimStart - _dragMin) * sp).round());
      newIn = newIn.clamp(lowest, _trimOut - minSource).toInt();
      clip.inMs = newIn;
      clip.startMs = _trimStart + ((newIn - _trimIn) / sp).round();
    } else {
      final end0 = _trimStart + ((_trimOut - _trimIn) / sp).round();
      var end = _snapEdge(end0 + deltaMs, clip);
      final max = _dragMax;
      if (max != null && end > max) end = max;
      var newOut = _trimIn + ((end - _trimStart) * sp).round();
      newOut = newOut.clamp(_trimIn + minSource, math.max(_trimIn + minSource, sourceMax)).toInt();
      clip.outMs = newOut;
    }
    _notify();
  }

  void endTrim() => _changed();

  // ---------------- Mıknatıs, işaretçi, kesim noktaları ----------------

  bool get snapping => _doc.snapping;

  void toggleSnapping() {
    _doc.snapping = !_doc.snapping;
    _changed();
  }

  int _snapEdge(int ms, Object? self) {
    if (!_doc.snapping) return ms;
    final threshold = (10 / _doc.pxPerSecond * 1000).round();
    var best = ms;
    var bestDist = threshold + 1;
    void check(int p) {
      final d = (p - ms).abs();
      if (d < bestDist) {
        bestDist = d;
        best = p;
      }
    }
    check(0);
    check(playhead.value);
    for (final m in _doc.markers) {
      check(m);
    }
    for (final c in _doc.clips) {
      if (identical(c, self)) continue;
      check(c.startMs);
      check(c.endMs);
    }
    for (final t in _doc.titles) {
      if (identical(t, self)) continue;
      check(t.startMs);
      check(t.endMs);
    }
    return bestDist <= threshold ? best : ms;
  }

  List<int> get markers => List.unmodifiable(_doc.markers);

  /// M: oynatma kafasına işaretçi koyar; aynı yerde varsa kaldırır.
  void toggleMarker() {
    final ms = playhead.value;
    final tolerance = math.max(40, (6 / _doc.pxPerSecond * 1000).round());
    final existing = _doc.markers.indexWhere((m) => (m - ms).abs() <= tolerance);
    if (existing >= 0) {
      _doc.markers.removeAt(existing);
    } else {
      _doc.markers
        ..add(ms)
        ..sort();
    }
    _changed();
  }

  int? neighbourMarker({required bool forward}) => _neighbour(_doc.markers, forward);

  /// ↑/↓: bir önceki / sonraki kesim noktası.
  int? neighbourEdit({required bool forward}) {
    final points = <int>{0};
    for (final c in _doc.clips) {
      points
        ..add(c.startMs)
        ..add(c.endMs);
    }
    return _neighbour(points.toList()..sort(), forward);
  }

  int? _neighbour(List<int> sorted, bool forward) {
    final ms = playhead.value;
    if (forward) {
      for (final p in sorted) {
        if (p > ms + 1) return p;
      }
    } else {
      for (final p in sorted.reversed) {
        if (p < ms - 1) return p;
      }
    }
    return null;
  }

  /// \\: bütün kurguyu görünür alana sığdırır.
  void zoomToFit(double viewportPx) {
    final end = timelineEndMs;
    if (end <= 0 || viewportPx <= 0) return;
    _doc.pxPerSecond = (viewportPx * 0.95 / (end / 1000)).clamp(4.0, 400.0).toDouble();
    _changed();
  }

  // ---------------- Geri al / yinele ----------------

  String _snapshot() => jsonEncode({
        'clips': [for (final c in _doc.clips) c.toJson()],
        'titles': [for (final t in _doc.titles) t.toJson()],
      });

  void _record() {
    _undo.add(_snapshot());
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
  }

  void _restore(String snapshot) {
    final decoded = jsonDecode(snapshot) as Map;
    _doc.clips
      ..clear()
      ..addAll([
        for (final item in decoded['clips'] as List) TimelineClip.fromJson((item as Map).cast<String, Object?>()),
      ]);
    _doc.titles
      ..clear()
      ..addAll([
        for (final item in decoded['titles'] as List) TitleClip.fromJson((item as Map).cast<String, Object?>()),
      ]);
    if (_selectedTitleId != null && titleById(_selectedTitleId!) == null) _selectedTitleId = null;
    _doc.clips.removeWhere((c) => _find(c.assetId) == null);
    _clipSel.removeWhere((id) => clipById(id) == null);
    if (_selectedClipId != null && clipById(_selectedClipId!) == null) _selectedClipId = null;
  }

  bool undo() {
    if (_undo.isEmpty) return false;
    _redo.add(_snapshot());
    _restore(_undo.removeLast());
    _changed();
    return true;
  }

  bool redo() {
    if (_redo.isEmpty) return false;
    _undo.add(_snapshot());
    _restore(_redo.removeLast());
    _changed();
    return true;
  }

  // ---------------- Medya havuzu ----------------

  Future<ImportReport> importMedia() async {
    if (_importing) return const ImportReport();
    final picked = await NativeMedia.pick(multiple: true);
    if (picked.isEmpty) return const ImportReport();

    _importing = true;
    _importTotal = picked.length;
    _importDone = 0;
    _notify();

    var added = 0;
    var duplicates = 0;
    var failed = 0;
    String? lastId;
    try {
      for (final p in picked) {
        if (_doc.media.any((m) => m.uri == p.uri)) {
          duplicates++;
        } else {
          try {
            final asset = await _ingest(p);
            _doc.media.add(asset);
            lastId = asset.id;
            added++;
            _scheduleSave();
          } catch (_) {
            failed++;
          }
        }
        _importDone++;
        _notify();
      }
    } finally {
      _importing = false;
      _importTotal = 0;
      _importDone = 0;
      if (lastId != null) _selectedId = lastId;
      _notify();
    }
    return ImportReport(added: added, duplicates: duplicates, failed: failed);
  }

  Future<bool> relink(String id) async {
    final asset = _find(id);
    if (asset == null) return false;
    final picked = await NativeMedia.pick(multiple: false);
    if (picked.isEmpty) return false;
    final p = picked.first;
    final oldUri = asset.uri;
    asset.uri = p.uri;
    asset.name = p.name;
    asset.sizeBytes = p.sizeBytes ?? asset.sizeBytes;
    asset.mime = p.mime ?? asset.mime;
    try {
      await _applyProbe(asset);
    } catch (_) {}
    await _writeThumbnail(asset);
    asset.offline = !await _safeAccessible(asset.uri);
    if (oldUri != p.uri && !_doc.media.any((m) => m.uri == oldUri)) {
      unawaited(_safeRelease(oldUri));
    }
    _changed();
    return !asset.offline;
  }

  RemovedMedia? remove(String id) {
    final index = _doc.media.indexWhere((m) => m.id == id);
    if (index < 0) return null;
    final asset = _doc.media.removeAt(index);
    final removedClips = _doc.clips.where((c) => c.assetId == id).toList();
    _doc.clips.removeWhere((c) => c.assetId == id);
    if (_selectedId == id) _selectedId = null;
    _clipSel.removeWhere((cid) => clipById(cid) == null);
    if (_selectedClipId != null && clipById(_selectedClipId!) == null) _selectedClipId = null;
    _changed();
    return RemovedMedia(asset, index, removedClips);
  }

  void undoRemove(RemovedMedia removed) {
    if (_doc.media.any((m) => m.id == removed.asset.id)) return;
    final index = math.min(removed.index, _doc.media.length);
    _doc.media.insert(index, removed.asset);
    _doc.clips.addAll(removed.clips);
    _selectedId = removed.asset.id;
    _focus = FocusArea.media;
    _changed();
  }

  /// Geri alma süresi bittikten sonra izin ve önizleme dosyası temizlenir.
  Future<void> finalizeRemove(RemovedMedia removed) async {
    if (_doc.media.any((m) => m.id == removed.asset.id || m.uri == removed.asset.uri)) return;
    await _safeRelease(removed.asset.uri);
    try {
      final thumb = File(_store.thumbPathFor(removed.asset.id));
      if (await thumb.exists()) await thumb.delete();
    } catch (_) {}
  }

  Future<void> recheckMedia() => _verifyMedia();

  // ---------------- Kayıt ----------------

  Future<void> flushNow() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (_saveState == SaveState.saved) return;
    await _runSave();
  }

  // ---------------- İç işler ----------------

  MediaAsset? _find(String id) {
    for (final m in _doc.media) {
      if (m.id == id) return m;
    }
    return null;
  }

  String _newId() {
    final time = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final salt = _random.nextInt(1 << 20).toRadixString(36);
    return 'm$time$salt';
  }

  Future<MediaAsset> _ingest(PickedMedia p) async {
    final asset = MediaAsset(
      id: _newId(),
      uri: p.uri,
      name: p.name,
      kind: mediaKindFrom(p.mime, p.name),
      importedAt: DateTime.now(),
      sizeBytes: p.sizeBytes,
      mime: p.mime,
    );
    await _applyProbe(asset);
    await _writeThumbnail(asset);
    return asset;
  }

  Future<void> _applyProbe(MediaAsset asset) async {
    final probe = await NativeMedia.probe(asset.uri);
    asset.durationMs = asset.kind == MediaKind.image ? null : probe.durationMs;
    asset.width = probe.width;
    asset.height = probe.height;
    asset.rotation = probe.rotation;
    asset.frameRate = probe.frameRate;
    asset.videoCodec = probe.videoCodec;
    asset.audioCodec = probe.audioCodec;
    asset.sampleRate = probe.sampleRate;
    asset.channels = probe.channels;
    asset.bitrate = probe.bitrate;
    asset.hasAudio = probe.hasAudio || probe.audioCodec != null;
    final noPicture = !probe.hasVideo && probe.videoCodec == null;
    if (asset.kind == MediaKind.video && noPicture && asset.hasAudio) {
      asset.kind = MediaKind.audio;
    }
  }

  Future<void> _writeThumbnail(MediaAsset asset) async {
    try {
      final atMs = asset.kind == MediaKind.video ? math.min(1000, (asset.durationMs ?? 0) ~/ 10) : 0;
      final bytes = await NativeMedia.thumbnail(asset.uri, atMs: atMs, maxSize: 480);
      if (bytes == null || bytes.isEmpty) return;
      final file = File(_store.thumbPathFor(asset.id));
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      PaintingBinding.instance.imageCache.evict(FileImage(file));
    } catch (_) {}
  }

  Future<bool> _safeAccessible(String uri) async {
    try {
      return await NativeMedia.isAccessible(uri);
    } catch (_) {
      return false;
    }
  }

  Future<void> _safeRelease(String uri) async {
    try {
      await NativeMedia.releaseAccess(uri);
    } catch (_) {}
  }

  Future<void> _verifyMedia() async {
    var changed = false;
    for (final asset in List<MediaAsset>.of(_doc.media)) {
      final ok = await _safeAccessible(asset.uri);
      if (asset.offline == ok) {
        asset.offline = !ok;
        changed = true;
      }
      if (ok && !await File(_store.thumbPathFor(asset.id)).exists()) {
        await _writeThumbnail(asset);
        changed = true;
      }
    }
    if (changed) _notify();
  }

  void _changed() {
    _scheduleSave();
    _notify();
  }

  void _scheduleSave() {
    _saveState = SaveState.pending;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), () {
      unawaited(_runSave());
    });
  }

  Future<void> _runSave() async {
    if (_saveRunning) {
      _saveAgain = true;
      return;
    }
    _saveRunning = true;
    _saveState = SaveState.saving;
    _notify();
    try {
      do {
        _saveAgain = false;
        _doc.updatedAt = DateTime.now();
        _doc.revision++;
        await _store.save(_doc);
      } while (_saveAgain);
      _saveState = SaveState.saved;
    } catch (_) {
      _saveState = SaveState.failed;
    } finally {
      _saveRunning = false;
      _notify();
    }
  }

  int _timelineRevision = 0;

  /// Her değişiklikte artar; çizim planı önbelleği için.
  int get timelineRevision => _timelineRevision;

  void _notify() {
    _timelineRevision++;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _saveTimer?.cancel();
    playhead.dispose();
    super.dispose();
  }
}
