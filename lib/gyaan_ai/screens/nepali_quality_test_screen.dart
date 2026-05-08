import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/gyaan_ai_providers.dart';
import '../services/gyaan_ai_system_prompt.dart';
import '../theme/gyaan_ai_theme.dart';

/// Pre-shoot diagnostic for the hackathon video.
///
/// Runs 10 real Nepal NCF Class 8/9 questions through the on-device Gemma 4
/// E2B and shows the responses side-by-side with the expected answers, so
/// you can decide in 60 seconds whether to commit to the "Nepali" pitch in
/// the demo.
///
/// Important: every question is asked in Nepali (Devanagari) — the system
/// prompt instructs the model to reply in the same script. If most outputs
/// come back in English or are garbled, drop the Nepali angle from the
/// video and lean on offline + multimodal + free + private instead.
class NepaliQualityTestScreen extends ConsumerStatefulWidget {
  const NepaliQualityTestScreen({super.key});

  @override
  ConsumerState<NepaliQualityTestScreen> createState() =>
      _NepaliQualityTestScreenState();
}

class _NepaliQualityTestScreenState
    extends ConsumerState<NepaliQualityTestScreen> {
  final List<_Probe> _probes = _kProbes
      .map((p) => _Probe(spec: p))
      .toList();
  bool _running = false;
  int _runningIndex = -1;
  String? _modelError;

  Future<void> _runAll() async {
    if (_running) return;
    setState(() {
      _running = true;
      for (final p in _probes) {
        p.reset();
      }
    });

    final gemma = ref.read(gemmaOfflineProvider);
    if (!gemma.isReady) {
      final ok = await gemma.initialize();
      if (!ok) {
        setState(() {
          _running = false;
          _modelError =
              'Offline model is not loaded. Open the chat screen once to download/initialize it.';
        });
        return;
      }
    }

    for (var i = 0; i < _probes.length; i++) {
      if (!mounted) return;
      setState(() => _runningIndex = i);
      final probe = _probes[i];
      final spec = probe.spec;
      final sw = Stopwatch()..start();
      final system = buildGyaanAiSystemPrompt(
        grade: spec.grade,
        subjectEnglish: spec.subject,
      );

      var lastAcc = '';
      try {
        await for (final acc in gemma.runInferenceAccumulating(
          grade: spec.grade,
          subjectEnglish: spec.subject,
          userMessage: spec.questionNepali,
          systemPrompt: system,
          sessionId: 900000 + i, // dedicated diagnostic session ids
        )) {
          lastAcc = acc;
          if (!mounted) return;
          setState(() {
            probe.partial = acc;
          });
        }
      } catch (e) {
        if (!mounted) return;
        setState(() {
          probe.error = e.toString();
        });
        continue;
      }
      sw.stop();
      if (!mounted) return;
      setState(() {
        probe.partial = lastAcc;
        probe.elapsedMs = sw.elapsedMilliseconds;
        probe.scriptScore = _scoreNepaliScript(lastAcc);
      });
    }

    if (!mounted) return;
    setState(() {
      _running = false;
      _runningIndex = -1;
    });
  }

  /// Fraction of letter codepoints in the response that are Devanagari.
  /// 1.0 = pure Nepali, 0.0 = pure Latin/English. Numerals don't count
  /// either way (formulas should stay in Latin).
  double _scoreNepaliScript(String text) {
    var nepali = 0;
    var latin = 0;
    for (final code in text.runes) {
      if (code >= 0x0900 && code <= 0x097F) {
        nepali++;
      } else if ((code >= 0x41 && code <= 0x5A) ||
          (code >= 0x61 && code <= 0x7A)) {
        latin++;
      }
    }
    final total = nepali + latin;
    if (total == 0) return 0;
    return nepali / total;
  }

  double get _aggregateNepaliScore {
    final completed =
        _probes.where((p) => p.partial.isNotEmpty && p.error == null).toList();
    if (completed.isEmpty) return 0;
    return completed.map((p) => p.scriptScore).reduce((a, b) => a + b) /
        completed.length;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GyaanAiColors.background,
      appBar: AppBar(
        title: const Text('Nepali quality test'),
        backgroundColor: GyaanAiColors.background,
        foregroundColor: GyaanAiColors.primary,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _Header(
            running: _running,
            aggregate: _aggregateNepaliScore,
            completed: _probes
                .where((p) => p.partial.isNotEmpty || p.error != null)
                .length,
            total: _probes.length,
            onRun: _runAll,
          ),
          if (_modelError != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEE2E2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _modelError!,
                style: const TextStyle(color: Color(0xFFB91C1C)),
              ),
            ),
          ],
          const SizedBox(height: 12),
          for (var i = 0; i < _probes.length; i++)
            _ProbeCard(
              probe: _probes[i],
              isCurrent: i == _runningIndex,
            ),
          const SizedBox(height: 32),
          const _InterpretationGuide(),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.running,
    required this.aggregate,
    required this.completed,
    required this.total,
    required this.onRun,
  });

  final bool running;
  final double aggregate;
  final int completed;
  final int total;
  final VoidCallback onRun;

  @override
  Widget build(BuildContext context) {
    final pct = (aggregate * 100).toStringAsFixed(0);
    final verdict = aggregate >= 0.8
        ? 'Strong — keep the Nepali pitch'
        : aggregate >= 0.5
            ? 'Mixed — consider bilingual framing'
            : aggregate > 0
                ? 'Weak — drop Nepali from the pitch'
                : 'No data yet';
    final verdictColor = aggregate >= 0.8
        ? const Color(0xFF22C55E)
        : aggregate >= 0.5
            ? const Color(0xFFF9A825)
            : aggregate > 0
                ? const Color(0xFFEF4444)
                : GyaanAiColors.textSecondary;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: GyaanAiColors.gradientHero,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.science_outlined, color: Colors.white),
              SizedBox(width: 8),
              Text(
                'Nepali output check',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Asks 10 real Class 8/9 questions in Nepali and measures how much '
            'of the reply comes back in Devanagari.',
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$pct% Nepali',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$completed / $total complete',
                  style: const TextStyle(color: Colors.white),
                ),
              ),
              FilledButton.icon(
                onPressed: running ? null : onRun,
                icon: running
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.play_arrow_rounded),
                label: Text(running ? 'Running…' : 'Run all'),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: GyaanAiColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 6,
            ),
            decoration: BoxDecoration(
              color: verdictColor,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Verdict: $verdict',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProbeCard extends StatelessWidget {
  const _ProbeCard({required this.probe, required this.isCurrent});

  final _Probe probe;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final pct = (probe.scriptScore * 100).toStringAsFixed(0);
    final spec = probe.spec;
    final color = probe.scriptScore >= 0.8
        ? const Color(0xFF22C55E)
        : probe.scriptScore >= 0.5
            ? const Color(0xFFF9A825)
            : const Color(0xFFEF4444);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: GyaanAiColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isCurrent
              ? GyaanAiColors.primary
              : Colors.black.withValues(alpha: 0.06),
          width: isCurrent ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${spec.subject} · Class ${spec.grade} · ${spec.chapter}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: GyaanAiColors.textPrimary,
                  ),
                ),
              ),
              if (probe.partial.isNotEmpty || probe.error != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '$pct%',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            spec.questionNepali,
            style: const TextStyle(color: GyaanAiColors.textPrimary),
          ),
          if (spec.expectedAnswer != null) ...[
            const SizedBox(height: 4),
            Text(
              'Expected: ${spec.expectedAnswer}',
              style: TextStyle(
                color: GyaanAiColors.textSecondary,
                fontSize: 12,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
          const SizedBox(height: 8),
          if (probe.error != null)
            Text(
              'Error: ${probe.error}',
              style: const TextStyle(color: Color(0xFFEF4444)),
            )
          else if (probe.partial.isEmpty)
            Text(
              isCurrent ? 'Running…' : 'Not run yet',
              style: TextStyle(color: GyaanAiColors.textSecondary),
            )
          else ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: GyaanAiColors.surfaceVariant,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                probe.partial,
                style: const TextStyle(
                  color: GyaanAiColors.textPrimary,
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${probe.elapsedMs} ms',
              style: TextStyle(
                color: GyaanAiColors.textSecondary,
                fontSize: 11,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InterpretationGuide extends StatelessWidget {
  const _InterpretationGuide();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: GyaanAiColors.surfaceVariant,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          Text(
            'How to read these scores',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: GyaanAiColors.textPrimary,
            ),
          ),
          SizedBox(height: 8),
          Text(
            '≥ 80% Nepali — the model speaks Nepali well enough to demo. '
            'Lead with Nepali in the video.',
            style: TextStyle(color: GyaanAiColors.textSecondary, height: 1.5),
          ),
          SizedBox(height: 4),
          Text(
            '50–80% — bilingual replies. Show one Nepali answer in the video, '
            'pitch as "answers in your language".',
            style: TextStyle(color: GyaanAiColors.textSecondary, height: 1.5),
          ),
          SizedBox(height: 4),
          Text(
            '< 50% — the model defaults to English. Drop Nepali from the '
            'pitch, lean on offline + multimodal + free.',
            style: TextStyle(color: GyaanAiColors.textSecondary, height: 1.5),
          ),
          SizedBox(height: 8),
          Text(
            'Numerals, formulas, and code are intentionally Latin even on a '
            'high-Nepali response — the percentage only counts letters.',
            style: TextStyle(
              color: GyaanAiColors.textHint,
              height: 1.5,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _Probe {
  _Probe({required this.spec});
  final _ProbeSpec spec;
  String partial = '';
  String? error;
  int elapsedMs = 0;
  double scriptScore = 0;

  void reset() {
    partial = '';
    error = null;
    elapsedMs = 0;
    scriptScore = 0;
  }
}

class _ProbeSpec {
  const _ProbeSpec({
    required this.grade,
    required this.subject,
    required this.chapter,
    required this.questionNepali,
    this.expectedAnswer,
  });

  final int grade;
  final String subject;
  final String chapter;
  final String questionNepali;
  final String? expectedAnswer;
}

/// 10 real Class 8/9 questions translated into Nepali. Each is a known
/// curriculum problem with a verifiable answer so we can spot when the
/// model drifts (regardless of script).
const List<_ProbeSpec> _kProbes = [
  _ProbeSpec(
    grade: 9,
    subject: 'Mathematics',
    chapter: 'Algebra',
    questionNepali:
        'समीकरण समाधान गर्नुहोस्: 2x + 5 = 13। चरण-चरणमा देखाउनुहोस्।',
    expectedAnswer: 'x = 4',
  ),
  _ProbeSpec(
    grade: 9,
    subject: 'Mathematics',
    chapter: 'Geometry',
    questionNepali:
        'पाइथागोरस प्रमेय के हो? एउटा सजिलो उदाहरणसहित नेपालीमा व्याख्या गर्नुहोस्।',
    expectedAnswer: 'a² + b² = c² (समकोण त्रिभुज)',
  ),
  _ProbeSpec(
    grade: 8,
    subject: 'Mathematics',
    chapter: 'Number Theory',
    questionNepali: '12 र 18 को HCF र LCM निकाल्नुहोस्।',
    expectedAnswer: 'HCF = 6, LCM = 36',
  ),
  _ProbeSpec(
    grade: 9,
    subject: 'Mathematics',
    chapter: 'Commercial Math',
    questionNepali:
        'एक पसलेले रेडियोको मूल्य रु ४,५०० राख्यो। १०% छुट दिएर पनि २५% नाफा कमाउँछ। लागत मूल्य कति हो?',
    expectedAnswer: 'लागत = रु 3,240',
  ),
  _ProbeSpec(
    grade: 9,
    subject: 'Science',
    chapter: 'Biology',
    questionNepali:
        'प्रकाश संश्लेषण के हो? चरण-चरणमा सरल नेपालीमा व्याख्या गर्नुहोस्।',
  ),
  _ProbeSpec(
    grade: 9,
    subject: 'Science',
    chapter: 'Physics',
    questionNepali:
        'न्युटनको दोस्रो नियम के हो? नेपालमा कुनै दैनिक उदाहरण दिनुहोस्।',
    expectedAnswer: 'F = ma',
  ),
  _ProbeSpec(
    grade: 8,
    subject: 'Science',
    chapter: 'Chemistry',
    questionNepali: 'अम्ल र क्षार बीचको भिन्नता के हो? प्रत्येकको दुई उदाहरण दिनुहोस्।',
  ),
  _ProbeSpec(
    grade: 9,
    subject: 'Social Studies',
    chapter: 'Geography of Nepal',
    questionNepali:
        'नेपालका हिमाली, पहाडी र तराई क्षेत्रको भौगोलिक विशेषता वर्णन गर्नुहोस्।',
  ),
  _ProbeSpec(
    grade: 9,
    subject: 'English',
    chapter: 'Grammar',
    questionNepali:
        'सक्रिय र निष्क्रिय वाक्यको भिन्नता के हो? दुई उदाहरणसहित नेपालीमा बुझाउनुहोस्।',
  ),
  _ProbeSpec(
    grade: 8,
    subject: 'Mathematics',
    chapter: 'Arithmetic',
    questionNepali: 'प्रतिशत कसरी निकाल्ने? ४० को २५% कति हुन्छ? चरणसहित।',
    expectedAnswer: '10',
  ),
];
