/// Uygulamaya gömülü yazı tipleri (hepsi Türkçe karakterleri destekler).
/// [family] hem Flutter'daki yazı tipi adı hem de Kotlin tarafındaki anahtardır.
class AppFont {
  const AppFont(this.family, this.label, this.group);

  final String family;
  final String label;
  final String group;
}

const List<AppFont> kFonts = [
  AppFont('Poppins', 'Poppins', 'Modern'),
  AppFont('BebasNeue', 'Bebas Neue', 'Sinematik'),
  AppFont('Anton', 'Anton', 'Sinematik'),
  AppFont('ArchivoBlack', 'Archivo Black', 'Modern'),
  AppFont('Righteous', 'Righteous', 'Modern'),
  AppFont('DMSerifDisplay', 'DM Serif', 'Zarif'),
  AppFont('CinzelDecorative', 'Cinzel', 'Zarif'),
  AppFont('AbrilFatface', 'Abril Fatface', 'Zarif'),
  AppFont('GreatVibes', 'Great Vibes', 'El yazısı'),
  AppFont('Allura', 'Allura', 'El yazısı'),
  AppFont('AlexBrush', 'Alex Brush', 'El yazısı'),
  AppFont('Parisienne', 'Parisienne', 'El yazısı'),
  AppFont('Sacramento', 'Sacramento', 'El yazısı'),
  AppFont('KaushanScript', 'Kaushan', 'El yazısı'),
  AppFont('Pacifico', 'Pacifico', 'Eğlenceli'),
  AppFont('Lobster', 'Lobster', 'Eğlenceli'),
  AppFont('Bangers', 'Bangers', 'Eğlenceli'),
  AppFont('Monoton', 'Monoton', 'Eğlenceli'),
  AppFont('SpecialElite', 'Daktilo', 'Eğlenceli'),
];

/// Eski projelerdeki 'sans' / 'serif' / 'mono' değerleri de desteklenir.
String? fontFamilyFor(String font) => switch (font) {
      'sans' => null,
      'serif' => 'serif',
      'mono' => 'monospace',
      _ => font,
    };

String fontLabel(String font) {
  for (final f in kFonts) {
    if (f.family == font) return f.label;
  }
  return switch (font) { 'serif' => 'Tırnaklı', 'mono' => 'Daktilo', _ => 'Sistem' };
}
