import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../providers/gyaan_ai_providers.dart';
import '../services/progress_service.dart';
import '../theme/gyaan_ai_theme.dart';

/// Teacher view that summarises everything happening in the local DB:
/// recent sessions, mastery per subject, and the topics the student appears
/// to be struggling with. All data is real — derived from chat usage.
///
/// Designed to be the "wow moment" in the hackathon demo: a teacher can see
/// in 10 seconds where their class is stuck, even when student progress was
/// only synced hours later from offline devices.
class TeacherDashboardScreen extends ConsumerStatefulWidget {
  const TeacherDashboardScreen({super.key});

  @override
  ConsumerState<TeacherDashboardScreen> createState() =>
      _TeacherDashboardScreenState();
}

class _TeacherDashboardScreenState
    extends ConsumerState<TeacherDashboardScreen> {
  late Future<_DashboardData> _data;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  Future<_DashboardData> _load() async {
    final progress = ref.read(progressServiceProvider);
    final summary = await progress.getWeekSummary();
    final mastery = await progress.getMasteryBySubject();
    final struggles = await progress.getStruggles(limit: 5);
    final recent = await progress.getRecentSessions(limit: 6);
    return _DashboardData(
      summary: summary,
      mastery: mastery,
      struggles: struggles,
      recent: recent,
    );
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() => _data = next);
    await next;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GyaanAiColors.background,
      appBar: AppBar(
        title: const Text('Teacher dashboard'),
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
      body: FutureBuilder<_DashboardData>(
        future: _data,
        builder: (ctx, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Could not load dashboard: ${snap.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final data = snap.data!;
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _SummaryCard(summary: data.summary),
                const SizedBox(height: 20),
                _SectionHeader(
                  title: 'Subject mastery',
                  subtitle: 'Average across topics asked about',
                ),
                const SizedBox(height: 8),
                if (data.mastery.isEmpty)
                  const _EmptyHint(
                    text:
                        'No subjects yet. Ask GyaanAi a question in chat — it will appear here.',
                  )
                else
                  ...data.mastery.map((m) => _MasteryBar(mastery: m)),
                const SizedBox(height: 20),
                _SectionHeader(
                  title: 'Common struggles',
                  subtitle: 'Topics with low mastery and high engagement',
                ),
                const SizedBox(height: 8),
                if (data.struggles.isEmpty)
                  const _EmptyHint(
                    text:
                        'Nothing flagged. Struggles appear when a topic has 2+ messages and mastery below 50%.',
                  )
                else
                  ...data.struggles.map((s) => _StruggleCard(topic: s)),
                const SizedBox(height: 20),
                _SectionHeader(
                  title: 'Recent activity',
                  subtitle: 'Latest chat sessions on this device',
                ),
                const SizedBox(height: 8),
                if (data.recent.isEmpty)
                  const _EmptyHint(text: 'No chats yet.')
                else
                  ...data.recent.map(_RecentSessionTile.fromRow),
                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DashboardData {
  final ClassSummary summary;
  final List<SubjectMastery> mastery;
  final List<StruggleTopic> struggles;
  final List<Map<String, Object?>> recent;

  _DashboardData({
    required this.summary,
    required this.mastery,
    required this.struggles,
    required this.recent,
  });
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.summary});
  final ClassSummary summary;

  @override
  Widget build(BuildContext context) {
    final masteryPct = (summary.overallMastery * 100).toStringAsFixed(0);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: GyaanAiColors.gradientHero,
        borderRadius: BorderRadius.circular(20),
        boxShadow: GyaanAiShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.groups_2_rounded, color: Colors.white),
              const SizedBox(width: 8),
              Text(
                'This week',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _SummaryStat(label: 'Sessions', value: '${summary.totalSessions}'),
              _SummaryStat(
                label: 'Questions',
                value: '${summary.totalMessages}',
              ),
              _SummaryStat(
                label: 'Time',
                value: '${summary.totalMinutes}m',
              ),
              _SummaryStat(
                label: 'Subjects',
                value: '${summary.activeSubjects}',
              ),
              _SummaryStat(label: 'Mastery', value: '$masteryPct%'),
            ],
          ),
        ],
      ),
    );
  }
}

