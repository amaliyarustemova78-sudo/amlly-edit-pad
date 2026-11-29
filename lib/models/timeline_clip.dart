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
    );
  }

  static const int videoTrack = 0;
  static const int audioTrack = 1;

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
      };
}
