import 'speed_curve.dart';

/// Dönüştürme anahtar karesi: klibin başından [t] ms sonra ölçek, konum ve saydamlık.
class Keyframe {
  Keyframe({required this.t, this.scale = 1, this.x = 0, this.y = 0, this.opacity = 1});

  factory Keyframe.fromJson(Map<String, Object?> j) => Keyframe(
        t: (j['t'] as num?)?.toInt() ?? 0,
        scale: (j['s'] as num?)?.toDouble() ?? 1,
        x: (j['x'] as num?)?.toDouble() ?? 0,
        y: (j['y'] as num?)?.toDouble() ?? 0,
        opacity: (j['o'] as num?)?.toDouble() ?? 1,
      );

  int t;
  double scale;
  double x;
  double y;
  double opacity;

  Keyframe copy({int? t}) => Keyframe(t: t ?? this.t, scale: scale, x: x, y: y, opacity: opacity);
  Map<String, Object?> toJson() => {'t': t, 's': scale, 'x': x, 'y': y, 'o': opacity};
  List<num> toList() => [t, scale, x, y, opacity];
}

/// Dönüştürmenin bir andaki değeri.
typedef TransformValue = ({double scale, double x, double y, double opacity});

/// Zaman çizelgesindeki bir klip: havuzdaki medyanın [inMs, outMs) aralığı, çizelgede [startMs]'den başlar.
class TimelineClip {
  TimelineClip({
    required this.id,
    required this.assetId,
    required this.track,
    required this.startMs,
    required this.inMs,
    required this.outMs,
    this.volume = 1,
    this.muted = false,
    this.speed = 1,
    this.inAnim,
    this.inAnimMs = 0,
    this.outAnim,
    this.outAnimMs = 0,
    this.filter,
    this.filterAmount = 1,
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.temperature = 0,
    this.tScale = 1,
    this.tX = 0,
    this.tY = 0,
    this.opacity = 1,
    this.fadeInMs = 0,
    this.fadeOutMs = 0,
    List<Keyframe>? keyframes,
    this.speedCurve,
    List<(int, double)>? duck,
    this.chroma,
    this.chromaSimilarity = 0.12,
    this.chromaSoftness = 5,
  })  : keyframes = keyframes ?? <Keyframe>[],
        duck = duck ?? <(int, double)>[];

  factory TimelineClip.fromJson(Map<String, Object?> j) {
    int n(Object? v) => v is num ? v.toInt() : 0;
    return TimelineClip(
      id: j['id']! as String,
      assetId: j['assetId']! as String,
      track: n(j['track']),
      startMs: n(j['startMs']),
      inMs: n(j['inMs']),
      outMs: n(j['outMs']),
      volume: (j['volume'] as num?)?.toDouble() ?? 1,
      muted: (j['muted'] as bool?) ?? false,
      speed: ((j['speed'] as num?)?.toDouble() ?? 1).clamp(0.1, 16).toDouble(),
      inAnim: j['inAnim'] as String?,
      inAnimMs: n(j['inAnimMs']),
      outAnim: j['outAnim'] as String?,
      outAnimMs: n(j['outAnimMs']),
      filter: j['filter'] as String?,
      filterAmount: (j['filterAmount'] as num?)?.toDouble() ?? 1,
      brightness: (j['brightness'] as num?)?.toDouble() ?? 0,
      contrast: (j['contrast'] as num?)?.toDouble() ?? 0,
      saturation: (j['saturation'] as num?)?.toDouble() ?? 0,
      temperature: (j['temperature'] as num?)?.toDouble() ?? 0,
      tScale: ((j['tScale'] as num?)?.toDouble() ?? 1).clamp(0.05, 4).toDouble(),
      tX: (j['tX'] as num?)?.toDouble() ?? 0,
      tY: (j['tY'] as num?)?.toDouble() ?? 0,
      opacity: ((j['opacity'] as num?)?.toDouble() ?? 1).clamp(0, 1).toDouble(),
      fadeInMs: n(j['fadeInMs']),
      fadeOutMs: n(j['fadeOutMs']),
      keyframes: [
        if (j['keyframes'] is List)
          for (final k in j['keyframes'] as List)
            if (k is Map) Keyframe.fromJson(k.cast<String, Object?>()),
      ]..sort((a, b) => a.t.compareTo(b.t)),
      speedCurve: j['speedCurve'] as String?,
      duck: [
        if (j['duck'] is List)
          for (final p in j['duck'] as List)
            if (p is List && p.length == 2) ((p[0] as num).toInt(), (p[1] as num).toDouble()),
      ],
      chroma: j['chroma'] as String?,
      chromaSimilarity: (j['chromaSimilarity'] as num?)?.toDouble() ?? 0.12,
      chromaSoftness: (j['chromaSoftness'] as num?)?.toDouble() ?? 5,
    );
  }

