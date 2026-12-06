import 'dart:math' as math;

import 'timeline_clip.dart';

/// Kesimlerde kullanılan geçişler. Bir geçiş, klibin bitişine (çıkış) ve
/// sonraki klibin başlangıcına (giriş) aynı türle uygulanır.
class TransitionType {
  const TransitionType(this.key, this.name, this.icon);

  final String key;
  final String name;

  /// Material ikon kod noktası (galeri için).
  final int icon;
}

const List<TransitionType> kTransitions = [
  TransitionType('dissolve', 'Çapraz geçiş', 0),
  TransitionType('fade_black', 'Siyaha karar', 0xe3ab),
  TransitionType('fade_white', 'Beyaza aç', 0xe430),
  TransitionType('flash', 'Flaş', 0xe3e7),
  TransitionType('zoom_in', 'Yakınlaş', 0xe8ff),
  TransitionType('zoom_out', 'Uzaklaş', 0xe900),
  TransitionType('slide_left', 'Sola kaydır', 0xe5c4),
  TransitionType('slide_right', 'Sağa kaydır', 0xe5c8),
  TransitionType('slide_up', 'Yukarı kaydır', 0xe5d8),
  TransitionType('slide_down', 'Aşağı kaydır', 0xe5db),
];

String transitionName(String? key) {
  for (final t in kTransitions) {
    if (t.key == key) return t.name;
  }
  return 'Yok';
}

/// Bir anın görünüm ayarları: ölçek, kaydırma (kare oranı, aşağı +), siyah/beyaz örtü.
class ClipLook {
  const ClipLook({this.scale = 1, this.dx = 0, this.dy = 0, this.black = 0, this.white = 0});

  final double scale;
  final double dx;
  final double dy;
  final double black;
  final double white;

  bool get isIdentity => scale == 1 && dx == 0 && dy == 0 && black == 0 && white == 0;
}

double _ease(double p) => p < 0.5 ? 4 * p * p * p : 1 - math.pow(-2 * p + 2, 3) / 2;

/// [localMs]: klibin başından geçen süre (çizelge zamanı). Kotlin'deki ClipEffects ile birebir aynı formül.
ClipLook lookAt({
  required int localMs,
  required int durationMs,
  String? inType,
  int inMs = 0,
  String? outType,
  int outMs = 0,
}) {
  var scale = 1.0, dx = 0.0, dy = 0.0, black = 0.0, white = 0.0;
  void apply(String type, double p, bool entering) {
    switch (type) {
      case 'fade_black':
        black = math.max(black, p);
      case 'fade_white':
      case 'flash':
        white = math.max(white, p);
      case 'zoom_in':
        scale *= 1 + 0.6 * p;
      case 'zoom_out':
        scale *= 1 - 0.4 * p;
      case 'slide_left':
        dx += entering ? p : -p;
      case 'slide_right':
        dx += entering ? -p : p;
      case 'slide_up':
        dy += entering ? p : -p;
      case 'slide_down':
        dy += entering ? -p : p;
    }
  }

  if (inType != null && inMs > 0 && localMs < inMs) {
    apply(inType, _ease(1 - localMs / inMs), true);
  }
  final left = durationMs - localMs;
  if (outType != null && outMs > 0 && left < outMs) {
    apply(outType, _ease(1 - left / outMs), false);
  }
  return ClipLook(scale: scale, dx: dx, dy: dy, black: black, white: white);
}

ClipLook clipLookAt(TimelineClip c, int timelineMs) => lookAt(
      localMs: timelineMs - c.startMs,
      durationMs: c.durationMs,
      inType: c.inAnim,
      inMs: c.inAnimMs,
      outType: c.outAnim,
      outMs: c.outAnimMs,
    );

// ---------------------------------------------------------------- Renk

/// Hazır filtre: ayarların bir bileşimi.
class FilterPreset {
  const FilterPreset(this.key, this.name, this.adj);

  final String key;
  final String name;

  /// brightness, contrast, saturation, temperature (−1..1), sepia/grayscale (0..1)
  final Map<String, double> adj;
}

const List<FilterPreset> kFilters = [
  FilterPreset('sinematik', 'Sinematik', {'contrast': 0.25, 'saturation': -0.2, 'temperature': -0.25, 'brightness': -0.05}),
  FilterPreset('dugun', 'Sıcak düğün', {'temperature': 0.35, 'saturation': 0.1, 'brightness': 0.05, 'contrast': 0.05}),
  FilterPreset('altin', 'Altın saat', {'temperature': 0.6, 'saturation': 0.2, 'contrast': 0.1}),
  FilterPreset('canli', 'Canlı', {'saturation': 0.45, 'contrast': 0.2}),
  FilterPreset('soguk', 'Soğuk', {'temperature': -0.55, 'saturation': -0.05}),
  FilterPreset('soluk', 'Soluk film', {'contrast': -0.3, 'saturation': -0.25, 'brightness': 0.08, 'temperature': 0.1}),
  FilterPreset('vintage', 'Vintage', {'sepia': 0.55, 'contrast': -0.1, 'brightness': 0.03}),
  FilterPreset('sb', 'Siyah-beyaz', {'grayscale': 1}),
  FilterPreset('noir', 'Noir', {'grayscale': 1, 'contrast': 0.45, 'brightness': -0.08}),
  FilterPreset('pastel', 'Pastel', {'saturation': -0.3, 'brightness': 0.12, 'contrast': -0.2, 'temperature': 0.1}),
  FilterPreset('gece', 'Gece', {'temperature': -0.7, 'brightness': -0.15, 'saturation': -0.3, 'contrast': 0.1}),
  FilterPreset('dram', 'Dram', {'contrast': 0.5, 'saturation': -0.35, 'brightness': -0.05}),
];

