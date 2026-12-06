import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/theme.dart';
import '../app/version.dart';
import '../core/format.dart';
import '../services/project_store.dart';
import '../state/workspace_controller.dart';
import 'workspace_page.dart';

/// Ana ekran: projeler. Yeni proje, aç, yeniden adlandır, çoğalt, sil.
class ProjectsPage extends StatefulWidget {
  const ProjectsPage({super.key, required this.store});

  final ProjectStore store;

  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  List<ProjectSummary>? _items;

  ProjectStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final items = await store.list();
    if (mounted) setState(() => _items = items);
  }

  Future<void> _open(String id) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => _WorkspaceLoader(store: store, projectId: id)),
    );
    await _refresh();
  }

  Future<void> _create() async {
    final name = TextEditingController(text: 'Proje ${formatDate(DateTime.now())}');
    var aspect = '16:9';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          backgroundColor: AppColors.raised,
          title: const Text('Yeni proje', style: TextStyle(fontSize: 16)),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Proje adı')),
              const SizedBox(height: 16),
              const Text('Görüntü oranı', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final a in const [
                  ('16:9', 'Yatay · YouTube, düğün'),
                  ('9:16', 'Dikey · Reels, TikTok'),
                  ('1:1', 'Kare'),
                  ('4:5', 'Dikey gönderi'),
                ])
                  ChoiceChip(
                    label: Text('${a.$1}  ${a.$2}', style: const TextStyle(fontSize: 12)),
                    selected: aspect == a.$1,
                    showCheckmark: false,
                    onSelected: (_) => setLocal(() => aspect = a.$1),
                  ),
              ]),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Oluştur')),
          ],
        ),
      ),
    );
    final text = name.text.trim();
    name.dispose();
    if (ok != true) return;
    final doc = await store.create(text.isEmpty ? 'Yeni proje' : text, aspect: aspect);
    await _refresh();
    if (mounted) await _open(doc.id);
  }

  Future<void> _rename(ProjectSummary p) async {
    final ctrl = TextEditingController(text: p.name);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.raised,
        title: const Text('Yeniden adlandır', style: TextStyle(fontSize: 16)),
        content: TextField(controller: ctrl, autofocus: true, onSubmitted: (v) => Navigator.pop(dialogContext, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton.tonal(onPressed: () => Navigator.pop(dialogContext, ctrl.text), child: const Text('Kaydet')),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.trim().isEmpty) return;
    await store.rename(p.id, name.trim());
    await _refresh();
  }

  Future<void> _delete(ProjectSummary p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.raised,
        title: Text('"${p.name}" silinsin mi?', style: const TextStyle(fontSize: 16)),
        content: const Text(
          'Proje (kurgu, yazılar, ayarlar) silinir. Tabletteki video ve fotoğraf dosyaların silinmez.',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await store.delete(p.id);
    await _refresh();
  }

  Future<void> _menu(ProjectSummary p) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Yeniden adlandır'),
            onTap: () {
              Navigator.pop(sheetContext);
              unawaited(_rename(p));
            },
          ),
          ListTile(
            leading: const Icon(Icons.control_point_duplicate),
            title: const Text('Çoğalt'),
            subtitle: const Text('Aynı kurgunun kopyasını oluşturur'),
            onTap: () async {
              Navigator.pop(sheetContext);
              await store.duplicate(p.id);
              await _refresh();
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: AppColors.danger),
            title: const Text('Sil'),
            onTap: () {
              Navigator.pop(sheetContext);
              unawaited(_delete(p));
            },
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  Future<void> _confirmExit() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.raised,
        title: const Text('Uygulamadan çıkılsın mı?', style: TextStyle(fontSize: 16)),
        content: const Text('Projelerin kayıtlı; açtığında kaldığın yerden devam edersin.',
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton.tonal(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Çık')),
        ],
      ),
    );
    if (leave == true) await SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_confirmExit());
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
              child: Row(children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: AppColors.activeBg, borderRadius: BorderRadius.circular(7)),
                  child: const Icon(Icons.movie_filter_outlined, size: 18, color: AppColors.accent),
                ),
                const SizedBox(width: 12),
                const Text(kAppName, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                const SizedBox(width: 10),
                const Text('v$kAppVersion', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                const Spacer(),
                FilledButton.icon(
                  onPressed: _create,
                  icon: const Icon(Icons.add),
                  label: const Text('Yeni proje'),
                ),
              ]),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 6, 24, 10),
              child: Text('Projeler', style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
            ),
            Expanded(
              child: items == null
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty
                      ? _Empty(onCreate: _create)
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 300,
                            mainAxisSpacing: 16,
                            crossAxisSpacing: 16,
                            childAspectRatio: 1.15,
                          ),
                          itemCount: items.length,
                          itemBuilder: (context, i) => _ProjectCard(
                            project: items[i],
                            coverPath: items[i].coverAssetId == null ? null : store.thumbPathFor(items[i].coverAssetId!),
                            onOpen: () => _open(items[i].id),
                            onMenu: () => _menu(items[i]),
                          ),
                        ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _ProjectCard extends StatelessWidget {
  const _ProjectCard({required this.project, required this.coverPath, required this.onOpen, required this.onMenu});

  final ProjectSummary project;
  final String? coverPath;
  final VoidCallback onOpen;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final p = project;
    final info = [
      if (p.durationMs > 0) formatDuration(p.durationMs),
      '${p.clipCount} klip',
      p.aspect,
    ].join(' · ');
    return GestureDetector(
      onTap: onOpen,
      onLongPress: onMenu,
      onSecondaryTap: onMenu,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppColors.panel,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Stack(fit: StackFit.expand, children: [
              const ColoredBox(color: AppColors.thumbBg),
              if (coverPath != null)
                Image.file(
                  File(coverPath!),
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stack) => const SizedBox.shrink(),
                )
              else
                const Center(child: Icon(Icons.movie_outlined, size: 36, color: AppColors.textDisabled)),
              Positioned(
                right: 4,
                top: 4,
                child: IconButton(
                  onPressed: onMenu,
                  icon: const Icon(Icons.more_vert, size: 20),
                  style: IconButton.styleFrom(backgroundColor: const Color(0xAA0D0E10)),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('$info\n${formatDate(p.updatedAt)}',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary, height: 1.4)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.video_call_outlined, size: 48, color: AppColors.textDisabled),
        const SizedBox(height: 12),
        const Text('Henüz proje yok', style: TextStyle(fontSize: 15)),
        const SizedBox(height: 14),
        FilledButton.icon(onPressed: onCreate, icon: const Icon(Icons.add), label: const Text('İlk projeni oluştur')),
      ]),
    );
  }
}

/// Projeyi açar, çalışma alanını gösterir; sayfa kapanınca denetleyiciyi bırakır.
class _WorkspaceLoader extends StatefulWidget {
  const _WorkspaceLoader({required this.store, required this.projectId});

  final ProjectStore store;
  final String projectId;

  @override
  State<_WorkspaceLoader> createState() => _WorkspaceLoaderState();
}

class _WorkspaceLoaderState extends State<_WorkspaceLoader> {
  WorkspaceController? _controller;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WorkspaceController.open(widget.store, widget.projectId).then((c) {
      if (mounted) {
        setState(() => _controller = c);
      } else {
        c.dispose();
      }
    }, onError: (Object e) {
      if (mounted) setState(() => _error = e);
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (_error != null) {
      return Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, color: AppColors.danger, size: 36),
            const SizedBox(height: 10),
            Text('Proje açılamadı: $_error', textAlign: TextAlign.center),
            const SizedBox(height: 14),
            FilledButton.tonal(onPressed: () => Navigator.pop(context), child: const Text('Geri')),
          ]),
        ),
      );
    }
    if (c == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    return WorkspacePage(controller: c);
  }
}
