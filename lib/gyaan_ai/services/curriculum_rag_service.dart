import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'curriculum_index_service.dart';

/// One retrieval result attached to an answer for citation in the UI.
class RagCitation {
  final String sourceTitle;
  final String chapter;
  final String? pageLabel;
  final int grade;
  final String subject;
  final String snippet;

  const RagCitation({
    required this.sourceTitle,
    required this.chapter,
    required this.grade,
    required this.subject,
    required this.snippet,
    this.pageLabel,
  });

  factory RagCitation.fromChunk(CurriculumChunk c) => RagCitation(
        sourceTitle: c.sourceTitle,
        chapter: c.chapter,
        pageLabel: c.pageLabel,
        grade: c.grade,
        subject: c.subject,
        snippet: c.text.length > 220 ? '${c.text.substring(0, 220)}…' : c.text,
      );

  Map<String, dynamic> toJson() => {
        'source_title': sourceTitle,
        'chapter': chapter,
        if (pageLabel != null) 'page_label': pageLabel,
        'grade': grade,
        'subject': subject,
        'snippet': snippet,
      };

  static RagCitation? fromJson(Map<String, dynamic> j) {
    try {
      return RagCitation(
        sourceTitle: j['source_title'] as String,
        chapter: j['chapter'] as String,
        pageLabel: j['page_label'] as String?,
        grade: j['grade'] as int,
        subject: j['subject'] as String,
        snippet: j['snippet'] as String,
      );
    } catch (_) {
      return null;
    }
  }

  /// "NCF Class 9 Math · Ch. Algebra"
  String get shortLabel {
    final parts = [
      sourceTitle,
      'Ch. $chapter',
      if (pageLabel != null && pageLabel!.isNotEmpty) 'p. $pageLabel',
    ];
    return parts.join(' · ');
  }
}

/// Wraps [CurriculumIndexService] with retrieval + prompt-assembly logic.
///
/// Returns both:
/// 1. A formatted **context block** that gets prepended to the system prompt
///    so the model can ground its answer in real curriculum text.
/// 2. The list of [RagCitation]s, so the UI can show a citation chip row
///    under each grounded answer.
class CurriculumRagService {
  CurriculumRagService(this._index);

  final CurriculumIndexService _index;

  static const _maxChunks = 3;
  static const _maxContextChars = 1500;

  /// Retrieves the most relevant chunks for [userMessage] in the given
  /// (grade, subject), then formats them as a context block. If no chunks
  /// match, returns an empty result and the chat falls back to plain
  /// generation.
  Future<RagResult> retrieve({
    required String userMessage,
    int? grade,
    String? subject,
  }) async {
    if (userMessage.trim().length < 4) {
      return RagResult.empty();
    }
    List<CurriculumChunk> chunks;
    try {
      chunks = await _index.search(
        query: userMessage,
        grade: grade,
        subject: subject,
        limit: _maxChunks,
      );
    } catch (e) {
      debugPrint('CurriculumRag: search failed: $e');
      return RagResult.empty();
    }

    // Tier 1: scoped to grade+subject. If empty, broaden search.
    if (chunks.isEmpty && (grade != null || subject != null)) {
      try {
        chunks = await _index.search(
          query: userMessage,
          subject: subject,
          limit: _maxChunks,
        );
      } catch (_) {/* keep empty */}
    }
    if (chunks.isEmpty) return RagResult.empty();

    final buffer = StringBuffer();
    final citations = <RagCitation>[];
    var totalChars = 0;
    for (final c in chunks) {
      final tag = '[${c.sourceTitle} — Ch. ${c.chapter}'
          '${c.pageLabel != null ? " — p. ${c.pageLabel}" : ""}]';
      var passage = c.text;
      // Cap each passage so a single long chunk doesn't crowd the budget.
      if (passage.length > 600) passage = '${passage.substring(0, 600)}…';
      final segment = '$tag\n$passage\n\n';
      if (totalChars + segment.length > _maxContextChars && citations.isNotEmpty) {
        break;
      }
      buffer.write(segment);
      totalChars += segment.length;
      citations.add(RagCitation.fromChunk(c));
    }

    final contextBlock =
        '[CURRICULUM CONTEXT — use this to ground your answer; cite the source if you use it]\n'
        '${buffer.toString().trim()}\n[END CONTEXT]\n\n';

    return RagResult(contextBlock: contextBlock, citations: citations);
  }
}

class RagResult {
  final String contextBlock;
  final List<RagCitation> citations;

  const RagResult({required this.contextBlock, required this.citations});

  factory RagResult.empty() =>
      const RagResult(contextBlock: '', citations: []);

  bool get isNotEmpty => citations.isNotEmpty;

  Map<String, dynamic> toMessageMetadata() => {
        'citations': citations.map((c) => c.toJson()).toList(),
      };

  static List<RagCitation> citationsFromMetadataJson(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const [];
      final list = decoded['citations'];
      if (list is! List) return const [];
      return list
          .whereType<Map>()
          .map((m) => RagCitation.fromJson(Map<String, dynamic>.from(m)))
          .whereType<RagCitation>()
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
