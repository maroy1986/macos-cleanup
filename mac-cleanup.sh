#!/usr/bin/env bash
# mac-cleanup.sh: reclaim disk space from regenerable caches.
#
# Scans for cleanable items, lets you tick the ones you want in an
# interactive checklist, then asks for a final confirmation before deleting.
#
#   mac-cleanup          # interactive checklist
#   mac-cleanup --yes    # select everything and skip prompts (automation)
#
# Checklist keys: up/down (or k/j) move, space toggles, a toggles all,
# enter confirms, q cancels.
#
# Never touches: Trash, Downloads, simulator devices, app settings, Claude vm_bundles.

set -u
AUTO=0
[[ "${1:-}" == "--yes" ]] && AUTO=1

LIB="$HOME/Library"
PATHS=()
KBS=()
CATS=()

size_kb() { du -sk "$1" 2>/dev/null | awk '{print $1}'; }
human() { awk -v k="$1" 'BEGIN{ if (k>=1048576) printf "%.1f GB", k/1048576; else printf "%.0f MB", k/1024 }'; }

add() {
  local cat="$1" path="$2"
  [[ -e "$path" ]] || return 0
  local kb; kb=$(size_kb "$path"); kb=${kb:-0}
  CATS+=("$cat"); PATHS+=("$path"); KBS+=("$kb")
}

# True if any of the given commands is on the PATH
has_cmd() {
  local c
  for c in "$@"; do command -v "$c" >/dev/null 2>&1 && return 0; done
  return 1
}

# True if any app whose name starts with one of the arguments is installed
has_app() {
  local a
  for a in "$@"; do
    compgen -G "/Applications/$a*.app" >/dev/null && return 0
    compgen -G "$HOME/Applications/$a*.app" >/dev/null && return 0
  done
  return 1
}

# need <name> <check...>: run the check, and report the cleanup as skipped if it fails
need() {
  local name="$1"; shift
  "$@" && return 0
  echo "  $name cleanup - Skipped, not installed"
  return 1
}

echo "Free space now: $(df -h / | awk 'NR==2{print $4}')"
echo "Scanning..."

# Every item below is listed only if the tool or app that owns it is installed.

# Old JetBrains versions: keep the newest of each product
JETBRAINS_APPS=("JetBrains" "IntelliJ IDEA" "PyCharm" "WebStorm" "PhpStorm" "Rider"
  "CLion" "GoLand" "RubyMine" "RustRover" "DataGrip" "DataSpell" "Aqua" "Writerside")
JETBRAINS=0
need "JetBrains" has_app "${JETBRAINS_APPS[@]}" && JETBRAINS=1
for base in "$LIB/Caches/JetBrains" "$LIB/Logs/JetBrains"; do
  [[ $JETBRAINS -eq 1 && -d "$base" ]] || continue
  for product in $(ls "$base" | sed -E 's/[0-9]{4}\.[0-9]+.*$//' | sort -u); do
    versions=$(ls "$base" | grep -E "^${product}[0-9]{4}\.[0-9]+" | sort -V)
    newest=$(echo "$versions" | tail -1)
    for v in $versions; do
      [[ "$v" == "$newest" ]] || add "Old JetBrains" "$base/$v"
    done
  done
done

need "Yarn" has_cmd yarn && add "App cache" "$LIB/Caches/Yarn"
# Playwright is usually installed per project, so look for its runtimes too
need "Playwright" has_cmd playwright node dotnet && add "App cache" "$LIB/Caches/ms-playwright"
need "Microsoft Edge" has_app "Microsoft Edge" && add "App cache" "$LIB/Caches/Microsoft Edge"
need "Google" has_app "Google" "Android Studio" && add "App cache" "$LIB/Caches/Google"
need "Spotify" has_app "Spotify" && add "App cache" "$LIB/Caches/com.spotify.client"
need "Xamarin" has_cmd dotnet msbuild && add "App cache" "$LIB/Caches/XamarinBuildDownload"
need "npm" has_cmd npm && add "App cache" "$HOME/.npm/_cacache"
# Check for the app: macOS ships an xcodebuild stub even without Xcode
need "Xcode" has_app "Xcode" && add "Xcode" "$LIB/Developer/Xcode/DerivedData"
need "NuGet" has_cmd dotnet nuget && add "Packages (re-download later)" "$HOME/.nuget/packages"

# Rust: downloaded crates and git dependencies (not toolchains or ~/.cargo/bin)
CARGO="${CARGO_HOME:-$HOME/.cargo}"
if need "Rust" has_cmd cargo "$CARGO/bin/cargo"; then
  add "Rust" "$CARGO/registry/cache"
  add "Rust" "$CARGO/registry/src"
  add "Rust" "$CARGO/git/checkouts"
  add "Rust" "$CARGO/git/db"
