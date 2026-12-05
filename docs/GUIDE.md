# tcal user guide

## 1. Installation
    bash install.sh

The installer asks before each optional step: data folder (first run only), PATH, gpg, ffmpeg,
whisper.cpp and its model, the Ollama model, Git for the data folder, and reminders.
It is safe to run again. Open a new terminal afterwards.

## 2. Interface
Run `tcal`.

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
| S, E | sync, export to `.ics` |
| q | quit |

Mouse: click a day to select it, click again to open it; click an event line (month and day views) to edit it; click the
footer buttons; the wheel changes month. Hold Shift to select text with the mouse.
After an action, press the next command key directly, or Enter to go back.

### Appearance
The interface sets a dark background while it runs and restores your colors on exit.
In the config file: `THEME=none` keeps your terminal colors; `ANIM=off` disables the animation,
`ANIM=1` to `10` fixes one (train, rocket, fish, cat, satellite, car, ball, snake, digital rain, snail).

## 3. Commands
    tcal month 2026-12-01
    tcal add "Team sync" 2026-12-07 10:00 11:00 work
    tcal list 2026-12-07
    tcal show | edit | delete
    tcal free 2026-12-07
    tcal categories
    tcal export ~/calendar.ics
    tcal help

Dates are `YYYY-MM-DD`, times are 24h `HH:MM[:SS]`, weeks start on Monday.

## 4. Notes and templates
    tcal note new           # from a template
    tcal note quick "Call the lab"
    tcal note open
    tcal note template      # edit or create a template

Templates: meeting, 1-on-1, project-review, working-group, conference-talk, paper-discussion,
daily-journal, family-personal. A new note with the same title as an earlier one carries over
its open actions and open questions. The editor is `$EDITOR`, otherwise vim or nano.

### Linking notes to events
Press `e` (or run `tcal edit`), pick the event, then choose `2` for a text note or `3` to record.
A recording is appended to the existing note; if either one is encrypted it stays in a separate,
unlinked note. `tcal record` creates a note that is not linked to any event.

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
    tcal process mic.wav system.wav   # process existing audio

Always get the consent of the participants. With system audio, speakers are labelled "Me" and
"Others"; use headphones. The note contains the original transcript, an English translation and,
optionally, an Ollama summary marked as generated. Check them before relying on them.

- Linux: system audio is detected through PulseAudio/PipeWire.
- macOS: install a loopback driver (for example BlackHole) and set `SYSTEM_DEVICE`.
- Windows: set `MIC_DEVICE` and `SYSTEM_DEVICE` (`ffmpeg -list_devices true -f dshow -i dummy`).

## 8. Reminders
A scheduled job checks every minute and a morning agenda is sent at 08:30.
Test with `tcal agenda`.

## 9. Synchronisation
Use a second, **private** repository for your data, never the code repository.

    git -C /path/to/tcal-data remote add origin https://github.com/USER/tcal-data.git
    tcal sync

Audio is not committed. On another computer, clone the data repository first and give that
folder to the installer.

## 10. Configuration
File: `~/.config/tcal/config`

    DATA=/path/to/tcal-data
    REMIND_DEFAULT=15
    OLLAMA_MODEL=qwen2.5:1.5b
    #WHISPER_BIN=whisper-cli
    #WHISPER_MODEL=/path/to/model.bin
    #MIC_DEVICE=""
    #SYSTEM_DEVICE=""

## 11. Data layout
    events/YYYY/*.md    notes/*.md[.gpg]    templates/*.md    categories    audio/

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

### Git after a reset
The new folder has no repository. Run `bash install.sh` and answer `y` to Git.
To start with an empty history on GitHub too, delete the old `tcal-data` repository there (this erases
the remote copy and its history), create a new private empty one, and enter its URL in the installer.
If you keep the old remote, do not connect the new empty folder to it: clone it instead to get the data back.

### Reset only the settings
    mv ~/.config/tcal/config ~/.config/tcal/config.old
    bash install.sh     # asks for the data folder again

## 13. Troubleshooting
| Problem | Fix |
|---|---|
| `tcal: command not found` | add `~/.local/bin` to PATH, open a new terminal |
| Ollama unreachable | `sudo systemctl start ollama` or `ollama serve` |
| No reminders | check `crontab -l` and `tcal agenda` |
| GitHub rejects the password | use a token or `gh auth login` |
| Anything else | `bash -x "$(command -v tcal)" COMMAND` (not with passwords) |
