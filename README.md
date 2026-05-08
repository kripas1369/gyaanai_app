# GyaanAi — Offline AI Tutor for Nepal, on a $150 Phone

> **Frontier intelligence in any pocket, in any language, with no signal.**
>
> A Gemma 4 multimodal AI tutor that runs **fully on-device** for students in
> Nepal — works in airplane mode, costs zero per inference, grounds every
> answer in the actual Nepal NCF curriculum, and gives the teacher a class-
> wide progress view.

Submission for **The Gemma 4 Good Hackathon** (Kaggle, May 2026) — Digital
Equity & Inclusivity track.

---

## What the app does in 30 seconds

1. **Snap a photo** of a textbook problem → Gemma 4 multimodal solves it on
   the phone, step by step, in the student's language (English or Nepali).
2. **Ask a follow-up** (text or voice) → the model retrieves the matching
   passage from the indexed Nepal NCF curriculum and **cites the chapter**
   under its answer.
3. **Tap the speaker** → answer is read aloud in Nepali (or English),
   offline if the device has the Nepali TTS pack.
4. **Teacher view** shows aggregated mastery + struggles for the class —
   even when student devices were offline and synced hours later.

---

## Why it's different

Most "offline AI tutor" submissions stop at "wrap a local LLM in chat." This
project layers four ideas judges asked for in the brief:

| Brief feature | What we shipped |
|---|---|
| **Local frontier intelligence** | Gemma 4 E2B multimodal via LiteRT (`flutter_gemma`), end-to-end on-device. RAM-aware (parses `/proc/meminfo`), GPU→CPU backend fallback, status-13 retry, KV-cache lifecycle, prefill timeout. |
| **Multimodal understanding** | Photo-of-textbook → answer pipeline, with KV-cache fast path correctly bypassed when an image is present. |
| **Agentic retrieval** | On-device curriculum corpus (SQLite + FTS5). Top-3 NCF passages retrieved per question and prepended to the system prompt. Citations rendered as tappable chips and persisted with each assistant message. |
| **Linguistic diversity** | Nepali system prompt; Devanagari-aware TTS; speech-to-text in Nepali. Built-in 10-question diagnostic that scores how much of each reply comes back in Nepali. |
| **Empower the educator** | Teacher dashboard reading from the same local DB: weekly summary, subject-mastery bars, struggle list, recent sessions. Sync queue drains to Django when reachable so the teacher can see the whole class even if students are offline. |

---

## Architecture

```
┌─────────────────────────── Phone ────────────────────────────┐
│                                                              │
│  Flutter UI (Riverpod)                                       │
│   ├─ Splash → seeds curriculum on first launch              │
│   ├─ Chat (text · photo · voice in / voice out)             │
│   ├─ Teacher dashboard                                       │
│   ├─ Curriculum library                                      │
│   └─ Nepali quality test (10-question diagnostic)            │
│            │                                                 │
│            ▼                                                 │
│   HybridAiService                                            │
│   ├─ Online path  → Django /api/ai/chat/stream (SSE)         │
│   └─ Offline path → GemmaOfflineService                      │
│                       │                                      │
│                       ▼                                      │
│         flutter_gemma (LiteRT / MediaPipe)                   │
│         Gemma 4 E2B on GPU→CPU                               │
│                       ▲                                      │
│                       │ pre-prompt context block             │
│                       │                                      │
│   CurriculumRagService ──── search ───┐                      │
│                                       ▼                      │
│         SQLite (sqflite)                                     │
│         ├─ chat_sessions, messages (+ metadata: citations)   │
│         ├─ topic_progress    (drives teacher dashboard)      │
│         ├─ sync_queue        (offline-first chat → Django)   │
│         ├─ curriculum_chunks                                 │
│         └─ curriculum_fts (FTS5 virtual table)               │
│                                                              │
│   VoiceService                                               │
│   ├─ flutter_tts        → Nepali TTS (offline if pack ok)    │
│   └─ speech_to_text     → Nepali STT (platform recognizer)   │
│                                                              │
└──────────────────────────────────────────────────────────────┘
                       │ optional sync
                       ▼
            Django backend (gyaanai_backend)
            ├─ /api/ai/model/info, /download   (model file)
            ├─ /api/ai/chat/stream             (online fallback)
            ├─ /api/ai/sync/chat-message       (offline replay)
            └─ /api/progress/sync              (teacher backfill)
```

**Key engineering** (every file path is a real file in this repo):

- `lib/gyaan_ai/services/gemma_offline_service.dart` — 1300 lines of
  production LiteRT integration. Adaptive token / context limits per
  detected RAM tier, persisted backend pick, KV-cache reset on Stop /
  timeout / context refresh, mutex on inference, multimodal prefill
  bypassing the fast path correctly.
