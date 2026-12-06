import 'dart:convert';
import 'dart:io';

import '../models/project_doc.dart';

/// Proje listesinde gösterilen özet.
class ProjectSummary {
  const ProjectSummary({
    required this.id,
    required this.name,
    required this.updatedAt,
    required this.aspect,
    required this.clipCount,
    required this.mediaCount,
    required this.durationMs,
    this.coverAssetId,
  });

  final String id;
  final String name;
  final DateTime updatedAt;
  final String aspect;
  final int clipCount;
  final int mediaCount;
  final int durationMs;
  final String? coverAssetId;
}

/// Projeleri tablette saklar. Her proje ayrı dosyadır: projeler/<id>.amlly.json.
/// Yazma güvenlidir: önce geçici dosyaya yazılır, eski kayıt yedeklenir, sonra tek hamlede yer değiştirilir.
class ProjectStore {
  ProjectStore(this.rootPath);

  final String rootPath;

  Directory get projectsDir => Directory('$rootPath/projeler');
  Directory get thumbsDir => Directory('$rootPath/onizlemeler');

  File _main(String id) => File('${projectsDir.path}/$id.amlly.json');
  File _backup(String id) => File('${projectsDir.path}/$id.amlly.json.yedek');
  File _temp(String id) => File('${projectsDir.path}/$id.amlly.json.tmp');

  String thumbPathFor(String assetId) => '${thumbsDir.path}/$assetId.jpg';
  String wavePathFor(String assetId) => '${thumbsDir.path}/$assetId.dalga';

  Future<void> ensureDirs() async {
    await projectsDir.create(recursive: true);
    await thumbsDir.create(recursive: true);
  }

  /// v0.8 ve öncesindeki tek proje dosyasını yeni düzene taşır.
  Future<void> migrateLegacy() async {
    final legacy = File('${projectsDir.path}/varsayilan.amlly.json');
    final legacyBackup = File('${projectsDir.path}/varsayilan.amlly.json.yedek');
    for (final file in [legacy, legacyBackup]) {
      if (!await file.exists()) continue;
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          final doc = ProjectDoc.fromJson(decoded.cast<String, Object?>());
          if (!await _main(doc.id).exists()) await save(doc);
          await legacy.rename('${legacy.path}.tasindi').catchError((_) => legacy);
          if (await legacyBackup.exists()) await legacyBackup.delete();
          return;
        }
      } catch (_) {}
    }
  }

  Future<List<ProjectSummary>> list() async {
    await ensureDirs();
    final out = <ProjectSummary>[];
    await for (final entity in projectsDir.list()) {
      if (entity is! File || !entity.path.endsWith('.amlly.json')) continue;
      final id = entity.uri.pathSegments.last.replaceAll('.amlly.json', '');
      final doc = await load(id);
      if (doc == null) continue;
      var end = 0;
      String? cover;
      var coverStart = 1 << 30;
      for (final c in doc.clips) {
        if (c.endMs > end) end = c.endMs;
        if (c.onVideoTrack && c.startMs < coverStart) {
          coverStart = c.startMs;
          cover = c.assetId;
        }
      }
      for (final t in doc.titles) {
        if (t.endMs > end) end = t.endMs;
      }
      cover ??= doc.media.isEmpty ? null : doc.media.first.id;
      out.add(ProjectSummary(
        id: doc.id,
        name: doc.name,
        updatedAt: doc.updatedAt,
        aspect: doc.aspect,
        clipCount: doc.clips.length,
        mediaCount: doc.media.length,
        durationMs: end,
        coverAssetId: cover,
      ));
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  Future<ProjectDoc?> load(String id) async {
    for (final file in [_main(id), _backup(id)]) {
      try {
        if (!await file.exists()) continue;
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) return ProjectDoc.fromJson(decoded.cast<String, Object?>());
      } catch (_) {
        // Bozuk dosya: yedeğe geç.
      }
    }
    return null;
  }

  Future<void> save(ProjectDoc doc) async {
    await projectsDir.create(recursive: true);
    final encoded = const JsonEncoder.withIndent(' ').convert(doc.toJson());
    final temp = _temp(doc.id);
    await temp.writeAsString(encoded, flush: true);
    final main = _main(doc.id);
    if (await main.exists()) await main.copy(_backup(doc.id).path);
    await temp.rename(main.path);
  }

  Future<ProjectDoc> create(String name, {String aspect = '16:9'}) async {
    final doc = ProjectDoc.empty()
      ..name = name
      ..aspect = aspect;
    await save(doc);
    return doc;
  }

  Future<void> rename(String id, String name) async {
    final doc = await load(id);
    if (doc == null) return;
    doc
      ..name = name
      ..updatedAt = DateTime.now();
    await save(doc);
  }

  Future<ProjectDoc?> duplicate(String id) async {
    final doc = await load(id);
    if (doc == null) return null;
    final now = DateTime.now();
    final copy = ProjectDoc.fromJson({
      ...doc.toJson(),
      'id': 'proje-${now.microsecondsSinceEpoch.toRadixString(36)}',
      'name': '${doc.name} (kopya)',
      'createdAt': now.toIso8601String(),
      'updatedAt': now.toIso8601String(),
    });
    await save(copy);
    return copy;
  }

  Future<void> delete(String id) async {
    for (final f in [_main(id), _backup(id), _temp(id)]) {
      if (await f.exists()) await f.delete();
    }
  }
}
