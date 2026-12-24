# EQ Hotbars

Copy your EverQuest character setup (hotbars, macros, windows, chat, loot filters) between characters and PCs.

Download the zip from Releases, unzip it, and double-click `EQHotbars.cmd`.

## Setting up Google Drive (each PC)
1. Install Google Drive for desktop and sign in.
2. Copy this folder to `My Drive\EQHotbars\app` (first PC only; Drive syncs it to the others).
3. Run `EQHotbars.cmd` from there. Setups are kept in `My Drive\EQHotbars`.

**My Drive** (usually `G:\My Drive`) is the simplest place to keep setups; see below for backed-up folders.

## Setups from other PCs
If a PC saves into a folder that Google Drive backs up (such as Documents) instead of My Drive, other PCs
find it under Drive's **Other computers** and list it with that computer's name. The setups folder must be
the backed-up folder itself or directly inside it. Saving always goes to this PC's own setups folder.

## Use
EverQuest keeps settings in memory and writes them to its files later, so the app warns you before
saving, applying or undoing while it is running.

- **Save setup:** pick your character. Camp first so EverQuest has written its files.
- **Apply:** pick the setup and a character of the same class, **Preview**, then **Apply** while that character is camped out.
- **Undo last apply:** puts the files back. Backups are in `%LOCALAPPDATA%\EQHotbars\backups`.
- **Inventory:** `/outputfile inventory` on a character lets the app skip items it lacks and swap in its mount.
  Without that list, every item button is copied.
