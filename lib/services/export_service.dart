import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';

import '../models/look.dart';
import '../models/media_asset.dart';
import '../models/render_plan.dart';
import '../models/timeline_clip.dart';
import '../models/title_clip.dart';

/// Dışa aktarma ayarları.
class ExportSettings {
  const ExportSettings({
    required this.width,
    required this.height,
    required this.fps,
    required this.bitrate,
    required this.fileName,
    required this.fromMs,
    required this.toMs,
  });

  final int width;
  final int height;
  final double fps;
  final int bitrate;
  final String fileName;
  final int fromMs;
  final int toMs;
}

class ExportResultInfo {
  const ExportResultInfo({required this.uri, required this.name, this.sizeBytes, this.durationMs});

  final String uri;
  final String name;
  final int? sizeBytes;
  final int? durationMs;
}

/// En-boy oranı ve kalite seçiminden çıkış çözünürlüğü (çift sayılara yuvarlanır).
(int, int) outputSize(String aspect, int shortSide) {
  final parts = aspect.split(':');
  final a = double.tryParse(parts.first) ?? 16;
  final b = parts.length > 1 ? (double.tryParse(parts[1]) ?? 9) : 9;
  int even(double v) => (v / 2).round() * 2;
  if (a >= b) return (even(shortSide * a / b), shortSide);
  return (shortSide, even(shortSide * b / a));
}

/// Bir katmanı [from, to) aralığında sıralı parçalara çevirir; aradaki boşluklar "gap" olur.
/// Görüntü parçalarına geçiş ('look'), renk ('color'), dönüştürme ('pip') ve saydamlık ('opacity') eklenir.
List<Map<String, Object?>> segmentsFor(
  PlanLayer layer, {
  required int fromMs,
  required int toMs,
  required MediaAsset? Function(String id) assetOf,
}) {
  final out = <Map<String, Object?>>[];
  var cursor = fromMs;
  void gap(int until) {
    if (until - cursor >= 20) out.add({'type': 'gap', 'durationMs': until - cursor});
    cursor = until;
  }

  final items = [...layer.items]..sort((a, b) => a.startMs.compareTo(b.startMs));
  for (final item in items) {
    final c = item.clip;
    final asset = assetOf(c.assetId);
    if (asset == null || asset.offline) continue;
    final start = item.startMs < cursor ? cursor : item.startMs;
    final end = item.endMs > toMs ? toMs : item.endMs;
    if (end - start < 20) continue;
    gap(start);
    final Map<String, Object?> m;
    if (asset.kind == MediaKind.image) {
      m = {'type': 'image', 'uri': asset.uri, 'mime': asset.mime, 'durationMs': end - start};
    } else if (!layer.video && (c.muted || c.volume <= 0)) {
      m = {'type': 'gap', 'durationMs': end - start};
    } else {
      m = {
        'type': 'clip',
        'uri': asset.uri,
        'mime': asset.mime,
        'inMs': item.sourceAt(start),
        'outMs': item.sourceAt(end),
        'speed': c.speed,
        'volume': c.volume,
        'muted': c.muted || c.volume <= 0 || !item.withAudio,
        'fadeInMs': c.fadeInMs,
        'fadeOutMs': c.fadeOutMs,
        if (c.duck.isNotEmpty)
          'duck': [
            for (final p in c.duck) [p.$1, p.$2],
          ],
        if (c.speedCurve != null && item.isBase) 'speedSteps': _speedSteps(item, start, end),
        'localStartMs': start - c.startMs,
        'clipDurationMs': c.durationMs,
      };
    }
    if (layer.video && m['type'] != 'gap') {
      if (c.inAnim != null || c.outAnim != null) {
        m['look'] = {
          'localStartMs': start - c.startMs,
          'durationMs': c.durationMs,
          'inType': c.inAnim,
          'inMs': c.inAnimMs,
          'outType': c.outAnim,
          'outMs': c.outAnimMs,
        };
      }
      final color = colorMatrixFor(c);
      if (color != null) m['color'] = color;
      m['localStartMs'] = start - c.startMs;
      if (c.keyframes.isNotEmpty) {
        m['keys'] = [for (final k in c.keyframes) k.toList()];
      } else {
        if (c.hasTransform) m['pip'] = {'scale': c.tScale, 'x': c.tX, 'y': c.tY};
        if (c.opacity < 1) m['opacity'] = c.opacity;
      }
    }
    out.add(m);
    cursor = end;
  }
  gap(toMs);
  return out;
}

/// Eğri hızı dışa aktarma için 32 sabit hızlı basamağa böler: [parça içi kaynak ms, hız].
List<List<num>> _speedSteps(PlanItem item, int start, int end) {
  const n = 32;
  final src0 = item.sourceAt(start);
  final src1 = item.sourceAt(end);
  final out = <List<num>>[];
  for (var k = 0; k < n; k++) {
    final a = src0 + (src1 - src0) * k / n;
    final b = src0 + (src1 - src0) * (k + 1) / n;
    final ta = item.timelineAt(a.round());
    final tb = item.timelineAt(b.round());
    final speed = tb > ta ? (b - a) / (tb - ta) : item.clip.speed;
    out.add([(a - src0).round(), speed.clamp(0.05, 32.0)]);
  }
  return out;
}

