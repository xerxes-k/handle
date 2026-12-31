# Handle

Android app for todos, events and memos kept as lines in Obsidian notes. The notes are the only copy of the data.
Brief: `handle-kickoff-prompt.md`. Requirements: `handle-audit-prompt.md` (don't edit). Full design: `docs/SPEC.md`.

## Rules

- Never look for, list or open real notes. Use made-up notes only (`tool/make_vault.dart`).
- Work only in this folder. Ask before `sudo`, installing anything, or adding a package.
- Local git only: don't push or publish.
- Build one step at a time, then stop for the audit. All planned steps (1 to 5b) are done. The Naver script and the home-screen widget were dropped by the user. Don't start them unless asked. Decisions and known limits: end of `docs/SPEC.md`.
- In the brief, "step 1 only" and "don't start step 2" are finished. Its session rules and 1c to 1g still apply.
- "All files access" is approved by the user for reading only. Only `DirectReader.kt` may use it, only for `.md` notes in the picked folder, and it must never write. Every read around a write uses `VaultFiles.read`, never `peek`.
- Start each step with a short plan and any questions, then wait for the user's OK. Before that, read `docs/SPEC.md` (with the decisions at the end), the rules in the brief and the step's part of the audit file.
- When a step is built, test it yourself on the emulator and the connected test phone over adb. Don't hand the user a checklist; ask only to unlock the phone. Then have an independent agent audit it, and only then ask to commit.
- Before building a large screen part, such as calendar views, look for a respected, good-looking package first.
- Keep reading fast and never show an out-of-date list.
- Naver script, if it is ever wanted: never ask for the Naver password in the chat, and keep it out of files, logs and git.
- Replies to the user: short, in plain words, no "-" bullet lists. Write points as `**-> Point.** text` with a blank line between.
- Be brief. Mark anything unchecked as "unverified". Say so if the brief is wrong.
- Keep `lib/core` plain Dart. Only `Vault` may write notes, through `VaultFiles`.
- `VaultFiles.write` must overwrite in place and never empty or create a file. Crash repair depends on it. Only `create` makes a file.
- Changing a line must keep everything the user didn't change, including odd spacing, web addresses and tags. The step 3 audit found this broken twice.
- After an `await`, a screen may already be closed. Close that screen's own route, never just the top one.
- A test for a fixed fault must fail on the old code. Check that once.
- After changing `Vault.kt`, run `tool/device_test.dart` on the emulator.

## Commands

```
./setup.sh                 # install tools, safe to run twice. If it stops at the Android licence, the user must agree first
. ./env.sh                 # in each new terminal
emulator -avd handle       # visible window
fvm flutter test            # faster in parts: `test/home_test.dart` and `test/calendar_test.dart` with `--total-shards 3 --shard-index 0` (then 1, 2), and the other files together
fvm flutter analyze
tool/make_key.sh             # make the signing key, once. It lives in ~/.local/share/handle-signing/, never in git
fvm flutter build apk --release --target-platform android-arm64   # phone (android-x64: emulator)
fvm dart run tool/make_vault.dart <new folder> 3000
fvm dart run tool/time_scan.dart <folder>
```
