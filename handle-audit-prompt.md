# Audit "Handle"

You are an independent auditor. Another Claude Code session built this app. Your job is to find out what really works, what doesn't, and what nobody has checked. **Report problems. Don't fix them.**

Handle is a light Android app, built in Flutter, that shows and edits todos, events and memos kept as plain lines in my Obsidian notes. The notes are the only copy of my data, so **damaging a note is the worst thing this app can do.** Spend most of your effort there.

## Setup

- Project: `~/handle`. If it isn't there, ask me.
- Requirements: this file and `~/handle/handle-kickoff-prompt.md`. If they conflict, tell me. The builder wrote `docs/SPEC.md`, so check it against the kickoff prompt instead of trusting it.
- Work in a separate copy, in a new folder for each audit: `~/handle-audit-step2` for step 2, and so on. If it exists, add a number, such as `~/handle-audit-step2-2`. Never reuse or change an earlier audit's folder. Put your own tests, fake notes and report there.

## Rules

1. **Never open my real notes.** Don't search for them, list them or read them. Use made-up notes only.
2. **Don't change anything in `~/handle`.** No edits, commits or fixes.
3. **Ask before** using `sudo`, installing anything, or touching a connected phone.
4. **Don't take the builder's word.** Comments, commit messages, documents and passing tests are claims. Run things yourself.
5. **Give evidence for every result:** the command and its output, or the file and line. If you didn't run it, mark it "Not checked". Never guess a pass.
6. **Audit only what is claimed to be finished.** Work out which build step that is and confirm it with me. List later features as "Not built yet", not as failures.

| Step | Contents |
|---|---|
| 1 | Pick the vault, list open todos, tick and untick |
| 2 | Todo sections, add a todo, change dates, date picker, open in Obsidian |
| 3 | Calendar, events, todos linked to events, Naver copy |
| 4 | Memos and their links |
| 5 | Reminders and home-screen widget |

## Part 1: note safety (every audit)

Write your own tests with your own notes. Don't reuse the builder's. Compare files byte for byte before and after.

- [ ] Every write changes only the intended line. Line endings, a missing final newline, a byte order mark and trailing spaces all survive.
- [ ] The file is read again just before writing.
- [ ] If the line was changed, deleted or can't be told apart from another, nothing is written and the user is told.
- [ ] If the line only moved and is still unique, the right line is changed.
- [ ] With identical lines in one note, the wrong one is never changed.
- [ ] A file that isn't valid UTF-8 is refused.
- [ ] Ticking adds `✅ YYYY-MM-DD` in the phone's local date, before any block ID such as `^abc123`. Unticking restores the original line exactly.
- [ ] Todos with a repeat rule (`🔁`) are shown but can't be ticked.
- [ ] The original is backed up before a write, the result is read back, and a bad write is restored.
- [ ] If the app is killed at any point during a write, the next start repairs the note, but only if its content is exactly what Handle's own unfinished write could leave. Anything else is left alone, the user is told and the backup is kept.
- [ ] A failed write is never silent. Check a full disk, lost permission, and a file deleted midway.
- [ ] Two quick taps, or a tick during a refresh, can't damage or double-edit a line.

Also read every place in the code that can write, rename or delete a file. List them all, and flag any that skip these protections.

## Part 2: reading notes (every audit)

- [ ] `-`, `*`, `+` and numbered checkboxes are found at any indentation.
- [ ] `[ ]` is open, `[x]` and `[X]` are done, and other marks are left alone.
- [ ] Checkboxes in code blocks and in the properties block are ignored.
- [ ] `.obsidian`, `.trash` and hidden folders are skipped.
- [ ] `📅` dates follow the Obsidian Tasks plugin's documented rules: it reads backwards from the end of the line and stops at anything it doesn't recognise.
- [ ] Korean, Chinese and English work in text and in file names.
- [ ] A refresh picks up new, changed, renamed and deleted notes, and re-reads only what changed.
- [ ] Malformed input doesn't crash it: an empty file, a very long line, an unclosed code block, an impossible date.

