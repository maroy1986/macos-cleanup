# mac-cleanup

A small Bash script that frees disk space on macOS by deleting caches and build artifacts that can be regenerated. It scans first, shows what it found with sizes, and lets you pick exactly what to remove before anything is deleted.

## What it cleans

| Category | Location | Notes |
| --- | --- | --- |
| Old JetBrains versions | `~/Library/Caches/JetBrains/*`, `~/Library/Logs/JetBrains/*` | Keeps the newest version of each product and removes the older ones |
| App caches | `~/Library/Caches/Yarn` | |
| | `~/Library/Caches/ms-playwright` | Playwright browsers, re-downloaded on demand |
| | `~/Library/Caches/Microsoft Edge` | |
| | `~/Library/Caches/Google` | |
| | `~/Library/Caches/com.spotify.client` | |
| | `~/Library/Caches/XamarinBuildDownload` | |
| | `~/.npm/_cacache` | npm cache |
| Xcode | `~/Library/Developer/Xcode/DerivedData` | Build intermediates; Xcode rebuilds them |
| Packages | `~/.nuget/packages` | NuGet restores them on the next build (requires a re-download) |
| Homebrew | Old downloads and outdated versions | Uses `brew cleanup -s`; the list comes from `brew cleanup -n -s` |

Only items that exist on your machine are listed.

### What it never touches

Trash, Downloads, simulator devices, app settings and preferences, and Claude `vm_bundles`.

## Requirements

- macOS
- Bash (the system `/bin/bash` works)
- [Homebrew](https://brew.sh) is optional; the Homebrew item only appears if `brew` is installed

## Installation

```sh
git clone <repo-url> macos-cleanup
cd macos-cleanup
chmod +x mac-cleanup.sh
```

Optionally put it on your `PATH` so you can run it as `mac-cleanup`:

```sh
ln -s "$PWD/mac-cleanup.sh" /usr/local/bin/mac-cleanup
```

## Usage

```sh
./mac-cleanup.sh          # interactive checklist
./mac-cleanup.sh --yes    # select everything and skip all prompts
```

### Interactive mode

1. The script prints your current free space and scans for cleanable items.
2. A checklist shows each item with its category, size and path. Nothing is selected by default.
3. After you confirm the selection, it prints a summary with the total size and asks `Delete these items? [y/N]`.
4. It deletes the selected items and prints the new free space.

Checklist keys:

| Key | Action |
| --- | --- |
| `↑` / `↓` or `k` / `j` | Move |
| `Space` | Toggle the current item |
| `a` | Select or deselect all |
| `Enter` | Confirm the selection |
| `q` | Cancel without deleting anything |

If standard input is not a terminal (for example, when input is piped), the script shows a numbered list instead and asks you to type item numbers such as `1 3`, `a` for all, or press Enter to cancel.

### Automated mode

`--yes` selects every item and skips both the checklist and the final confirmation. Use it in scheduled jobs or scripts, and only once you're comfortable with everything it removes.

## Safety

- Nothing is deleted until you confirm, unless you pass `--yes`.
- Everything on the list is a cache or build output that the owning tool recreates, though some (NuGet packages, Playwright browsers) take a download to restore.
- Deletion uses `rm -rf`. Removed files do not go to the Trash and cannot be recovered.
- The Homebrew total is not included in the size summary, since `brew` reports files rather than sizes.

## Customising

To add a location, add a line next to the existing ones in `mac-cleanup.sh`:

```sh
add "App cache" "$LIB/Caches/com.example.app"
```

The first argument is the category label shown in the checklist; the second is the path. Paths that don't exist are skipped automatically.
