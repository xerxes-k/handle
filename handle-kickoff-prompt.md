# Build "Handle", step 1

You are starting a new project on my Linux machine (with a monitor). This file and `handle-audit-prompt.md` are the whole brief.

**Do step 1 only, then stop for the audit and my phone test.** Later steps are listed so you don't build something that blocks them. Keep everything simple: the least code and fewest packages that meet the rules below.

## What Handle is

A light, fast Android app for the todos, events and memos kept as plain lines in my Obsidian notes.

- My notes are the only copy of the data. Any index must be safe to delete and rebuild.
- Handle reads the vault on the phone and changes one item at a time.
- I handle syncing, through Obsidian Sync. My diary and long reading stay in Obsidian.
- No server, account, tags, colours or repeating items.
- Android first. iPhone and a public release may come later.

## Session rules

1. **Never open my real notes.** Don't search for them, list them or read them. Use made-up notes only.
2. Work only in this folder, apart from installing build tools.
3. Ask before using `sudo` or installing outside my home folder. I accept the Android licences myself.
4. Use git locally. Don't push or publish.
5. Be brief. Mark anything you haven't checked as "unverified", and check current official docs for versions, permissions and storage rules.
6. If something here is wrong or contradictory, tell me before working around it.

**Audit:** a separate session will check each finished step with `handle-audit-prompt.md`. If that file is missing, ask me for it.

- Treat its checklists as requirements: Parts 1, 2, 4 and 5 now, Part 3 when you reach that step.
- Its instructions to the auditor, such as "don't fix", don't apply to you.
- Build the real behaviour, not just enough to pass. Don't edit that file or write the report.

## Step 1: prove it works

Can a Flutter app read an Obsidian vault on my phone quickly, and tick a todo without damaging the note?

### 1a. Tools

First check the processor (must be `x86_64`), Linux version, memory, disk space, desktop session, `/dev/kvm` and what is already installed. Show me the plan and wait for my OK. Then install:

| Tool | Notes |
|---|---|
| git, curl, unzip, JDK | The JDK version Flutter needs |
| FVM | Pins the Flutter version for this project |
| Flutter | Through FVM |
| Android command-line tools | SDK, build tools, `adb`, emulator, one phone image. No Android Studio unless it proves necessary: ask first |
| Official Dart and Flutter plugin for Claude Code | Check the command at docs.flutter.dev/ai/get-started. It was `claude plugin install dart-and-flutter@anthropic-plugin-directory`. Tell me if I must restart the session |

- No other plugins, skills or MCP servers without asking.
- Use uv only if you need Python.
- Record the setup in `setup.sh`: versions pinned, safe to run twice.

### 1b. Emulator

- Needs KVM. If `/dev/kvm` is missing or I'm not in the `kvm` group, tell me what to change.
- Run it in a visible window so I can watch and use it. If there is no desktop session, tell me instead of going headless.
- Put only the made-up vault on it.
- Use it to test folder access, ticking, closing the app during a write, and a lost folder.

### 1c. Test app

One screen, standard Flutter look, no design work.

- Pick the vault folder once. It is remembered after a restart.
- List open todos with text, due date and note path.
- Tick and untick. Todos ticked in this session stay visible.
- Refresh by button or by pulling down.
- Show notes scanned, todos found, first scan time and refresh time.
- Never fail silently. If the folder is moved, renamed or loses permission, say so and let me pick again.
- English interface, with all wording in one place for later translation.

### 1d. Folder access

- The vault is in shared device storage. Use Android's folder picker (Storage Access Framework) with saved permission to that one folder.
- If plugins list files too slowly, query in bulk through a small Kotlin layer.
- If it is still too slow, show me the numbers and options. Don't switch to all-files access without asking.
- The release build must not request internet permission.

### 1e. Reading

- Read `.md` files in all subfolders. Skip hidden folders, including `.obsidian` and `.trash`. Allow for a list of excluded folders later.
- A todo is a `-`, `*`, `+` or numbered list item with a checkbox, at any indentation.
- `[ ]` is open. `[x]` and `[X]` are done. Leave other marks alone and don't list them.
- Ignore checkboxes in code blocks and in the properties block at the top.
- Due dates look like `📅 2026-12-29`. Follow the Obsidian Tasks plugin's documented rules: it reads backwards from the end of the line and stops at anything it doesn't recognise.
- Text and file names may be Korean, Chinese or English.
- On refresh, re-read only new or changed files, and drop deleted ones.

### 1f. Ticking safely (most important)

```
before:  - [ ] Call broker 📅 2026-12-29
after:   - [x] Call broker 📅 2026-12-29 ✅ 2026-12-29
```

**Before writing:** read the file again and find the line by position and exact text. If it moved, accept it only if exactly one line matches. If it is missing, changed or ambiguous, write nothing, refresh and tell me.

**Writing:**

- Change only that line. Every other byte stays the same, including line endings, a missing final newline and a byte order mark.
- Add `✅` with the phone's local date at the end, but before a block ID such as `^abc123`. Unticking restores the original line.
- Refuse files that aren't valid UTF-8.
- Show todos with a repeat rule (`🔁`), but don't tick them. Say they must be ticked in Obsidian.
- Two quick taps, or a tick during a refresh, must not edit twice.

