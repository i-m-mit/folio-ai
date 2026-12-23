# Podcast studio

Paths and commands below are relative to this directory. The [root guide](../AGENTS.md)
covers setup, privacy, and packaging.

## Where to make changes

- [server.js](./server.js) owns the Express API, queue, and library persistence.
  Preserve Host and Origin validation and the `X-Folio: 1` check on writes.
  Keep older saved books readable and require manual retry for interrupted paid requests.
- [books.js](./books.js) extracts chapters. Keep upload limits and chapter validation
  consistent with the API. [dist/plan.js](./dist/plan.js) is shared by the review
  screen and lesson writer; change section planning there rather than duplicating it.
- [lessons.js](./lessons.js) writes lessons, [podcast.js](./podcast.js) handles
  dialogue and recording, and [edition.js](./edition.js) creates alternate editions.
  Preserve completed work on retry and keep the original edition intact.
- [teacher.swift](./teacher.swift) and [dialogue.swift](./dialogue.swift) are optional
  Apple Intelligence helpers. [neural.js](./neural.js) handles optional Kokoro voices.
  Keep local highlights, system voices, and offline quizzes working without them.
- [dist/](./dist/) contains hand-written browser source and bundled assets. Edit it
  directly. Escape book text and generated content before inserting it into HTML.

## Choosing checks

Run `npm test` for code changes. For focused runs, use `node --test` with
[tests/core.test.js](./tests/core.test.js), [tests/quiz.test.js](./tests/quiz.test.js),
or [tests/voices.test.js](./tests/voices.test.js).

For end-to-end checks, start Folio on the default port in a clean macOS copy with
Google Chrome installed. Run these from a second terminal in the same app directory:

- `node tests/browser.mjs` checks PDF and EPUB parsing, creates a test podcast,
  plays and downloads audio, then deletes the test podcast.
- `node tests/quiz-browser.mjs` checks sample quizzes, answer feedback, retries,
  and score persistence at mobile width.

For Swift edits, compile the affected helper separately with the macOS 26+ SDK,
for example `swiftc -parse-as-library teacher.swift -o teacher`. Server startup
alone doesn't prove compilation succeeded: Folio falls back when a helper fails.
