import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/subject_catalog.dart';
import '../navigation/slide_route.dart';
import '../providers/gyaan_ai_providers.dart';
import '../services/curriculum_index_service.dart';
import '../theme/gyaan_ai_theme.dart';

/// Library of indexed textbook chapters. Each row is a source — the seed
/// import bundles 9 NCF chapters; users can paste their own chapters via the
/// Add screen and they're chunked + indexed locally with FTS5.
class CurriculumLibraryScreen extends ConsumerStatefulWidget {
  const CurriculumLibraryScreen({super.key});

  @override
  ConsumerState<CurriculumLibraryScreen> createState() =>
      _CurriculumLibraryScreenState();
}

class _CurriculumLibraryScreenState
    extends ConsumerState<CurriculumLibraryScreen> {
  late Future<List<CurriculumSource>> _sources;

  @override
  void initState() {
    super.initState();
    _sources = _load();
  }

  Future<List<CurriculumSource>> _load() {
    return ref.read(curriculumIndexProvider).listSources();
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() => _sources = next);
    await next;
  }

  Future<void> _openAdd() async {
    final added = await Navigator.of(context).push<bool>(
      slideFromRight(const _AddChapterScreen()),
    );
    if (added == true) await _refresh();
  }

  Future<void> _delete(CurriculumSource s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove from library?'),
        content: Text(
          'Delete "${s.sourceTitle} — Ch. (${s.chunkCount} passages)"? '
          'Future answers will no longer cite this source.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(curriculumIndexProvider).deleteSource(s.sourceId);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GyaanAiColors.background,
      appBar: AppBar(
        title: const Text('Curriculum library'),
        backgroundColor: GyaanAiColors.background,
        foregroundColor: GyaanAiColors.primary,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _refresh,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAdd,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add chapter'),
        backgroundColor: GyaanAiColors.primary,
      ),
      body: FutureBuilder<List<CurriculumSource>>(
        future: _sources,
        builder: (ctx, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final list = snap.data ?? const <CurriculumSource>[];
          if (list.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.menu_book_rounded,
                      size: 60,
                      color: GyaanAiColors.textHint,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'No chapters indexed yet',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: GyaanAiColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Paste a textbook chapter to ground GyaanAi answers in it. '
                      'Every cited passage is searched on-device with no network.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: GyaanAiColors.textSecondary),
                    ),
                  ],
                ),
              ),
            );
          }
          final totalChunks = list.fold<int>(0, (s, e) => s + e.chunkCount);
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                _StatsCard(sources: list.length, chunks: totalChunks),
                const SizedBox(height: 16),
                for (final s in list)
                  _SourceCard(source: s, onDelete: () => _delete(s)),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.sources, required this.chunks});
  final int sources;
  final int chunks;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: GyaanAiColors.gradientHero,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.menu_book_rounded, color: Colors.white, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$sources source${sources == 1 ? '' : 's'} · $chunks passage${chunks == 1 ? '' : 's'} indexed',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'On-device · FTS5 · cited in every grounded answer',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({required this.source, required this.onDelete});
  final CurriculumSource source;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('MMM d, yyyy');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: GyaanAiColors.surface,
        borderRadius: BorderRadius.circular(14),
        boxShadow: GyaanAiShadows.card,
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: GyaanAiColors.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.menu_book_rounded,
              color: GyaanAiColors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  source.sourceTitle,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: GyaanAiColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${source.subject} · Class ${source.grade} · ${source.chunkCount} passage${source.chunkCount == 1 ? '' : 's'} · ${fmt.format(source.addedAt)}',
                  style: TextStyle(
                    color: GyaanAiColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline_rounded, color: Colors.red),
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

class _AddChapterScreen extends ConsumerStatefulWidget {
  const _AddChapterScreen();

  @override
  ConsumerState<_AddChapterScreen> createState() => _AddChapterScreenState();
}

class _AddChapterScreenState extends ConsumerState<_AddChapterScreen> {
  final _titleCtrl = TextEditingController();
  final _chapterCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  int _grade = 9;
  String _subject = 'Mathematics';
  bool _saving = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _chapterCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _titleCtrl.text.trim();
    final chapter = _chapterCtrl.text.trim();
    final body = _bodyCtrl.text.trim();
    if (title.isEmpty || chapter.isEmpty || body.length < 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Fill in title, chapter, and at least ~100 characters of body text.',
          ),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final inserted =
          await ref.read(curriculumIndexProvider).addChapterFromText(
                sourceTitle: title,
                grade: _grade,
                subject: _subject,
                chapter: chapter,
                body: body,
              );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Indexed $inserted passage(s)')),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subjects = subjectsForGrade(_grade);
    if (!subjects.any((s) => s.english == _subject) && subjects.isNotEmpty) {
      _subject = subjects.first.english;
    }
    return Scaffold(
      backgroundColor: GyaanAiColors.background,
      appBar: AppBar(
        title: const Text('Add chapter'),
        backgroundColor: GyaanAiColors.background,
        foregroundColor: GyaanAiColors.primary,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _titleCtrl,
            decoration: const InputDecoration(
              labelText: 'Source title',
              hintText: 'e.g. NCF Class 9 Mathematics',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: _grade,
                  decoration: const InputDecoration(
                    labelText: 'Grade',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (var g = 1; g <= 10; g++)
                      DropdownMenuItem(value: g, child: Text('Class $g')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _grade = v);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _subject,
                  decoration: const InputDecoration(
                    labelText: 'Subject',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final s in subjects)
                      DropdownMenuItem(
                        value: s.english,
                        child: Text(s.english),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _subject = v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _chapterCtrl,
            decoration: const InputDecoration(
              labelText: 'Chapter',
              hintText: 'e.g. Algebra',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _bodyCtrl,
            minLines: 8,
            maxLines: 18,
            decoration: const InputDecoration(
              labelText: 'Chapter text',
              hintText: 'Paste the chapter content. It will be split into '
                  '~700-character passages and indexed for retrieval.',
              border: OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.save_rounded),
            label: Text(_saving ? 'Indexing…' : 'Save & index'),
            style: FilledButton.styleFrom(
              backgroundColor: GyaanAiColors.primary,
              minimumSize: const Size.fromHeight(48),
            ),
          ),
          const SizedBox(height: 32),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: GyaanAiColors.surfaceVariant,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'How retrieval works',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: GyaanAiColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Pasted text is split at paragraph boundaries into ~700-char '
                  'passages and stored locally in SQLite with an FTS5 index. '
                  'When the student asks a question, the top 3 matching '
                  'passages are prepended to the system prompt and shown as '
                  'citation chips under the answer.',
                  style: TextStyle(
                    color: GyaanAiColors.textSecondary,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
