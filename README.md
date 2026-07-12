# MyNote

A fast, private, Notion-style notes app for macOS — built with SwiftUI. Everything runs on your Mac: no accounts required, no data leaves your machine unless you turn on sync.

## Features

**Notes**
- Rich text: fonts from your Mac's Font Book, 12-color palette, one-click text styles (Title / Heading / Body), bold & italic
- Note tabs (browser-style), pinned notes, colored labels, full-text search
- Templates: Meeting Notes, Daily Journal, To-Do List, Brainstorm
- Calc Table: a mini spreadsheet inside any note with `=A1+B2` and `=SUM(A1:A5)` formulas, column totals, and a bar chart
- Share via AirDrop/Messages/Mail, and export as PDF, PNG, JPEG, or Illustrator-compatible `.ai`
- Trash with restore and delete-forever

**Voice**
- Real dictation using the Mac's built-in Speech engine — words appear live as you talk
- Say "stop recording" to end dictation hands-free

**On-device AI (Apple Intelligence)**
- Summarize any note in 3 bullets
- Extract action items straight onto the kanban board
- 100% on-device — nothing is sent to any server

**Organization**
- Kanban task board: To-do / In progress / In review / Complete, with drag & drop
- Teams with members, roles (Admin / Editor / Viewer), and invites
- Projects under teams, notes nested in a sidebar file tree
- WhatsApp-style team chat in a side panel, with admin-controlled send rights and per-team nicknames

**Privacy & Security**
- Whole-app lock with Touch ID / your Mac password
- Password locks for individual notes and projects, plus admin secret codes for projects
- All data encrypted on disk (AES) with a key stored in the macOS Keychain
- Forgot-password rescue via your Mac identity

**Sync**
- Optional iCloud sync (CloudKit) — free for users, rides their own iCloud account
- Theme picker: Match my Mac, Off-white, or jet-black Dark mode (Notion-inspired design)

## Requirements

- macOS 26+ (Apple Intelligence features require a compatible Mac)
- Xcode 26+ to build

## Building

1. Open `MyNote.xcodeproj` in Xcode
2. Select your development team under Signing & Capabilities
3. Press Run

## License

All rights reserved (change this to MIT/Apache-2.0 if you want it open source).
