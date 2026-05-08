import 'package:flutter/foundation.dart';

import '../../data/services/local_db_service.dart';

/// Snapshot of class-wide stats for the teacher dashboard.
class ClassSummary {
  final int totalSessions;
  final int totalMessages;
  final int totalMinutes;
  final int activeSubjects;
  final double overallMastery;

  const ClassSummary({
    required this.totalSessions,
    required this.totalMessages,
    required this.totalMinutes,
    required this.activeSubjects,
    required this.overallMastery,
  });
}

/// Per-subject mastery rolled up from [topic_progress].
class SubjectMastery {
  final int grade;
  final String subject;
  final double mastery;
  final int topicCount;
  final int messageCount;

  const SubjectMastery({
    required this.grade,
    required this.subject,
    required this.mastery,
    required this.topicCount,
    required this.messageCount,
  });
}

/// One topic the student appears to be struggling with (low mastery + high engagement).
class StruggleTopic {
  final int grade;
  final String subject;
  final String topicId;
  final double mastery;
  final int messageCount;
  final int struggleCount;
  final DateTime lastActivity;

  const StruggleTopic({
    required this.grade,
    required this.subject,
    required this.topicId,
    required this.mastery,
    required this.messageCount,
    required this.struggleCount,
    required this.lastActivity,
  });
}

/// Records progress as the student uses the chat and exposes derived stats.
///
/// Topic IDs are derived from the chat subject + a short hash of the first
/// user message in the session. This is a deliberately simple bucketing —
/// good enough to surface "topics the student keeps asking about" without
/// running another inference pass to classify content.
class ProgressService {
  ProgressService(this._db);

  final LocalDbService _db;

  /// Cheap, stable topic id from the first user question in the session.
  /// Falls back to "general" if the message is too short.
  static String topicIdFromMessage(String firstUserMessage) {
    final cleaned = firstUserMessage
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9ऀ-ॿ\s]'), '')
        .trim();
    if (cleaned.length < 3) return 'general';
    final words = cleaned.split(RegExp(r'\s+')).take(4).toList();
    return words.join('-');
  }

  /// Phrases that signal the student is struggling — drop mastery a bit.
  static final _struggleMarkers = [
    'i don\'t understand',
    'don\'t get',
    'confused',
    'still wrong',
    "can't",
    'help',
    'मैले बुझिनँ',
    'थाहा भएन',
    'गाह्रो',
  ];

  static bool _looksLikeStruggle(String text) {
    final lower = text.toLowerCase();
    return _struggleMarkers.any(lower.contains);
  }

  /// Call after each user→assistant turn to update progress for the topic.
  Future<void> recordTurn({
    required int grade,
    required String subject,
    required String topicId,
    required String userMessage,
    required String assistantReply,
    required int turnDurationSeconds,
  }) async {
    final struggled = _looksLikeStruggle(userMessage);
    // Mastery moves up on a normal exchange, down on explicit struggle markers.
    // Saturating fractions keep mastery from spiking on a single question.
    final masteryDelta = struggled ? -0.05 : 0.04;
    try {
      await _db.upsertTopicProgress(
        grade: grade,
        subject: subject,
        topicId: topicId,
        messagesDelta: 1,
        timeSpentSecondsDelta: turnDurationSeconds.clamp(1, 600),
        masteryDelta: masteryDelta,
        struggleDelta: struggled ? 1 : 0,
      );
    } catch (e) {
      debugPrint('ProgressService: recordTurn failed: $e');
    }
  }

  Future<ClassSummary> getWeekSummary() async {
    final since = DateTime.now().subtract(const Duration(days: 7));
    final progress = await _db.getAllTopicProgress();
    final sessions = await _db.countChatSessionsSince(since);
    final messages = await _db.countMessagesSince(since);

    var totalSeconds = 0;
    final subjectsSet = <String>{};
    var masterySum = 0.0;
    var masteryN = 0;
    for (final row in progress) {
      totalSeconds += (row['time_spent_seconds'] as int? ?? 0);
      subjectsSet.add(row['subject'] as String);
      masterySum += (row['mastery_score'] as num).toDouble();
      masteryN++;
    }
    final overall = masteryN == 0 ? 0.0 : masterySum / masteryN;

    return ClassSummary(
      totalSessions: sessions,
      totalMessages: messages,
      totalMinutes: (totalSeconds / 60).round(),
      activeSubjects: subjectsSet.length,
      overallMastery: overall,
    );
  }

  Future<List<SubjectMastery>> getMasteryBySubject() async {
    final rows = await _db.getAllTopicProgress();
    final byKey = <String, _SubjectAcc>{};
    for (final r in rows) {
      final grade = r['grade'] as int;
      final subject = r['subject'] as String;
      final key = '$grade::$subject';
      final acc = byKey.putIfAbsent(key, () => _SubjectAcc(grade, subject));
      acc.masterySum += (r['mastery_score'] as num).toDouble();
      acc.topicCount += 1;
      acc.messageCount += (r['message_count'] as int? ?? 0);
    }
    final list = byKey.values
        .map((a) => SubjectMastery(
              grade: a.grade,
              subject: a.subject,
              mastery: a.topicCount == 0 ? 0 : a.masterySum / a.topicCount,
              topicCount: a.topicCount,
              messageCount: a.messageCount,
            ))
        .toList()
      ..sort((a, b) => b.messageCount.compareTo(a.messageCount));
    return list;
  }

  Future<List<StruggleTopic>> getStruggles({int limit = 5}) async {
    final rows = await _db.getStruggleTopics(limit: limit);
    return rows
        .map(
          (r) => StruggleTopic(
            grade: r['grade'] as int,
            subject: r['subject'] as String,
            topicId: r['topic_id'] as String,
            mastery: (r['mastery_score'] as num).toDouble(),
            messageCount: r['message_count'] as int? ?? 0,
            struggleCount: r['struggle_count'] as int? ?? 0,
            lastActivity:
                DateTime.tryParse(r['last_activity_at'] as String? ?? '') ??
                    DateTime.now(),
          ),
        )
        .toList();
  }

  Future<List<Map<String, Object?>>> getRecentSessions({int limit = 5}) {
    return _db.getRecentChatSessions(limit: limit);
  }
}

class _SubjectAcc {
  _SubjectAcc(this.grade, this.subject);
  final int grade;
  final String subject;
  double masterySum = 0;
  int topicCount = 0;
  int messageCount = 0;
}
