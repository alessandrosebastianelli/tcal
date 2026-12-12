# tcal

A terminal calendar, agenda and note-taking tool written in bash. Your data stays in plain files on your machine.

![Week view](docs/img/week.png)

| Month and animation | Menus |
|---|---|
| ![Month view](docs/img/animation.gif) | ![Menu window](docs/img/menu.png) |

Images are rendered from the program output with demo data.

## Features
- Year, month, week and day views, with colored, editable categories
- Events with reminders, conflict warnings, free slots and `.ics` export
- Notes and minutes from editable Markdown templates, with follow-up of open items
- Recurring events, trash, `.ics` import, shareable free slots
- Read-only import of GNOME Calendar / Google calendars (`tcal gcal`)
- People and tag pages, statistics, time tracking, countdowns
- Task list built from the actions in your notes
- Note export to PDF, Word, OpenDocument, PowerPoint, HTML and text
- Optional password encryption of notes (GnuPG, AES256)
- Obsidian vault mode: events, notes and recordings sorted by calendar, template, year, month and day; #tcal tags; hub notes linked at every level (clean graph)
- Installer with choices: vault or Git, transcription model, summary model
- Click the calendar names to hide/show calendars in the views
- Choose the transcription (whisper) and summary (Ollama) models from the Settings menu
- Meeting "mix": type notes while recording and get one note with your text, summary and transcript
- Meeting recording, local transcription and English translation (whisper.cpp), summary (Ollama)
- Synchronisation through your own private Git repository

## Quick start
    git clone https://github.com/alessandrosebastianelli/tcal.git
    cd tcal
    bash install.sh
    tcal

Keep the cloned folder: `~/.local/bin/tcal` is a link to it.

See the [user guide](docs/GUIDE.md).

## Requirements
| Need | Tool |
|---|---|
| Core | bash 3.2+, awk, sed, grep |
| Encryption | gpg |
| Recording | ffmpeg |
| Transcription | whisper.cpp and a model |
| Summaries (optional) | Ollama |
| Sync (optional) | git |
| Notifications and scheduling | notify-send and cron (Linux), osascript and launchd (macOS), PowerShell and Task Scheduler (Windows) |

## Platform status
Early version. Core features were tested on Linux; the test suite also passes on Windows (Git Bash). The test suite also passes on macOS (bash 3.2); recording with real hardware is tested on Ubuntu, while Windows and macOS (BlackHole + Multi-Output) still need field testing. See the troubleshooting section of the guide.

## License
MIT, see [LICENSE](LICENSE).

## Limitations
No multi-day events, no per-event time zones, no online calendar sync.
