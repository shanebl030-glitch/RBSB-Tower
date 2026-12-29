# RBSB-Tower: finding and describing save folders - Created By Shane BlackbuRn
# A library for backup-my-saves.sh, copy-saves-to-test-profile.sh and find-my-saves.sh (sourced,
# not run). It only reads. A tower can live in three kinds of place:
#   - the normal profile: ${XDG_DATA_HOME:-~/.local/share}/RBSB-Tower/saves (the game started
#     directly or from the menu entry),
#   - the installed beta package's own folder: ${XDG_DATA_HOME:-~/.local/share}/RBSB-Tower-Beta/saves
#     (PKG1: the rbsb-tower-beta package never shares the normal profile), and
#   - a build folder's test profile: <build folder>/test-profile/RBSB-Tower/saves (the game
#     started with ./play-test-profile.sh, e.g. from a desktop shortcut to that script).
# The scripts never guess between them: with more than one place holding saves, they ask for
# --from. James 8061732211.

# Prints the normal profile's saves folder.
rbsb_normal_saves() {
  local data="${XDG_DATA_HOME:-}"
  [[ -n "$data" ]] || data="$HOME/.local/share"
  printf '%s\n' "$data/RBSB-Tower/saves"
}

# Prints the installed beta package's saves folder (PKG1).
rbsb_beta_saves() {
  local data="${XDG_DATA_HOME:-}"
  [[ -n "$data" ]] || data="$HOME/.local/share"
  printf '%s\n' "$data/RBSB-Tower-Beta/saves"
}

# True when the folder holds at least one slot file.
rbsb_has_slots() {
  [[ -d "$1" ]] && [[ -n "$(find "$1" -maxdepth 1 -type f -name 'slot_*.rbsbsave' -print -quit 2>/dev/null)" ]]
}

