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
    this.font = 'Poppins',
    this.shadow = true,
    this.strokeColor = 0xFF000000,
    this.strokeWidth = 0,
    this.letterSpacing = 0,
    this.uppercase = false,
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
      font: (j['font'] as String?) ?? 'Poppins',
      shadow: (j['shadow'] as bool?) ?? true,
      strokeColor: i(j['strokeColor'], 0xFF000000),
      strokeWidth: d(j['strokeWidth'], 0).clamp(0.0, 0.3).toDouble(),
      letterSpacing: d(j['letterSpacing'], 0).clamp(-0.1, 1.0).toDouble(),
      uppercase: (j['uppercase'] as bool?) ?? false,
    );
  }

  /// Şablon kataloğundan yeni yazı.
  factory TitleClip.template(String key, {required String id, required int startMs}) {
    final tpl = kTitleTemplates.firstWhere((t) => t.key == key, orElse: () => kTitleTemplates.first);
    return TitleClip.fromJson({...tpl.props, 'id': id, 'startMs': startMs, 'text': tpl.text});
  }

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
  int strokeColor;

  /// Kontur kalınlığı, yazı boyuna oranla (0 = yok).
  double strokeWidth;

  /// Harf aralığı, yazı boyuna oranla (em).
  double letterSpacing;
  bool uppercase;

  int get endMs => startMs + durationMs;
  bool contains(int ms) => ms >= startMs && ms < endMs;
  String get displayText => uppercase ? text.replaceAll('i', 'İ').toUpperCase() : text;
  String get firstLine {
    final line = text.split('\n').first.trim();
    return line.isEmpty ? '(boş yazı)' : line;
  }

  TitleClip copyWith({required String id, int? startMs}) =>
      TitleClip.fromJson({...toJson(), 'id': id, 'startMs': startMs ?? this.startMs});

  /// Bir şablonun görünümünü (metin, zaman ve konum hariç) bu yazıya uygular.
  void applyStyle(TitleTemplate tpl) {
    final keepText = text;
    final keepStart = startMs;
    final keepDuration = durationMs;
    final next = TitleClip.fromJson({...tpl.props, 'id': id});
    size = next.size;
    color = next.color;
    bgColor = next.bgColor;
    x = next.x;
    y = next.y;
    bold = next.bold;
    align = next.align;
    font = next.font;
    shadow = next.shadow;
    strokeColor = next.strokeColor;
    strokeWidth = next.strokeWidth;
    letterSpacing = next.letterSpacing;
    uppercase = next.uppercase;
    text = keepText;
    startMs = keepStart;
    durationMs = keepDuration;
  }

  /// Dışa aktarma motoruna giden ayarlar.
  Map<String, Object?> renderSpec() => {
        'text': displayText,
        'size': size,
        'color': color,
        'bg': bgColor,
        'x': x,
        'y': y,
        'bold': bold,
        'align': align,
        'font': font,
        'shadow': shadow,
        'strokeColor': strokeColor,
        'strokeWidth': strokeWidth,
        'letterSpacing': letterSpacing,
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
        'strokeColor': strokeColor,
        'strokeWidth': strokeWidth,
        'letterSpacing': letterSpacing,
        'uppercase': uppercase,
      };
}

class TitleTemplate {
  const TitleTemplate(this.key, this.name, this.group, this.text, this.props);

  final String key;
  final String name;
  final String group;
  final String text;
  final Map<String, Object?> props;
}

const List<String> kTitleGroups = ['Temel', 'Sosyal medya', 'Düğün', 'Sinematik', 'Altyazı', 'Alt bant'];

