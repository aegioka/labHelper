# lab

Record terminal sessions as clean, readable text files.

`lab` is a Bash command for documenting hands-on Linux practice, such as RHCSA lab exercises. It records your commands and their output without filling the log with ANSI color codes, backspaces or cursor movements. Your terminal keeps its colors, tab completion, aliases and history.

## Features

- Plain-text logs of commands, output and errors
- Links several terminal windows into one log, in time order
- Logs `vim` `:` commands and searches, and `less` searches
- Shows what changed in files edited with `vim` or `nano`
- Recovers recordings cut off by a reboot or closed window

## Quick start

```bash
lab in ~/labs/redirection.txt
echo hello > output
cat output
ls nonexistent
lab out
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

## Requirements

- Bash 5.1 or later
- `script` (from util-linux)
- `tmux`
- `pgrep` and `ps` (from procps)
- `diff` (from diffutils)

Developed for RHEL 10. Tested on Ubuntu 24.04 with tmux 3.4 and util-linux 2.39.

## Installation

Install the dependencies.

RHEL and Fedora:

```bash
sudo dnf install git tmux diffutils /usr/bin/script /usr/bin/pgrep
```

Ubuntu:

```bash
sudo apt install git tmux diffutils bsdutils procps
```

Clone this repository and copy the script into place:

```bash
git clone https://github.com/aegioka/labHelper.git
cd labHelper
mkdir -p ~/.bashrc.d
cp lab.sh ~/.bashrc.d/
```

RHEL and Fedora load files in `~/.bashrc.d/` by default. On distributions that do not, such as Ubuntu, add this line to your `~/.bashrc`:

```bash
echo 'source ~/.bashrc.d/lab.sh' >> ~/.bashrc
```

Open a new terminal and check the installation:

```bash
type lab    # lab is a function
```

### Upgrading

Finish or recover any recordings first. Then, from your copy of the repository:

```bash
git pull
cp lab.sh ~/.bashrc.d/
```

Open new terminals afterwards.

## Usage

| Command | Action |
|---|---|
| `lab in FILE` | Start recording to `FILE`. Missing folders and files are created. |
| `lab bond` | Link this window to a running recording. |
| `lab bond FILE` | Choose which recording to join when several are running. |
| `lab out` | Stop recording in all linked windows and save the log. |
| `lab out -f` | Stop even if another linked window is busy. |
| `exit` | Stop recording in this window only. |
| `lab recover` | Save recordings interrupted by a reboot or closed window. |

Recording to an existing file appends a new dated section. The file is written when the last linked window stops.

### Linking windows

Start in one window:

```bash
lab in ~/labs/services.txt
```

In each additional window:

```bash
lab bond
```

Commands are sorted by the time they started, and each keeps its own output:

```text
[tm1] [user@server1 ~]$ echo first
first
[tm2] [user@server1 ~]$ echo second
second
[tm1] [user@server1 ~]$ sleep 6; echo slow_done
slow_done
[tm3] [user@server1 ~]$ ls nonexistent
ls: cannot access 'nonexistent': No such file or directory
```

`lab out` refuses to stop while another window has a running program or background job.

### Editors and pagers

While recording, extra `[lab]` lines appear after you close `vim`, `nano` or `less`:

```text
[user@server1 ~]$ vim app.log
[lab] vim  :%s/alpha/beta/
[lab] vim  :wq
[lab] changes to app.log:
--- before
+++ after
@@ -1,2 +1,2 @@
-alpha
+beta
 ERROR x
[user@server1 ~]$ less app.log
[lab] less search: ERROR
```

## How it works

1. `script` records the raw terminal session.
2. On `lab out`, a hidden `tmux` session replays the recording, applying backspaces, redraws and escape codes as a terminal would.
3. For linked windows, invisible time markers are used to merge the commands.
4. The text is appended to your file, and the raw recordings are deleted.

You do not need to run your shell inside `tmux`.

## Limitations

- **Child shell:** recording starts a new Bash shell. Unexported variables, functions defined by hand and background jobs do not carry over.
- **Editors:** Normal-mode keys such as `dd` or `ggdG` are not listed, though the file changes are shown.
- **Indirect launches:** `sudo vim`, `man`, pagers opened by `git` or `systemctl`, and Vim `:terminal` splits are not covered.
- **`less` history:** searches made while recording are not saved to your `less` history, and earlier searches are not available.
- **Suspending:** after Ctrl+Z in `vim`, `nano` or `less` during a recording, `jobs` shows internal code instead of the command name. `fg` still works.
- **Tab completion:** lists of matches shown on screen remain in the log.
- **Resizing:** resizing a window during a recording may affect line layout.
- **Other users and hosts:** link windows from the same user. After `su -`, `sudo -i` or `ssh`, type `exit` before running `lab out`.
- **Reboots:** run `lab out` before rebooting. If you forget, run `lab recover` afterwards.

## Before you share a log

Review every log before committing it. Anything shown on screen is recorded, including file contents in diffs, passwords typed as command arguments, private keys, IP addresses, hostnames and subscription details.

Unconverted recordings are stored in `~/.local/state/lab/` (or `$XDG_STATE_HOME/lab/`) and may contain the same information.

## Uninstall

```bash
rm ~/.bashrc.d/lab.sh
```

If you added a `source` line to `~/.bashrc`, remove it too. Then open a new terminal.
