/// Eğri hız şablonları (CapCut "Eğri hız" benzeri).
/// Noktalar: (u, hız); u kaynak klibin 0–1 arası konumu. Aradaki hız doğrusal değişir.
class SpeedCurvePreset {
  const SpeedCurvePreset(this.key, this.name, this.points);

  final String key;
  final String name;
  final List<(double, double)> points;
}

const List<SpeedCurvePreset> kSpeedCurves = [
  SpeedCurvePreset('montaj', 'Montaj', [(0, 1), (0.35, 1), (0.45, 4), (0.55, 4), (0.65, 0.6), (1, 1)]),
  SpeedCurvePreset('kahraman', 'Kahraman', [(0, 2), (0.4, 2), (0.5, 0.25), (0.6, 0.25), (0.7, 2), (1, 2)]),
  SpeedCurvePreset('mermi', 'Mermi', [(0, 3), (0.45, 3), (0.5, 0.2), (0.55, 0.2), (0.6, 3), (1, 3)]),
  SpeedCurvePreset('flas-giris', 'Flaş giriş', [(0, 5), (0.3, 5), (0.45, 1), (1, 1)]),
  SpeedCurvePreset('flas-cikis', 'Flaş çıkış', [(0, 1), (0.55, 1), (0.7, 5), (1, 5)]),
  SpeedCurvePreset('atlama', 'Atlamalı', [(0, 1), (0.2, 1), (0.25, 5), (0.45, 5), (0.5, 1), (0.7, 1), (0.75, 5), (1, 5)]),
  SpeedCurvePreset('yavas-baslangic', 'Yavaş başla', [(0, 0.3), (0.5, 1), (1, 1.6)]),
  SpeedCurvePreset('yavas-bitis', 'Yavaş bitir', [(0, 1.6), (0.5, 1), (1, 0.3)]),
  SpeedCurvePreset('nabiz', 'Nabız', [(0, 1), (0.15, 3), (0.3, 1), (0.45, 3), (0.6, 1), (0.75, 3), (0.9, 1), (1, 1)]),
];

SpeedCurvePreset? speedCurveByKey(String? key) {
  for (final c in kSpeedCurves) {
    if (c.key == key) return c;
  }
  return null;
}

/// Eğrinin u konumundaki hızı.
double curveSpeedAt(List<(double, double)> pts, double u) {
  if (u <= pts.first.$1) return pts.first.$2;
  for (var i = 0; i < pts.length - 1; i++) {
    final a = pts[i];
    final b = pts[i + 1];
    if (u <= b.$1) {
      final span = b.$1 - a.$1;
      final p = span <= 0 ? 0.0 : (u - a.$1) / span;
      return a.$2 + (b.$2 - a.$2) * p;
    }
  }
  return pts.last.$2;
}

/// Kaynak uzunluğu [sourceMs] olan klip için birikimli çizelge zamanı tablosu (n+1 değer, ms).
List<double> buildSpeedTable(List<(double, double)> pts, int sourceMs, double multiplier, {int n = 128}) {
  final table = List<double>.filled(n + 1, 0);
  final step = sourceMs / n;
  for (var i = 0; i < n; i++) {
    final s = (curveSpeedAt(pts, (i + 0.5) / n) * multiplier).clamp(0.05, 32.0);
    table[i + 1] = table[i] + step / s;
  }
  return table;
}
