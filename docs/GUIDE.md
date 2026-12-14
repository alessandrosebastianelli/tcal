# tcal user guide

## Choose your system
| | Ubuntu / Linux | macOS | Windows |
|---|---|---|---|
| Guide | [Ubuntu](#ubuntu--linux) | [macOS](#macos) | [Windows](#windows-git-bash) |
| Setup effort | lowest | medium (BlackHole + Multi-Output) | highest (Git Bash, Stereo Mix) |
| Audio of the others | automatic | needs BlackHole | needs Stereo Mix or a virtual cable |
| Transcription speed | CPU only (slow on old machines) | fast (Apple GPU) | CPU, or GPU build |
| Tested | most tested | test suite and install | test suite only |

Read your system guide first, then the common guide (section 1 onwards), which is the same everywhere.

## Ubuntu / Linux
**Install**: `bash install.sh` and answer the questions (section 1). Packages: `sudo apt install ffmpeg sqlite3 pandoc` (the installer offers them).

**Audio and recording**
On Linux tcal records your microphone and, separately, a copy of the default audio output, so it does not block
either: the meeting application keeps working. Both sides are recorded with headphones ("Me" and "Others"; all remote
participants share one channel). Connect the headphones **before** starting, because the output is read when the recording
starts; an application that uses a non-default output, or a Bluetooth headset that changes profile during the call, leaves
"Others" silent. Test with a short recording first (`pactl get-default-sink`, `pactl list short sinks`) and set
`SYSTEM_DEVICE` in the config if needed. Ask the participants for consent.

**Pros**: system audio is detected automatically; no extra software for "Others"; the most tested system.
**Cons**: no GPU acceleration for whisper and Ollama on most laptops, so long meetings take a long time: use the `base` model and `TRANSLATE_EN=0`.

**Tips**
- Run `tcal audiotest` before a meeting; it prints OK or SILENT for the microphone and for "Others".
- If Ollama is not running tcal starts it for you; `tcal summarize NOTE` redoes a failed summary.
- If clicks stop working after a long transcription, tcal resets the terminal mouse mode at start and exit; also check `dmesg | grep -i -E "oom|killed"`.

## macOS
**Install**: `bash install.sh` from Terminal (zsh is fine; tcal runs in bash 3.2).

1. `brew install bash ffmpeg whisper-cpp ollama blackhole-2ch`, then **reboot** (BlackHole needs it). Update Ollama with `brew upgrade ollama` if a model pull fails.
2. Open *Audio MIDI Setup*, create a **Multi-Output Device** with your headphones (or speakers) and **BlackHole 2ch**, and select it as the output in Sound settings. Without it the "Others" track is silent (about -91 dB in `tcal audiotest`).
3. Use device **names**, not numbers, in the config (numbers change after a reboot):
   `SYSTEM_DEVICE="BlackHole 2ch"` and `MIC_DEVICE="MacBook Air Microphone"` (list them with `ffmpeg -f avfoundation -list_devices true -i ""`).
4. Check with `tcal audiotest`: both tracks must show a level. Allow the terminal to use the microphone in System Settings, Privacy.
5. The system shell is bash 3.2 and your login shell is zsh: paste commands without `#` comments, and run `tcal` as usual.
6. whisper and Ollama use the Apple GPU natively, so they are much faster than on a CPU-only Linux machine.

**Pros**: whisper and Ollama use the Apple GPU: fast. Reminders through launchd.
**Cons**: two manual steps for "Others" (BlackHole, Multi-Output device); device numbers change after a reboot (use names).

**Tips**
- Without the Multi-Output device you hear the call but "Others" is silent: this is the usual cause.
- A Linux VM on a Mac cannot capture the system audio and has no GPU: use tcal natively.

## Windows (Git Bash)
1. Install Git for Windows, open Git Bash, clone the repository and run `bash install.sh`.
2. `tcal` is a small launcher in `~/.local/bin` (Git Bash cannot create real links). If you move or re-download the code folder,
   recreate it from the code folder:

       printf '#!/usr/bin/env bash\nexec bash "%s/tcal" "$@"\n' "$PWD" > ~/.local/bin/tcal && chmod +x ~/.local/bin/tcal

3. If `tcal` is not found in new windows: `echo 'source ~/.bashrc' > ~/.bash_profile`. After installing programs, close and reopen Git Bash,
   because an open window does not see them.
4. Install the tools with `winget` (from PowerShell): `Gyan.FFmpeg`, `JohnMacFarlane.Pandoc`, `Ollama.Ollama` and, optionally,
   `TheDocumentFoundation.LibreOffice`. Exit code 1602 means the installation was cancelled: accept the administrator prompt.
5. whisper.cpp: download the Windows build (`whisper-bin-x64.zip`) from a `bNNNN` pre-release on the whisper.cpp GitHub releases page
   (the `v1.x` releases contain only source code). Extract it anywhere and set in the config:

       WHISPER_BIN=/c/path/to/whisper-cli.exe
       WHISPER_MODEL=/c/Users/YOU/.local/share/tcal/ggml-base.bin

6. Recording: choose the microphone from the menu, or set `MIC_DEVICE` and `SYSTEM_DEVICE` (see section 7). Without a loopback device only the microphone is recorded.
7. Messages such as `LF will be replaced by CRLF` are harmless; `git config core.autocrlf false` hides them.

**Audio and recording**
- **Check the levels before the meeting**: `tcal audiotest` (also in Settings) records 6 seconds from the devices you
  choose and tells you whether the microphone and "Others" are OK or SILENT. Play a video or join a call while it runs.
  After every recording tcal also warns when a track is silent.
- **Others silent**: Windows only gives access to what you hear through a device such as "Stereo Mix" (Sound settings,
  Recording tab, show disabled devices, enable it) or a virtual audio cable. It follows the **default** playback device:
  make the headphones (or the speakers) the default output and let Teams use it. A USB or Bluetooth headset that is not
  the default output is not captured.
- **Teams cannot use the microphone while tcal records**: some drivers give a device to one application at a time. Open
  Sound settings, the microphone, Additional device properties, Advanced, and untick "Allow applications to take
  exclusive control of this device" (also for Teams' own device). tcal releases the microphone as soon as the recording
  ends; check with `tasklist | grep -i ffmpeg` that no `ffmpeg.exe` is left, and close it with `taskkill //F //IM ffmpeg.exe`.
- **Two tcal windows**: do not record in both at the same time: they would open the same microphone twice. Start the
  second recording after the first one has ended (transcription can go on in the other window: it does not use the devices).

**Pros**: works with Git Bash and Task Scheduler reminders; test suite passes.
**Cons**: needs Stereo Mix or a virtual audio cable for "Others"; some drivers allow only one application on the microphone at a time; more manual installation.

---

# Common guide (all systems)

## 1. Installation
System-specific steps are in your system guide above.
    bash install.sh

The installer asks before each step, every time you run it:
1. where to keep your data: an Obsidian vault, a folder with Git, or a plain folder (and "keep the current setting" when
   a configuration already exists; choosing the vault then offers to move your data into it);
2. the text editor, PATH, gpg, ffmpeg and the export tools;
3. speech-to-text: whisper.cpp, then a menu to choose the transcription model (downloaded for you);
4. Ollama: it offers to start the server, then a menu with the installed and suggested summary models (downloaded for you);
5. Git for the data folder (not in vault mode), and reminders with the 08:30 agenda.
Models can be changed later from Settings (`tcal whisper-model`, `tcal summary-model`). It is safe to run again.
Open a new terminal afterwards.

## 2. Interface
Run `tcal`. It opens on the week view, shown in columns (rows on very narrow terminals).
A summary line shows events, today's events, notes and open tasks.

| Key | Action |
|---|---|
| y, m, w, d | year, month, week, day view |
| h / l, left / right | previous / next day |
| k / j, up / down | previous / next week |
| [ / ] | previous / next month |
| t, g | today, go to a date |
| a, e, x | add, edit (or open linked note), delete an event |
| n, i | notes menu, quick note |
| r | record |
| T, D | list tasks, mark a task done |
| s, c | search, categories |
| O | choose the editor |
| P | statistics pages (n / p / 1-5, q to go back) |
| X, A | export notes, next animation |
| S, E | sync, export to `.ics` |
| q | quit |

Mouse: click a day to select it, click again to open it; click an event (a block in the week and day grids, or a line in the lists) to open it directly; click the
footer buttons; the wheel changes month. Hold Shift to select text with the mouse.
After an action, press the next command key directly, or Enter to go back.

### Appearance
The interface sets a dark background while it runs and restores your colors on exit.
In the config file: `THEME=none` keeps your terminal colors; `ANIM=off` disables the animation,
`ANIM=1` to `20` fixes one (train, rocket, fish, cat, satellite, car, ball, snake, digital rain, snail,
cat with yarn, UFO, starfield, black hole, comet, astronaut, penguin, fireworks, qubit, shuttle).
Press `A` in the interface, or click the animation, to switch to the next one.

### Menus
The bar at the top has five menus: Calendar, Events, Notes, Tools, Settings. Open them with `1`-`5`,
`Space`/`M`, or a click. Inside a window: arrows (or hjkl) move, Enter or click selects, Esc or `q` closes.
Single-key shortcuts are shown on the right of each entry and still work from the main screen.

### Utilities
| Command | What it does |
|---|---|
| `tcal upcoming` (key U) | next 7 days, task deadlines (`due: YYYY-MM-DD`, overdue in red), countdowns |
| `tcal report` | weekly report of events, decisions, actions and open questions in any export format |
| `tcal timer start/stop/status/report` | time tracking, stored in `timelog.csv` |
| `tcal pomodoro` | countdown with desktop notification |
| `tcal countdown [add/delete]` | days left to deadlines |
| `tcal duplicate` | copy an event to another date (the note link is not copied) |
| `tcal backup` | encrypted archive in `~/tcal-backups` (without Git history) |
| `tcal autosync` | sync when the interface opens and closes |
| `tcal doctor` | check tools, microphone, reminders and Git |

Restore a backup into an empty folder: `gpg -d FILE.tar.gz.gpg | tar -xzf - -C FOLDER`

### Day and week grid
Events are drawn as colored blocks next to an hour column (08:00-19:00, extended when needed).
Overlapping events sit side by side. Rows are 30 minutes if the terminal is tall enough, otherwise 60;
force it with `SLOT=30` or `SLOT=60` in the config. Click a day header to select it, a block to edit
it, or a free slot of the selected day to add an event at that time.
Each block has a dark line on its top edge (terminal "overline" attribute), so events that touch each other stay
distinguishable. A terminal without overline support simply shows no line.
Blocks show the title only (the height of the block already tells the time); a long title continues on the next rows.

### Showing and hiding calendars
The calendar names (categories) below the views are buttons. **Click a name to hide or show** that calendar in the
views, like in Google Calendar or GNOME Calendar: a hidden name is dimmed and struck through. **Right click** a name to
show only that calendar; right click it again to show all of them. The choice is saved (`HIDE_CATS` in the config).
Hiding only affects what the views list: reminders, exports and statistics still use every event.

### Going back
`Esc` leaves any menu, question or list and returns to the main screen; `Ctrl+C` stops a running
action. At a yes/no question `Esc` means no. Inside an editor use the editor's own quit command
(vim: `:q`, nano: `Ctrl+X`); during recording press `q`.

### Sharing your free slots
Press `F` (Calendar menu) for the week of the selected day, or run `tcal slots 2026-12-07 clipboard`.
Formats: clipboard, txt, pdf, png, docx, ics. Only availability is shared, never titles or categories.
Past time is excluded. Config defaults: `WORK_START=09:00`, `WORK_END=18:00`, `LUNCH_START=13:00`
(empty for no lunch break), `LUNCH_END=14:00`, `WORK_DAYS=5`, `MIN_SLOT=30`, `TZ_LABEL` (automatic).
The `.ics` file uses local times without a time zone.

### Tests
    bash tests/run.sh      # uses a temporary folder only; also run by GitHub Actions

### Event form, repetition, moving blocks
Each field has a micro menu: press Enter or Right, or click the field. Date and Until open a month
calendar; Start lists half hours marked free or busy; End lists lengths and warns about overlaps;
Category, Reminder, Location, People, Tags, Note template, Repeat and Week days offer lists, and
"Type manually..." is always available. You can also type straight into a field. Select Save to finish.

`a` opens the form (also `tcal new`). Move with Up/Down/Tab, Esc cancels. Repeat: daily, weekly (week days such as `mon,wed`), biweekly, monthly,
always with an end date (at most 500 occurrences). Each occurrence is a separate file: edit or delete
one to make an exception; deletion offers "this and following". Editing changes one occurrence only.

In day and week views press `v` to select an event of the selected day (marked with `»`), then
Shift+arrows to move it (30 minutes or one day) and `+` / `-` to change its length.

### GNOME Calendar and Google calendars (read only)
If GNOME Calendar keeps your Google calendars synchronised, tcal can show them: it reads the local
copy that GNOME stores, so it needs no login and no network. Needs `sqlite3` (`sudo apt install sqlite3`).

    tcal gcal status     # lists the calendars it finds and how many events each has
    tcal gcal setup      # choose a tcal category for each calendar (skip the ones you do not want)
    tcal gcal sync       # import now (also runs when the interface opens and at every sync)

Events are refreshed from GNOME: new, changed and removed ones follow, including recurring events
(daily, weekly, monthly, yearly, exceptions and moved occurrences). The window is 30 days back and
365 days ahead (`GCAL_PAST_DAYS`, `GCAL_FUTURE_DAYS` in the config). Imported events are stored in
`events/gcal/`, are not committed to Git, and are not included in the `.ics` export, so nothing is
duplicated. Changes made to them in tcal are overwritten: edit them in GNOME Calendar. You can still
attach notes to them. Menu: Settings > Import / Choose GNOME calendars.

### Trash
Deleted events and notes stay in `.trash/` for 30 days (`TRASH_DAYS`), not synchronised.
Restore with `tcal restore`.

### Import, people, tags, update
    tcal import invite.ics work     # duplicates (same UID) are skipped
    tcal people                     # @name in notes
    tcal tags                       # #tag in notes
    tcal update                     # git pull of the code
Imported recurring events get only their first occurrence; multi-day events are cut at midnight.

![Event form](img/form.png)
![Moving and resizing a block](img/moved.png)
![Statistics](img/stats.png)

### Git history
`sync` creates one descriptive commit per changed file, for example `note(work): add 2026-12-05_sync`
or `event(family): delete ...` (a move shows as delete plus add). `tcal autocommit` also commits
locally after each action; pushing still needs `sync`. `tcal history` shows recent changes and the
versions of a note or event, and restores one. Everything stays on `main`.
Plain text committed before encrypting a note remains in the history.

## 3. Commands
    tcal month 2026-12-01
    tcal add "Team sync" 2026-12-07 10:00 11:00 work
    tcal list 2026-12-07
    tcal show | edit | delete
    tcal free 2026-12-07
    tcal categories
    tcal export ~/calendar.ics
    tcal new                  event form with menus
    tcal sync                 commit, pull and push the data repository
    tcal gcal [setup|sync|status]   read-only import of GNOME / Google calendars
    tcal history | autocommit | restore | import | people | tags | update | version
    tcal help                 every command

Dates are `YYYY-MM-DD`, times are 24h `HH:MM[:SS]`, weeks start on Monday.

## 4. Notes and templates
    tcal note new           # from a template
    tcal note quick "Call the lab"
    tcal note open
    tcal note template      # edit or create a template

Templates: meeting, 1-on-1, project-review, working-group, conference-talk, paper-discussion,
daily-journal, family-personal. A new note with the same title as an earlier one carries over
its open actions and open questions. See "Choosing the editor" below.

### Choosing the editor
Run `tcal editor` (or press `O` in the interface) and pick one of the installed editors, or type a
command. The choice is saved as `EDITOR_CMD` in the config file. Without it, tcal uses `$EDITOR`,
then vim, then nano. Graphical editors must wait until the file is closed (`code --wait`).
For encrypted notes prefer a terminal editor: graphical ones may keep copies of the plain text.

### Linking notes to events
Press `e` (or run `tcal edit`), pick the event, then choose `2` for a text note or `3` to record.
A recording is appended to the existing note; if either one is encrypted it stays in a separate,
unlinked note. `tcal record` creates a note that is not linked to any event.

### Exporting notes
    tcal note export                    # choose format and note (key X in the interface)
    tcal note export pdf 2026-12-05     # every note of that day

| Format | Needs |
|---|---|
| md, txt | nothing |
| docx, odt, html, pptx | pandoc |
| pdf, odp | pandoc and LibreOffice |

Files go to `~/tcal-exports/DATE/CATEGORY/` (set `EXPORT_DIR` in the config), outside the data
repository. Exports of encrypted notes are plain text.

## 5. Tasks
Write actions in a note as:

    - [ ] Send the report (@owner, due: 2026-12-10)

Then use `tcal tasks` and `tcal tasks done`.

## 6. Encryption
    tcal note encrypt
    tcal note open
    tcal note decrypt
    gpg -d note.md.gpg      # without tcal

A lost password cannot be recovered. Events are not encrypted. Search and tasks skip encrypted
notes. If a note was already committed to Git before encryption, the plain text stays in the history.

## 7. Recording
    tcal record                       # press q to stop
    tcal process mic.wav system.wav   # process existing audio (microphone first, then the others)

`tcal process` asks where the transcript goes: the note of an event (created and linked if missing), an existing note
(your own text is kept; summary and transcripts are added) or a new note. Use it to finish a meeting whose
transcription was interrupted.

tcal starts the Ollama server by itself when it is not running (on a Mac it opens the Ollama app; set `OLLAMA_START` in the
config to use another command). If the summary fails, tcal says why (server not running, model not installed...) and the transcript is saved anyway.
Add it later with `tcal summarize [NOTE]`: it uses the transcript already in the note and replaces any previous summary.

Always get the consent of the participants. With system audio, speakers are labelled "Me" and
"Others"; use headphones. The note contains the original transcript, an English translation and,
optionally, an Ollama summary marked as generated. Check them before relying on them.

- Linux: system audio is detected through PulseAudio/PipeWire (see the Ubuntu guide at the top).
- macOS: see the macOS guide at the top (BlackHole + Multi-Output device, device names in the config).
- Windows: every time you record, tcal asks for two devices and remembers your last choice (press Enter to keep it):
  your **microphone**, and the device that carries **the other participants**. Windows applications do not expose
  what you hear unless a device offers it: enable "Stereo Mix" (Sound settings, Recording tab, right click, show
  disabled devices, enable) or install a virtual audio cable, and it will appear in the list. Without it only your own voice
  is recorded ("0) none"). To skip the menus set `MIC_DEVICE` and `SYSTEM_DEVICE` (`ffmpeg -list_devices true -f dshow -i dummy`).

### Background processing
After a recording tcal asks everything first (title, language, private, summary) and then offers to run the rest **in the background**:
transcription, summary, note and audio folder are done by a separate process while you go back to the home screen and keep using tcal
(you can even start another recording: jobs run one at a time, in order). A progress bar appears under the calendar
(`▶ Transcribing (Me) 42% [████░░░░] Title`); when it ends tcal shows a notification and the note is ready.

- Answer `n` to run it in the foreground as before. To skip the question set `PROCESS_BG=yes` (always background) or `PROCESS_BG=no` in the config.
- `tcal jobs` lists the jobs; a failed job keeps its log next to the status file in `TCAL/.state/jobs/`. Your audio is never deleted if a job fails.
- With "Private", the password is asked first and passed to the job through its environment only (it is never written to a file).
- Git sync does not push while a job is running; it is done at the next close.

### Quality: transcription and summary models
The English translation is a second pass that doubles the time: set `TRANSLATE_EN=0` in the config to skip it (the summary then uses the original transcript).
Accuracy depends mostly on the models. Choose them from **Settings** (or `tcal whisper-model` and `tcal summary-model`):

- **Transcription (whisper)**: `tiny`, `base`, `small`, `medium`, `large-v3-turbo-q5_0` (recommended) and
  `large-v3-turbo`. tcal downloads the model you pick. `base` is fast but misses a lot; use `small` or better for meetings.
- **Summary (Ollama)**: the menu lists the models you have and suggests bigger ones (3b, 7b, 8b, 12b), downloading
  what you choose. Small models (1.5b) write poor summaries; 7b and above are much better but need more RAM.

tcal also cleans the audio (high-pass filter and volume levelling) before transcribing, uses whisper's beam search
and runs the summary on a copy of the model with a 16k context (`OLLAMA_CTX`), because Ollama otherwise silently
drops the end of a long transcript. Set the spoken language (`it` or `en`) instead of `auto`, speak close to the
microphone and check the microphone level in the system sound settings.


### Notes while recording: the "mix"
Three ways to keep a meeting: a **simple note** (`n`, text only), an **audio note** (`r`, recording only, with transcript and summary)
and the **mix**, which does both in one note. Start it with `tcal meeting`, from the Notes menu ("Meeting: notes + recording"),
or from an event (`e`, then `5`, so that the note is linked to the event).

1. tcal creates the note from a template (or reuses the note already linked to the event) and starts recording in the background.
2. Your editor opens on the note: type your notes as usual.
3. When you **close the editor** the recording stops, and tcal transcribes it (and summarises it if you choose Ollama).

The result is a single note: the AI summary on top, then what you typed, then the English translation and the original
transcript. Parts written by the AI are marked as such, and the transcript stays separate from your text. An event whose note is
encrypted must be decrypted first.

## 8. Reminders
A scheduled job checks every minute and a morning agenda is sent at 08:30.
Test with `tcal agenda`.

## 9. Synchronisation
Use a second, **private** repository for your data, never the code repository.

    git -C /path/to/tcal-data remote add origin https://github.com/USER/tcal-data.git
    tcal sync

From version 0.9, `tcal` pulls when it opens (the interface) and pushes when it closes; `tcal autosync` turns this off (and on), and `tcal sync` still works by hand. Audio is not committed. On another computer, clone the data repository first and give that
folder to the installer.

## 10. Configuration
File: `~/.config/tcal/config`

    DATA=/path/to/tcal-data          # where events and notes live
    REMIND_DEFAULT=15                # minutes before an event
    EDITOR_CMD=vim                   # set with: tcal editor
    AUTOSYNC=0                       # 1 = sync when the interface opens and closes
    AUTOCOMMIT=0                     # 1 = commit every change with a descriptive message
    SLOT=30                          # 30 or 60 minute rows in the grid (default: automatic)
    TRASH_DAYS=30                    # how long deleted items stay in the trash
    GCAL_MAP=...                     # set with: tcal gcal setup (calendar ids and categories)
    GCAL_PAST_DAYS=30                # window of the GNOME calendar import
    GCAL_FUTURE_DAYS=365
    OLLAMA_MODEL=qwen2.5:1.5b
    #WHISPER_BIN=whisper-cli
    #WHISPER_MODEL=/path/to/model.bin
    #MIC_DEVICE=""
    #SYSTEM_DEVICE=""
    #HIDE_CATS="ieee|personal"       # calendars hidden from the views (set by clicking the legend)
    #OLLAMA_CTX=16384
    #VAULT_DIR=/path/to/vault        # Obsidian mode (set with: tcal vault PATH)

## 11. Data layout
    events/YYYY/*.md
    events/gcal/*.md                         (imported from GNOME calendars, not in Git)
    notes/YYYY-MM-DD/CATEGORY/*.md[.gpg]     (quick notes in .../quick/)
    templates/*.md    categories    audio/

Older notes stored directly in `notes/` are moved automatically, and event links are updated.
Renaming a category does not move existing note folders.

### Obsidian vault
If you keep your notes in Obsidian, tcal can use a vault instead of its own data folder: `tcal vault /path/to/vault`
(or choose the vault in `install.sh`; also in Settings, "Obsidian vault"). To go back: `tcal vault off`.
In this mode:

- Everything lives in a mother folder `TCAL/` inside the vault: events, templates, categories and the notes.
- Every calendar (category) has its folder and hub note from the start (`TCAL/WORK/WORK.md`...), and a new calendar gets
  its own as soon as you add it in the Categories menu; renaming a calendar renames the folder and fixes links and tags.
- A note goes to `TCAL/<CALENDAR>/<template>/YYYY/MM/DD/`, for example `TCAL/WORK/meeting-notes/2026/12/09/2026-12-09_weekly-sync.md`.
  The calendar is the category of the note (WORK, PERSONAL...); the folder is the template it was made from
  (the "meeting" template gives `meeting-notes`, a recording gives `recordings`, quick notes go to `INBOX/quick`),
  then year, month and day.
- The same rule holds for everything: events, notes, recordings (`TCAL/audio/2026/12/09/2026-12-09_143817_event-title/` with `mic.ogg` and `system.ogg` inside; the note carries an `audio:` field pointing to that folder) and quick notes (`INBOX/quick/2026/12/09/`). Whatever is out of place is moved back by tcal at the next command (the date in the file name or front matter decides), and the event links to moved notes are updated.
- Every note starts with the tags `#tcal #tcal/work #tcal/work/meeting-notes` and an `Up:` link to the hub of its day.
- Every folder has a **hub note** named like the folder (`WORK/WORK.md`, `WORK/meeting-notes/WORK-meeting-notes.md`, then `...-2026`, `...-2026-12`, `...-2026-12-09`; below the calendar the name is prefixed with the parent's, so every hub is unique in the graph):
  it links the level above and lists what is inside, notes included, automatically. `TCAL/TCAL.md` is the top.
  Links are written with the full path (`[[TCAL/WORK/WORK|WORK]]`), so they stay unambiguous in a big vault.
- Events live in the calendar too: `TCAL/WORK/events/2026/12/09/2026-12-09_100000_weekly-sync.md`, with the tags
  `#tcal #tcal/work #tcal/work/events` and an `Up:` link to the day hub. The hubs chain WORK > WORK-events >
  WORK-events-2026 > WORK-events-2026-12 > WORK-events-2026-12-09. Changing an event's calendar or date moves the file.
- Events imported from Google Calendar go to `TCAL/<CALENDAR>/events/gcal/` without tags or hubs, to keep the graph clean.
- `tcal vault rebuild` recreates every hub, tag and link and moves misplaced events, notes and recordings (use it after updating from an older version).
- Git: tcal and the Obsidian Git plugin can work together on the **same repository** of the vault. If `brain/` is already a Git repository, `TCAL/` is part of it: tcal commits only the files inside `TCAL/` (one commit per file), pulls when it opens (`--rebase --autostash`, so your other uncommitted vault files are kept) and pushes when it closes. Do not create a second repository inside `TCAL/`: `tcal sync-setup` removes an empty one. If the vault has no Git, `tcal sync-setup` creates one inside `TCAL/` and asks for the remote. Work on one computer at a time.
- `tcal vault /path` on an existing installation offers to move your data into `TCAL/` and to sort the old notes and events into the
  new folders. Encrypted notes are moved but get no tags (they cannot be edited).

### Moving the data folder
Close tcal, move the folder (the `.git` folder and the remote move with it), then point the config to it:

    mv /old/path/tcal-data /new/path/tcal-data
    sed -i '/^DATA=/d' ~/.config/tcal/config
    printf 'DATA=%q\n' /new/path/tcal-data >> ~/.config/tcal/config

If `TCAL_DATA` is set in your shell profile it takes precedence. On an external disk formatted as
exFAT (readable on Linux, Windows and macOS) there are no file permissions, so use a folder on it and run
`git config --global --add safe.directory /new/path/tcal-data` and `git -C /new/path/tcal-data config core.filemode false`.
If the disk is unplugged tcal cannot find the data and reminders stop.

## 12. Reset: delete the data and start from scratch
tcal has no database server: everything is in the data folder (see `DATA` in `~/.config/tcal/config`).
Close tcal first. The examples use `~/Desktop/dev/tcal-data`; **check your own path**.

    grep '^DATA=' ~/.config/tcal/config

### Safe reset (recommended): keep a backup
    mv ~/Desktop/dev/tcal-data ~/Desktop/dev/tcal-data.backup-$(date +%Y%m%d-%H%M%S)
    tcal month          # recreates an empty data folder with default categories and templates

To restore, move the new folder aside and rename the backup to `tcal-data`.

### Permanent deletion
This cannot be undone and also removes recordings, which are not stored in Git.
Run it on the backup folder once you are sure you no longer need it, typing its full name:

    ls -d ~/Desktop/dev/tcal-data.backup-*
    rm -rI ~/Desktop/dev/tcal-data.backup-YYYYMMDD-HHMMSS

### Reset the remote (GitHub) too
`tcal sync` always **merges** the remote with the local folder. A local reset alone does not delete
anything on GitHub, and the next sync brings the old data back. To empty both, work inside the
**data** repository (never the code repository):

    cd ~/Desktop/dev/tcal-data
    git remote -v                 # must show your tcal-data repository

If you moved or deleted the folder, clone it first: `git clone URL ~/Desktop/dev/tcal-data`.
Both options remove all events and notes and keep templates and categories.

**Option A: delete the files, keep the history** (old data can be recovered)

    git rm -r -q --ignore-unmatch events notes
    tcal sync

**Option B: delete the history too** (cannot be undone)

    git rm -r -q --ignore-unmatch events notes
    git checkout --orphan fresh
    git add -A
    git commit -m "Fresh start"
    git branch -M main
    git push --force -u origin main

GitHub may keep unreferenced commits for a while. If they held sensitive data, delete the repository
on GitHub, create a new private empty one and push to it.

Notes:
- Files never added to Git and recordings in `audio/` stay on your computer; remove them by hand.
- On every other computer, move the old data folder aside and clone the repository again,
  otherwise its next sync can restore the old files.
- Messages such as `patch contents already upstream` during sync are harmless.

### Reset only the settings
    mv ~/.config/tcal/config ~/.config/tcal/config.old
    bash install.sh     # asks for the data location and the models again

## 13. Troubleshooting
| Problem | Fix |
|---|---|
| `tcal: command not found` | add `~/.local/bin` to PATH and open a new terminal (see the Windows guide above if you use Git Bash) |
| A copied command fails with `$'\302\203...'` or `ssource: not found` | the paste added an invisible character or a typo; type the command by hand |
| Ollama unreachable | `sudo systemctl start ollama` or `ollama serve` (Windows: open the Ollama app) |
| `tcal doctor` shows a missing Ollama model | `ollama pull qwen2.5:1.5b` |
| No reminders | check `crontab -l` and `tcal agenda` |
| GitHub rejects the password | use a token or `gh auth login` |
| `Pull failed: resolve conflicts` on the first sync of a second computer | see "First sync of a second computer" below |
| The data folder is on an external disk and tcal finds nothing | mount the disk first; see "Moving the data folder" |
| On Windows a terminal window flashes now and then | reminders ran in a visible console: update the code and run `bash install.sh` again (answer `n` to everything except the reminders), it recreates the tasks hidden |
| Anything else | `bash -x "$(command -v tcal)" COMMAND` (not with passwords) |

### GNOME and Google calendars
| Problem | Fix |
|---|---|
| `tcal gcal status` lists calendars with 0 events | install `sqlite3` (`sudo apt install sqlite3`) and run it again |
| Calendars appear as `(unnamed)` | normal for Google calendars: GNOME stores no name locally. Recognise them by the sample titles, and choose the category in `tcal gcal setup` |
| A calendar is missing | open GNOME Calendar once so that it synchronises, then run `tcal gcal status` |
| Holiday calendars show up | skip them in `tcal gcal setup` (choose `(empty)` or press Esc) |
| Stop the import | `sed -i '/^GCAL_MAP=/d' ~/.config/tcal/config`, then delete the `events/gcal` folder in your data folder |
| An imported event comes back after deleting it | it is refreshed from GNOME at every import; delete it in GNOME Calendar |

### First sync of a second computer
If both computers created the data repository, the first `tcal sync` can stop with a conflict in `categories` (both created it).
Keep the version from the first computer (during a rebase, "ours" is the remote one):

    cd /path/to/tcal-data
    git checkout --ours categories
    git add categories
    GIT_EDITOR=true git rebase --continue
    tcal sync

Before the first commit on a computer, run `git pull --rebase` in the code folder if you also push the program from another computer.
