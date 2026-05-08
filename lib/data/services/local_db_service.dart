import 'dart:convert';

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

/// Local SQLite cache mirroring Django curriculum payloads for offline use.
class LocalDbService {
  LocalDbService(this._db);

  final Database _db;

  static const _version = 4;

  static Future<LocalDbService> open() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'gyaanai.db');
    final db = await openDatabase(
      path,
      version: _version,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''
CREATE TABLE subjects (
  id INTEGER PRIMARY KEY,
  json TEXT NOT NULL,
  synced_at INTEGER NOT NULL
)''');
        await db.execute('''
CREATE TABLE topics (
  id INTEGER PRIMARY KEY,
  subject_id INTEGER NOT NULL,
  json TEXT NOT NULL,
  synced_at INTEGER NOT NULL
)''');
        await db.execute('''
CREATE TABLE lesson_list (
  topic_id INTEGER NOT NULL,
  lesson_id INTEGER NOT NULL,
  json TEXT NOT NULL,
  PRIMARY KEY (topic_id, lesson_id)
)''');
        await db.execute('''
CREATE TABLE lesson_detail (
  lesson_id INTEGER PRIMARY KEY,
  json TEXT NOT NULL,
  synced_at INTEGER NOT NULL
)''');
        await db.execute('''
CREATE TABLE sync_queue (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL,
  payload TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  retry_count INTEGER NOT NULL DEFAULT 0,
  last_attempt_at INTEGER
)''');
        await db.execute(
          'CREATE INDEX idx_topics_subject ON topics(subject_id)',
        );
        await _createGyaanAiChatTables(db);
        await _createTopicProgressTable(db);
        await _createCurriculumTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createGyaanAiChatTables(db);
        }
        if (oldVersion < 3) {
          await _createTopicProgressTable(db);
          // sync_queue exists from v1 without retry_count; add it.
          try {
            await db.execute(
              'ALTER TABLE sync_queue ADD COLUMN retry_count INTEGER NOT NULL DEFAULT 0',
            );
          } catch (_) {/* column may already exist */}
          try {
            await db.execute(
              'ALTER TABLE sync_queue ADD COLUMN last_attempt_at INTEGER',
            );
          } catch (_) {/* column may already exist */}
        }
        if (oldVersion < 4) {
          await _createCurriculumTables(db);
          try {
            await db.execute(
              'ALTER TABLE messages ADD COLUMN metadata TEXT',
            );
          } catch (_) {/* column may already exist */}
        }
      },
    );
    return LocalDbService(db);
  }

  /// Curriculum corpus: text chunks pulled from Nepal NCF chapters.
  /// Powers retrieval-augmented generation — every chat answer can be
  /// grounded in actual textbook content with a citation.
  ///
  /// FTS5 contentless index is mirrored via triggers; if FTS5 is missing
  /// (rare on sqflite Android/iOS but possible on desktop), the index
  /// silently no-ops and we fall back to LIKE search at query time.
  static Future<void> _createCurriculumTables(Database db) async {
    await db.execute('''
CREATE TABLE IF NOT EXISTS curriculum_chunks (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  source_id TEXT NOT NULL,
  source_title TEXT NOT NULL,
  grade INTEGER NOT NULL,
  subject TEXT NOT NULL,
  chapter TEXT NOT NULL,
  chunk_index INTEGER NOT NULL,
  text TEXT NOT NULL,
  page_label TEXT,
  added_at INTEGER NOT NULL,
  UNIQUE(source_id, chunk_index)
)''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_curriculum_grade_subject ON curriculum_chunks(grade, subject)',
    );
    try {
      await db.execute('''
CREATE VIRTUAL TABLE IF NOT EXISTS curriculum_fts USING fts5(
  text,
  content='curriculum_chunks',
  content_rowid='id',
  tokenize='unicode61 remove_diacritics 2'
)''');
      await db.execute('''
CREATE TRIGGER IF NOT EXISTS curriculum_chunks_ai
AFTER INSERT ON curriculum_chunks BEGIN
  INSERT INTO curriculum_fts(rowid, text) VALUES (new.id, new.text);
END''');
      await db.execute('''
CREATE TRIGGER IF NOT EXISTS curriculum_chunks_ad
AFTER DELETE ON curriculum_chunks BEGIN
  INSERT INTO curriculum_fts(curriculum_fts, rowid, text) VALUES ('delete', old.id, old.text);
END''');
      await db.execute('''
CREATE TRIGGER IF NOT EXISTS curriculum_chunks_au
AFTER UPDATE ON curriculum_chunks BEGIN
  INSERT INTO curriculum_fts(curriculum_fts, rowid, text) VALUES ('delete', old.id, old.text);
  INSERT INTO curriculum_fts(rowid, text) VALUES (new.id, new.text);
END''');
    } catch (e) {
      // FTS5 not available — chunks still inserted, search falls back to LIKE.
    }
  }

  static Future<void> _createTopicProgressTable(Database db) async {
    await db.execute('''
CREATE TABLE IF NOT EXISTS topic_progress (
  grade INTEGER NOT NULL,
  subject TEXT NOT NULL,
  topic_id TEXT NOT NULL,
  mastery_score REAL NOT NULL DEFAULT 0,
  message_count INTEGER NOT NULL DEFAULT 0,
  time_spent_seconds INTEGER NOT NULL DEFAULT 0,
  struggle_count INTEGER NOT NULL DEFAULT 0,
  last_activity_at TEXT NOT NULL,
  PRIMARY KEY (grade, subject, topic_id)
)''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_progress_subject ON topic_progress(grade, subject)',
    );
  }

  static Future<void> _createGyaanAiChatTables(Database db) async {
    await db.execute('''
CREATE TABLE IF NOT EXISTS chat_sessions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  grade INTEGER NOT NULL,
  subject TEXT NOT NULL,
  title TEXT NOT NULL,
  created_at TEXT NOT NULL,
  last_message_at TEXT NOT NULL
)''');
    await db.execute('''
CREATE TABLE IF NOT EXISTS messages (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  session_id INTEGER NOT NULL,
  role TEXT NOT NULL,
  content TEXT NOT NULL,
  created_at TEXT NOT NULL,
  metadata TEXT,
  FOREIGN KEY (session_id) REFERENCES chat_sessions (id) ON DELETE CASCADE
)''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_messages_session ON messages(session_id)',
    );
  }

  // --- GyaanAi chat (grade + subject tutoring) ---

  Future<int> insertChatSession({
    required int grade,
    required String subject,
    required String title,
    required DateTime createdAt,
    required DateTime lastMessageAt,
  }) async {
    return _db.insert('chat_sessions', {
      'grade': grade,
      'subject': subject,
      'title': title,
      'created_at': createdAt.toIso8601String(),
      'last_message_at': lastMessageAt.toIso8601String(),
    });
  }

  Future<void> updateChatSessionTitle(int sessionId, String title) async {
    await _db.update(
      'chat_sessions',
      {'title': title},
      where: 'id = ?',
      whereArgs: [sessionId],
    );
  }

  Future<void> updateChatSessionLastMessageAt(
    int sessionId,
    DateTime at,
  ) async {
    await _db.update(
      'chat_sessions',
      {'last_message_at': at.toIso8601String()},
      where: 'id = ?',
      whereArgs: [sessionId],
    );
  }

  Future<List<Map<String, Object?>>> getChatSessionsForGradeSubject(
    int grade,
    String subject,
  ) async {
    return _db.query(
      'chat_sessions',
      where: 'grade = ? AND subject = ?',
      whereArgs: [grade, subject],
      orderBy: 'last_message_at DESC',
    );
  }

  Future<int> insertChatMessage({
    required int sessionId,
    required String role,
    required String content,
    required DateTime createdAt,
    Map<String, dynamic>? metadata,
  }) async {
    return _db.insert('messages', {
      'session_id': sessionId,
      'role': role,
      'content': content,
      'created_at': createdAt.toIso8601String(),
      if (metadata != null) 'metadata': jsonEncode(metadata),
    });
  }

  Future<void> updateMessageMetadata(
    int messageId,
    Map<String, dynamic> metadata,
  ) async {
    await _db.update(
      'messages',
      {'metadata': jsonEncode(metadata)},
      where: 'id = ?',
      whereArgs: [messageId],
    );
  }

  Future<List<Map<String, Object?>>> getMessagesForSession(int sessionId) async {
    return _db.query(
      'messages',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'created_at ASC',
    );
  }

  Future<String?> getLastMessagePreview(int sessionId) async {
    final rows = await _db.query(
      'messages',
      columns: ['content'],
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'created_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['content'] as String?;
  }

  Future<void> deleteMessagesForSession(int sessionId) async {
    await _db.delete(
      'messages',
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
  }

  Future<void> deleteMessage(int messageId) async {
    await _db.delete(
      'messages',
      where: 'id = ?',
      whereArgs: [messageId],
    );
  }

  Future<void> updateMessageContent(int messageId, String content) async {
    await _db.update(
      'messages',
      {'content': content},
      where: 'id = ?',
      whereArgs: [messageId],
    );
  }

  Future<void> deleteChatSession(int sessionId) async {
    await _db.delete(
      'messages',
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
    await _db.delete(
      'chat_sessions',
      where: 'id = ?',
      whereArgs: [sessionId],
    );
  }

  Future<void> clearCurriculumCache() async {
    await _db.delete('lesson_detail');
    await _db.delete('lesson_list');
    await _db.delete('topics');
    await _db.delete('subjects');
  }

  Future<void> upsertSubjects(List<Map<String, dynamic>> rows) async {
    final batch = _db.batch();
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final m in rows) {
      final id = m['id'] as int;
      batch.insert(
        'subjects',
        {'id': id, 'json': jsonEncode(m), 'synced_at': now},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<Map<String, dynamic>>> getAllSubjects() async {
    final rows = await _db.query('subjects', orderBy: 'id ASC');
    return rows
        .map((r) => jsonDecode(r['json']! as String) as Map<String, dynamic>)
        .toList();
  }

  Future<void> upsertTopics(int subjectId, List<Map<String, dynamic>> rows) async {
    final batch = _db.batch();
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.delete('topics', where: 'subject_id = ?', whereArgs: [subjectId]);
    for (final m in rows) {
      final id = m['id'] as int;
      batch.insert(
        'topics',
        {'id': id, 'subject_id': subjectId, 'json': jsonEncode(m), 'synced_at': now},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<List<Map<String, dynamic>>> getTopicsForSubject(int subjectId) async {
    final rows = await _db.query(
      'topics',
      where: 'subject_id = ?',
      whereArgs: [subjectId],
      orderBy: 'id ASC',
    );
    return rows
        .map((r) => jsonDecode(r['json']! as String) as Map<String, dynamic>)
        .toList();
  }

  Future<void> upsertLessonList(
    int topicId,
    List<Map<String, dynamic>> lessons,
  ) async {
    final batch = _db.batch();
    await _db.delete('lesson_list', where: 'topic_id = ?', whereArgs: [topicId]);
    for (final m in lessons) {
      final id = m['id'] as int;
      batch.insert('lesson_list', {
        'topic_id': topicId,
        'lesson_id': id,
        'json': jsonEncode(m),
      });
    }
    await batch.commit(noResult: true);
  }

  Future<List<Map<String, dynamic>>> getLessonsForTopic(int topicId) async {
    final rows = await _db.query(
      'lesson_list',
      where: 'topic_id = ?',
      whereArgs: [topicId],
      orderBy: 'lesson_id ASC',
    );
    return rows
        .map((r) => jsonDecode(r['json']! as String) as Map<String, dynamic>)
        .toList();
  }

  Future<void> upsertLessonDetail(Map<String, dynamic> detail) async {
    final id = detail['id'] as int;
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.insert(
      'lesson_detail',
      {'lesson_id': id, 'json': jsonEncode(detail), 'synced_at': now},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>?> getLessonDetail(int lessonId) async {
    final rows = await _db.query(
      'lesson_detail',
      where: 'lesson_id = ?',
      whereArgs: [lessonId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return jsonDecode(rows.first['json']! as String) as Map<String, dynamic>;
  }

  Future<void> enqueueSync(String kind, Map<String, dynamic> payload) async {
    await _db.insert('sync_queue', {
      'kind': kind,
      'payload': jsonEncode(payload),
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'retry_count': 0,
    });
  }

  /// Read pending sync tasks oldest-first. Used by [OfflineTaskSyncService].
  Future<List<Map<String, Object?>>> fetchPendingSyncTasks({
    int limit = 100,
    int maxRetryCount = 5,
  }) async {
    return _db.query(
      'sync_queue',
      where: 'retry_count < ?',
      whereArgs: [maxRetryCount],
      orderBy: 'created_at ASC',
      limit: limit,
    );
  }

  Future<void> deleteSyncTask(int id) async {
    await _db.delete('sync_queue', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> bumpSyncRetry(int id) async {
    await _db.rawUpdate(
      'UPDATE sync_queue SET retry_count = retry_count + 1, last_attempt_at = ? WHERE id = ?',
      [DateTime.now().millisecondsSinceEpoch, id],
    );
  }

  Future<int> countPendingSyncTasks() async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS c FROM sync_queue WHERE retry_count < 5',
    );
    return (rows.first['c'] as int?) ?? 0;
  }

  // --- Topic progress (drives teacher dashboard + progress screen) ---

  /// Records activity on a topic. Mastery is bounded [0..1] and increases with
  /// engagement, decreases with explicit struggle signals.
  Future<void> upsertTopicProgress({
    required int grade,
    required String subject,
    required String topicId,
    required int messagesDelta,
    required int timeSpentSecondsDelta,
    required double masteryDelta,
    required int struggleDelta,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final existing = await _db.query(
      'topic_progress',
      where: 'grade = ? AND subject = ? AND topic_id = ?',
      whereArgs: [grade, subject, topicId],
      limit: 1,
    );
    if (existing.isEmpty) {
      final start = masteryDelta.clamp(0.0, 1.0);
      await _db.insert('topic_progress', {
        'grade': grade,
        'subject': subject,
        'topic_id': topicId,
        'mastery_score': start,
        'message_count': messagesDelta,
        'time_spent_seconds': timeSpentSecondsDelta,
        'struggle_count': struggleDelta,
        'last_activity_at': nowIso,
      });
      return;
    }
    final row = existing.first;
    final newMastery =
        ((row['mastery_score'] as num).toDouble() + masteryDelta).clamp(0.0, 1.0);
    await _db.update(
      'topic_progress',
      {
        'mastery_score': newMastery,
        'message_count':
            (row['message_count'] as int? ?? 0) + messagesDelta,
        'time_spent_seconds':
            (row['time_spent_seconds'] as int? ?? 0) + timeSpentSecondsDelta,
        'struggle_count':
            (row['struggle_count'] as int? ?? 0) + struggleDelta,
        'last_activity_at': nowIso,
      },
      where: 'grade = ? AND subject = ? AND topic_id = ?',
      whereArgs: [grade, subject, topicId],
    );
  }

  Future<List<Map<String, Object?>>> getAllTopicProgress() async {
    return _db.query('topic_progress', orderBy: 'last_activity_at DESC');
  }

  Future<List<Map<String, Object?>>> getStruggleTopics({int limit = 5}) async {
    // Topics the student worked on a lot but mastered little — likely struggles.
    return _db.rawQuery(
      'SELECT * FROM topic_progress '
      'WHERE message_count >= 2 AND mastery_score < 0.5 '
      'ORDER BY (struggle_count * 2 + message_count) DESC, mastery_score ASC '
      'LIMIT ?',
      [limit],
    );
  }

  Future<List<Map<String, Object?>>> getRecentChatSessions({int limit = 5}) async {
    return _db.query(
      'chat_sessions',
      orderBy: 'last_message_at DESC',
      limit: limit,
    );
  }

  Future<int> countChatSessionsSince(DateTime since) async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS c FROM chat_sessions WHERE last_message_at >= ?',
      [since.toIso8601String()],
    );
    return (rows.first['c'] as int?) ?? 0;
  }

  Future<int> countMessagesSince(DateTime since) async {
    final rows = await _db.rawQuery(
      'SELECT COUNT(*) AS c FROM messages WHERE created_at >= ?',
      [since.toIso8601String()],
    );
    return (rows.first['c'] as int?) ?? 0;
  }

  // --- Curriculum corpus (RAG) ---

  Future<int> insertCurriculumChunk({
    required String sourceId,
    required String sourceTitle,
    required int grade,
    required String subject,
    required String chapter,
    required int chunkIndex,
    required String text,
    String? pageLabel,
  }) async {
    return _db.insert(
      'curriculum_chunks',
      {
        'source_id': sourceId,
        'source_title': sourceTitle,
        'grade': grade,
        'subject': subject,
        'chapter': chapter,
        'chunk_index': chunkIndex,
        'text': text,
        'page_label': pageLabel,
        'added_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> countCurriculumChunks({int? grade, String? subject}) async {
    if (grade == null && subject == null) {
      final r = await _db.rawQuery('SELECT COUNT(*) AS c FROM curriculum_chunks');
      return (r.first['c'] as int?) ?? 0;
    }
    final where = <String>[];
    final args = <Object?>[];
    if (grade != null) {
      where.add('grade = ?');
      args.add(grade);
    }
    if (subject != null) {
      where.add('subject = ?');
      args.add(subject);
    }
    final r = await _db.rawQuery(
      'SELECT COUNT(*) AS c FROM curriculum_chunks WHERE ${where.join(' AND ')}',
      args,
    );
    return (r.first['c'] as int?) ?? 0;
  }

  Future<List<Map<String, Object?>>> listCurriculumSources() async {
    return _db.rawQuery('''
SELECT
  source_id,
  MIN(source_title) AS source_title,
  MIN(grade) AS grade,
  MIN(subject) AS subject,
  COUNT(*) AS chunk_count,
  MAX(added_at) AS added_at
FROM curriculum_chunks
GROUP BY source_id
ORDER BY MAX(added_at) DESC
''');
  }

  Future<void> deleteCurriculumSource(String sourceId) async {
    await _db.delete(
      'curriculum_chunks',
      where: 'source_id = ?',
      whereArgs: [sourceId],
    );
  }

  /// Searches curriculum_chunks for the given query. Tries FTS5 first;
  /// falls back to LIKE if the virtual table is missing or the query
  /// has no matchable tokens.
  Future<List<Map<String, Object?>>> searchCurriculum({
    required String query,
    int? grade,
    String? subject,
    int limit = 3,
  }) async {
    final cleaned = query.trim();
    if (cleaned.isEmpty) return const [];

    // FTS5 path
    try {
      final ftsTokens = _ftsTokensFor(cleaned);
      if (ftsTokens.isNotEmpty) {
        final where = <String>['curriculum_fts MATCH ?'];
        final args = <Object?>[ftsTokens];
        if (grade != null) {
          where.add('c.grade = ?');
          args.add(grade);
        }
        if (subject != null) {
          where.add('c.subject = ?');
          args.add(subject);
        }
        args.add(limit);
        final rows = await _db.rawQuery('''
SELECT c.*, bm25(curriculum_fts) AS rank
FROM curriculum_fts
JOIN curriculum_chunks c ON c.id = curriculum_fts.rowid
WHERE ${where.join(' AND ')}
ORDER BY rank
LIMIT ?
''', args);
        if (rows.isNotEmpty) return rows;
      }
    } catch (_) {
      // Fall through to LIKE search.
    }

    // LIKE fallback — slower but always works.
    final words = cleaned
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 2)
        .take(4)
        .toList();
    if (words.isEmpty) return const [];
    final whereParts = words.map((_) => 'text LIKE ?').toList();
    final args = <Object?>[for (final w in words) '%$w%'];
    if (grade != null) {
      whereParts.add('grade = ?');
      args.add(grade);
    }
    if (subject != null) {
      whereParts.add('subject = ?');
      args.add(subject);
    }
    args.add(limit);
    return _db.rawQuery(
      'SELECT * FROM curriculum_chunks WHERE ${whereParts.join(' AND ')} LIMIT ?',
      args,
    );
  }

  /// Build an FTS5 OR-query of the meaningful tokens, keeping only
  /// tokens that won't break the parser. Returns empty if nothing usable.
  String _ftsTokensFor(String input) {
    final tokens = input
        .replaceAll(RegExp(r'[^\wऀ-ॿ\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 2)
        .take(8)
        .toList();
    if (tokens.isEmpty) return '';
    return tokens.join(' OR ');
  }
}