fi

# Ruby: index caches and downloaded .gem archives (not installed gems or rubies)
if need "Ruby" has_cmd ruby; then
  add "Ruby" "$HOME/.bundle/cache"
  add "Ruby" "$HOME/.gem/specs"
  add "Ruby" "$HOME/.cache/gem/specs"
  HOME_REAL=$(cd "$HOME" && pwd -P)
  for dir in \
    "$HOME"/.gem/ruby/*/cache \
    "$HOME"/.rbenv/versions/*/lib/ruby/gems/*/cache \
    "$HOME"/.rvm/gems/*/cache \
    "$HOME"/.asdf/installs/ruby/*/lib/ruby/gems/*/cache \
    "$HOME"/.local/share/mise/installs/ruby/*/lib/ruby/gems/*/cache; do
    [[ -d "$dir" ]] || continue
    # Skip symlinked paths (version aliases), which would list a cache twice
    [[ "$(cd "$dir" && pwd -P)" == "$HOME_REAL${dir#"$HOME"}" ]] && add "Ruby" "$dir"
  done
fi

# Aerial wallpaper and screen saver videos: per user on macOS 26 (Tahoe),
# system-wide on earlier versions (root-owned, so deleting them needs sudo)
AERIAL_CAT="Aerial wallpapers"
AERIALS=0
for dir in \
  "$LIB/Application Support/com.apple.wallpaper/aerials/videos" \
  "/Library/Application Support/com.apple.idleassetsd/Customer/4KSDR240FPS"; do
  compgen -G "$dir/*.mov" >/dev/null || continue
  add "$AERIAL_CAT" "$dir"
  AERIALS=1
done
[[ $AERIALS -eq 1 ]] || echo "  $AERIAL_CAT cleanup - Skipped, none downloaded"

# Delete the videos in a folder but keep the folder itself, which macOS owns
delete_aerials() {
  local dir="$1" run=()
  if [[ ! -w "$dir" ]]; then
    run=(sudo)
    # With --yes there may be nobody to type a password, so never prompt
    [[ $AUTO -eq 1 ]] && run=(sudo -n)
    echo "Administrator rights are needed to delete the videos in $dir"
  fi
  # The odd expansion keeps an empty array safe under "set -u" in macOS's Bash 3.2
  ${run[@]+"${run[@]}"} find "$dir" -type f -name '*.mov' -delete ||
    echo "Could not delete all aerial wallpapers in $dir"
}

# Homebrew: ask brew itself what it would remove (dry run)
BREW_LINES=()
if need "Homebrew" has_cmd brew; then
  while IFS= read -r line; do
    [[ -n "$line" ]] && BREW_LINES+=("$line")
  done < <(brew cleanup -n -s 2>/dev/null | sed -n 's/^Would remove: //p')
fi

