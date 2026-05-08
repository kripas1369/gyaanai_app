# GyaanAi — Offline AI Tutor for Nepal, on a $150 Phone

**Track: Digital Equity & Inclusivity**

---

## The problem

There are about 7 million school-age students in Nepal. They share three
realities at once:

1. **Internet is unreliable.** Even in Kathmandu, daily power cuts and weak
   2G mean a cloud-based AI tutor cannot be relied on. Outside the valley,
   it is often simply not an option.
2. **Cloud AI is too expensive.** A monthly ChatGPT-style subscription
   costs more than the monthly food budget for many families.
3. **English is not the first language.** Nepal's National Curriculum
   Framework (NCF) is increasingly Nepali-medium, but almost every general-
   purpose AI assistant defaults to English.

A teacher I work with manages 40 students per class. She cannot give 1:1
attention. The students who fall behind do not catch up.

GyaanAi is the answer: a Gemma 4 multimodal tutor that runs **entirely on a
mid-range Android phone**, replies in **Nepali or English**, **grounds every
answer in the actual NCF curriculum**, and gives the teacher a **class-wide
view** of who is stuck.

## Demo in 30 seconds

A Class 9 student opens GyaanAi in airplane mode. She points the camera at a
quadratic equation in her textbook. Three seconds later the answer streams
in Nepali, with a chip below it reading **"NCF Class 9 Mathematics ·
Ch. Algebra · p. 4.2"**. Tapping the chip reveals the exact textbook passage
the model used. She taps the speaker — the answer is read aloud in Nepali.
She presses the microphone, asks a follow-up question by voice in Nepali,
and the cycle repeats. Hours later, when her phone next sees Wi-Fi, the
session syncs to the school. The teacher's dashboard now shows the whole
class struggling with Algebra Chapter 4 — and tomorrow's lesson can adapt.

Nothing left the phone for inference. The model is 2.4 GB, sitting in the
app's documents directory.

## What we built on top of Gemma 4

A naive submission for this challenge would wrap a local model in a chat UI.
We ship four extras that align with what the brief explicitly asks for:

### 1. LiteRT execution that survives a real phone

`lib/gyaan_ai/services/gemma_offline_service.dart` is the heart. 1300 lines.
We had to do real engineering to make Gemma 4 E2B usable on a 3 GB-RAM
device:

- **Adaptive token / context budget per RAM tier**, parsed directly from
  `/proc/meminfo` (the Flutter `ProcessInfo.maxRss × multiplier` heuristic
  was wrong on low-end devices and was OOMing).
- **GPU-then-CPU backend fallback**, with the working backend persisted to
  `SharedPreferences` so the next cold start skips known-bad combinations.
  We ran into LiteRT status-13 (`DYNAMIC_UPDATE_SLICE` / XNNPACK) and built
  a retry loop that swaps backends and reloads the model.
- **KV-cache lifecycle**. `flutter_gemma`'s `_createCompleter` is only
  reset when the InferenceChat session is `close()`-d via the `onClose`
  callback. Without this, calling `createChat()` returns the *old* native
  session — same KV cache, same subject context — silently. We track every
  chat object and call `session.close()` on dispose, on Stop, on timeout,
  and on grade/subject change. The Stop button now actually stops, instead
  of leaking a half-finished assistant turn into the next user message.
- **Multimodal prefill** with a fast KV-reuse path that **correctly
  bypasses** when an image is attached, because vision tokens must be
  paired with the system prompt for correct encoding.
- **Stall and prefill timeouts** (15 s / 30 s / 60 s) that surface a
  user-friendly error and reset the cache instead of freezing the UI.

### 2. On-device curriculum RAG (the differentiator)

The brief calls out *agentic retrieval to ensure accurate, grounded
outputs*. We took it literally. Nepal NCF chapters are stored in
`assets/curriculum/seed_ncf.json` and imported on first launch into a SQLite
table backed by an FTS5 virtual table with `unicode61` tokenization that
handles both Latin and Devanagari.

For every chat turn:

1. `CurriculumRagService.retrieve()` runs an FTS5 BM25 search scoped to the
   current grade and subject; if nothing matches, it broadens to subject
   only.
2. The top 3 passages (capped at ~600 chars each, 1500 total) are wrapped
   in a `[CURRICULUM CONTEXT]…[END CONTEXT]` block and prepended to the
   system prompt.