String filterName(String? key) {
  for (final f in kFilters) {
    if (f.key == key) return f.name;
  }
  return 'Yok';
}

typedef Mat = List<double>; // 4x5 satır düzeninde (Flutter ColorFilter.matrix), ofset 0–255.

Mat _identity() => [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0];

Mat _mul(Mat a, Mat b) {
  // a ∘ b: önce b, sonra a.
  final out = List<double>.filled(20, 0);
  for (var r = 0; r < 4; r++) {
    for (var c = 0; c < 5; c++) {
      var v = c == 4 ? a[r * 5 + 4] : 0.0;
      for (var k = 0; k < 4; k++) {
        v += a[r * 5 + k] * (c == 4 ? b[k * 5 + 4] : b[k * 5 + c]);
      }
      out[r * 5 + c] = v;
    }
  }
  return out;
}

Mat _saturation(double s) {
  const lr = 0.2126, lg = 0.7152, lb = 0.0722;
  final i = 1 - s;
  return [
    lr * i + s, lg * i, lb * i, 0, 0,
    lr * i, lg * i + s, lb * i, 0, 0,
    lr * i, lg * i, lb * i + s, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

Mat _contrast(double c) {
  final o = 127.5 * (1 - c);
  return [c, 0, 0, 0, o, 0, c, 0, 0, o, 0, 0, c, 0, o, 0, 0, 0, 1, 0];
}

Mat _brightness(double b) {
  final o = b * 0.35 * 255;
  return [1, 0, 0, 0, o, 0, 1, 0, 0, o, 0, 0, 1, 0, o, 0, 0, 0, 1, 0];
}

Mat _temperature(double t) => [1 + 0.15 * t, 0, 0, 0, 0, 0, 1 + 0.02 * t, 0, 0, 0, 0, 0, 1 - 0.15 * t, 0, 0, 0, 0, 0, 1, 0];

Mat _sepia(double k) {
  final s = <double>[0.393, 0.769, 0.189, 0, 0, 0.349, 0.686, 0.168, 0, 0, 0.272, 0.534, 0.131, 0, 0, 0, 0, 0, 1, 0];
  final id = _identity();
  return [for (var i = 0; i < 20; i++) id[i] * (1 - k) + s[i] * k];
}

/// Klibin filtre + ayarlarından tek renk matrisi; değişiklik yoksa null.
Mat? colorMatrixFor(TimelineClip c) {
  final adj = <String, double>{};
  for (final f in kFilters) {
    if (f.key == c.filter) {
      f.adj.forEach((k, v) => adj[k] = v * c.filterAmount);
    }
  }
  void add(String k, double v) => adj[k] = (adj[k] ?? 0) + v;
  add('brightness', c.brightness);
  add('contrast', c.contrast);
  add('saturation', c.saturation);
  add('temperature', c.temperature);
  final key = _chromaMatrix(c);
  if (adj.values.every((v) => v.abs() < 0.001)) return key;

  var m = key ?? _identity();
  final gray = (adj['grayscale'] ?? 0).clamp(0.0, 1.0);
  final sat = (1 + (adj['saturation'] ?? 0)) * (1 - gray);
  m = _mul(_saturation(sat.clamp(0.0, 3.0).toDouble()), m);
  if ((adj['sepia'] ?? 0) > 0) m = _mul(_sepia(adj['sepia']!.clamp(0.0, 1.0).toDouble()), m);
  if ((adj['temperature'] ?? 0) != 0) m = _mul(_temperature(adj['temperature']!), m);
  if ((adj['contrast'] ?? 0) != 0) m = _mul(_contrast((1 + adj['contrast']!).clamp(0.0, 3.0).toDouble()), m);
  if ((adj['brightness'] ?? 0) != 0) m = _mul(_brightness(adj['brightness']!), m);
  return m;
}


/// Yeşil/mavi ekran: saydamlık = 1 + yumuşaklık × (eşik − (anahtar renk − diğer iki rengin ortalaması)).
/// Renk ayarları bu matrisin üstüne uygulanır; saydamlık özgün renklere göre hesaplanır.
Mat? _chromaMatrix(TimelineClip c) {
  if (c.chroma == null) return null;
  final s = c.chromaSoftness;
  final offset = 255 * (1 + s * c.chromaSimilarity);
  final alpha = c.chroma == 'blue' ? <double>[0.5 * s, 0.5 * s, -s, 0, offset] : <double>[0.5 * s, -s, 0.5 * s, 0, offset];
  return [1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, ...alpha];
}
