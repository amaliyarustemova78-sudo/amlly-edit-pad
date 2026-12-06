import 'media_asset.dart';
import 'timeline_clip.dart';

/// Bir katmanda gösterilecek parça: bir klibin [startMs, endMs) aralığı.
/// Çapraz geçiş parçalarında saydamlık [alphaFrom] → [alphaTo] arasında doğrusal değişir.
class PlanItem {
  PlanItem({
    required this.clip,
    required this.startMs,
    required this.endMs,
    required this.sourceStartMs,
    this.alphaFrom = 1,
    this.alphaTo = 1,
    this.withAudio = true,
  });

  final TimelineClip clip;
  final int startMs;
  final int endMs;

  /// [startMs] anında kaynak dosyadaki konum.
  final int sourceStartMs;
  final double alphaFrom;
  final double alphaTo;
  final bool withAudio;

  bool contains(int ms) => ms >= startMs && ms < endMs;
  /// Klibin kendi aralığı mı (çapraz geçiş parçası değil): eğri hız tablosu kullanılabilir.
  bool get isBase => startMs == clip.startMs && sourceStartMs == clip.inMs;

  int sourceAt(int ms) => isBase ? clip.sourceAt(ms) : sourceStartMs + ((ms - startMs) * clip.speed).round();

  /// Kaynak konumunun çizelge karşılığı.
  int timelineAt(int sourceMs) =>
      isBase ? clip.startMs + clip.localAtSource(sourceMs) : startMs + ((sourceMs - sourceStartMs) / clip.speed).round();

  double speedAt(int ms) => isBase ? clip.speedAtLocal(ms - clip.startMs) : clip.speed;

  /// Saydamlık rampası × klibin kendi saydamlığı.
  double alphaAt(int ms) {
    final span = endMs - startMs;
    final p = span <= 0 ? 1.0 : ((ms - startMs) / span).clamp(0.0, 1.0);
    return (alphaFrom + (alphaTo - alphaFrom) * p) * clip.opacityAt(ms - clip.startMs);
  }
}

class PlanLayer {
  PlanLayer({required this.key, required this.track, required this.items, this.dissolve = false});

  final String key;
  final int track;
  final List<PlanItem> items;
  final bool dissolve;

  bool get video => TimelineClip.isVideo(track);

  PlanItem? at(int ms) {
    PlanItem? found;
    for (final i in items) {
      if (i.contains(ms)) found = i;
    }
    return found;
  }
}

/// Zaman çizelgesinden çizim planı. Önizleme ve dışa aktarma aynı planı kullanır.
/// Sıra: görüntü katmanları alttan üste (V1, V1 geçiş katmanı, V2, …), ardından ses katmanları (A1, A2, …).
List<PlanLayer> buildPlan(List<TimelineClip> clips, MediaAsset? Function(String id) assetOf) {
  final tracks = clips.map((c) => c.track).toSet().toList()..sort();
  final layers = <PlanLayer>[];
  for (final t in tracks.where(TimelineClip.isVideo)) {
    final lane = clips.where((c) => c.track == t && assetOf(c.assetId) != null).toList()
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    if (lane.isEmpty) continue;
    layers.add(PlanLayer(
      key: 'v$t',
      track: t,
      items: [for (final c in lane) PlanItem(clip: c, startMs: c.startMs, endMs: c.endMs, sourceStartMs: c.inMs)],
    ));
    final dissolves = <PlanItem>[];
    for (final b in lane) {
      if (b.inAnim != 'dissolve' || b.inAnimMs <= 0) continue;
      TimelineClip? a;
      for (final o in lane) {
        if (!identical(o, b) && (b.startMs - o.endMs).abs() <= 40) a = o;
      }
      if (a == null) continue;
      final d = b.inAnimMs;
      final cut = b.startMs;
      final bAsset = assetOf(b.assetId);
      final needB = (d * b.speed).round();
      if (b.inMs >= needB || bAsset?.kind == MediaKind.image) {
        // B'nin başındaki fazla kısım: kesimden önce A'nın üstünde belirir.
        dissolves.add(PlanItem(
          clip: b,
          startMs: cut - d,
          endMs: cut,
          sourceStartMs: bAsset?.kind == MediaKind.image ? 0 : b.inMs - needB,
          alphaFrom: 0,
          alphaTo: 1,
          withAudio: false,
        ));
        continue;
      }
      final aAsset = assetOf(a.assetId);
      final needA = (d * a.speed).round();
      final tail = aAsset == null
          ? 0
          : (aAsset.kind == MediaKind.image ? 1 << 30 : (aAsset.durationMs ?? 0) - a.outMs);
      if (tail >= needA) {
        // A'nın sonundaki fazla kısım: kesimden sonra B'nin üstünde kaybolur.
        dissolves.add(PlanItem(
          clip: a,
          startMs: cut,
          endMs: cut + d,
          sourceStartMs: a.outMs,
          alphaFrom: 1,
          alphaTo: 0,
          withAudio: false,
        ));
      }
    }
    if (dissolves.isNotEmpty) {
      layers.add(PlanLayer(key: 'v${t}d', track: t, items: dissolves, dissolve: true));
    }
  }
  for (final t in tracks.where((t) => !TimelineClip.isVideo(t))) {
    final lane = clips.where((c) => c.track == t && assetOf(c.assetId) != null).toList()
      ..sort((a, b) => a.startMs.compareTo(b.startMs));
    if (lane.isEmpty) continue;
    layers.add(PlanLayer(
      key: 'a$t',
      track: t,
      items: [for (final c in lane) PlanItem(clip: c, startMs: c.startMs, endMs: c.endMs, sourceStartMs: c.inMs)],
    ));
  }
  return layers;
}

/// Çapraz geçişin dosyada yeterli fazla kısım bulup bulamadığı (bulamazsa kararma ile yapılır).
bool dissolveFeasible(TimelineClip a, TimelineClip b, MediaAsset? Function(String id) assetOf) {
  final d = b.inAnimMs;
  final bAsset = assetOf(b.assetId);
  if (bAsset?.kind == MediaKind.image || b.inMs >= (d * b.speed).round()) return true;
  final aAsset = assetOf(a.assetId);
  if (aAsset == null) return false;
  if (aAsset.kind == MediaKind.image) return true;
  return (aAsset.durationMs ?? 0) - a.outMs >= (d * a.speed).round();
}