3. Citations are persisted with the assistant message in a new `metadata`
   JSON column and rendered as tappable chips below the answer.
4. On reload, the chips re-attach because we store them in SQLite, not
   memory.

Users can index their own chapters from the **Curriculum library** screen —
paste a chapter, the service splits it at paragraph boundaries into
~700-character chunks and adds them to the same FTS5 index. There is no
remote vector DB and no embedding model — judges asked for *frontier
intelligence in places that need it most*, and the simplest retrieval that
works offline is full-text search. Embedding-based RAG was tempting but
adds another ~50–500 MB model and another inference pass; FTS5 is enough
for a curriculum-grounded tutor.

### 3. Linguistic diversity that we actually verified

We did not want to claim "Nepali support" without testing. The app ships
with a `Nepali quality test` screen that runs 10 real Class 8/9 NCF questions
in Devanagari through the on-device model and computes the percentage of
the response that comes back in Devanagari. This is a 60-second pre-flight
check before any demo. The system prompt was rewritten to **match the
student's script** (was previously hard-coded to "English only — no
Devanagari"). Numerals, formulas, and code stay in Latin even within Nepali
prose.

Voice is layered on top: `flutter_tts` with `ne-NP` for output (offline if
the device has the Google TTS Nepali language pack), `speech_to_text` with
`ne_NP` for input. We are honest in the UI that voice input typically
requires a network round-trip on Android — the *reasoning* is offline; the
*recognition* is platform-mediated.

### 4. The teacher half of the loop

`ProgressService` watches every chat turn, derives a topic ID from the
first user message in the session, and updates a `topic_progress` row with
mastery deltas, message counts, and time spent. Explicit struggle markers
("I don't understand", "मैले बुझिनँ", "गाह्रो") drop mastery faster.

`TeacherDashboardScreen` reads from the same DB and renders:

- a weekly summary card (sessions / questions / minutes / subjects / overall
  mastery)
- per-subject mastery bars colour-coded by score
- the top 5 struggle topics
- recent chat sessions

When the device is online, `OfflineTaskSyncService.syncAll()` (now
implemented — it was a stub at the start of the build) drains the queue to
Django so a school server can aggregate across devices. The implementation
is exactly: fetch oldest-first → POST to the right endpoint → delete on
success → bump retry counter on failure → skip after 5 retries.

## Why each technical choice

- **Gemma 4 E2B over E4B**: E2B fits comfortably in 3 GB RAM with our 768-
  token KV budget; E4B does not. The hackathon's audience is the 90% of
  Android devices, not flagships.
- **flutter_gemma over llama.cpp**: LiteRT-LM has the cleanest path from
  `.litertlm` to GPU on Android with native MediaPipe support. We used the
  package's hooks aggressively (the KV-cache reset described above is *not*
  documented; we inferred it from reading the source).
- **SQLite FTS5 over an embedding DB**: zero extra weight, no second
  model, full-text scoring with BM25 is perfect for curriculum-grounded
  tutoring where students ask in textbook terminology.
- **Django backend for model hosting and optional sync, not inference**:
  the brief says *places that need it most*. Anything that requires a
  backend for chat is wrong for our user. Inference must be free at the
  margin.

## What we did not do, and why

- **Whisper.cpp on-device** for truly offline Nepali STT — 3 days of
  integration on top of an already-2.4 GB model, for marginal demo value.
  Logged as future work.
- **Fine-tuning Gemma 4 on Nepal curriculum** — high risk in 11 days.
- **Cloud-based vector RAG** — would have given better recall but
  contradicts the offline pitch.

## Real-world impact

If a school deploys GyaanAi to even one shared device per classroom, every
student gets 1:1 tutoring, **in their language, on their textbook, with no
data plan, with the teacher informed**. The marginal cost per question is
zero. The privacy risk is zero. The English-language lock-out is zero. The
only barrier is the one-time 2.4 GB download — which a school's Wi-Fi
covers in 5 minutes.

The technology is real. The video shows it running on a real student's
phone in airplane mode, with citations that you can tap to verify against
the actual NCF chapter. The repo is documented top to bottom and the
critical paths are exercised by the diagnostic screens we built.

## Links

- Code: see attached repository
- Live demo (Android): attached
- Video: attached

—

*GyaanAi is a project for the Gemma 4 Good Hackathon, May 2026. Built with
Gemma 4 (Google), Flutter, LiteRT, and SQLite.*
