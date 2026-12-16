# lab - record terminal sessions as clean, readable text.
# Install: copy to ~/.bashrc.d/lab.sh   Requires: script, tmux, pgrep
#
#   lab in FILE    start recording (appends to FILE)
#   lab bond       add this window to a recording started elsewhere
#                  (lab bond FILE picks one if several are running)
#   lab out        stop recording in all linked windows and write the text
#   exit           unlink only this window
#   lab recover    write up recordings cut off by a reboot or closed window
#
# While recording, vim also logs ':' commands and searches, vim and nano log
# file changes, and less and man log searches.

_lab_state="${XDG_STATE_HOME:-$HOME/.local/state}/lab"

# Inside a recording, mark each prompt and command start with a code that
# terminals ignore. It is used to merge linked windows in time order.
if [[ -n $LAB_ACTIVE && -z $_lab_hooked ]]; then
    _lab_hooked=1
    # Real escape and bell characters are stored in the variables, so nothing
    # depends on how a given bash decodes backslash sequences in prompts.
    _lab_mark_p() { printf '\033]7777;P\007'; }
    PROMPT_COMMAND+=(_lab_mark_p)
    PS0+=$'\033]7777;C ${EPOCHREALTIME}\007'
fi

# Replay the raw bytes into an invisible tmux terminal and print what that
# terminal would have displayed. With marks=1, keep the time markers as text.
_lab_text() (
    raw=$1 cols=$2 rows=$3 marks=$4
    sock="lab-render-$BASHPID" mark="__LAB_END_${RANDOM}${RANDOM}__"
    tmp=$(mktemp -d) || exit 1
    trap 'tmux -L "$sock" kill-server 2>/dev/null; command rm -rf -- "$tmp"' EXIT

    # Drop script's header/footer, and the codes "clear" and "reset" use to
    # erase scrollback, so earlier work is kept.
    edits=(-e '1{/^Script started on /d}' -e '/^Script done on /d'
           -e 's/\x1b\[3J//g' -e 's/\x1bc//g')
    # The second pattern covers a marker whose escape character was lost and
    # which therefore printed as plain text.
    if [[ $marks == 1 ]]; then
        edits+=(
            -e 's/\x1b\]7777;P\x07/\r\n@@LABP@@\r\n/g'
            -e 's/\x1b\]7777;C \([0-9.,]*\)\x07/@@LABC \1@@\r\n/g'
            -e 's/e\]7777;C \([0-9][0-9.,]*\)\x07\{0,1\}/@@LABC \1@@\r\n/g')
    else
        edits+=(-e 's/e\]7777;C [0-9][0-9.,]*\x07\{0,1\}//g')
    fi
    LC_ALL=C sed "${edits[@]}" "$raw" > "$tmp/in"

    # Leave a full-screen program only if one is still open (doing it
    # otherwise moves the cursor back and loses later lines), then mark the end.
    last=$(LC_ALL=C grep -ao $'\x1b\\[?1049[hl]' "$tmp/in" | tail -n 1)
    [[ $last == *h ]] && printf '\033[?1049l' >> "$tmp/in"
    printf '\r\n%s\r\n' "$mark" >> "$tmp/in"
    echo 'set -g history-limit 1000000' > "$tmp/conf"

    env -u TMUX tmux -L "$sock" -f "$tmp/conf" new-session -d \
        -x "$cols" -y "$rows" "stty -echo; cat '$tmp/in'; sleep 600" || exit 1
    for ((i = 0; i < 300; i++)); do
        tmux -L "$sock" capture-pane -p -J -S - > "$tmp/out" 2>/dev/null
        grep -q "$mark" "$tmp/out" && break
        sleep 0.1
    done
    grep -q "$mark" "$tmp/out" || exit 1
    awk -v mark="$mark" 'index($0, mark) { exit } { sub(/[ \t]+$/, ""); print }' "$tmp/out"
)