- `lib/gyaan_ai/services/curriculum_index_service.dart` /
  `curriculum_rag_service.dart` — corpus management, FTS5 search with LIKE
  fallback, chunk assembly, citation extraction.
- `lib/gyaan_ai/services/progress_service.dart` — derives mastery from
  chat usage; flags struggle phrases in either language.
- `lib/gyaan_ai/services/offline_task_sync_service.dart` — drains the
  sync queue (chat messages + progress) to Django when reachable.
- `lib/data/services/local_db_service.dart` — single SQLite layer; v4
  schema with migrations, FTS5 triggers.

---

## Reproduce in 5 minutes

```sh
git clone <this repo>
cd gyaanai

# 1. Flutter deps
flutter --version           # tested on Flutter 3.27 / Dart 3.10
flutter pub get

# 2. Configure the backend URL (where the model is served from)
#    Default constant is in lib/data/services/app_settings_service.dart.
#    Override at run-time to point at your local Django:
flutter run --dart-define=DJANGO_BASE_URL=http://<LAN-IP>:8080

# 3. Or — for the bundled cloud demo — just:
flutter run

# 4. On first launch:
#    - Splash downloads gemma-4-E2B-it.litertlm (~2.4 GB) from the
#      configured backend (resumable, validated by size).
#    - Splash auto-imports the bundled NCF curriculum into FTS5.
#    - You're dropped into the grade picker. Pick Class 9, Mathematics,
#      ask "Solve 2x + 5 = 13" and the answer comes back with a chip
#      reading "NCF Class 9 Mathematics · Ch. Algebra · p. 4.1".
```

Backend (Django) lives in a separate repo. See `DJANGO_REQUIREMENTS.md` for
the four endpoints the app expects.

---

## Demo highlights for the video

- **Airplane-mode toggle visible on screen** while the photo→answer demo
  runs. (Nothing leaves the phone for inference; only model download and
  optional sync.)
- **Citation chip** under the answer ("NCF Class 9 Mathematics · Ch.
  Algebra · p. 4.1"). Tap → see the actual source passage.
- **Teacher view** with this week's struggles aggregated from real chat
  usage — not dummy data.

---

## File map (everything that matters)

```
lib/
├── main.dart                                      # Riverpod root
├── data/services/
│   ├── local_db_service.dart                      # SQLite v4
│   ├── app_settings_service.dart                  # backend URL, prefs
│   └── api_service.dart
└── gyaan_ai/
    ├── providers/gyaan_ai_providers.dart          # All Riverpod providers
    ├── services/
    │   ├── gemma_offline_service.dart             # LiteRT wrapper
    │   ├── hybrid_ai_service.dart                 # online/offline router
    │   ├── model_loader_service.dart              # resumable model DL
    │   ├── conversation_memory_manager.dart       # KV cache + summary
    │   ├── curriculum_index_service.dart          # corpus + FTS5
    │   ├── curriculum_rag_service.dart            # retrieve + format
    │   ├── progress_service.dart                  # teacher metrics
    │   ├── offline_task_sync_service.dart         # queue drainer
    │   ├── voice_service.dart                     # TTS + STT
    │   ├── translation_service.dart
    │   ├── gyaan_ai_chat_repository.dart
    │   └── gyaan_ai_system_prompt.dart            # bilingual prompt
    └── screens/
        ├── splash_screen.dart                     # init + seed curriculum
        ├── model_download_screen.dart
        ├── grade_selection_screen.dart
        ├── subject_selection_screen.dart
        ├── gyaan_ai_chat_screen.dart              # main UI
        ├── teacher_dashboard_screen.dart          # ★ class progress
        ├── curriculum_library_screen.dart         # ★ RAG sources
        ├── nepali_quality_test_screen.dart        # ★ 10-Q diagnostic
        └── ...
assets/
├── curriculum/seed_ncf.json                       # 9 NCF chapters
├── images/
└── ...
```

Files marked ★ are new for the hackathon submission.

---

## Tech stack

- **Flutter** 3.27, **Dart** 3.10, **Riverpod** 2 for state
- **Gemma 4 E2B** via `flutter_gemma` 0.14 (LiteRT-LM / MediaPipe)
- **SQLite** (`sqflite`) with **FTS5** virtual table for retrieval
- **flutter_tts** + **speech_to_text** for voice
- **Django** REST backend for the optional online accelerator and the
  model file host

---

## Licence

MIT. See `LICENSE`.

---

## Credits

Built for the Gemma 4 Good Hackathon. Nepal NCF curriculum content
paraphrased from open-source CDC textbooks for demonstration. Real
deployments should use officially licensed textbook sources.
