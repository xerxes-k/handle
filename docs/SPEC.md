# Handle: full design

## Line formats

| Item | Line | Rule |
|---|---|---|
| Todo | `- [ ] Call broker 📅 2026-12-29` | The date goes last |
| Done todo | `- [x] Call broker 📅 2026-12-29 ✅ 2026-12-29` | Handle adds the done date |
| Timed event | `- ALM meeting [event:: 2026-12-29] [time:: 14:00-15:00]` | Start and end time |
| All-day event | `- Team offsite [event:: 2026-12-29]` | No time means all day |
| Memo | `- Riesling goes well with spicy Thai food [[wine]]` | Any bullet in the memo file. No date, links optional |

## Files

| New item | Goes to | Read from |
|---|---|---|
| Todo | `_todo_fromhandle.md` | Any note |
| Event | `events/YYYY-MM.md`, by the event's month | Any note |
| Memo | `_memo_fromhandle.md` | That file only |

I move new items to other notes by hand. A memo I move leaves Handle.

## Linking by name

```
events/2026-12.md:  - [[ALM meeting 12-29]] [event:: 2026-12-29] [time:: 14:00-15:00]
diary note:         - [ ] Prepare slides [[ALM meeting 12-29]] 📅 2026-12-28
```

- Items with the same `[[name]]` belong together, whichever notes they are in. Ignore folders and display text.
- The named note usually doesn't exist. Handle must not create it.
- Only events that need todos or memos get a name. One name means one event. If a name is taken, suggest adding the date.

## Functions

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
| 12 | All | Open an item's note in Obsidian | Todos: tap the todo, then "Open note". Memos and events: tap the note name |

## Build order

1. **Prove it:** functions 1 and 3, todos only.
2. **Todos:** 2, 4, 5, 11 and 12.
3. **Calendar:** 6 to 8, then a one-time script that copies my Naver Calendar events into the month files over CalDAV. It only reads from Naver. Repeating events become separate lines.
4. **Memos:** 9 and 10, plus memos on the event screen.
5. **Extras:** reminders and a home-screen widget.

**Later:** visual design, colours, renaming an event everywhere, use without Obsidian, iPhone, app stores.

## Added after the brief

Everything above is copied from the brief. This part was written by the builder.

**Agreed with the user**

