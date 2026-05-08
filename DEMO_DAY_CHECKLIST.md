# Demo-Day Checklist (Days 5–11)

Everything that has to happen *outside* this codebase before submission.
Code work is done. The next 7 days are about turning the working app into a
3-minute video and a 1,500-word writeup that wins.

---

## Day 5 — Real-device readiness (4–6 hours)

Borrow / pick a real **mid-range Android** (4 GB RAM, e.g. Redmi Note 12,
Samsung A15, Realme C55). The video must be shot on a phone that looks
like what a Class 9 student in Nepal actually owns.

- [ ] `flutter run --dart-define=DJANGO_BASE_URL=http://<LAN-IP>:8080 --release`
- [ ] App installs, splash runs, model downloads (~2.4 GB) successfully
- [ ] First launch logs `CurriculumIndex: seeded N chunks` in adb logcat
- [ ] Open a Class 9 Math chat, ask "Solve 2x + 5 = 13" — answer arrives
      with the **NCF Class 9 Mathematics · Ch. Algebra** citation chip
- [ ] Tap the chip → bottom sheet shows the actual passage
- [ ] Toggle airplane mode ON → ask another question → answer still streams
      (RAG retrieval is local, generation is local)
- [ ] Take a photo of a real textbook problem → answer arrives, image is
      stored in chat history
- [ ] Tap the mic → speak a Nepali question → text appears in the input
- [ ] Long-press an assistant reply → "Read aloud" → speaker plays in
      Nepali (or English if device lacks the pack)
- [ ] Open **Teacher view** → weekly summary card shows your usage
- [ ] Open **Nepali quality test** → tap **Run all** → wait 5 minutes →
      record the **aggregate Nepali %**

**Decision point — based on the Nepali quality test result:**

- ≥ 80%: lead with Nepali in the video (Option A).
- 50–80%: pitch as "answers in your language" — show one Nepali answer and
  one English answer in the demo.
- < 50%: drop Nepali claims from the video script. Reposition to **LiteRT
  Special Tech** track instead — the on-device engineering still wins
  there. Keep the curriculum citations as the wow.

---

## Day 6 — Cast and consent (3–4 hours)

- [ ] Pick **one student** to film (or three of varying ability level for
      B-roll). City school is fine — see the storyboard for how to frame it.
- [ ] **Get written parental + school consent** for each minor on camera.
      A simple one-page form is enough; YouTube uploads of minors must have
      this on file. Keep originals; scan for your records.
- [ ] Pick the **textbook**. Nepal CDC Class 9 Math or Class 9 Science
      works best because the seed corpus has those chapters indexed.
- [ ] Generate **two weeks of usage data** by actually using the app in
      the chat — that's what makes the teacher dashboard look real on
      camera. Aim for ≥ 30 questions across 3+ subjects.

---

## Day 7 — Shoot (4–6 hours)

Two phones: one to film, one to demo. Tripod or stable surface for the
demo phone. Natural light on the student's face. No background music while
shooting — add it in post.

### Shot list (in order)

| Shot | Duration | Notes |
|---|---|---|
| 1. Wide of school / classroom / village path | 5 s | Natural ambient sound |
| 2. Close-up of student opening textbook | 3 s | One real student, eye contact briefly |
| 3. Phone status bar showing **0 bars / airplane mode** | 2 s | Crucial — frames the rest |
| 4. **Photo capture**: hold phone over textbook problem | 4 s | Tap shutter visibly |
| 5. **Streaming answer in Nepali** | 8 s | Screen-record at 60 fps |
| 6. **Citation chip pop-up** | 4 s | Tap the chip → bottom sheet → close. THIS is the wow shot |
| 7. **Speaker button** plays answer in Nepali | 6 s | Audio captures must be clean |
| 8. **Voice question** in Nepali | 5 s | Mic icon → speak → answer streams |
| 9. **Cut to teacher** opening dashboard on tablet/laptop | 6 s | Swipe through summary → struggle list |
| 10. Architecture card overlay | 5 s | "Gemma 4 E2B · LiteRT · 2.4 GB on-device · Zero data leaves the phone" |
| 11. Close on student's face / family / classroom | 4 s | Tagline overlay |

Capture **4 takes** of every demo shot. Phones glitch.

### Audio

- Record voice-over **separately** in a quiet room — phone built-in mic
  is fine if you hold it 6 inches from your mouth.
- Pre-write the script (~400 words for a 3-minute video at 130 wpm).

---

## Day 8 — Edit (4–6 hours)

- [ ] Cut to **3:00 hard** — judges said "3 minutes or less"; submissions
      over the limit are penalized.
- [ ] Lower-third overlays: subject + grade for the demo, name + role for
      the student/teacher