const List<TitleTemplate> kTitleTemplates = [
  // Temel
  TitleTemplate('baslik', 'Başlık', 'Temel', 'Başlık', {'size': 0.11, 'bold': true, 'durationMs': 3000}),
  TitleTemplate('sade', 'Sade', 'Temel', 'Metin', {'size': 0.07, 'shadow': true, 'durationMs': 3000}),
  TitleTemplate('kutulu', 'Kutulu', 'Temel', 'Yazı',
      {'size': 0.07, 'bold': true, 'bgColor': 0xE6111111, 'shadow': false, 'durationMs': 3000}),
  TitleTemplate('beyaz-kutu', 'Beyaz kutu', 'Temel', 'Yazı',
      {'size': 0.07, 'bold': true, 'color': 0xFF111111, 'bgColor': 0xFFFFFFFF, 'shadow': false, 'durationMs': 3000}),
  // Sosyal medya
  TitleTemplate('tiktok', 'TikTok konturlu', 'Sosyal medya', 'Bunu izle!', {
    'size': 0.085, 'bold': true, 'strokeWidth': 0.12, 'strokeColor': 0xFF000000, 'shadow': false, 'durationMs': 2500,
  }),
  TitleTemplate('reels-sari', 'Sarı vurgu', 'Sosyal medya', 'YENİ VİDEO', {
    'size': 0.09, 'font': 'Anton', 'color': 0xFFFFD84D, 'strokeWidth': 0.08, 'uppercase': true, 'shadow': false,
    'durationMs': 2500,
  }),
  TitleTemplate('komik', 'Çizgi roman', 'Sosyal medya', 'VAY BE!', {
    'size': 0.12, 'font': 'Bangers', 'color': 0xFFFFE14D, 'strokeWidth': 0.1, 'letterSpacing': 0.04,
    'uppercase': true, 'shadow': false, 'durationMs': 2000,
  }),
  TitleTemplate('neon', 'Neon', 'Sosyal medya', 'NEON', {
    'size': 0.13, 'font': 'Monoton', 'color': 0xFFFF5CC8, 'shadow': true, 'uppercase': true, 'durationMs': 3000,
  }),
  TitleTemplate('pembe-etiket', 'Pembe etiket', 'Sosyal medya', 'Takip et 💗', {
    'size': 0.06, 'bold': true, 'color': 0xFFFFFFFF, 'bgColor': 0xFFE84A8A, 'shadow': false, 'y': 0.85,
    'durationMs': 3000,
  }),
  TitleTemplate('eglenceli', 'Pacifico', 'Sosyal medya', 'Merhaba!', {
    'size': 0.1, 'font': 'Pacifico', 'color': 0xFFFFFFFF, 'shadow': true, 'durationMs': 3000,
  }),
  // Düğün
  TitleTemplate('dugun', 'Klasik düğün', 'Düğün', 'Ayşe & Mehmet\n12 Haziran 2027', {
    'size': 0.075, 'font': 'DMSerifDisplay', 'color': 0xFFF3E3C3, 'durationMs': 5000,
  }),
  TitleTemplate('dugun-script', 'El yazısı isimler', 'Düğün', 'Ayşe & Mehmet', {
    'size': 0.14, 'font': 'GreatVibes', 'color': 0xFFF6E7C8, 'shadow': true, 'durationMs': 5000,
  }),
  TitleTemplate('dugun-altin', 'Altın Cinzel', 'Düğün', 'SONSUZA DEK', {
    'size': 0.07, 'font': 'CinzelDecorative', 'bold': true, 'color': 0xFFE2C275, 'letterSpacing': 0.15,
    'durationMs': 5000,
  }),
  TitleTemplate('dugun-davet', 'Davetiye', 'Düğün', 'Bizi mutlu günümüzde\nyalnız bırakmayın', {
    'size': 0.055, 'font': 'Parisienne', 'color': 0xFFFFFFFF, 'shadow': true, 'durationMs': 5000,
  }),
  TitleTemplate('kina', 'Kına gecesi', 'Düğün', 'Kına Gecesi', {
    'size': 0.13, 'font': 'AlexBrush', 'color': 0xFFE8B4B8, 'shadow': true, 'durationMs': 5000,
  }),
  // Sinematik
  TitleTemplate('sinema', 'Film başlığı', 'Sinematik', 'KARANLIK ODA', {
    'size': 0.09, 'font': 'BebasNeue', 'letterSpacing': 0.35, 'uppercase': true, 'shadow': false,
    'durationMs': 4000,
  }),
  TitleTemplate('sinema-ince', 'Belgesel', 'Sinematik', 'Yozgat, 2026', {
    'size': 0.05, 'font': 'Poppins', 'letterSpacing': 0.25, 'uppercase': true, 'shadow': true, 'y': 0.9,
    'durationMs': 4000,
  }),
  TitleTemplate('fragman', 'Fragman', 'Sinematik', 'YAKINDA', {
    'size': 0.16, 'font': 'Anton', 'color': 0xFFFFFFFF, 'letterSpacing': 0.05, 'uppercase': true,
    'durationMs': 2500,
  }),
  TitleTemplate('daktilo', 'Daktilo', 'Sinematik', 'Bir zamanlar...', {
    'size': 0.06, 'font': 'SpecialElite', 'color': 0xFFEDE6D6, 'durationMs': 4000,
  }),
  TitleTemplate('zarif', 'Zarif serif', 'Sinematik', 'Bölüm Bir', {
    'size': 0.09, 'font': 'AbrilFatface', 'color': 0xFFFFFFFF, 'durationMs': 4000,
  }),
  // Altyazı
  TitleTemplate('altyazi', 'Altyazı', 'Altyazı', 'Altyazı metni', {
    'size': 0.055, 'y': 0.92, 'shadow': true, 'durationMs': 3000,
  }),
  TitleTemplate('altyazi-kutu', 'Kutulu altyazı', 'Altyazı', 'Altyazı metni', {
    'size': 0.05, 'y': 0.92, 'bgColor': 0xB3000000, 'shadow': false, 'durationMs': 3000,
  }),
  TitleTemplate('altyazi-sari', 'Sarı altyazı', 'Altyazı', 'Altyazı metni', {
    'size': 0.055, 'y': 0.92, 'color': 0xFFFFE14D, 'strokeWidth': 0.06, 'shadow': false, 'durationMs': 3000,
  }),
  // Alt bant
  TitleTemplate('altbant', 'Alt bant', 'Alt bant', 'Ad Soyad\nUnvan', {
    'size': 0.05, 'x': 0.05, 'y': 0.86, 'align': 'left', 'bgColor': 0xB3000000, 'shadow': false,
    'durationMs': 4000,
  }),
  TitleTemplate('altbant-beyaz', 'Beyaz alt bant', 'Alt bant', 'Ad Soyad\nUnvan', {
    'size': 0.05, 'x': 0.05, 'y': 0.86, 'align': 'left', 'color': 0xFF111111, 'bgColor': 0xF2FFFFFF,
    'bold': true, 'shadow': false, 'durationMs': 4000,
  }),
  TitleTemplate('altbant-haber', 'Haber bandı', 'Alt bant', 'SON DAKİKA', {
    'size': 0.055, 'x': 0.05, 'y': 0.88, 'align': 'left', 'color': 0xFFFFFFFF, 'bgColor': 0xFFC62828,
    'font': 'ArchivoBlack', 'uppercase': true, 'shadow': false, 'durationMs': 4000,
  }),
];