  /// Kanal numarası: çift sayılar görüntü (0=V1, 2=V2, 4=V3), tek sayılar ses (1=A1, 3=A2, 5=A3).
  static const int videoTrack = 0;
  static const int audioTrack = 1;
  static const int maxTracksPerKind = 3;

  static bool isVideo(int track) => track.isEven;
  static String label(int track) => '${track.isEven ? 'V' : 'A'}${track ~/ 2 + 1}';

  bool get onVideoTrack => track.isEven;

  final String id;
  final String assetId;
  int track;
  int startMs;
  int inMs;
  int outMs;

  /// Ses seviyesi: 0 sessiz, 1 orijinal, 2 iki kat.
  double volume;
  bool muted;

  /// Oynatma hızı: 0.5 yavaş çekim, 2 iki kat hızlı. Çizelgedeki süre buna göre değişir.
  double speed;

  /// Giriş/çıkış geçişi (look.dart'taki kTransitions anahtarları) ve süreleri.
  String? inAnim;
  int inAnimMs;
  String? outAnim;
  int outAnimMs;

  /// Renk: hazır filtre ve ince ayarlar (−1..1).
  String? filter;
  double filterAmount;
  double brightness;
  double contrast;
  double saturation;
  double temperature;

  /// Dönüştürme (resim içinde resim): ölçek, kare merkezinden kayma (kare oranı, aşağı +) ve saydamlık.
  double tScale;
  double tX;
  double tY;
  double opacity;

  /// Ses için yumuşak açılma / kapanma (çizelge ms).
  int fadeInMs;
  int fadeOutMs;

  /// Anahtar kareler (klibin başına göre ms, sıralı). Boş değilse sabit dönüştürme değerlerinin yerine geçer.
  final List<Keyframe> keyframes;

  bool get hasTransform => keyframes.isNotEmpty || tScale != 1 || tX != 0 || tY != 0;

  /// [localMs] anındaki dönüştürme (anahtar kareler arasında doğrusal geçiş).
  TransformValue transformAt(int localMs) {
    if (keyframes.isEmpty) return (scale: tScale, x: tX, y: tY, opacity: opacity);
    final first = keyframes.first;
    final last = keyframes.last;
    Keyframe a = first, b = first;
    if (localMs <= first.t) {
      a = b = first;
    } else if (localMs >= last.t) {
      a = b = last;
    } else {
      for (var i = 0; i < keyframes.length - 1; i++) {
        if (localMs >= keyframes[i].t && localMs <= keyframes[i + 1].t) {
          a = keyframes[i];
          b = keyframes[i + 1];
          break;
        }
      }
    }
    final span = b.t - a.t;
    final p = span <= 0 ? 0.0 : (localMs - a.t) / span;
    double lerp(double u, double v) => u + (v - u) * p;
    return (
      scale: lerp(a.scale, b.scale),
      x: lerp(a.x, b.x),
      y: lerp(a.y, b.y),
      opacity: lerp(a.opacity, b.opacity).clamp(0.0, 1.0).toDouble(),
    );
  }

  double opacityAt(int localMs) => keyframes.isEmpty ? opacity : transformAt(localMs).opacity;

  /// Ses kazancı çarpanı (yumuşak açılma/kapanma).
  double fadeGainAt(int localMs) {
    var g = 1.0;
    if (fadeInMs > 0) g *= (localMs / fadeInMs).clamp(0.0, 1.0);
    if (fadeOutMs > 0) g *= ((durationMs - localMs) / fadeOutMs).clamp(0.0, 1.0);
    return g;
  }

  /// Eğri hız şablonu (speed_curve.dart); null ise sabit [speed].
  String? speedCurve;

  /// Otomatik ses kısma zarfı: (klip içi ms, kazanç) noktaları; boşsa etkisiz.
  final List<(int, double)> duck;

  /// Yeşil/mavi ekran silme: 'green' / 'blue' / null; benzerlik eşiği ve yumuşaklık.
  String? chroma;
  double chromaSimilarity;
  double chromaSoftness;

  List<double>? _table;
  String? _tableKey;

  /// Eğri hızlı klipler için birikimli zaman tablosu (önbellekli).
  List<double>? get _speedTable {
    final preset = speedCurveByKey(speedCurve);
    if (preset == null) return null;
    final key = '${preset.key}|$sourceLengthMs|$speed';
    if (_tableKey != key) {
      _table = buildSpeedTable(preset.points, sourceLengthMs, speed);
      _tableKey = key;
    }
    return _table;
  }