class _SummaryStat extends StatelessWidget {
  const _SummaryStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.subtitle});
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: GyaanAiColors.textPrimary,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(
              color: GyaanAiColors.textSecondary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _MasteryBar extends StatelessWidget {
  const _MasteryBar({required this.mastery});
  final SubjectMastery mastery;

  Color _colorFor(double m) {
    if (m >= 0.7) return const Color(0xFF22C55E);
    if (m >= 0.4) return const Color(0xFFF9A825);
    return const Color(0xFFEF4444);
  }

  @override
  Widget build(BuildContext context) {
    final pct = (mastery.mastery * 100).toStringAsFixed(0);
    final color = _colorFor(mastery.mastery);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: GyaanAiColors.surface,
        borderRadius: BorderRadius.circular(14),
        boxShadow: GyaanAiShadows.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${mastery.subject} · Class ${mastery.grade}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: GyaanAiColors.textPrimary,
                  ),
                ),
              ),
              Text(
                '$pct%',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: mastery.mastery.clamp(0, 1),
              minHeight: 8,
              backgroundColor: GyaanAiColors.surfaceVariant,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${mastery.topicCount} topic${mastery.topicCount == 1 ? '' : 's'} · ${mastery.messageCount} question${mastery.messageCount == 1 ? '' : 's'}',
            style: TextStyle(
              color: GyaanAiColors.textSecondary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _StruggleCard extends StatelessWidget {
  const _StruggleCard({required this.topic});
  final StruggleTopic topic;

  @override
  Widget build(BuildContext context) {
    final pct = (topic.mastery * 100).toStringAsFixed(0);
    final ago = _shortAgo(topic.lastActivity);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: GyaanAiColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFEE2E2)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFFFEE2E2),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.warning_amber_rounded,
              color: Color(0xFFEF4444),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _humanTopic(topic.topicId),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: GyaanAiColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${topic.subject} · Class ${topic.grade} · $ago',
                  style: TextStyle(
                    color: GyaanAiColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$pct%',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFEF4444),
                ),
              ),
              Text(
                '${topic.messageCount} Qs',
                style: TextStyle(
                  color: GyaanAiColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RecentSessionTile extends StatelessWidget {
  const _RecentSessionTile({
    required this.title,
    required this.subject,
    required this.grade,
    required this.lastActivity,
  });

  factory _RecentSessionTile.fromRow(Map<String, Object?> row) {
    return _RecentSessionTile(
      title: (row['title'] as String? ?? 'Chat').trim(),
      subject: row['subject'] as String? ?? '',
      grade: (row['grade'] as int?) ?? 0,
      lastActivity:
          DateTime.tryParse(row['last_message_at'] as String? ?? '') ??
              DateTime.now(),
    );
  }

  final String title;
  final String subject;
  final int grade;
  final DateTime lastActivity;

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('MMM d, h:mm a');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: GyaanAiColors.surface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: GyaanAiShadows.card,
      ),
      child: Row(
        children: [
          const Icon(
            Icons.chat_bubble_outline_rounded,
            color: GyaanAiColors.secondary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: GyaanAiColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$subject · Class $grade · ${fmt.format(lastActivity)}',
                  style: TextStyle(
                    color: GyaanAiColors.textSecondary,
                    fontSize: 12,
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

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: GyaanAiColors.surfaceVariant,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            color: GyaanAiColors.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: GyaanAiColors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

String _humanTopic(String topicId) {
  if (topicId == 'general') return 'General questions';
  return topicId
      .split('-')
      .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
      .join(' ');
}

String _shortAgo(DateTime t) {
  final diff = DateTime.now().difference(t);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}
