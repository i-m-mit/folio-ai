# Folio

**A local-first podcast studio for your books, built for macOS.**

Drop in a PDF, EPUB, or text file. Folio turns each chapter you pick into a downloadable episode, complete with a transcript and a quiz. Listen to a solo lesson or hear a host and an expert talk through the ideas together.

**No account or API key required.** You can go from book to audio entirely on your Mac.

[Native Mac preview](#native-mac-preview) · [Quick start](#quick-start) · [Voice samples](#natural-voices) · [How it works](#how-it-works) · [Privacy](#privacy)

![Folio’s Create screen with a book drop zone and sample lessons from Marcus Aurelius, Sun Tzu, and Charles Darwin](./docs/folio.jpg)

## Native Mac preview

**Hear two voices talk through your book, without sending it off your Mac.** The [SwiftUI app](./macOS/) uses Apple Intelligence for lesson writing, conversations and comprehension questions on supported Macs with macOS 26+. It defaults to a two-host deep dive when available. Without Apple Intelligence, you can still record solo highlights and take instant recall quizzes.

### Install and listen

Download **Folio.dmg** from [GitHub Releases](https://github.com/i-m-mit/folio-ai/releases) or [build it locally](#build-from-source). Open the disk image and drag **Folio** to Applications. No browser, local server or separate Node installation is needed to run the app. This is an ad-hoc signed preview for the build Mac’s architecture, not a notarized release. It targets macOS 14+.

Folio starts in **Light**. Open **Folio → Settings → Appearance** (⌘,) to choose **Dark** or **System** to follow macOS. Folio remembers the choice across launches.

1. **Listen to the cast.** Preview Heart, Michael, Bella and George on the welcome screen. These are synthetic Kokoro voices, not recordings of human hosts. In **Settings → Natural voices**, download the verified pack from Hugging Face (about 312 MB), or choose **Import voice pack** and select an existing `podcast-studio/models/kokoro` folder. Installed voices work offline. System voices need no Kokoro download.
2. **Try a sample** or drop a text-based PDF, DRM-free EPUB or UTF-8 TXT. Choose chapters, edit the titles and use the pencil to edit, split or merge the text. Limits: 50 MB, 2,000 PDF pages, 500 chapters and 5 million extracted characters. PDFKit reads pages and bookmarks; scanned PDFs need OCR first.
3. **Choose the lesson and voices.** Quick summary uses selected passages for long chapters; Deep dive covers sections in order. Choose solo or two hosts and a voice for each role. OpenAI writing is optional and never the default. Add a key in Settings (stored in macOS Keychain), select OpenAI and confirm the estimated paid requests to send selected text to OpenAI.
4. **Create podcast.** Each chapter becomes a separate episode. Keep Folio running while it records. Pause and resume from the sidebar; interrupted jobs wait for manual resumption, including a separate confirmation for paid retries. Finished sections and dialogue are checkpointed; interrupted audio is recorded again.
5. **Listen and study.** Change speed, skip 15 seconds, jump to a topic, export M4A, or take a quiz with evidence from the saved lesson. Use **New edition** to change voices or turn a solo lesson into a conversation without rewriting the lesson. Check AI explanations against your book.

**Browse by book.** In **My library**, click a book to show or hide its episodes. The badge counts finished recordings, including new editions listed beside their original chapters. Single recordings open directly. Books recorded separately stay separate even when their titles match. **Next chapter** skips alternate editions and jumps to the next available chapter.

**Listen while browsing.** Start an episode, then open another chapter, import a book or review it. A mini-player floats at the bottom of the window, using Liquid Glass on macOS 26 or later. Click its title to reopen the book and return to the transcript, or use the controls to pause, skip 15 seconds, seek or change speed. Opening a different episode won't switch the audio until you play it. Click × to stop and save your place. Starting a voice preview or a quiz pauses playback.

You can also switch apps, hide Folio (⌘H) or minimize its window. Folio shares the current episode title, cast and playback status with macOS Now Playing for media keys and Control Center. Closing the main window or quitting stops playback. Reopen the episode and press Play to resume.

Recordings, transcripts and queued work live under `~/Library/Application Support/Folio/Episodes/`; temporary chapter text is removed from the queue on completion or discard. Settings, listening positions and latest quiz scores use local preferences. **Settings → Import web library** copies finished recordings and transcripts from a selected web studio library without modifying it. Reimport skips existing copies. Browser scores and unfinished jobs are not migrated.

### Build from source

Use Swift 6 with the macOS 26 SDK and a standalone Node distribution (Node 24 recommended, including its license). The build installs locked dependencies in an isolated build folder and bundles a private Node helper to run the same planning, writing, recording and quiz code as the web studio. It does not include the server, keys, user library or downloaded models. From the repository root:

```sh
./macOS/build.sh dmg
open macOS/.build/Folio.dmg
```

Use `./macOS/build.sh` for just the app. Run `./macOS/build.sh test` for isolated native checks, add `--voice` for local recording, muted playback across pages and library migration, and add `--studio` on a Mac with Apple Intelligence enabled and the web Kokoro pack installed to test two hosts, natural voices, quizzes and re-recording.

## Quick start

For the **web studio**, you'll need **macOS** and [Node.js 20.19 or later](https://nodejs.org/). From the repository root:

```sh
cd podcast-studio
npm ci
npm start
```

Open [Folio at 127.0.0.1:3478](http://127.0.0.1:3478). Prefer Finder? Double-click [Start Folio.command](./Start%20Folio.command) to install missing dependencies, start the server, and open the app.

> **Try it without a book.** Open *On the Origin of Species* under **Try a sample**. Why does Darwin start a book about life in the wild with domestic pigeons? Listen to the one-minute lesson, then choose **Take quiz**. Each answer comes with the passage that explains it.

## Make your first episode

1. **Pick a chapter.** Folio reads PDF bookmarks, EPUB reading order, and heading patterns. Skip the preface, fix extracted text, or split and merge chapters before recording.
2. **Choose the depth.** **Quick summary** gives you a short overview. **Deep dive** works through the chapter in order, then brings the sections together in one episode.
3. **Cast the voices.** Pick a solo narrator or, on supported Macs, a host and an expert. Select **Create podcast**. You can close the tab while Folio works; keep the server running.
4. **Listen and review.** Open **My library** to download an M4A, read the transcript, or take a quiz. In a two-host script, click a topic timestamp to jump straight to that exchange.

Want to hear the same lesson another way? **Write a two-host edition** adapts a saved transcript into dialogue. **Try natural voices** re-records the existing script and recalculates timestamps. Both keep the original recording in your library.

<details>
<summary>Supported books and limits</summary>

Use English-language, text-based PDFs, DRM-free EPUBs, or UTF-8 TXT files. Scanned pages need OCR first. Use material you have the right to process.

- Up to 50 MB per file, 2,000 PDF pages, 500 chapters, and 5 million extracted characters.
- PDF ranges use file page numbers, which may differ from printed numbers. Recognized extras such as glossaries and indexes can be added back during review.
- The time shown during review estimates listening time. Generating a long book can take over an hour.

</details>

## Choose how Folio writes

| Lesson style | What you hear | What you need |
| --- | --- | --- |
| **Local highlights** | Selected passages and a recall exercise | macOS system voices; no language model required |
| **On-device lesson** | Apple Intelligence explains the material with examples and review questions | A supported Mac with macOS 26+, Apple Intelligence enabled, and Swift tools with the Foundation Models SDK |
| **OpenAI lesson** | A generated lesson using the OpenAI API | An API key and paid API usage |

Folio checks for Apple Intelligence at startup. When available, it also powers **Two hosts** and comprehension quizzes. Otherwise, you can still make solo episodes and practice with instant fill-in-the-blank questions.

Quizzes ask up to five questions about the **saved lesson**, not the full book. For conversations, that's the source lesson rather than the dialogue. Replace an unanswered question, review the evidence for each answer, or try a fresh set. Check generated explanations and answers against the original text.

### Natural voices

Preview the four Kokoro voices right here: [Heart](./podcast-studio/dist/voices/Heart.wav) · [Michael](./podcast-studio/dist/voices/Michael.wav) · [Bella](./podcast-studio/dist/voices/Bella.wav) · [George](./podcast-studio/dist/voices/George.wav)

Mac system voices work out of the box. To add neural narration, stop the server and run these commands from [podcast-studio](./podcast-studio/):

```sh
npm run voices
npm start
```

The installer downloads about 330 MB from a pinned revision of [Kokoro-82M](https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX) and verifies the files against SHA-256 hashes. Speech synthesis runs locally with ONNX Runtime.

## How it works

Folio separates **writing** from **recording**. That lets you change narrators without asking a model to write the lesson again, or start a two-host edition while the original is still in progress.

| Stage | Implementation |
| --- | --- |
| Extract | [Book parser](./podcast-studio/books.js) uses PDF.js for PDFs and follows the EPUB spine for reading order. |
| Plan | The review screen and generation queue share a [section planner](./podcast-studio/dist/plan.js), so estimates reflect the work the server schedules. |
| Write | The [lesson writer](./podcast-studio/lessons.js) checkpoints completed sections. The [conversation writer](./podcast-studio/podcast.js) carries the previous exchange into the next topic for continuity. |
| Record | The [local server](./podcast-studio/server.js) queues episodes. macOS speech or a [Kokoro worker](./podcast-studio/voice-worker.js) produces the audio, encoded as AAC in an M4A file. |
| Review | The [quiz interface](./podcast-studio/dist/quiz-view.js) pairs questions with transcript excerpts and saves the latest completed score in the browser. |

<details>
<summary>What happens if generation stops?</summary>

Folio resumes queued local work on restart. If a long on-device lesson hits a difficult section, Folio retries smaller passages and labels any fallback to local highlights. If the dialogue writer can't adapt a topic, a labelled **Transcript reading** preserves that part of the lesson.

Retry failed episodes from the episode page. Completed sections and dialogue topics are saved, and interrupted paid requests require a manual retry.

</details>

## Privacy

- **Local by default.** The single-user server listens on loopback only. Parsing, narration, two-host adaptation, and quizzes run on your Mac. Don't expose the server to a network.
- **Your library stays out of Git.** Folio parses the upload in memory and keeps selected chapter text until recording succeeds. Audio, transcripts, and metadata remain in `podcast-studio/library/` until deleted. The [ignore rules](./.gitignore) exclude this folder, downloaded models, and compiled Swift helpers.
- **Cloud writing is opt-in.** To enable it, set `OPENAI_API_KEY` in the server's environment before starting Folio. Only selecting **OpenAI lesson** sends chapter text or passages to OpenAI. Review shows an estimated number of paid requests. The default model is `gpt-4.1-mini`; override it with `FOLIO_MODEL`. Never commit API keys.

## Development

Run `npm test` from [podcast-studio](./podcast-studio/) for the parser, lesson, dialogue, voice, and quiz tests.

With Google Chrome installed and Folio running on the default port, run these in a second terminal from the same directory:

```sh
node tests/browser.mjs       # Parse PDF and EPUB; create, play, download, and delete a test podcast
node tests/quiz-browser.mjs  # Check answer feedback, retries, and saved scores on sample episodes
```

Neither browser test selects the paid API.

## GitHub Actions and releases

The [workflow](./.github/workflows/ci.yml) runs on pull requests, pushes to `main` or `master`, and manual runs. To enforce CI before merging, require both checks in the default branch ruleset:

- **Unit tests (Node 20.19)** checks the minimum supported Node version on Linux.
- **macOS package and browser tests** tests the native preview, builds and verifies the DMG, unpacks the release ZIP, installs dependencies with Node 24, runs the unit tests, compiles both Swift helpers, and runs both Chrome tests. No API key or downloaded voice model is needed.

To publish a release, push a new version tag such as `v1.0.0` on the commit to ship. Let GitHub Actions create the release rather than creating it manually. After both checks pass, the workflow publishes **Folio.dmg**, **Folio-macOS.zip** and a separate **.sha256** checksum for each file. Manual workflow runs test packaging without publishing.

The ZIP contains source and bundled assets, not a standalone Mac app. Unzip it and follow [Quick start](#quick-start). Dependencies, generated audio, personal libraries, downloaded models, and compiled helpers are excluded.
