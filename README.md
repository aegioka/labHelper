# lab

Record a terminal session as a clean, readable text file.

`lab` is a small Bash function for documenting hands-on Linux practice, such as RHCSA lab exercises. It records your commands and their output without filling the log with ANSI color codes, backspaces or cursor movements. Your terminal keeps its colors, tab completion, aliases and history while recording.

## Example

```console
$ lab in ~/labs/redirection.txt
lab: recording to /home/user/labs/redirection.txt (stop with: lab out)
$ echo hello > output
$ cat output
hello
$ ls nonexistent
ls: cannot access 'nonexistent': No such file or directory
$ lab out
lab: saved to /home/user/labs/redirection.txt
```

The saved file:

```text
===== Lab session: 2026-12-12 11:20 =====
[user@server1 ~]$ echo hello > output
[user@server1 ~]$ cat output
hello
[user@server1 ~]$ ls nonexistent
ls: cannot access 'nonexistent': No such file or directory
[user@server1 ~]$
```

## How it works

1. `script` records the raw terminal session.
2. On `lab out`, a hidden `tmux` session replays the recording, applying backspaces, redraws and escape codes as a terminal would.
3. The resulting text is appended to your file, and the raw recording is deleted.

You do not need to run your shell inside `tmux`.

## Requirements

- Bash
- `script` (from util-linux)
- `tmux`

Developed for RHEL 10. Tested on Ubuntu 24.04 with tmux 3.4 and util-linux 2.39.

## Installation

Install the dependencies.

RHEL and Fedora:

```bash
sudo dnf install tmux /usr/bin/script
```

Ubuntu:

```bash
sudo apt install tmux bsdutils
```

Clone this repository and copy the script into place, replacing `<your-username>` and `<repo-name>`:

```bash
git clone https://github.com/<your-username>/<repo-name>.git
cd <repo-name>
mkdir -p ~/.bashrc.d
cp lab.sh ~/.bashrc.d/
```

RHEL and Fedora load files in `~/.bashrc.d/` by default. On distributions that do not, such as Ubuntu, add this line to your `~/.bashrc`:

```bash
echo 'source ~/.bashrc.d/lab.sh' >> ~/.bashrc
```

Reload your shell and check the installation:

```bash
source ~/.bashrc
type lab    # lab is a function
```

## Usage

| Command | Action |
|---|---|
| `lab in FILE` | Start recording to `FILE`. Missing folders and files are created. |
| `lab out` | Stop recording and save the text. |
| `lab recover` | Save recordings interrupted by a reboot or a closed window. |

Recording to an existing file appends a new dated section.

## Limitations

- **Child shell:** recording starts a new Bash shell. Unexported variables, functions defined by hand and background jobs do not carry over.
- **Full-screen programs:** the contents of `vim`, `less`, `top` and similar are not saved. Run `cat` on an edited file to include it in the log.
- **Tab completion:** lists of matches shown on screen remain in the log.
- **Resizing:** resizing the window during a recording may affect line layout.
- **Nested shells:** after `sudo -i`, `su -` or `ssh`, type `exit` before running `lab out`.
- **Reboots:** run `lab out` before rebooting. If you forget, run `lab recover` afterwards.

## Before you share a log

Review every log before committing it. Anything shown on screen is recorded, including passwords typed as command arguments, private keys you print, IP addresses, hostnames and subscription details.

Unconverted recordings are stored in `~/.local/state/lab/` (or `$XDG_STATE_HOME/lab/`) and may contain the same information.

## Uninstall

```bash
rm ~/.bashrc.d/lab.sh
unset -f lab _lab_render _lab_finish
```

If you added a `source` line to `~/.bashrc`, remove it too.