# One window: the screen as it was, ending in a bare prompt.
_lab_single() {
    awk '{ line[++n] = $0 }
        END {
            for (i = n; i > 0; i--)
                if (line[i] ~ /[$#] lab out( -f)?$/) {
                    sub(/ lab out( -f)?$/, "", line[i]); n = i; break
                }
            while (n > 0 && line[n] == "") n--
            for (i = 1; i <= n; i++) print line[i]
        }'
}

# Linked windows: cut one window's text into commands, each written as
# "start-time <tab> window <tab> line number <tab> text".
_lab_blocks() {
    awk -v win="$1" '
        BEGIN { last = 0 }
        function flush(   i, first, t) {
            while (n > 0 && line[n] == "") n--
            for (first = 1; first <= n && line[first] == ""; first++) ;
            # Skip empty blocks and a lone prompt. A block with no start time
            # (markers lost) keeps the window'"'"'s previous time so it is not dropped.
            if (first <= n && line[first] !~ /[$#] lab out( -f)?$/ &&
                !(ts == "" && n == first && line[first] ~ /[$#]$/)) {
                t = (ts != "" ? ts : last)
                for (i = first; i <= n; i++)
                    printf "%s\t%d\t%d\t%s%s\n", t, win, ++seq,
                           (i == first ? "[tm" win "] " : ""), line[i]
            }
            n = 0; ts = ""
        }
        /^@@LABP@@$/ { flush(); next }
        /^@@LABC [0-9.,]+@@$/ {
            ts = $2; sub(/@@$/, "", ts)
            gsub(/,/, ".", ts)          # some locales write a decimal comma
            last = ts; next
        }
        { line[++n] = $0 }
        END { flush() }'
}

# Is this raw file still being recorded by a window that exists? A recorder
# left behind by a closed window has no terminal ("?"), so it is stopped.
_lab_live() {
    local pid live=1
    for pid in $(pgrep -f -- "script -q -f $1\$"); do
        if [[ $(ps -o tty= -p "$pid") == *\?* ]]; then kill "$pid"; else live=0; fi
    done
    return $live
}

# Write up a session once none of its windows are still recording.
_lab_close() {
    local dir=$1 raw out cols rows n status=0
    local -a raws
    [[ -d $dir ]] || return 0
    for raw in "$dir"/*.raw; do
        if _lab_live "$raw"; then
            echo "lab: this window is unlinked; others are still recording"
            return 0
        fi
    done
    mkdir "$dir/writing" 2>/dev/null || return 0
    read -r out < "$dir/out"
    raws=("$dir"/*.raw)

    if ((${#raws[@]} == 1)); then
        read -r cols rows < "${raws[0]%.raw}.size"
        _lab_text "${raws[0]}" "$cols" "$rows" 0 > "$dir/text" &&
            _lab_single < "$dir/text" > "$dir/clean" || status=1
    else
        : > "$dir/all"
        for raw in "${raws[@]}"; do
            n=${raw##*/} n=${n%.raw}
            read -r cols rows < "${raw%.raw}.size"
            _lab_text "$raw" "$cols" "$rows" 1 > "$dir/text" &&
                _lab_blocks "$n" < "$dir/text" >> "$dir/all" || status=1
        done
        if [[ -s $dir/all ]]; then
            sort -t $'\t' -k1,1n -k2,2n -k3,3n "$dir/all" | cut -f4- > "$dir/clean"
        else
            # No time markers were found (something altered the shell's
            # prompt variables). Fall back to one section per window.
            : > "$dir/clean"
            for raw in "${raws[@]}"; do
                n=${raw##*/} n=${n%.raw}
                read -r cols rows < "${raw%.raw}.size"
                echo "[tm$n] (no time markers; shown in window order)" >> "$dir/clean"
                _lab_text "$raw" "$cols" "$rows" 0 | _lab_single >> "$dir/clean"
            done
        fi
    fi

    [[ -s $dir/clean ]] || status=1   # never save an empty log
    if ((status == 0)); then
        { [[ -s $out ]] && echo
          printf '===== Lab session: %s =====\n' "$(date -r "$dir/out" '+%F %H:%M')"
          cat "$dir/clean"
        } >> "$out" || status=1
    fi
    if ((status == 0)); then
        command rm -rf -- "$dir"
        echo "lab: saved to $out"
    else
        rmdir "$dir/writing"
        echo "lab: conversion failed; raw recordings kept in $dir" >&2
    fi
    return $status
}

# Record this window as number $2 of session $1.
_lab_record() {
    local dir=$1 n=$2
    echo "$(tput cols) $(tput lines)" > "$dir/$n.size"
    history -a
    LAB_ACTIVE="$dir/$n.raw" script -q -f "$dir/$n.raw"
    history -n
    _lab_close "$dir"
}

_lab_check() {
    local cmd
    [[ -z $LAB_ACTIVE ]] || { echo "lab: already recording" >&2; return 1; }
    for cmd in script tmux pgrep; do
        command -v "$cmd" >/dev/null || { echo "lab: please install $cmd" >&2; return 1; }
    done
}

lab() {
    local dir raw out n want shellpid found=
    local -a sessions busy others
    case $1 in
        in)
            [[ -n $2 ]] || { echo "usage: lab in FILE" >&2; return 2; }
            _lab_check || return
            out=$(realpath -m -- "$2")
            mkdir -p -- "$(dirname -- "$out")" "$_lab_state" || return 1
            touch -- "$out" || return 1
            dir=$(mktemp -d "$_lab_state/XXXXXX") || return 1
            echo "$out" > "$dir/out"
            : > "$dir/1.raw"
            echo "lab: recording to $out (stop with: lab out)"
            _lab_record "$dir" 1
            ;;
        bond)
            _lab_check || return
            [[ -z $2 ]] || want=$(realpath -m -- "$2")
            for dir in "$_lab_state"/*/; do
                dir=${dir%/}
                [[ -f $dir/out ]] || continue
                read -r out < "$dir/out"
                [[ -z $want || $out == "$want" ]] || continue
                for raw in "$dir"/*.raw; do
                    if _lab_live "$raw"; then sessions+=("$dir"); break; fi
                done
            done
            ((${#sessions[@]})) || { echo "lab: no running recording to join" >&2; return 1; }
            if ((${#sessions[@]} > 1)); then
                echo "lab: several recordings are running; use: lab bond FILE" >&2
                for dir in "${sessions[@]}"; do cat "$dir/out" >&2; done
                return 1
            fi
            dir=${sessions[0]}
            # Claim the next free window number.
            n=2
            until (set -C; : > "$dir/$n.raw") 2>/dev/null; do ((n++)); done
            read -r out < "$dir/out"
            echo "lab: linked to $out as [tm$n]"
            _lab_record "$dir" "$n"
            ;;
        out)
            [[ -n $LAB_ACTIVE ]] || { echo "lab: not recording" >&2; return 1; }
            if [[ $(ps -o comm= -p "$PPID") != script ]]; then
                echo "lab: you are in a nested shell; type 'exit' first" >&2
                return 1
            fi
            dir=${LAB_ACTIVE%/*}
            for raw in "$dir"/*.raw; do
                [[ $raw != "$LAB_ACTIVE" ]] && _lab_live "$raw" || continue
                for n in $(pgrep -f -- "script -q -f $raw\$"); do
                    shellpid=$(pgrep -P "$n") || continue
                    others+=("$shellpid")
                    n=${raw##*/}
                    pgrep -P "$shellpid" >/dev/null && busy+=("[tm${n%.raw}]")
                done
            done
            if ((${#busy[@]})) && [[ $2 != -f ]]; then
                echo "lab: still running something in: ${busy[*]}" >&2
                echo "lab: finish it there, or use 'lab out -f' to end it" >&2
                return 1
            fi
            ((${#others[@]})) && kill -HUP "${others[@]}"
            exit 0
            ;;
        recover)
            [[ -z $LAB_ACTIVE ]] || { echo "lab: run 'lab out' first" >&2; return 1; }
            for dir in "$_lab_state"/*/; do
                dir=${dir%/}
                [[ -f $dir/out ]] || continue
                found=1
                command rm -rf -- "$dir/writing"
                _lab_close "$dir"
            done
            [[ -n $found ]] || echo "lab: nothing to recover"
            ;;
        *)
            echo "usage: lab in FILE | lab bond [FILE] | lab out | lab recover" >&2
            return 2
            ;;
    esac
}

# Editor and pager logging. Defined only inside a recording shell, so normal
# terminals run the ordinary programs.
if [[ -n $LAB_ACTIVE ]]; then

_lab_edit() (
    editor=$1
    shift
    [[ -n $LAB_ACTIVE && -t 2 ]] || exec "$editor" "$@"
    tmp=$(mktemp -d) || exec "$editor" "$@"
    trap 'command rm -rf -- "$tmp"' EXIT

    # Keep a copy of each file as it was before editing.
    i=0
    for f in "$@"; do
        i=$((i + 1))
        [[ -f $f ]] && command cp -- "$f" "$tmp/$i" 2>/dev/null
    done

    extra=()
    if [[ $editor == vim ]]; then
        cat > "$tmp/hook.vim" <<'VIM'
if has('eval')
  augroup lab_log
    autocmd!
    autocmd CmdlineLeave [:/?] if !get(v:event, 'abort', 0) | call writefile([getcmdtype() . getcmdline()], $LAB_KEYS, 'a') | endif
  augroup END
endif
VIM
        extra=(-S "$tmp/hook.vim")
    fi
    LAB_KEYS="$tmp/keys" command "$editor" "${extra[@]}" "$@"
    status=$?

    [[ -s $tmp/keys ]] && sed -e '/^.\{0,1\}$/d' -e "s/^/[lab] $editor  /" "$tmp/keys" >&2
    i=0
    for f in "$@"; do
        i=$((i + 1))
        [[ -f $f ]] || continue
        old=$tmp/$i
        [[ -f $old ]] || old=/dev/null
        cmp -s -- "$old" "$f" && continue
        echo "[lab] changes to $f:" >&2
        diff -u --label before --label after -- "$old" "$f" >&2
    done
    exit "$status"
)

# Run a program that opens less (less itself, or man), then log the searches
# typed inside it. less saves them to a history file that is read afterwards.
_lab_pager() (
    prog=$1
    shift
    [[ -n $LAB_ACTIVE && -t 2 ]] || exec "$prog" "$@"
    tmp=$(mktemp) || exec "$prog" "$@"
    trap 'command rm -f -- "$tmp"' EXIT
    LESSHISTFILE=$tmp command "$prog" "$@"
    status=$?
    awk -v p="$prog" '/^\./ { s = ($0 == ".search"); next }
         s && /^"/ { print "[lab] " p " search: " substr($0, 2) }' "$tmp" >&2
    exit "$status"
)

function vim  { _lab_edit vim "$@"; }
function nano { _lab_edit nano "$@"; }
function less { _lab_pager less "$@"; }
function man  { _lab_pager man "$@"; }
fi
