import 'dart:convert';

import 'package:amlly_edit_pad/core/format.dart';
import 'package:amlly_edit_pad/models/media_asset.dart';
import 'package:amlly_edit_pad/models/project_doc.dart';
import 'package:amlly_edit_pad/models/timeline_clip.dart';
import 'package:amlly_edit_pad/services/export_service.dart';
import 'package:amlly_edit_pad/models/title_clip.dart';
import 'package:amlly_edit_pad/models/look.dart';
import 'package:amlly_edit_pad/models/render_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Biçimlendirme', () {
    test('süre', () {
      expect(formatDuration(null), '--:--');
      expect(formatDuration(65000), '01:05');
      expect(formatDuration(3723000), '1:02:03');
    });
    test('zaman kodu', () {
      expect(formatTimecode(1500, fps: 30), '00:00:01:15');
    });
    test('boyut', () {
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1536), '1,5 KB');
      expect(formatBytes(1024 * 1024 * 250), '250 MB');
    });
    test('en-boy', () {
      expect(formatAspect(1920, 1080), '16:9');
      expect(formatAspect(1080, 1920), '9:16');
      expect(formatAspect(1000, 1000), '1:1');
      expect(parseAspect('9:16'), closeTo(0.5625, 1e-9));
    });
    test('kare hızı', () {
      expect(formatFrameRate(30), '30 fps');
      expect(formatFrameRate(29.97), '29,97 fps');
    });
  });

  group('Proje kaydı', () {
    test('JSON gidiş-dönüş', () {
      final doc = ProjectDoc.empty();
      doc.media.add(MediaAsset(
        id: 'a1',
        uri: 'content://x/1',
        name: 'klip.mp4',
        kind: MediaKind.video,
        importedAt: DateTime(2026, 11, 23),
        durationMs: 12000,
        width: 1920,
        height: 1080,
        frameRate: 29.97,
        rotation: 90,
      ));
      doc.clips.add(TimelineClip(id: 'k1', assetId: 'a1', track: 0, startMs: 1000, inMs: 500, outMs: 4500));
      doc.layout['sol'] = 0.3;
      doc.aspect = '9:16';
      final back = ProjectDoc.fromJson(jsonDecode(jsonEncode(doc.toJson())) as Map<String, Object?>);
      expect(back.media.single.displayWidth, 1080);
      expect(back.media.single.frameRate, 29.97);
      expect(back.layout['sol'], 0.3);
      expect(back.aspect, '9:16');
      expect(back.clips.single.endMs, 5000);
      expect(back.clips.single.contains(4999), isTrue);
      expect(back.clips.single.contains(5000), isFalse);
    });

    test('bozuk medya kaydı atlanır', () {
      final back = ProjectDoc.fromJson({
        'media': [
          {'bozuk': true},
          {'id': 'b', 'uri': 'u', 'name': 'n', 'kind': 'audio'},
        ],
      });
      expect(back.media.length, 1);
      expect(back.media.first.kind, MediaKind.audio);
    });

    test('tür tespiti', () {
      expect(mediaKindFrom('video/mp4', 'a'), MediaKind.video);
      expect(mediaKindFrom(null, 'muzik.MP3'), MediaKind.audio);
      expect(mediaKindFrom('', 'foto.jpeg'), MediaKind.image);
    });
  });

  group('Dışa aktarma', () {
    test('çıkış boyutu', () {
      expect(outputSize('16:9', 1080), (1920, 1080));
      expect(outputSize('9:16', 1080), (1080, 1920));
      expect(outputSize('1:1', 720), (720, 720));
    });

    test('parçalar ve boşluklar', () {
      final asset = MediaAsset(
        id: 'a', uri: 'content://v', name: 'v.mp4', kind: MediaKind.video, importedAt: DateTime(2026), durationMs: 10000);
      final clips = [
        TimelineClip(id: '1', assetId: 'a', track: 0, startMs: 1000, inMs: 0, outMs: 3000),
        TimelineClip(id: '2', assetId: 'a', track: 0, startMs: 5000, inMs: 2000, outMs: 6000),
      ];
      final segs = buildSegments(clips: clips, track: 0, fromMs: 0, toMs: 9000, assetOf: (_) => asset);
      expect(segs.map((s) => s['type']).toList(), ['gap', 'clip', 'gap', 'clip']);
      expect(segs[0]['durationMs'], 1000);
      expect(segs[2]['durationMs'], 1000);

      final part = buildSegments(clips: clips, track: 0, fromMs: 2000, toMs: 6000, assetOf: (_) => asset);
      expect(part.first['inMs'], 1000);
      expect(part.last['outMs'], 3000);
    });
  });

  test('hız süreyi değiştirir', () {
    final c = TimelineClip(id: 'x', assetId: 'a', track: 0, startMs: 1000, inMs: 0, outMs: 4000, speed: 2);
    expect(c.durationMs, 2000);
    expect(c.endMs, 3000);
    expect(c.sourceAt(2000), 2000);
    final back = TimelineClip.fromJson(c.toJson());
    expect(back.speed, 2);
    expect(back.volume, 1);
  });

  test('çapraz geçiş planı', () {
    final asset = MediaAsset(
        id: 'a', uri: 'content://v', name: 'v.mp4', kind: MediaKind.video, importedAt: DateTime(2026), durationMs: 20000);
    final a = TimelineClip(id: '1', assetId: 'a', track: 0, startMs: 0, inMs: 0, outMs: 4000)
      ..outAnim = 'dissolve'
      ..outAnimMs = 1000;
    final b = TimelineClip(id: '2', assetId: 'a', track: 0, startMs: 4000, inMs: 5000, outMs: 9000)
      ..inAnim = 'dissolve'
      ..inAnimMs = 1000;
    final v2 = TimelineClip(id: '3', assetId: 'a', track: 2, startMs: 1000, inMs: 0, outMs: 2000, tScale: 0.35);
    final plan = buildPlan([a, b, v2], (_) => asset);
    expect(plan.map((l) => l.key).toList(), ['v0', 'v0d', 'v2']);
    final d = plan[1].items.single;
    expect(d.startMs, 3000);
    expect(d.sourceStartMs, 4000);
    expect(d.alphaAt(3500), closeTo(0.5, 0.01));
    final segs = segmentsFor(plan[2], fromMs: 0, toMs: 9000, assetOf: (_) => asset);
    expect(segs.map((s) => s['type']).toList(), ['gap', 'clip', 'gap']);
    expect((segs[1]['pip'] as Map)['scale'], 0.35);
    final sched = scheduleFor(plan[1], fromMs: 0, toMs: 9000);
    expect(sched.single['a0'], 0);
    expect(sched.single['a1'], 1);
    expect(TimelineClip.label(2), 'V2');
    expect(TimelineClip.label(3), 'A2');
  });

  test('geçiş ve renk', () {
    final mid = lookAt(localMs: 750, durationMs: 1000, outType: 'fade_black', outMs: 500);
    expect(mid.black, closeTo(0.5, 0.01));
    expect(lookAt(localMs: 100, durationMs: 1000, outType: 'fade_black', outMs: 500).isIdentity, isTrue);
    final start = lookAt(localMs: 0, durationMs: 1000, inType: 'slide_left', inMs: 500);
    expect(start.dx, closeTo(1, 0.001));
    final plain = TimelineClip(id: 'p', assetId: 'a', track: 0, startMs: 0, inMs: 0, outMs: 1000);
    expect(colorMatrixFor(plain), isNull);
    plain.filter = 'sb';
    final m = colorMatrixFor(plain)!;
    expect(m[0], closeTo(m[5], 1e-9));
    expect(kTitleTemplates.map((t) => t.key).toSet().length, kTitleTemplates.length);
    final up = TitleClip.template('sinema', id: 'x', startMs: 0)..text = 'şiir';
    expect(up.displayText, 'ŞİİR');
  });

  test('anahtar kare ve yumuşak geçiş', () {
    final c = TimelineClip(id: 'k', assetId: 'a', track: 2, startMs: 0, inMs: 0, outMs: 4000)
      ..keyframes.addAll([Keyframe(t: 0, scale: 1, opacity: 0), Keyframe(t: 2000, scale: 0.5, x: 0.4, opacity: 1)])
      ..fadeInMs = 1000
      ..fadeOutMs = 1000;
    final mid = c.transformAt(1000);
    expect(mid.scale, closeTo(0.75, 1e-9));
    expect(mid.x, closeTo(0.2, 1e-9));
    expect(c.transformAt(3000).scale, 0.5);
    expect(c.opacityAt(500), closeTo(0.25, 1e-9));
    expect(c.fadeGainAt(500), closeTo(0.5, 1e-9));
    expect(c.fadeGainAt(3500), closeTo(0.5, 1e-9));
    final back = TimelineClip.fromJson(c.toJson());
    expect(back.keyframes.length, 2);
    expect(back.fadeOutMs, 1000);
    final plan = buildPlan([c], (_) => MediaAsset(
        id: 'a', uri: 'u', name: 'n', kind: MediaKind.video, importedAt: DateTime(2026), durationMs: 9000));
    final sched = scheduleFor(plan.single, fromMs: 0, toMs: 4000);
    expect(sched.length, 2);
    expect(sched.first['a0'], 0);
    expect(sched.first['a1'], 1);
  });

  test('eğri hız, kısma zarfı, kroma', () {
    final c = TimelineClip(id: 'h', assetId: 'a', track: 0, startMs: 1000, inMs: 0, outMs: 10000, speedCurve: 'kahraman');
    // Kahraman: çoğunlukla 2x, ortada 0,25x yavaş çekim → süre 5 sn'den uzun, 40 sn'den kısa.
    expect(c.durationMs, greaterThan(5000));
    expect(c.durationMs, lessThan(40000));
    expect(c.sourceAt(1000), 0);
    expect((c.sourceAt(c.endMs) - 10000).abs(), lessThan(20));
    final mid = c.sourceAt(1000 + c.durationMs ~/ 3);
    expect((c.localAtSource(mid) - c.durationMs ~/ 3).abs(), lessThan(30));
    expect(c.speedAtLocal(0), closeTo(2, 0.01));
    final back = TimelineClip.fromJson(c.toJson());
    expect(back.durationMs, c.durationMs);

    final d = TimelineClip(id: 'd', assetId: 'a', track: 1, startMs: 0, inMs: 0, outMs: 4000)
      ..duck.addAll([(0, 1.0), (1000, 1.0), (1200, 0.25), (3000, 0.25), (3200, 1.0)]);
    expect(d.duckGainAt(500), 1);
    expect(d.duckGainAt(2000), 0.25);
    expect(d.duckGainAt(1100), closeTo(0.625, 1e-9));
    expect(TimelineClip.fromJson(d.toJson()).duck.length, 5);

    final k = TimelineClip(id: 'k', assetId: 'a', track: 2, startMs: 0, inMs: 0, outMs: 1000, chroma: 'green');
    final m = colorMatrixFor(k)!;
    // Saf yeşil (0,255,0) saydam, beyaz (255,255,255) opak olmalı.
    double alpha(double r, double g, double b) => (m[15] * r + m[16] * g + m[17] * b + m[18] * 255 + m[19]) / 255;
    expect(alpha(0, 255, 0), lessThan(0));
    expect(alpha(255, 255, 255), greaterThan(0.99));
  });
}
