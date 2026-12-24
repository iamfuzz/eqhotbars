# EQ Hotbars

Copy your EverQuest character setup (hotbars, macros, windows, chat, loot filters) between characters and PCs.

Download the zip from Releases, unzip it, and double-click `EQHotbars.cmd`.

## Setting up Google Drive (each PC)
1. Install Google Drive for desktop and sign in.
2. Copy this folder to `My Drive\EQHotbars\app` (first PC only; Drive syncs it to the others).
3. Run `EQHotbars.cmd` from there. Setups are kept in `My Drive\EQHotbars`.

Use **My Drive** (usually `G:\My Drive`). Backing up a PC's Documents folder to Drive does not copy those files to your other PCs.

## Use
EverQuest keeps settings in memory and writes them to its files later, so the app warns you before
saving, applying or undoing while it is running.

- **Save setup:** pick your character. Camp first so EverQuest has written its files.
- **Apply:** pick the setup and a character of the same class, **Preview**, then **Apply** while that character is camped out.
- **Undo last apply:** puts the files back. Backups are in `%LOCALAPPDATA%\EQHotbars\backups`.
- **Inventory:** `/outputfile inventory` on a character lets the app skip items it lacks and swap in its mount.
  Without that list, every item button is copied.