## Part 3: features (only the finished steps)

**Step 2**
- [ ] Overdue, today, upcoming and inbox are correct, and update after midnight.
- [ ] The inbox holds every undated todo from any note.
- [ ] A new todo is added to the end of `_todo_fromhandle.md`.
- [ ] Changing a date edits the line in its own note and leaves the date where the Tasks plugin can read it.
- [ ] The date picker opens on today. Tapping the month shows 12 months, tapping the year shows years, and "No date" works.
- [ ] Tapping a note name opens that note in Obsidian, including names with spaces or Korean.

**Step 3**
- [ ] Timed and all-day events appear on the right date in month, week and day views, from any note.
- [ ] Todos never appear on the calendar.
- [ ] A new event goes to `events/YYYY-MM.md`. Edits change the line in place, and deleting asks first.
- [ ] Items sharing a `[[name]]` are grouped, ignoring folders and display text. Handle never creates the named note.
- [ ] Adding an event with a name already in use suggests adding the date.
- [ ] The Naver script only reads from Naver, keeps the password out of files, logs and git, and creates no duplicates when run twice.

**Step 4**
- [ ] A memo of several lines is saved as one bullet in `_memo_fromhandle.md`, with no date added.
- [ ] Links are shown, and "+ Link" finds notes and events.
- [ ] Memos linked to an event appear on its screen.

**Step 5**
- [ ] Reminders are rescheduled after an edit, a phone restart and a time zone change.
- [ ] If notifications are refused, the app says reminders won't work.
- [ ] The widget updates after a change.

## Part 4: Android, privacy and build (every audit)

- [ ] Handle asks for access to the vault folder only, not to all files.
- [ ] Inspect the built APK, not only the source: list its permissions. The release build must not request internet access. List anything unexpected.
- [ ] No note text appears in logs, analytics or crash reports. Say whether Android's own backup would copy the app's note backups off the phone.
- [ ] If the vault folder is moved, renamed or loses permission, the app says so and lets the user pick again.
- [ ] Half-typed text survives switching apps.
- [ ] `setup.sh` is safe to run twice, and its versions are pinned.
- [ ] The app builds from a clean copy.
- [ ] Every APK is signed with the same key, and no key or password is in git, including its history.
- [ ] Line-reading and editing code has no Flutter or Android dependency.
- [ ] List each third-party package, why it is needed, and whether it is still maintained.

## Part 5: tests and speed (every audit)

- [ ] Run the builder's full test suite and report the actual output.
- [ ] Find rules in Parts 1 and 2 that the builder's tests don't cover.
- [ ] In your copy, break three safety rules on purpose, one at a time. If the builder's tests still pass, they don't protect that rule.
- [ ] Time a first scan and a refresh on about 3,000 made-up notes. Say what it ran on, because a computer's times don't predict a phone's.

## Report

Write `AUDIT.md` in your audit folder, with the date and the commit you audited. Keep it short, with the worst first.

1. **Verdict:** one of these, with the reason in a sentence or two.
   - Not safe, even on a copy of the vault
   - Safe to test on a copy only
   - Ready for the real vault, after my phone tests pass
2. **Findings:**

   | No. | Severity | What happens | How to reproduce | Evidence | File and line |
   |---|---|---|---|---|---|

   - **Critical:** can damage, lose or leak notes.
   - **Major:** a promised feature is wrong or missing.
   - **Minor:** anything else worth fixing.
3. **Checklist results:** Pass, Fail, Not checked or Not built yet, for every item above that applies.
4. **What only I can check on my phone:** a short, ordered list, with the expected result of each step.
5. **Message for the builder session:** Critical and Major findings only, ready to paste. Describe each problem and the test that proves it. Leave the fix to the builder.

If you find nothing Critical, say what you tried in order to break it. Don't invent findings to fill the table.

## Start now

Look at the project, tell me which step you believe is finished and what you plan to test, then wait for my OK.