- [ ] Add subtle royalty-free background music (e.g. Pixabay, Free Music
      Archive — credit in the video description)
- [ ] Captions in English. Minor on camera = always captioned.
- [ ] Export 1080p, H.264, ~25 Mbps
- [ ] Upload to YouTube. **Public**, not unlisted (judges shouldn't have
      to log in). Add a clean title + 200-word description that links to
      the repo.

### Storyboard (3:00 hard cap)

| Time | Visual | Voiceover |
|---|---|---|
| 0:00 | Wide of village/classroom + statistic card | "Seven million students in Nepal. Most have no internet at home, no money for tutoring, and a textbook in a language AI doesn't speak." |
| 0:20 | Student looking at textbook | "Cloud AI was never built for them." |
| 0:30 | Airplane mode toggle ON | "GyaanAi runs entirely on the phone. No signal needed. No data leaves the device." |
| 0:45 | Photo of textbook → answer streaming in Nepali | "Snap a problem. Get an answer. In your language." |
| 1:10 | Citation chip pop-up | "Every answer is grounded in the actual Nepal NCF curriculum — citations included." |
| 1:35 | Voice input + voice output | "Talk to it. It talks back." |
| 1:55 | Teacher dashboard | "When the phone next sees Wi-Fi, the session syncs. The teacher sees what the whole class is stuck on." |
| 2:25 | Architecture card | "Gemma 4 E2B on LiteRT. Two-point-four gigabytes on-device. SQLite plus FTS5 for retrieval. Zero inference cost. Zero data leaves the phone." |
| 2:45 | Student close-up + tagline | "Frontier intelligence. In any pocket. In any language. With no signal." |
| 2:55 | URLs (repo + Kaggle) | (silent) |

---

## Day 9 — Writeup (3–4 hours)

Use `KAGGLE_WRITEUP.md` as the starting point — it's already 1,461 words
and aligned with the rubric. Read through it once and personalize:

- [ ] Replace placeholder team name and contact info
- [ ] Add 3–5 screenshots (use the **Media Gallery** required for Kaggle)
- [ ] Insert the YouTube link
- [ ] Insert the GitHub link
- [ ] Insert the live-demo link / APK
- [ ] **Cover image** (required) — a single hero shot of the citation chip
      moment from the video, 1280×720 ideally

---

## Day 10 — Polish (3 hours)

- [ ] `flutter analyze` clean (currently 7 pre-existing warnings; can
      ignore or sweep)
- [ ] `flutter test` runs without errors
- [ ] README.md reviewed top-to-bottom — no broken paths
- [ ] LICENSE present
- [ ] `.gitignore` excludes `*.litertlm` and `build/`
- [ ] Push to a **public** GitHub repo. Tag a release `v1.0-kaggle`.
- [ ] Test the public repo by cloning fresh and running `flutter pub get`
      from a clean machine

---

## Day 11 — Submit and breathe (1–2 hours)

- [ ] Submit by **noon Kaggle time** — not 11:59 PM. Servers crash on
      deadline.
- [ ] Verify the writeup status is **Submitted**, not **Draft**
- [ ] Verify all four required attachments are public:
  - YouTube video link
  - Public code repository
  - Live demo link or APK
  - Cover image in Media Gallery
- [ ] Refresh the Kaggle page once after submission to confirm

---

## Risk register (things that have killed past submissions)

| Risk | Mitigation |
|---|---|
| Demo fails on camera (LiteRT status 13 / OOM) | Day 5 dry run on the *exact* phone. Persist the working backend before recording. |
| Nepali output looks broken | Run the quality test screen first; have an English-only fallback script ready |
| Battery dies during shoot | Carry a 10000 mAh pack |
| YouTube auto-strikes for music | Use Pixabay / Free Music Archive only |
| Public repo accidentally has secrets | Audit `.env`, API keys, JWT files before pushing |
| Submission marked draft | Re-submit at least once to verify the green "Submitted" badge |

---

## Software status (reference, not a checklist)

Already shipped (no further work needed):
- ✅ Offline Gemma 4 multimodal with LiteRT
- ✅ Curriculum RAG (FTS5 + citation chips)
- ✅ Bundled 9-chapter NCF seed corpus
- ✅ Curriculum library UI (paste your own chapters)
- ✅ Voice input (STT) + voice output (TTS) in Nepali
- ✅ Teacher dashboard with real progress tracking
- ✅ Working sync queue (drains on connectivity)
- ✅ Nepali quality test diagnostic
- ✅ Repo cleaned of dead GetX code
- ✅ README, LICENSE, KAGGLE_WRITEUP.md, this checklist

If the Day 5 dry run uncovers something, file it as a hotfix — but do not
add new features after Day 4.
