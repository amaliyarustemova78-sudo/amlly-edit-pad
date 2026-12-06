import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';

import '../models/look.dart';
import '../models/media_asset.dart';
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

/// Kanal içeriğini [from, to) aralığında sıralı parçalara çevirir; aradaki boşluklar "gap" olur.
/// Görüntü kanalında parçalar yazıların başlangıç/bitiş anlarından da bölünür ve
/// her parçaya o sırada ekranda olan yazılar ('titles') eklenir.
List<Map<String, Object?>> buildSegments({
  required List<TimelineClip> clips,
  required int track,
  required int fromMs,
  required int toMs,
  required MediaAsset? Function(String id) assetOf,
  List<TitleClip> titles = const [],
}) {
  final lane = clips.where((c) => c.track == track).toList()..sort((a, b) => a.startMs.compareTo(b.startMs));
  final useTitles = track == TimelineClip.videoTrack && titles.isNotEmpty;
  final cuts = useTitles
      ? ({for (final t in titles) ...[t.startMs, t.endMs]}.where((c) => c > fromMs && c < toMs).toList()..sort())
      : const <int>[];
  final out = <Map<String, Object?>>[];

  void emit(Map<String, Object?> Function(int a, int b) make, int a, int b) {
    void add(int x, int y) {
      if (y - x < 20) return;
      final m = make(x, y);
      if (useTitles) {
        final mid = (x + y) ~/ 2;
        final active = titles.where((t) => t.contains(mid)).map((t) => t.renderSpec()).toList();
        if (active.isNotEmpty) m['titles'] = active;
      }
      out.add(m);
    }

    var s = a;
    for (final c in cuts) {
      if (c > s && c < b) {
        add(s, c);
        s = c;
      }
    }
    add(s, b);
  }

  var cursor = fromMs;
  void gap(int until) {
    if (until > cursor) emit((a, b) => {'type': 'gap', 'durationMs': b - a}, cursor, until);
    cursor = until;
  }

  /// Klip parçasına geçiş ve renk bilgisini ekler (parçanın klip içindeki başlangıcıyla).
  Map<String, Object?> withLook(Map<String, Object?> m, TimelineClip c, int a) {
    if (track != TimelineClip.videoTrack) return m;
    if (c.inAnim != null || c.outAnim != null) {
      m['look'] = {
        'localStartMs': a - c.startMs,
        'durationMs': c.durationMs,
        'inType': c.inAnim,
        'inMs': c.inAnimMs,
        'outType': c.outAnim,
        'outMs': c.outAnimMs,
      };
    }
    final color = colorMatrixFor(c);
    if (color != null) m['color'] = color;
    return m;
  }

  for (final c in lane) {
    final asset = assetOf(c.assetId);
    if (asset == null || asset.offline) continue;
    final start = c.startMs < cursor ? cursor : c.startMs;
    final end = c.endMs > toMs ? toMs : c.endMs;
    if (end - start < 20) continue;
    gap(start);
    if (asset.kind == MediaKind.image) {
      emit((a, b) => withLook({'type': 'image', 'uri': asset.uri, 'mime': asset.mime, 'durationMs': b - a}, c, a),
          start, end);
    } else if (track == TimelineClip.audioTrack && (c.muted || c.volume <= 0)) {
      emit((a, b) => {'type': 'gap', 'durationMs': b - a}, start, end);
    } else {
      emit(
        (a, b) => withLook({
          'type': 'clip',
          'uri': asset.uri,
          'mime': asset.mime,
          'inMs': c.sourceAt(a),
          'outMs': c.sourceAt(b),
          'speed': c.speed,
          'volume': c.volume,
          'muted': c.muted || c.volume <= 0,
        }, c, a),
        start,
        end,
      );
    }
    cursor = end;
  }
  gap(toMs);
  return out;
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
    final video = buildSegments(
      clips: clips,
      track: TimelineClip.videoTrack,
      fromMs: settings.fromMs,
      toMs: settings.toMs,
      assetOf: assetOf,
      titles: titles,
    );
    final audio = buildSegments(
      clips: clips,
      track: TimelineClip.audioTrack,
      fromMs: settings.fromMs,
      toMs: settings.toMs,
      assetOf: assetOf,
    );
    if (!video.any((s) => s['type'] != 'gap' || s['titles'] != null)) {
      throw PlatformException(code: 'EMPTY', message: 'Seçilen aralıkta görüntü kanalında (V1) klip yok');
    }
    final raw = await _channel.invokeMapMethod<String, Object?>('start', {
      'width': settings.width,
      'height': settings.height,
      'fps': settings.fps,
      'bitrate': settings.bitrate,
      'fileName': settings.fileName,
      'video': video,
      'audio': audio,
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
