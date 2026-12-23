# Working on Folio

Folio turns books into podcasts and quizzes on a Mac. Keep the default path usable
without an account, API key, Apple Intelligence, or downloaded voice models.

## Getting started

- The npm project is in [podcast-studio](./podcast-studio/), not at the repository root.
  See its [agent guide](./podcast-studio/AGENTS.md) for the code map and focused checks.
- Use Node.js 20.19 or later. From the root, run `cd podcast-studio`, then `npm ci`
  for a clean install and `npm test` for the unit suite. There is no frontend build.
- On macOS, `npm start` serves the app at `http://127.0.0.1:3478`. Startup can resume
  queued work. Use a clean copy for integration tests rather than a personal library.

## Privacy and data

- Keep the server loopback-only. Book content stays local unless the user explicitly
  chooses an OpenAI lesson. Use synthetic text or bundled samples in tests and screenshots.
- Treat `podcast-studio/library/` as user data, not a cache. Don't clear it to fix a
  test. Keep credentials, generated recordings, models, and compiled helpers out of
  commits and release archives. See [.gitignore](./.gitignore).

## Shipping changes

- Update the [README](./README.md) when setup, user-facing behavior, or limits change.
- The [release workflow](./.github/workflows/ci.yml) tests an unpacked source ZIP.
  Check its explicit copy patterns when adding runtime files or test fixtures. Keep
  [Start Folio.command](./Start%20Folio.command) executable and check launcher edits
  with `zsh -n "Start Folio.command"` from the root.
- Pushing a `vMAJOR.MINOR.PATCH` tag publishes a GitHub Release after CI passes.
  Use a manual workflow run to test CI without publishing.