- After an interrupted write, restore the backup only if the note is exactly what Handle's own unfinished write could leave. Otherwise leave the note, tell the user and keep the backup.
- The signing key and password live in `~/.local/share/handle-signing/`.
- The event parts of functions 2 and 4 (show a todo's event, pick one when adding) move to step 3, because events aren't read before then.
- If `_todo_fromhandle.md` doesn't exist, create it at the top of the vault when the first todo is added. If it exists, only add the new line at the end.
- Refuse to change the date of a repeating todo (`🔁`), as with ticking. Say to do it in Obsidian.

- If a note changed since it was read and also holds the same todo in the other state (ticked or not), refuse, refresh and ask to try again. This narrows the brief's "moved, exactly one match" rule.
- Weeks start on Monday.
- The date picker is the package `calendar_date_picker2` (Apache licence).

**How it behaves**

- If a note has changed since it was read and the todo had, or now has, an identical twin, Handle refuses to change it.
- A new date goes at the end of the line, before a block ID. Changing one replaces only its digits. If Tasks couldn't read the result, nothing is written. Only open todos can be changed.
- A new todo is refused if the todo file ends inside an unclosed code block. Line breaks in the text become spaces.
- `VaultFiles.create` makes an empty file and never replaces one. Nothing renames or deletes notes.
- After a repair, its record is kept for a week, with the folders it was dealt with in, so copies of the vault can be repaired too. It is closed as soon as the original folder is found to be fine.
- An edit is refused if the result would no longer be a todo.
- Only the checkbox ticks. A tap elsewhere on a todo opens a panel with its full text, date, reminder, note and events. From there the date and reminder are changed, and the note or event is opened.
- Every todo in a list is a tinted block of the same height with two lines: its text, then the date, note name and events. What doesn't fit ends in `…` (user, 2026-12-30). A row shows the note's name without its folder, and a filled bell for a reminder. A reminder that can't come is said in red. The code is in `lib/todo_row.dart`.
- Dates in rows are short: `Today`, `4 Jan`, with the year when more than 180 days away. Overdue ones are red with a warning sign and the word.
- Notes open by vault name and path. Obsidian's documented `path` link does nothing in Obsidian 1.16.2 on Android.
- Backups are saved as `.txt`, so a copy kept in the vault doesn't add its todos again.
- Code blocks end with the list item they are in, as in CommonMark. A closing fence that isn't indented also ends one.

**Known limits**

- Android has no lock that Obsidian respects. If another app saves a note between Handle's last check and the end of its write, text can be lost or mixed.
- If the listed todo was deleted, rescheduled or cancelled elsewhere and one identical todo was added, a change goes to the new one.
- If Handle is stopped during a tick or a date change, and the same todo is then changed by hand in a way that looks exactly like that unfinished write (such as a tick without a done date), the next start undoes it and says so. This can also happen in any other vault with the same note, if Handle hasn't read that vault since. So before changing vaults, open Handle once more on the old one, then let it read the new one before ticking there by hand.
- If a vault is copied with a half-written note, and the original is mended or edited by hand before the copy is opened, the copy isn't repaired, and nothing is said.
- If Handle is stopped just after saving a new todo, its text can still be in the add box, so it could be added twice.
- Obsidian can't tell two vaults with the same name apart, so a note could open in the wrong one. Give a test copy its own name. The folder picked in Handle must be the vault itself, not a folder inside it.
- A todo is missed if it follows an unclosed code block in a list item whose text runs on, unindented, before that block, or if it is in a quote straight after an unclosed code block in a quoted list item.

### Step 2b: faster reading (2026-12-30)

- The user wants the list current every time Handle opens, about 100 times a day, and approved "All files access" for reading only.
- `DirectReader.kt` lists, reads and watches `.md` notes straight from storage. Android no longer enforces the folder on that route, so the code does: no `..`, hidden names or links, and only the folder the user picked.
- Writing, and every read around a write, still goes through Android's folder access, as audited in step 2.
- No saved list: every fresh start reads all notes, so nothing can be out of date.
- Another app's change is reported by Android and only that note is read again. Returning to Handle also checks the whole vault, in case a report was missed.
- With the permission off, or before Android 11, Handle works as before, only slower, and offers the setting.
- Google Play restricts this permission.
- Found while testing: Android's folder access is the slow part, not finding todos. Its change reports name only the folder; `FileObserver` names the note. Stopping one watch on a folder ends every watch on it, so each full check restarts them all.
- Low risk, never tried, and closed by the user on 2026-12-30, so don't raise again: change reports after hours in the background, the change at midnight, true split screen, SD cards, and no re-audit of the last four small fixes.
- If an old Handle screen is still listing while a new one starts, the older list can miss a change made in that instant. The newer one has it, so this is left as it is.

### Step 3: calendar (started 2026-12-30)

**Agreed with the user**

- An event over several days is one line with its last day: `- Jeju trip [event:: 2026-12-29] [end:: 2027-01-02]`. With `[time:: 14:00-11:00]` it runs from 14:00 on the first day to 11:00 on the last. It must show as one bar, as in Google or Naver Calendar.
- The calendar views use the package `kalender`, pinned to 0.34.0 (MIT licence). In a trial it was the only one of two that drew one bar in both month and week view. It still uses Flutter's old Material library, so it needs a theme of its own.
- The Naver script was skipped by the user on 2026-12-30, who copies events by hand for now. What was agreed before, if it is ever wanted: The user runs it, so no session touches real notes. It copies everything in the past and two years ahead, only adds lines, and keeps a list outside the vault of what it copied.

**How it behaves**

- An event is a list item with a real `[event:: date]` and no checkbox of any kind. Fields in `code` don't count.
- An end time before the start means the next day. Handle itself always writes `[end:: ]` then.
- An unreadable time shows as all day and is kept. A last day that is wrong, or not after the first, is ignored, and dropped when the event's time is changed.
- An edit changes only the fields and text that differ. It is refused if the line would not read back as asked, or if it would change how any other todo or event in the note reads.
- Deleting is refused if lines below belong to the event or would join the line above.
- A todo belongs to an event if they share any `[[name]]`. Capitals are ignored, as in Obsidian.
- An event's own name is its whole title if that is one link, or else its first link that no other event has.
- The calendar only shows events. Nothing can be dragged or resized. Tap a day to open it, press long on an empty place to add there, tap an event to open its screen.
- Back closes the list behind "+2", then returns from a day to the view it was opened from.
- A new event starts at the next full hour. A half-typed one is kept in the app's private storage, as for todos.
- The first todo added to an event without a name asks for one and turns the title into a `[[name]]`. A taken name gets the date added. If the title holds a web address, tag or `[field:: ]`, it is kept and the link is added after it.
- New events go to the vault's own `Events` folder if it is spelled with other capitals.
- A half-typed event keeps its own day, unless another place in the calendar is pressed long.

**Found while building, useful for step 4**

- Android's storage ignores capitals in names. `Vault._append` therefore finds a file as the vault spells it. Memos should be added through it too.
- `links.dart` has the shared name rules: `linksIn`, `showLinks`, `nameOf`, `suggestName`, `withName`. `showEventPicker` in `event_dialogs.dart` lists events with a search. "+ Link" also needs notes, which nothing lists yet.
- `kalender` starts a new view on the first day of the month, so `CalendarView` jumps to the right day itself. It doesn't handle Back or large text, so that is done there too.

**Known limits**

- An event with an impossible date, such as `2026-02-30`, isn't shown.
- The calendar runs from 2000 to 2100. Events outside it stay in the notes but can't be reached there.
- Changes typed in the form for an existing event are dropped on Back. The note keeps what it had.
- There is one half-typed todo. Tapping New todo on another event moves it to that event, and the form shows which.
- If creating `events` or a month file collides with another app, an empty extra folder or note can be left.

### Step 4: memos (started 2026-12-30)

**Agreed with the user**

- A memo of several lines is one bullet with its other lines indented below it. Obsidian 1.16.2 shows it as one bullet with line breaks (checked on the emulator).
- Newest first is the order in the file, from the bottom up. New memos go at the end.
- "+ Link" searches notes and events in one box. An event without a name asks for one first. A tap on a link opens the event in Handle or the note in Obsidian. If there is neither, Handle says so and makes nothing.
- Memos can be changed and deleted. Delete asks first and removes the memo with all its lines.

**How it behaves**

- A memo is an outermost list item (bullet or number) in `_memo_fromhandle.md` that isn't a todo, an event or any other checkbox. Everything indented below it belongs to it, and so does plain text straight below. Lists in quotes don't count.
- A change replaces only the lines that differ. It is refused if the memo would not read back as typed, or if any todo, event or other memo in the file would change. So a memo with a todo inside can be changed around it, but not deleted.
- A new memo with a checkbox or an event line in it is refused, and the form says why.
- Links use the note's name. If two notes share it, the folder goes in too: `[[folder/name|name]]`. Notes with `#`, `^`, `|` or brackets in their name can't be linked, so they aren't offered.
- A link leads to an event if the name is that event's own, else to the note, else to the first event that shares it.
- "+ Link" uses the paths Handle already has, so nothing more is read.
- New memo on the event screen puts the event's link in the text. A half-typed memo gets it too, and loses it again if nothing else is typed.

**Known limits**

- Changes typed in the form for an existing memo are dropped on Back, as for events.
- If a memo changes elsewhere while its form is open, it can't be saved from that form. The form says to copy the text and open the memo again.
- A note with the same name as an event can't be opened from a memo: its link leads to the event.
- Links to notes whose Korean file names are stored in decomposed form (some Macs) are said to lead nowhere.
- A bullet indented under an empty bullet, or under one with plain text between, counts as part of it even where Markdown says otherwise. The delete question shows all of it.
- If Handle is stopped just after saving a new memo, its text can still be in the form, as for todos.

### Step 5: morning report (5a) and reminders (5b) (started 2026-12-30)

**Agreed with the user (interview)**

- No default reminders. An item only gets one if the user sets it.
- A reminder is kept as a mark in the item's own line, so it syncs and moves with it.
- Quick choices plus any date and time. Relative ones ("1 hour before") follow the item when its date changes, also in Obsidian. Custom ones stay.
- A morning report, every day at one time, 7:00 by default, which can be changed or turned off. The notification only says that the report is ready, with nothing from the notes. A tap opens the report as a page in Handle, which can also be opened at any time.
- The report is a bird's-eye view. Its main point is how the next 5 days look: today and the next 4.
- `<3>` means 3 open todos: next to a day, those due that day; next to an event, those linked to it. The word "todos" isn't repeated.
- Today lists its todos by name, later days only count them. Overdue todos count as today's, without a label. On the day's own page they do say "Overdue", as in every list. Those due today come first. At most 5 names, then `+ 7`. Tap for more.
- The page shows when the notes last changed on the phone, because Obsidian may not have synced.
- It also comes when nothing is due, so silence means that something is wrong.
- No home-screen widget for now.

**Functions (5a, 13 to 15 and 18, approved with the permissions for notifications, exact alarms and starting after a restart; 5b, 16 and 17, comes after it)**

| No. | Where | What it does | It works when |
|---|---|---|---|
| 13 | Report | Page with today and the next 4 days, with overdue todos under today | It fits the rules above and reads the notes afresh |
| 14 | Report | Notification at the set time, every day | It comes with Handle closed, after a restart and after a time zone change |
| 15 | Report | Settings: time, on or off | A new time counts from the next one |
| 16 | Item | Set, change or remove a reminder on a todo or event | Only that line changes, and Tasks still reads the date |
| 17 | Item | Notify at that time with the title, when it is and `<n>`, and open the item on a tap. No buttons | Nothing comes for an item that was ticked, deleted or moved |
| 18 | All | Say when reports or reminders can't work | Refused notifications and Samsung's sleep lists are explained |

**Checked for the plan**

- Android: `USE_EXACT_ALARM` is granted by itself and meant for calendar and alarm apps. Alarms are lost on a restart and must be set again. Inexact ones can be an hour late, or more while the phone sleeps. Notifications are off until the user allows them (Android 13 and later).
- Samsung: apps on "Sleeping apps" have alarms restricted, and "Deep sleeping apps" can't notify at all. "Never sleeping apps" is the way out.
- Obsidian Sync while Obsidian is closed on Android: forum reports say it doesn't run reliably. No official statement found.

**How 5a behaves**

- `Report.kt` only keeps the alarm and shows the notification. It never reads notes. The page is made in `lib/core/report.dart` from the notes as read when Handle opens or returns.
- One notification a day. If the phone was off at the time, it comes after the start. A new time that has already passed today counts from tomorrow. After a restart, an update, or a clock or time zone change, the alarm is set again.
- An event over several days is listed once, on its first day or today, with its last day. A todo linked to an event by two names counts once.
- Handle asks once by itself to show notifications, after the folder is chosen. If refused, the todo list, the report and its settings say so, with a button.

- If a reading fails, the lists and the report say that they may be out of date.
- After going back to an earlier date, by travel or a changed clock, that day's report isn't repeated.
- A tap starts over with one report page, and closes an Android screen left open on top of Handle. Half-typed text stays.

**Known limits of 5a**

- No report comes until Handle has been opened once after installing, or after "Force stop" in Android's settings.
- The page shows the time of the newest note change found by the last full check. It can't tell whether Obsidian has more to sync.
- On Android 12 only, taking away "Alarms & reminders" stops the report until Handle is opened, and Handle doesn't say so.
- A restart was tested on the emulator, not on the Samsung. Closed by the user on 2026-12-30, so don't raise it again. Android 7 to 14 weren't tried.

**How 5b behaves**

- Marks: `at start`, `10 minutes before`, `1 hour before`, `1 day before`, `on the day, 09:00`, `1 day before, 09:00` or `2026-12-29 09:00`, with other numbers and times too. In a todo the mark goes before the fields Tasks reads, in an event after its own fields. A repeating todo's mark counts, but is only changed in Obsidian.
- The code: `lib/core/reminder.dart` reads and writes marks, `lib/core/due_reminders.dart` decides what is due, `Reminders.kt` keeps the plan and the alarm. At the time, and every 3 hours while any reminder is planned, it runs the same Dart code without a screen to read all notes again. That part can only read: its channel has no way to write.
- Each reminder comes once. One up to a day late still comes, for a phone that was off or notes synced late. Ticking an item afterwards, or editing it where it is, doesn't bring it back. After the clock was set back to before its time, it does come again. While notifications are refused it stays due.
- If the notes can't be read at the time, a notification says so, and the reminder comes when Handle can read them again.
- If Android stops Handle during a check, it tries again after 2 minutes, for up to an hour.
- A tap opens the item, ticked or not. If its line was changed since, Handle says so instead of guessing.
- Several reminders are held together by a bundle that opens nothing. Android's own bundle opened Handle and cleared them all on one tap.
- One that can't come says why: no due date, no start time, or an unreadable mark. If notifications are refused, setting a reminder asks for them, and the lists say so.

**Known limits of 5b**

- An item changed on the computer counts once Obsidian has synced it to the phone and Handle has looked again: when it is opened, at the morning report or at the next reminder, or within 3 hours if any reminder is planned.
- Two identical lines with the same time give one notification.
- An item that was both reworded and moved to another line within a day after its reminder comes once more.
- Android shows about 50 to 60 notifications per app. More at one time are lost.
- After setting and removing a reminder, `Call📅 2026-12-31` has a space before the date.
- Not tried: Android 7 to 14, and a real 3-hour check.
- A new item can't get a reminder in its form. Add it first, then tap the bell.

### After step 5: linking a todo to an event (0.5.3, 2027-01-01)

**Agreed with the user**

- An event is a basic part of a todo, like its date and reminder. The todo's panel sets, changes or removes it at any time. No "add existing todo" button on the event's page.
- The date stays last in the line, as Tasks needs it. Handle doesn't read a date with a link after it.
- A todo's text doesn't show the links to its events. They are in the small line below it, before the note's name, which is cut first if there is no room.

**How it behaves**

- Only an event's own name (`nameOf`) can be changed. A `[[person]]` that several events share can't.
- It is only hidden if it is the event's whole title, or its only link, at the end, after text with a web address, tag or field, as Handle adds it. In `lunch with [[Kim]]` it may be a person, so todos keep showing "Kim".
- Hidden are links at the end of the text, also with tags, reminders or other links after them. Inside a sentence, or if nothing else would be left, the name stays without brackets. All other links show without brackets too. The same goes for the report and notifications.
- A new link goes before the fields Tasks reads. Removing a hidden link deletes it. Removing one that is shown leaves its words.
- Removing or changing a link that stood after the date makes the date readable again.
- It is refused if the date, the reminder or another link would read differently.
- As with the date, ticked and repeating todos can't be changed.
- `EventIndex` in `links.dart` finds a todo's events. `Vault` keeps one until a note changes, so rows stay quick.
- Of events with the same name, a todo belongs to all. Changing one changes them all.

**Known limits**

- A todo of only tags keeps the event's name as its text when the link is removed. So does one where a tab stands between a tag and the link.
- A todo of only a block ID gets its link after the ID.