  int get sourceLengthMs => outMs - inMs;
  int get durationMs {
    final t = _speedTable;
    return t == null ? (sourceLengthMs / speed).round() : t.last.round();
  }

  /// Çizelgedeki bir anın kaynak dosyadaki karşılığı.
  int sourceAt(int timelineMs) {
    final local = timelineMs - startMs;
    final t = _speedTable;
    if (t == null) return inMs + (local * speed).round();
    final n = t.length - 1;
    if (local <= 0) return inMs + (local * speed).round();
    if (local >= t.last) return outMs + ((local - t.last) * speed).round();
    var lo = 0, hi = n;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (t[mid] <= local) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final span = t[lo + 1] - t[lo];
    final frac = span <= 0 ? 0.0 : (local - t[lo]) / span;
    return inMs + ((lo + frac) / n * sourceLengthMs).round();
  }

  /// Kaynak konumunun klip içindeki çizelge karşılığı (ms).
  int localAtSource(int sourceMs) {
    final t = _speedTable;
    if (t == null) return ((sourceMs - inMs) / speed).round();
    final n = t.length - 1;
    final u = ((sourceMs - inMs) / sourceLengthMs * n).clamp(0.0, n.toDouble());
    final i = u.floor().clamp(0, n - 1);
    return (t[i] + (u - i) * (t[i + 1] - t[i])).round();
  }

  /// Klip içi andaki oynatma hızı.
  double speedAtLocal(int localMs) {
    final preset = speedCurveByKey(speedCurve);
    if (preset == null || sourceLengthMs <= 0) return speed;
    final u = ((sourceAt(startMs + localMs) - inMs) / sourceLengthMs).clamp(0.0, 1.0);
    return curveSpeedAt(preset.points, u) * speed;
  }

  /// Otomatik ses kısma kazancı.
  double duckGainAt(int localMs) {
    if (duck.isEmpty) return 1;
    if (localMs <= duck.first.$1) return duck.first.$2;
    for (var i = 0; i < duck.length - 1; i++) {
      final a = duck[i];
      final b = duck[i + 1];
      if (localMs <= b.$1) {
        final span = b.$1 - a.$1;
        return span <= 0 ? b.$2 : a.$2 + (b.$2 - a.$2) * (localMs - a.$1) / span;
      }
    }
    return duck.last.$2;
  }
  int get endMs => startMs + durationMs;
  bool contains(int ms) => ms >= startMs && ms < endMs;

  TimelineClip copyWith({required String id, int? startMs, int? inMs, int? outMs}) => TimelineClip(
        id: id,
        assetId: assetId,
        track: track,
        startMs: startMs ?? this.startMs,
        inMs: inMs ?? this.inMs,
        outMs: outMs ?? this.outMs,
        volume: volume,
        muted: muted,
        speed: speed,
        inAnim: inAnim,
        inAnimMs: inAnimMs,
        outAnim: outAnim,
        outAnimMs: outAnimMs,
        filter: filter,
        filterAmount: filterAmount,
        brightness: brightness,
        contrast: contrast,
        saturation: saturation,
        temperature: temperature,
        tScale: tScale,
        tX: tX,
        tY: tY,
        opacity: opacity,
        fadeInMs: fadeInMs,
        fadeOutMs: fadeOutMs,
        keyframes: [for (final k in keyframes) k.copy()],
        speedCurve: speedCurve,
        duck: [...duck],
        chroma: chroma,
        chromaSimilarity: chromaSimilarity,
        chromaSoftness: chromaSoftness,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'assetId': assetId,
        'track': track,
        'startMs': startMs,
        'inMs': inMs,
        'outMs': outMs,
        'volume': volume,
        'muted': muted,
        'speed': speed,
        'inAnim': inAnim,
        'inAnimMs': inAnimMs,
        'outAnim': outAnim,
        'outAnimMs': outAnimMs,
        'filter': filter,
        'filterAmount': filterAmount,
        'brightness': brightness,
        'contrast': contrast,
        'saturation': saturation,
        'temperature': temperature,
        'tScale': tScale,
        'tX': tX,
        'tY': tY,
        'opacity': opacity,
        'fadeInMs': fadeInMs,
        'fadeOutMs': fadeOutMs,
        'keyframes': [for (final k in keyframes) k.toJson()],
        'speedCurve': speedCurve,
        'duck': [
          for (final p in duck) [p.$1, p.$2],
        ],
        'chroma': chroma,
        'chromaSimilarity': chromaSimilarity,
        'chromaSoftness': chromaSoftness,
      };
}