N=${#PATHS[@]}
BREW_IDX=0                       # 1-based index of the Homebrew item, 0 if none
[[ ${#BREW_LINES[@]} -gt 0 ]] && BREW_IDX=$((N + 1))
TOTAL_ITEMS=$((N + (BREW_IDX > 0 ? 1 : 0)))

if [[ $TOTAL_ITEMS -eq 0 ]]; then
  echo "Nothing to clean."; exit 0
fi

# One display label per selectable item (index 0..TOTAL_ITEMS-1)
LABELS=()
for ((i=0; i<N; i++)); do
  LABELS+=("$(printf '%-27s %9s  %s' "${CATS[$i]}" "$(human "${KBS[$i]}")" "${PATHS[$i]/#$HOME/~}")")
done
if [[ $BREW_IDX -gt 0 ]]; then
  LABELS+=("$(printf '%-27s %9s  %s' "Homebrew" "${#BREW_LINES[@]} item(s)" "old downloads (brew cleanup -s)")")
fi

CHECK=()
for ((i=0; i<TOTAL_ITEMS; i++)); do CHECK+=(0); done

# Interactive checklist. Returns 0 on confirm, 1 on cancel.
checklist() {
  local cur=0 key rest cols i mark ptr line
  cols=$(tput cols 2>/dev/null || echo 100)
  printf '\033[?25l'                      # hide cursor
  trap 'printf "\033[?25h"' RETURN

  draw() {
    for ((i=0; i<TOTAL_ITEMS; i++)); do
      mark=" "; [[ ${CHECK[$i]} -eq 1 ]] && mark="x"
      ptr=" ";  [[ $i -eq $cur ]] && ptr=">"
      line="$ptr [$mark] ${LABELS[$i]}"
      printf '\033[2K%s\n' "${line:0:$((cols-1))}"
    done
    printf '\033[2K\n'
    printf '\033[2K%s\n' "up/down move | space toggle | a all | enter confirm | q cancel"
  }

  echo
  draw
  while true; do
    IFS= read -rsn1 key
    if [[ "$key" == $'\033' ]]; then
      read -rsn2 -t 1 rest
      key="$key$rest"
    fi
    case "$key" in
      $'\033[A'|k) ((cur > 0)) && ((cur--)) ;;
      $'\033[B'|j) ((cur < TOTAL_ITEMS-1)) && ((cur++)) ;;
      ' ') CHECK[$cur]=$((1 - CHECK[cur])) ;;
      a|A)
        local all=1
        for ((i=0; i<TOTAL_ITEMS; i++)); do [[ ${CHECK[$i]} -eq 0 ]] && all=0; done
        for ((i=0; i<TOTAL_ITEMS; i++)); do CHECK[$i]=$((1 - all)); done ;;
      '') return 0 ;;
      q|Q) return 1 ;;
    esac
    printf '\033[%dA' "$((TOTAL_ITEMS + 2))"   # move back to top of the list
    draw
  done
}

SELECTED=()   # 1-based indices
if [[ $AUTO -eq 1 ]]; then
  for ((i=1; i<=TOTAL_ITEMS; i++)); do SELECTED+=("$i"); done
elif [[ -t 0 ]]; then
  checklist || { echo; echo "Cancelled. Nothing was deleted."; exit 0; }
  for ((i=0; i<TOTAL_ITEMS; i++)); do [[ ${CHECK[$i]} -eq 1 ]] && SELECTED+=("$((i+1))"); done
else
  # No terminal (piped input): fall back to typing numbers
  echo
  for ((i=0; i<TOTAL_ITEMS; i++)); do printf "  %2d  %s\n" "$((i+1))" "${LABELS[$i]}"; done
  echo
  read -r -p "Which items to clean? (numbers like '1 3', 'a' for all, Enter to cancel): " reply
  reply=$(echo "$reply" | tr ',' ' ')
  [[ -z "${reply// /}" ]] && { echo "Cancelled. Nothing was deleted."; exit 0; }
  if [[ "$reply" =~ ^[[:space:]]*[Aa][[:space:]]*$ ]]; then
    for ((i=1; i<=TOTAL_ITEMS; i++)); do SELECTED+=("$i"); done
  else
    for tok in $reply; do
      if [[ "$tok" =~ ^[0-9]+$ ]] && (( tok >= 1 && tok <= TOTAL_ITEMS )); then
        SELECTED+=("$tok")
      else
        echo "Invalid choice: '$tok'. Nothing was deleted."; exit 1
      fi
    done
  fi
fi

if [[ ${#SELECTED[@]} -eq 0 ]]; then
  echo; echo "Nothing selected. Nothing was deleted."; exit 0
fi

# Summary of the selection
SEL_KB=0
DO_BREW=0
echo
echo "You selected:"
for idx in $(printf '%s\n' "${SELECTED[@]}" | sort -nu); do
  if [[ $BREW_IDX -gt 0 && $idx -eq $BREW_IDX ]]; then
    DO_BREW=1
    echo "  Homebrew cleanup:"
    for line in "${BREW_LINES[@]}"; do echo "      ${line/#$HOME/~}"; done
  else
    k=$((idx-1))
    SEL_KB=$((SEL_KB + KBS[$k]))
    printf "  %9s  %s\n" "$(human "${KBS[$k]}")" "${PATHS[$k]/#$HOME/~}"
  fi
done
echo "  Total (excluding Homebrew): $(human $SEL_KB)"
echo

if [[ $AUTO -eq 0 ]]; then
  read -r -p "Delete these items? [y/N] " answer
  [[ "$answer" =~ ^[Yy]$ ]] || { echo "Cancelled. Nothing was deleted."; exit 0; }
fi

# Delete
for idx in $(printf '%s\n' "${SELECTED[@]}" | sort -nu); do
  [[ $BREW_IDX -gt 0 && $idx -eq $BREW_IDX ]] && continue
  k=$((idx-1))
  if [[ "${CATS[$k]}" == "$AERIAL_CAT" ]]; then
    delete_aerials "${PATHS[$k]}"
  else
    rm -rf "${PATHS[$k]}"
  fi
done
[[ $DO_BREW -eq 1 ]] && brew cleanup -s 2>&1 | tail -1

echo
echo "Done. Free space now: $(df -h / | awk 'NR==2{print $4}')"
