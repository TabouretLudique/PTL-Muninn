# Changelog

What changed in PTL Muninn, newest first.

## 0.1.0 (2026-12-09): first public version

- **Clean import**: new photos go to `Photos Inbox/To Cull`, or to `To Import`
  when they were already rated or marked on the card; clips go to
  `Videos Inbox/To Organize`. Photos and clips can be renamed by date on the
  way in, each switched on or off.
- **Field backup**: the whole card, copied as it is, into `Card Backups`.
  When the card comes back, only what is new is copied.
- **Backup drive**: an exact copy of the card on a second drive after an
  import, by itself or when you say so.
- **Checked copies**: every file is read back and compared by SHA-256 before
  it gets its name. A run cut short (card or drive pulled, app quit) picks up
  where it stopped, with nothing lost or doubled.
- **Safe to format**: said only when every photo and clip of the card has a
  checked copy on two drives.
- **Older photos**: photos on the card that are older than the last import and
  were never imported are found and asked about. A photo already imported is
  recognised by its content, even after it was renamed.
- **Project folders** made on request, and settings for the drives, the
  folder structure and the file names. A setup is a profile file: no drive
  name or path in the code.
- **Seven languages**: English, French, Spanish, German, Japanese, Simplified
  Chinese and Brazilian Portuguese.
- macOS 14 or newer.
