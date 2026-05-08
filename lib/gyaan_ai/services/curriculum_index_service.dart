import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../data/services/local_db_service.dart';

/// One indexed passage from a textbook.
class CurriculumChunk {
  final int id;
  final String sourceId;
  final String sourceTitle;
  final int grade;
  final String subject;
  final String chapter;
  final int chunkIndex;
  final String text;
  final String? pageLabel;

  const CurriculumChunk({
    required this.id,
    required this.sourceId,
    required this.sourceTitle,
    required this.grade,
    required this.subject,
    required this.chapter,
    required this.chunkIndex,
    required this.text,
    this.pageLabel,
  });

  factory CurriculumChunk.fromRow(Map<String, Object?> row) {
    return CurriculumChunk(
      id: row['id'] as int,
      sourceId: row['source_id'] as String,
      sourceTitle: row['source_title'] as String,
      grade: row['grade'] as int,
      subject: row['subject'] as String,
      chapter: row['chapter'] as String,
      chunkIndex: row['chunk_index'] as int,
      text: row['text'] as String,
      pageLabel: row['page_label'] as String?,
    );
  }

  Map<String, dynamic> toCitationJson() => {
        'source_id': sourceId,
        'source_title': sourceTitle,
        'chapter': chapter,
        'page_label': pageLabel,
        'grade': grade,
        'subject': subject,
      };
}

/// One textbook source — a row in the library list.
class CurriculumSource {
  final String sourceId;
  final String sourceTitle;
  final int grade;
  final String subject;
  final int chunkCount;
  final DateTime addedAt;

  const CurriculumSource({
    required this.sourceId,
    required this.sourceTitle,
    required this.grade,
    required this.subject,
    required this.chunkCount,
    required this.addedAt,
  });

  factory CurriculumSource.fromRow(Map<String, Object?> row) {
    return CurriculumSource(
      sourceId: row['source_id'] as String,
      sourceTitle: row['source_title'] as String? ?? '',
      grade: row['grade'] as int? ?? 0,
      subject: row['subject'] as String? ?? '',
      chunkCount: row['chunk_count'] as int? ?? 0,
      addedAt: DateTime.fromMillisecondsSinceEpoch(
        (row['added_at'] as int?) ?? 0,
      ),
    );
  }
}

/// Manages the on-device curriculum corpus that powers RAG. All search and
/// import is entirely local — no network round-trips.
class CurriculumIndexService {
  CurriculumIndexService(this._db);

  final LocalDbService _db;

  /// SharedPreferences key for "seed corpus already imported".
  static const String prefsKeySeedImportedV1 = 'curriculum_seed_v1_imported';

  /// Read the bundled NCF chapters JSON and import any that aren't there yet.
  /// Idempotent — safe to call on every cold start.
  Future<int> importBundledSeedIfNeeded({
    required Future<bool> Function() shouldImport,
    required Future<void> Function() markImported,
  }) async {
    if (!await shouldImport()) return 0;
    try {
      final raw =
          await rootBundle.loadString('assets/curriculum/seed_ncf.json');
      final decoded = jsonDecode(raw);
      if (decoded is! List) return 0;
      var inserted = 0;
      for (final entry in decoded) {
        if (entry is! Map) continue;
        inserted += await _ingestSourceMap(Map<String, dynamic>.from(entry));
      }
      await markImported();
      debugPrint('CurriculumIndex: seeded $inserted chunks');
      return inserted;
    } catch (e) {
      debugPrint('CurriculumIndex: seed import failed: $e');
      return 0;
    }
  }

  /// Ingest a single source described by a JSON map. The expected shape is:
  /// `{ source_id, source_title, grade, subject, chapter, chunks: [string|{text,page}] }`
  /// `chunks` may contain either plain strings or objects with `text`/`page`.
  Future<int> _ingestSourceMap(Map<String, dynamic> src) async {
    final sourceId = src['source_id'] as String?;
    final sourceTitle = src['source_title'] as String?;
    final grade = (src['grade'] as num?)?.toInt();
    final subject = src['subject'] as String?;
    final chapter = src['chapter'] as String?;
    final chunks = src['chunks'];
    if (sourceId == null ||
        sourceTitle == null ||
        grade == null ||
        subject == null ||
        chapter == null ||
        chunks is! List) {
      return 0;
    }
    var inserted = 0;
    for (var i = 0; i < chunks.length; i++) {
      final entry = chunks[i];
      String text;
      String? page;
      if (entry is String) {
        text = entry;
      } else if (entry is Map) {
        text = (entry['text'] as String?) ?? '';
        page = entry['page'] as String?;
      } else {
        continue;
      }
      final cleaned = text.trim();
      if (cleaned.length < 30) continue;
      await _db.insertCurriculumChunk(
        sourceId: sourceId,
        sourceTitle: sourceTitle,
        grade: grade,
        subject: subject,
        chapter: chapter,
        chunkIndex: i,
        text: cleaned,
        pageLabel: page,
      );
      inserted++;
    }
    return inserted;
  }

  /// Add a textbook chapter pasted by the user. The body is split into
  /// ~700-character chunks at paragraph boundaries.
  Future<int> addChapterFromText({
    required String sourceTitle,
    required int grade,
    required String subject,
    required String chapter,
    required String body,
  }) async {
    final sourceId =
        'user-${DateTime.now().millisecondsSinceEpoch}-${chapter.hashCode}';
    final paragraphs = body
        .split(RegExp(r'\n\s*\n'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    final chunks = <String>[];
    var buffer = StringBuffer();
    for (final para in paragraphs) {
      if (buffer.length + para.length > 700 && buffer.isNotEmpty) {
        chunks.add(buffer.toString().trim());
        buffer = StringBuffer();
      }
      if (buffer.isNotEmpty) buffer.write('\n\n');
      buffer.write(para);
    }
    if (buffer.isNotEmpty) chunks.add(buffer.toString().trim());

    var inserted = 0;
    for (var i = 0; i < chunks.length; i++) {
      final text = chunks[i];
      if (text.length < 30) continue;
      await _db.insertCurriculumChunk(
        sourceId: sourceId,
        sourceTitle: sourceTitle,
        grade: grade,
        subject: subject,
        chapter: chapter,
        chunkIndex: i,
        text: text,
      );
      inserted++;
    }
    return inserted;
  }

  Future<List<CurriculumChunk>> search({
    required String query,
    int? grade,
    String? subject,
    int limit = 3,
  }) async {
    final rows = await _db.searchCurriculum(
      query: query,
      grade: grade,
      subject: subject,
      limit: limit,
    );
    return rows.map(CurriculumChunk.fromRow).toList();
  }

  Future<int> count({int? grade, String? subject}) {
    return _db.countCurriculumChunks(grade: grade, subject: subject);
  }

  Future<List<CurriculumSource>> listSources() async {
    final rows = await _db.listCurriculumSources();
    return rows.map(CurriculumSource.fromRow).toList();
  }

  Future<void> deleteSource(String sourceId) {
    return _db.deleteCurriculumSource(sourceId);
  }
}
