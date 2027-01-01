# Handle

A small Android app for the todos, events and memos in my Obsidian notes. I made it so I don't have to open Obsidian just to tick something off.

[한국어](README.ko.md) · [The full story](STORY.md)

<img src="docs/demo.gif" width="300" alt="Handle demo: ticking a todo, adding one, the calendar and the morning report">

The demo uses made-up notes.

| Todos | Calendar | Morning report | The same note in Obsidian |
|---|---|---|---|
| <img src="docs/images/todos.png" width="200" alt="Todos"> | <img src="docs/images/calendar.png" width="200" alt="Calendar"> | <img src="docs/images/report.png" width="200" alt="Morning report"> | <img src="docs/images/obsidian.png" width="200" alt="The same note in Obsidian"> |

## What it does

Everything stays as plain lines in your own notes. Handle has no database, no account and no internet permission.

```
- [ ] Call broker 📅 2026-12-29
- ALM meeting [event:: 2026-12-29] [time:: 14:00-15:00]
- Riesling goes well with spicy Thai food [[wine]]
```

- **Todos:** overdue, today, upcoming and inbox, from any note. Add, tick, set dates and link them to events.
- **Calendar:** month, week and day views, with events over several days.
- **Memos:** quick notes that can link to notes and events.
- **Morning report:** today and the next four days, on one page.
- **Reminders:** only for the items you choose.

## Status

Handle started as a personal project. I recommend keeping a backup of your notes.

- **It can still make mistakes in rare cases.** If another app saves the same note in the same instant as Handle, an edit can be lost or mixed up. Android has no lock that Obsidian respects. The other cases are listed under "Known limits" in [docs/SPEC.md](docs/SPEC.md).
- **Not everything was audited twice.** Some fixes made after the later audits were tested, but not audited again.
- **Android only.** It was tested on an emulator and a Samsung test phone. The morning report and reminders haven't been tried on Android 7 to 14.
- **It asks for "All files access"** so it can read quickly. Android's permission covers all shared files. Handle's own code limits reading to the notes in the folder you pick, and never writes that way. That code is in `DirectReader.kt`.

## How to run it

Download the APK from [Releases](../../releases) and open it on your phone. It needs Android 7 or later and a 64-bit ARM processor, which nearly all recent phones have. Android will ask you to allow installs from your browser or file app.

Then pick your Obsidian vault folder in Handle.

### Build it yourself

The setup script is written for 64-bit Linux. It installs Flutter, Java and the Android tools in your home folder.

```
./setup.sh             # stops at the Android licence and tells you how to accept it
. ./env.sh             # in each new terminal
tool/make_key.sh       # makes your own signing key, outside the project
fvm flutter test
fvm flutter build apk --release --target-platform android-arm64
adb install build/app/outputs/flutter-apk/app-release.apk
```

To make a folder of made-up notes: `fvm dart run tool/make_vault.dart <new folder> 300`

The full design is in [docs/SPEC.md](docs/SPEC.md).

## The short story

I wanted my Obsidian todos without opening Obsidian. I planned the app with Claude on a whiteboard, then built it with Claude Code in about 10 hours of active work, spread over 24. I decided what it should do and what was good enough. Claude wrote the code, and separate Claude agents checked it. They found bugs that I had missed, including one that ticked the wrong todo.

[Read the full story](STORY.md)

## The prompts

[handle-kickoff-prompt.md](handle-kickoff-prompt.md) is the brief that started the build, and [handle-audit-prompt.md](handle-audit-prompt.md) is the checklist for the audits. [CLAUDE.md](CLAUDE.md) holds the rules Claude worked by. I removed a few private details from them before publishing. The checklist says Handle shouldn't ask for access to all files. I changed that later, to make reading fast.

## Licence

[MIT](LICENSE)
