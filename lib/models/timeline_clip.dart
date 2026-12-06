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
  });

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

  bool get hasTransform => tScale != 1 || tX != 0 || tY != 0;

  int get sourceLengthMs => outMs - inMs;
  int get durationMs => (sourceLengthMs / speed).round();

  /// Çizelgedeki bir anın kaynak dosyadaki karşılığı.
  int sourceAt(int timelineMs) => inMs + ((timelineMs - startMs) * speed).round();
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
      };
}