/// Katmanın saydamlık çizelgesi (birleştiriciye): parça dışında saydamlık 0.
/// Anahtar kareler doğrusal olduğu için her parça anahtar kare anlarından bölünür; böylece çizelge kesin olur.
List<Map<String, Object?>> scheduleFor(PlanLayer layer, {required int fromMs, required int toMs}) {
  final out = <Map<String, Object?>>[];
  for (final i in layer.items) {
    if (i.endMs <= fromMs || i.startMs >= toMs) continue;
    final s = i.startMs < fromMs ? fromMs : i.startMs;
    final e = i.endMs > toMs ? toMs : i.endMs;
    final points = <int>{
      s,
      for (final k in i.clip.keyframes)
        if (i.clip.startMs + k.t > s && i.clip.startMs + k.t < e) i.clip.startMs + k.t,
      e,
    }.toList()
      ..sort();
    for (var p = 0; p < points.length - 1; p++) {
      out.add({
        'start': points[p] - fromMs,
        'end': points[p + 1] - fromMs,
        'a0': i.alphaAt(points[p]),
        'a1': i.alphaAt(points[p + 1]),
      });
    }
  }
  return out;
}

/// Tek kanalın parçaları (testler ve basit kullanım için).
List<Map<String, Object?>> buildSegments({
  required List<TimelineClip> clips,
  required int track,
  required int fromMs,
  required int toMs,
  required MediaAsset? Function(String id) assetOf,
}) {
  final layers = buildPlan(clips.where((c) => c.track == track).toList(), assetOf);
  final key = '${TimelineClip.isVideo(track) ? 'v' : 'a'}$track';
  final layer = layers.where((l) => l.key == key).firstOrNull ??
      PlanLayer(key: key, track: track, items: const []);
  return segmentsFor(layer, fromMs: fromMs, toMs: toMs, assetOf: assetOf);
}

class ExportService {
  ExportService() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') {
        final value = call.arguments;
        if (value is num) progress.value = value.toInt();
      }
      return null;
    });
  }

  static const MethodChannel _channel = MethodChannel('amlly/export');

  final ValueNotifier<int> progress = ValueNotifier<int>(0);

  Future<ExportResultInfo> run({
    required ExportSettings settings,
    required List<TimelineClip> clips,
    required MediaAsset? Function(String id) assetOf,
    List<TitleClip> titles = const [],
  }) async {
    progress.value = 0;
    final from = settings.fromMs;
    final to = settings.toMs;
    final plan = buildPlan(clips, assetOf);
    final videoLayers = plan.where((l) => l.video).toList();
    final layers = [
      for (final l in videoLayers)
        {
          'key': l.key,
          'audio': !l.dissolve,
          'segments': segmentsFor(l, fromMs: from, toMs: to, assetOf: assetOf),
          'schedule': scheduleFor(l, fromMs: from, toMs: to),
        },
    ];
    // Yeşil ekran silinmiş klip tek katmanda kalırsa saydam yerler siyaha birleşsin diye altına siyah zemin eklenir.
    final keyed = clips.any((c) => c.onVideoTrack && c.chroma != null);
    if (keyed && layers.length == 1) {
      layers.insert(0, {
        'key': 'zemin',
        'audio': false,
        'segments': [
          {'type': 'gap', 'durationMs': to - from},
        ],
        'schedule': [
          {'start': 0, 'end': to - from, 'a0': 1.0, 'a1': 1.0},
        ],
      });
    }
    if (layers.isEmpty) {
      // Yalnızca yazı içeren kurgu: siyah zemin.
      layers.add({
        'key': 'bos',
        'audio': true,
        'segments': [
          {'type': 'gap', 'durationMs': to - from},
        ],
        'schedule': <Object?>[],
      });
    }
    final audio = [
      for (final l in plan.where((l) => !l.video)) segmentsFor(l, fromMs: from, toMs: to, assetOf: assetOf),
    ].where((segs) => segs.any((s) => s['type'] != 'gap')).toList();
    final titleSpecs = [
      for (final t in titles)
        if (t.endMs > from && t.startMs < to)
          {
            'start': (t.startMs < from ? from : t.startMs) - from,
            'end': (t.endMs > to ? to : t.endMs) - from,
            'spec': t.renderSpec(),
          },
    ];
    final hasPicture = videoLayers.isNotEmpty || titleSpecs.isNotEmpty;
    if (!hasPicture) {
      throw PlatformException(code: 'EMPTY', message: 'Seçilen aralıkta görüntü ya da yazı yok');
    }
    final raw = await _channel.invokeMapMethod<String, Object?>('start', {
      'width': settings.width,
      'height': settings.height,
      'fps': settings.fps,
      'bitrate': settings.bitrate,
      'fileName': settings.fileName,
      'layers': layers,
      'audio': audio,
      'titles': titleSpecs,
    });
    final map = raw ?? const <String, Object?>{};
    return ExportResultInfo(
      uri: map['uri']! as String,
      name: (map['name'] as String?) ?? settings.fileName,
      sizeBytes: (map['sizeBytes'] as num?)?.toInt(),
      durationMs: (map['durationMs'] as num?)?.toInt(),
    );
  }

  Future<void> cancel() => _channel.invokeMethod<Object?>('cancel');

  Future<void> open(String uri) => _channel.invokeMethod<Object?>('open', {'uri': uri});

  Future<void> share(String uri) => _channel.invokeMethod<Object?>('share', {'uri': uri});

  void dispose() {
    _channel.setMethodCallHandler(null);
    progress.dispose();
  }
}