# Prints every saves folder that holds a slot, one per line, newest first: the normal profile, the
# installed beta's folder, and test profiles found under $HOME (up to 6 levels, hidden folders skipped) and under any extra
# folder given. Never lists the folder given in RBSB_EXCLUDE.
rbsb_find_save_dirs() {
  local d found=()
  local normal; normal="$(rbsb_normal_saves)"
  rbsb_has_slots "$normal" && found+=("$normal")
  local beta; beta="$(rbsb_beta_saves)"
  rbsb_has_slots "$beta" && found+=("$beta")
  local roots=("$HOME" "$@")
  while IFS= read -r -d '' d; do
    rbsb_has_slots "$d" && found+=("$d")
  done < <(for r in "${roots[@]}"; do
             [[ -d "$r" ]] && find "$r" -maxdepth 6 \( -name '.*' -a ! -path "$r" -prune \) -o \
               -type d -path '*/test-profile/RBSB-Tower/saves' -print0 2>/dev/null
           done)
  local seen=() real out=()
  for d in "${found[@]}"; do
    real="$(cd "$d" && pwd -P)"
    [[ -n "${RBSB_EXCLUDE:-}" && "$real" == "$(cd "$RBSB_EXCLUDE" 2>/dev/null && pwd -P)" ]] && continue
    [[ " ${seen[*]} " == *" $real "* ]] && continue
    seen+=("$real")
    out+=("$(stat -c %Y "$(ls -t "$real"/slot_*.rbsbsave | head -1)") $real")
  done
  [[ ${#out[@]} -gt 0 ]] && printf '%s\n' "${out[@]}" | sort -rn | cut -d' ' -f2-
  return 0
}

# Turns what the person typed after --from into a saves folder: a build folder (with
# test-profile/), a test-profile folder, an RBSB-Tower data folder, or a saves folder.
rbsb_resolve_from() {
  local p="$1" c
  [[ -d "$p" ]] || { echo "error: $p is not a folder" >&2; return 1; }
  p="$(cd "$p" && pwd -P)"
  for c in "$p/test-profile/RBSB-Tower/saves" "$p/RBSB-Tower/saves" "$p/saves" "$p"; do
    if rbsb_has_slots "$c"; then printf '%s\n' "$c"; return 0; fi
  done
  echo "error: no RBSB-Tower saves (slot_N.rbsbsave) found in or under $p" >&2
  return 1
}

# A short name for where a saves folder is.
rbsb_label() {
  local d="$1"
  if [[ "$(cd "$d" && pwd -P)" == "$(cd "$(rbsb_normal_saves)" 2>/dev/null && pwd -P)" ]]; then
    echo "normal profile"
  elif [[ "$(cd "$d" && pwd -P)" == "$(cd "$(rbsb_beta_saves)" 2>/dev/null && pwd -P)" ]]; then
    echo "installed beta"
  elif [[ "$d" == */test-profile/RBSB-Tower/saves ]]; then
    echo "test profile of $(dirname "$(dirname "$(dirname "$d")")")"
  else
    echo "folder $d"
  fi
}

# Describes each slot in a saves folder (day, time, balance, rooms, people, format, when saved),
# read by this package's own game in a throwaway data folder (nothing is written anywhere
# else). Falls back to file dates if the game cannot run here.
rbsb_describe() {
  local d="$1" game="$2" f args=() tmp out
  for f in "$d"/slot_*.rbsbsave; do [[ -f "$f" ]] && args+=("--save-info=$f"); done
  [[ ${#args[@]} -gt 0 ]] || return 0
  tmp="$(mktemp -d)"
  out="$(XDG_DATA_HOME="$tmp" timeout 60 "$game" --headless -- "${args[@]}" 2>/dev/null | grep -E '^slot_[0-9]+\.rbsbsave: ' || true)"
  rm -rf "$tmp"
  if [[ -n "$out" ]]; then
    printf '%s\n' "$out" | sed 's/^/    /'
  else
    for f in "$d"/slot_*.rbsbsave; do
      [[ -f "$f" ]] && echo "    $(basename "$f"): last changed $(date -r "$f" '+%Y-%m-%d %H:%M')"
    done
  fi
  local extra; extra="$(find "$d" -maxdepth 1 -type f ! -name 'slot_*.rbsbsave' | wc -l)"
  [[ "$extra" -gt 0 ]] && echo "    (+ $extra backup or older-format copies: .bak, .v7-N, .pre-9-N, .pre-10-N, .pre-11-N, .pre-12-N, .pre-13-N)"
  return 0
}

# Picks the saves folder for a script: the --from argument if given; otherwise the only place
# with saves; otherwise stops and lists them. Prints the folder; messages go to stderr.
rbsb_choose() {
  local from="$1" game="$2" list n
  if [[ -n "$from" ]]; then rbsb_resolve_from "$from"; return; fi
  list="$(rbsb_find_save_dirs)"
  n=$(printf '%s' "$list" | grep -c . || true)
  if [[ "$n" == 0 ]]; then
    echo "No RBSB-Tower saves found (normal profile: $(rbsb_normal_saves); no test-profile under $HOME)." >&2
    echo "If your tower is somewhere else, give its build folder: --from <folder>" >&2
    return 1
  fi
  if [[ "$n" -gt 1 ]]; then
    echo "Saves were found in more than one place, so nothing was done. Newest first:" >&2
    while IFS= read -r d; do
      echo "  $(rbsb_label "$d")" >&2
      echo "    $d" >&2
      rbsb_describe "$d" "$game" >&2
    done <<< "$list"
    echo "Choose the one with your current tower and run again with --from <that folder>." >&2
    return 1
  fi
  printf '%s\n' "$list"
}

# Lists RBSB-Tower shortcuts and menu entries (read only) and what each starts:
#   <file>
#     starts: <program>
#     opens:  <which saves>
# Looks in the desktop folder and the application menu folders of this user.
rbsb_list_launchers() {
  local desk dirs=() f exec_line prog opens
  desk="$(command -v xdg-user-dir >/dev/null 2>&1 && xdg-user-dir DESKTOP 2>/dev/null || true)"
  [[ -n "$desk" && "$desk" != "$HOME" ]] || desk="$HOME/Desktop"
  dirs=("$desk" "${XDG_DATA_HOME:-$HOME/.local/share}/applications")
  for d in "${dirs[@]}"; do
    [[ -d "$d" ]] || continue
    for f in "$d"/*.desktop; do
      [[ -f "$f" ]] || continue
      exec_line="$(grep -m1 '^Exec=' "$f" 2>/dev/null || true)"
      [[ "$exec_line" == *RBSB-Tower* || "$exec_line" == *play-test-profile.sh* ]] || continue
      # Split Exec into words (double quotes and the \" \` \$ \\ escapes of the Desktop Entry
      # Specification), skip a leading env and its NAME=value words, and take the program.
      local words=() vars=() w="" q=0 i ch rest="${exec_line#Exec=}"
      for ((i = 0; i < ${#rest}; i++)); do
        ch="${rest:i:1}"
        if [[ $q == 1 ]]; then
          if [[ "$ch" == "\\" && $((i + 1)) -lt ${#rest} ]]; then i=$((i + 1)); w+="${rest:i:1}"
          elif [[ "$ch" == '"' ]]; then q=0
          else w+="$ch"; fi
        elif [[ "$ch" == '"' ]]; then q=1
        elif [[ "$ch" == " " ]]; then [[ -n "$w" ]] && words+=("$w"); w=""
        else w+="$ch"; fi
      done
      [[ -n "$w" ]] && words+=("$w")
      local k=0
      [[ "${words[0]:-}" == "env" || "${words[0]:-}" == */env ]] && k=1
      while [[ $k -lt ${#words[@]} && "${words[k]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do vars+=("${words[k]}"); k=$((k + 1)); done
      prog="${words[k]:-}"
      case "$prog" in
        */play-test-profile.sh) opens="test profile of $(dirname "$prog") ($(dirname "$prog")/test-profile/RBSB-Tower)" ;;
        */RBSB-Tower.x86_64) opens="normal profile ($(dirname "$(rbsb_normal_saves)"))" ;;
        *) opens="unknown: check what $prog does" ;;
      esac
      for w in "${vars[@]}"; do
        [[ "$w" == XDG_DATA_HOME=* ]] && opens="the folder its XDG_DATA_HOME points at: ${w#XDG_DATA_HOME=}"
      done
      echo "  $f"
      echo "    starts: $prog$([[ -e "$prog" ]] || echo "   (MISSING)")"
      echo "    opens:  $opens"
      [[ ${#vars[@]} -gt 0 ]] && echo "    with:   ${vars[*]}"
    done
  done
  return 0
}