**Recovery:**

- Back up the original in the app's private storage first. Read the file back after writing. If it is wrong, restore it and tell me. Keep only recent backups.
- If the app is killed during a write, repair the note from the backup on the next start, but only if the note hasn't changed since. Otherwise leave it and tell me.

### 1g. Code, tests and signing

- Keep reading and editing in plain Dart, with no Flutter or Android code, behind a small file-access interface. An iPhone version would replace only the file access.
- Write automated tests for every rule in 1e and 1f before connecting the screen.
- Write a script that makes a fake vault of about 3,000 varied notes, for tests and timing.
- Sign every APK with the same key so updates install over the old version. Keep the key and password out of git, and tell me where they are.

### 1h. Finish and stop

Give me:

1. **The arm64 APK path** and install steps: copying the file, or `adb install -r`. Mention the Play Protect warning, and Samsung's Auto Blocker, which can block both. The emulator needs a separate x86_64 build.
2. **A phone checklist:**
   - Copy the vault to a place outside the real one, and use only the copy.
   - Pick it in Handle. Check the todo count and scan times.
   - Tick and untick, then check the note in Obsidian. Open the copy as a separate vault with Sync off.
   - Edit a todo in Obsidian while Handle shows the old line, then tick it. It must refuse.
   - Tick, then close the app at once. The note must be fully changed or unchanged.
   - Rename the vault copy, then open Handle. It must ask for the folder again.
3. **Results:** what passed, failed and wasn't checked, with emulator and phone kept separate.

**Don't start step 2.** I'll begin it in a fresh session.

## Full design, for later steps

Save this section as `docs/SPEC.md`. Put the session rules and build commands in `CLAUDE.md`, as short as possible, with a link to the spec.

### Line formats

| Item | Line | Rule |
|---|---|---|
| Todo | `- [ ] Call broker 📅 2026-12-29` | The date goes last |
| Done todo | `- [x] Call broker 📅 2026-12-29 ✅ 2026-12-29` | Handle adds the done date |
| Timed event | `- ALM meeting [event:: 2026-12-29] [time:: 14:00-15:00]` | Start and end time |
| All-day event | `- Team offsite [event:: 2026-12-29]` | No time means all day |
| Memo | `- Riesling goes well with spicy Thai food [[wine]]` | Any bullet in the memo file. No date, links optional |

### Files

| New item | Goes to | Read from |
|---|---|---|
| Todo | `_todo_fromhandle.md` | Any note |
| Event | `events/YYYY-MM.md`, by the event's month | Any note |
| Memo | `_memo_fromhandle.md` | That file only |

I move new items to other notes by hand. A memo I move leaves Handle.

### Linking by name

```
events/2026-12.md:  - [[ALM meeting 12-29]] [event:: 2026-12-29] [time:: 14:00-15:00]
diary note:         - [ ] Prepare slides [[ALM meeting 12-29]] 📅 2026-12-28
```

- Items with the same `[[name]]` belong together, whichever notes they are in. Ignore folders and display text.
- The named note usually doesn't exist. Handle must not create it.
- Only events that need todos or memos get a name. One name means one event. If a name is taken, suggest adding the date.

### Functions

| No. | Where | What it does | It works when |
|---|---|---|---|
| 1 | Vault | Pick the folder once, then find todos, events and memos | An Obsidian edit shows after a refresh |
| 2 | Todo | List overdue, today, upcoming and inbox | The inbox holds every undated todo from any note. Each todo shows its note and event |
| 3 | Todo | Tick and untick | Only that line changes |
| 4 | Todo | Add, with an optional date and event | A line appears at the end of the todo file |
| 5 | Todo | Set, change or remove a date | A dated todo leaves the inbox but stays in its note |
| 6 | Calendar | Show events, month first, with month, week and day views | Todos never appear |
| 7 | Calendar | Add, edit and delete an event | Edits change the line in place. Delete asks first |
| 8 | Event | List its todos and memos, tick todos, add one | Items from different notes appear together |
| 9 | Memo | Write a memo of any length | Saved as one bullet, with no date |
| 10 | Memo | List newest first, with links | "+ Link" finds notes and events |
| 11 | Dates | One picker for todos and events | Opens on this month with today selected. Tap the month for 12 months, or the year for a list of years. Todos also get "No date". Events also get a start and end time, or all day |
| 12 | All | Open an item's note in Obsidian | A tap on the note name opens it |

### Build order

1. **Prove it:** functions 1 and 3, todos only.
2. **Todos:** 2, 4, 5, 11 and 12.
3. **Calendar:** 6 to 8, then a one-time script that copies my Naver Calendar events into the month files over CalDAV. It only reads from Naver. Repeating events become separate lines.
4. **Memos:** 9 and 10, plus memos on the event screen.
5. **Extras:** reminders and a home-screen widget.

**Later:** visual design, colours, renaming an event everywhere, use without Obsidian, iPhone, app stores.

## Start now

Read `handle-audit-prompt.md`, check the machine, then show me a short plan and any questions. Wait for my OK before installing anything.
