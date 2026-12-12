# lab - record a terminal session as clean, readable text.
# Install: copy to ~/.bashrc.d/lab.sh   Requires: script, tmux
#
#   lab in FILE   start recording (appends to FILE)
#   lab out       stop recording and write the text
#   lab recover   convert recordings cut off by a reboot or closed window

_lab_state="${XDG_STATE_HOME:-$HOME/.local/state}/lab"

# Replay the raw bytes into an invisible tmux terminal, then save what
# that terminal would have displayed.
_lab_render() {
    local raw=$1 out=$2 cols=$3 rows=$4
    local sock="lab-render-$$" tmp mark="__LAB_END_${RANDOM}${RANDOM}__" i
    tmp=$(mktemp -d) || return 1

    # Drop script's header/footer, and the codes "clear" and "reset" use to
    # erase scrollback, so earlier work is kept.
    LC_ALL=C sed -e '1{/^Script started on /d}' -e '/^Script done on /d' \
        -e 's/\x1b\[3J//g' -e 's/\x1bc//g' "$raw" > "$tmp/in"
    # Leave any full-screen program still open, then print an end marker.
    printf '\033[?1049l\r\n%s\r\n' "$mark" >> "$tmp/in"
    echo 'set -g history-limit 1000000' > "$tmp/conf"

    env -u TMUX tmux -L "$sock" -f "$tmp/conf" new-session -d \
        -x "$cols" -y "$rows" "stty -echo; cat '$tmp/in'; sleep 600" || {
        command rm -rf "$tmp"; return 1; }

    for ((i = 0; i < 300; i++)); do
        tmux -L "$sock" capture-pane -p -J -S - > "$tmp/out" 2>/dev/null
        grep -q "$mark" "$tmp/out" && break
        sleep 0.1
    done
    tmux -L "$sock" kill-server 2>/dev/null
    grep -q "$mark" "$tmp/out" || { command rm -rf "$tmp"; return 1; }

    # Trim trailing spaces and blank lines, and turn the final
    # "prompt$ lab out" into a bare prompt.
    awk -v mark="$mark" '
        index($0, mark) { exit }
        { sub(/[ \t]+$/, ""); line[++n] = $0 }
        END {
            for (i = n; i > 0; i--)
                if (line[i] ~ /[$#] lab out$/) {
                    sub(/ lab out$/, "", line[i]); n = i; break
                }
            while (n > 0 && line[n] == "") n--
            for (i = 1; i <= n; i++) print line[i]
        }' "$tmp/out" > "$tmp/clean"

    { [[ -s $out ]] && echo
      printf '===== Lab session: %s =====\n' "$(date -r "$raw" '+%F %H:%M')"
      cat "$tmp/clean"
    } >> "$out"
    local status=$?
    command rm -rf "$tmp"
    return $status
}

_lab_finish() {
    local raw=$1 out cols rows
    { read -r out; read -r cols; read -r rows; } < "$raw.meta" || return 1
    if _lab_render "$raw" "$out" "$cols" "$rows"; then
        command rm -f "$raw" "$raw.meta"
        echo "lab: saved to $out"
    else
        echo "lab: conversion failed; raw recording kept at $raw" >&2
        return 1
    fi
}

lab() {
    case $1 in
        in)
            [[ -n $2 ]] || { echo "usage: lab in FILE" >&2; return 2; }
            [[ -z $LAB_ACTIVE ]] || { echo "lab: already recording" >&2; return 1; }
            local cmd out raw
            for cmd in script tmux; do
                command -v "$cmd" >/dev/null ||
                    { echo "lab: please install $cmd" >&2; return 1; }
            done
            out=$(realpath -m -- "$2")
            mkdir -p -- "$(dirname -- "$out")" "$_lab_state" || return 1
            touch -- "$out" || return 1
            raw=$(mktemp "$_lab_state/XXXXXX.raw") || return 1
            printf '%s\n' "$out" "$(tput cols)" "$(tput lines)" > "$raw.meta"

            echo "lab: recording to $out (stop with: lab out)"
            history -a
            LAB_ACTIVE=$raw script -q -f "$raw"
            history -n
            _lab_finish "$raw"
            ;;
        out)
            [[ -n $LAB_ACTIVE ]] || { echo "lab: not recording" >&2; return 1; }
            if [[ $(ps -o comm= -p "$PPID") != script ]]; then
                echo "lab: you are in a nested shell; type 'exit' first" >&2
                return 1
            fi
            exit 0
            ;;
        recover)
            [[ -z $LAB_ACTIVE ]] || { echo "lab: run 'lab out' first" >&2; return 1; }
            local f found=
            for f in "$_lab_state"/*.raw; do
                [[ -e $f ]] || continue
                found=1
                pgrep -f -- "script -q -f $f" >/dev/null && { echo "lab: skipping a recording still in progress"; continue; }
                _lab_finish "$f"
            done
            [[ -n $found ]] || echo "lab: nothing to recover"
            ;;
        *)
            echo "usage: lab in FILE | lab out | lab recover" >&2
            return 2
            ;;
    esac
}
