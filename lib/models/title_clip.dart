/// Yazı kanalındaki (T1) bir metin.
///
/// Konum [x] ve [y] 0–1 arasıdır ve yazı kutusunu karenin içinde hizalar:
/// sol kenar = (genişlik − kutu genişliği) × x, üst kenar = (yükseklik − kutu yüksekliği) × y.
/// Böylece yazı hiçbir konumda karenin dışına taşmaz. Önizleme ve dışa aktarma aynı formülü kullanır.
class TitleClip {
  TitleClip({
    required this.id,
    required this.text,
    required this.startMs,
    required this.durationMs,
    this.size = 0.08,
    this.color = 0xFFFFFFFF,
    this.bgColor = 0,
    this.x = 0.5,
    this.y = 0.5,
    this.bold = false,
    this.align = 'center',
    this.font = 'sans',
    this.shadow = true,
  });

  factory TitleClip.fromJson(Map<String, Object?> j) {
    double d(Object? v, double f) => v is num ? v.toDouble() : f;
    int i(Object? v, int f) => v is num ? v.toInt() : f;
    return TitleClip(
      id: j['id']! as String,
      text: (j['text'] as String?) ?? '',
      startMs: i(j['startMs'], 0),
      durationMs: i(j['durationMs'], 3000).clamp(100, 1 << 30).toInt(),
      size: d(j['size'], 0.08).clamp(0.02, 0.4).toDouble(),
      color: i(j['color'], 0xFFFFFFFF),
      bgColor: i(j['bgColor'], 0),
      x: d(j['x'], 0.5).clamp(0.0, 1.0).toDouble(),
      y: d(j['y'], 0.5).clamp(0.0, 1.0).toDouble(),
      bold: (j['bold'] as bool?) ?? false,
      align: (j['align'] as String?) ?? 'center',
      font: (j['font'] as String?) ?? 'sans',
      shadow: (j['shadow'] as bool?) ?? true,
    );
  }

  /// Hazır şablonlar.
  factory TitleClip.template(String key, {required String id, required int startMs}) {
    final t = TitleClip(id: id, text: 'Başlık', startMs: startMs, durationMs: 3000);
    switch (key) {
      case 'altyazi':
        t
          ..text = 'Altyazı metni'
          ..size = 0.055
          ..y = 0.92;
      case 'altbant':
        t
          ..text = 'Ad Soyad\nUnvan'
          ..size = 0.05
          ..x = 0.05
          ..y = 0.86
          ..align = 'left'
          ..bgColor = 0xB3000000
          ..shadow = false
          ..durationMs = 4000;
      case 'dugun':
        t
          ..text = 'Ayşe & Mehmet\n12 Haziran 2027'
          ..size = 0.08
          ..font = 'serif'
          ..color = 0xFFF3E3C3
          ..durationMs = 5000;
      case 'kutulu':
        t
          ..text = 'Yazı'
          ..size = 0.07
          ..bold = true
          ..bgColor = 0xE6111111
          ..shadow = false;
      default:
        t
          ..size = 0.11
          ..bold = true;
    }
    return t;
  }

  static const List<(String, String)> templates = [
    ('baslik', 'Başlık'),
    ('altyazi', 'Altyazı'),
    ('altbant', 'Alt bant (isim / unvan)'),
    ('dugun', 'Düğün yazısı'),
    ('kutulu', 'Kutulu yazı'),
  ];

  final String id;
  String text;
  int startMs;
  int durationMs;
  double size;
  int color;
  int bgColor;
  double x;
  double y;
  bool bold;
  String align;
  String font;
  bool shadow;

  int get endMs => startMs + durationMs;
  bool contains(int ms) => ms >= startMs && ms < endMs;
  String get firstLine {
    final line = text.split('\n').first.trim();
    return line.isEmpty ? '(boş yazı)' : line;
  }

  TitleClip copyWith({required String id, int? startMs}) =>
      TitleClip.fromJson({...toJson(), 'id': id, 'startMs': startMs ?? this.startMs});

  /// Dışa aktarma motoruna giden ayarlar.
  Map<String, Object?> renderSpec() => {
        'text': text,
        'size': size,
        'color': color,
        'bg': bgColor,
        'x': x,
        'y': y,
        'bold': bold,
        'align': align,
        'font': font,
        'shadow': shadow,
      };

  Map<String, Object?> toJson() => {
        'id': id,
        'text': text,
        'startMs': startMs,
        'durationMs': durationMs,
        'size': size,
        'color': color,
        'bgColor': bgColor,
        'x': x,
        'y': y,
        'bold': bold,
        'align': align,
        'font': font,
        'shadow': shadow,
      };
}
