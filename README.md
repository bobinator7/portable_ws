# portable-ws

An encrypted USB SSD holds the one authoritative copy of a folder, the workspace. Every Linux machine you work on keeps its own copy of that folder, the mirror, and a background program keeps the two equal: plug the SSD in and the mirror is updated; save a file in the mirror and the SSD gets it seconds later. You can unplug at any moment and keep everything that reached the SSD.

`portable_ws_v2` is the program. `portable_ws_initial` is v1, kept for the upgrade test, which expects it at `../portable_ws`.

## If you used v1 with sudo

v1's `sudo portable_ws install` writes a setting that is too long for the kernel. After the next reboot **no USB disk works on that machine**. Installing v2 repairs it. If you cannot do that yet:

    sudo rm -f /etc/modprobe.d/99-portable-ws-bridges.conf

## One round trip

Two machines, A and B. `tests/test_core` runs this scenario.

On A, once, with the SSD plugged in (find its name with `lsblk`):

    sudo ./portable_ws_v2 init-ssd /dev/sdX   # ERASES the SSD, asks for a recovery passphrase, copies ~/workspace onto it
    sudo ./portable_ws_v2 install             # starts the background program

Copy A's key, `/etc/portable-ws.key`, to the same path on B. Plug the SSD into B and run the same `install` there.

From then on:

1. You edit files in `~/workspace` on A. Seconds later they are on the SSD.
2. `sudo portable-ws eject` prints `Synced and locked. Safe to unplug.`
3. You plug the SSD into B. B's mirror becomes equal to the SSD.
4. You edited A's mirror while the SSD was at B. On the next plug-in at A the SSD's version still wins, and A's replaced files are moved to `~/.workspace.conflict/`.

## How it works

Each step fixes a problem the step before leaves open.

### 1. Programs never open files on the SSD

Linux keeps saved bytes in RAM for seconds (up to 30 by kernel default) before it writes them to a disk. If the cable is pulled in that window, the file on the SSD is incomplete, and every program with a file open there gets read and write errors.

So your editor, compiler and shell work only on the mirror, on the machine's internal disk. The SSD only receives and supplies copies.

### 2. The SSD is mounted only while a copy runs

The program that copies to the SSD writes to it too. If the SSD stayed mounted (open for reading and writing), pulling the cable could still lose bytes waiting in RAM.

So for each batch of changes the program mounts the SSD, copies with `rsync`, forces every byte out of RAM (`sync -f`), and unmounts. Between batches nothing is waiting, and unplugging loses nothing. `rsync` writes each file under a temporary name and renames it when complete, so a pull of the cable during a copy leaves the previous version on the SSD, never half a file.

### 3. Push or pull

On plug-in the program must decide which side is newer: the mirror (copy mirror → SSD, a **push**) or the SSD (copy SSD → mirror, a **pull**). File times cannot decide it, because machines' clocks differ.

The SSD's filesystem, ext4, records the time of its last read-write mount. Each time a machine mounts the SSD for writing, it saves that time in `~/workspace/_ws-state/token`. On plug-in:

```mermaid
flowchart LR
  P[SSD plugged in] --> T{last mount time on the SSD<br>= time saved in the token?}
  T -- yes: no other machine wrote since --> Push[push]
  T -- no, or no token --> Pull[pull]
```

The token also holds the inode number of `_ws-state` and the boot id, so three cases that would otherwise look like "ours" pull instead: the mirror was copied to a new place (new inode), it was emptied with `rm -rf ~/workspace/*` (token gone), or the machine crashed before the mirror was written to its own disk (old boot id).

### 4. A pull keeps your offline edits

A pull makes the mirror equal to the SSD. That overwrites the files you edited on this machine while the SSD was elsewhere.

So before a pull the program lists every file changed since the last confirmed sync in `OFFLINE_EDITS.txt`, and during the pull `rsync` moves each file it would overwrite or delete into a dated folder. Both end up in the conflict buffer. For step 4 of the round trip:

    ~/.workspace.conflict/
      OFFLINE_EDITS.txt                  paths edited on A since its last sync
      20261217-101500/proj/seed.txt      A's version, replaced by the SSD's

The buffer is kept only if the pull replaced files and this machine had edits that were not on the SSD; otherwise it is discarded. It holds one pull: the next conflict replaces it. The move is a rename on the same disk, so it copies no data.

### 5. Finding what changed

Comparing the whole workspace after every save is slow for large trees. Comparing once a minute is late.

So the program uses three ways, from cheapest to most thorough:

- **Events.** `inotifywait` reports each created, saved, moved or deleted path. The program waits until 0.2 s pass without a new event, at most 3 s, then pushes only those paths.
- **Scan.** 5 s after activity and every 60 s, `find` lists paths changed since the last sync. This catches what events missed. A scan that took *t* seconds delays the next one by 10·*t*, at most 10 min.
- **Full comparison.** `rsync` compares every file. It runs on plug-in and replaces the other two when they cannot be trusted: `.wsignore` was edited or uses complex rules, `inotifywait` stopped or reported 8000 events at once, or the clock was set back.

A file still being written waits: one changed less than (size ÷ 50 MB) seconds ago is skipped until it settles, so a growing 400 MB file is not copied again and again. The last sync before an eject or a stop copies it anyway.

After each complete sync the program touches `_ws-state/stamp`. `status` reports paths changed after it as **Unconfirmed**.

### 6. Unplugging

- With `eject`: the program syncs a last time, unmounts, locks the SSD (step 7), and prints `Synced and locked. Safe to unplug.`, or `NOT ejected:` and the reason. The SSD stays locked until it is unplugged.
- Without `eject`: everything already pushed is on the SSD. Edits of the last seconds stay in the mirror. If the SSD comes back to this machine first, they are pushed (step 3); if it visits another machine first, they come back as a conflict (step 4).
- `systemctl stop` and shutdown push first, and wait up to 90 s for it.

### 7. Encryption and the USB bridge

- The SSD is encrypted with LUKS2, Linux's disk encryption. Two keys unlock it: a random 4096-byte key file, the same on every machine, and the recovery passphrase typed at `init-ssd`. Without one of them the SSD is unreadable.
- The SSD is found by its UUID, an id in its LUKS header. `install` picks the attached disk that unlocks with the key file.
- On plug-in the program unlocks the SSD once per session, refuses it if its header names no AES cipher (a forged header can switch encryption off), and repairs its filesystem with `e2fsck -p`.
- A udev rule hides the SSD from the desktop, so no passphrase dialog appears.
- A USB enclosure contains a bridge chip that Linux drives with `uas` (faster) or `usb-storage` (more reliable). JMicron bridges (USB vendor id `152d`) fail under `uas`, so the program moves them to `usb-storage` on plug-in. If a sync fails with any other bridge, it moves that one too on the next retry. Retries run every minute.

## Two modes: systemd or Docker

| | systemd | Docker |
|---|---|---|
| You need | `sudo`, packages `cryptsetup e2fsprogs rsync inotify-tools` | membership in the `docker` group, a Docker daemon that is not rootless |
| Runs as | service `portable-ws.service` | privileged container `portable-ws-<user>`, built from Alpine with the same script |
| You type | `sudo portable-ws …` | `./portable_ws_v2 …`, without `sudo` |
| Key | `/etc/portable-ws.key` | `~/.config/portable-ws/portable-ws.key` |

The mode is chosen on every call: systemd if the service is installed, or if you run as root on a systemd machine; Docker otherwise.

## Commands

| Command | Does |
|---|---|
| `init-ssd /dev/sdX` | erases the disk; creates the key file unless one is found; asks for the recovery passphrase; creates ext4; copies the mirror onto it |
| `install` | finds the key and the SSD, saves the settings, starts the background program, removes v1's files. Run it again to change a setting |
| `status [/dev/sdX]` | mode, SSD UUID, workspace, program state, SSD device and USB driver, time of the last sync, Unconfirmed count |
| `eject` | step 6 |
| `logs` | follows the log |
| `uninstall` | removes the service or container. Workspace, key and settings stay |
| `cleanup [--purge-workspace \| --keep-workspace]` | uninstall, then deletes key, settings, `_ws-state` and the Docker image. Without an option it asks about the workspace and buffer; it keeps the workspace if it has Unconfirmed changes. The recovery passphrase still unlocks the SSD |

`daemon`, `_eject`, `_format`, `_find-uuid` and `_close` are run by the service or the container, not by you.

`install` looks for the key at the mode's key path, at `$KEY_FILE`, at `~/.config/portable-ws/portable-ws.key`, and at `./portable-ws.key`, and copies the first one it finds to the key path.

## Settings

Give them as variables to `init-ssd` or `install`, for example `sudo LOCAL_DIR=/data/ws ./portable_ws_v2 install`. `install` saves them in `/etc/default/portable-ws` (systemd) or `~/.config/portable-ws/config.env` (Docker).

| Variable | Meaning |
|---|---|
| `LOCAL_DIR` | the mirror, default `~/workspace`. On a local disk, not NFS; not a top-level folder, your home or a folder above it; no `:`, `"` or line break. The buffer is `.<name>.conflict` next to it |
| `WS_USER` | owner of the mirror, default the user who ran `sudo` |
| `BRIDGE_MODE` | `auto` (default) moves JMicron bridges to `usb-storage`, `bot` moves every bridge, `uas` moves none |
| `RUNTIME_MODE` | `auto` (default), `systemd` or `docker`. Not saved |
| `KEY_FILE` | a key for `install` to copy in. Refused if a different key is already installed |
| `LUKS_UUID` | set by `install`. Set it yourself to prefer one SSD when several unlock with the key |

## Ignoring files

Put a `.wsignore` at the top of the workspace. One `rsync` pattern per line: folders end with `/`, a leading `/` means the top of the workspace, `**/` matches any depth, `+ ` re-includes, `#` starts a comment.

    __pycache__/
    .venv/
    wandb/
    /data/raw/
    *.vcd
    *.fsdb
    simv.daidir/
    .Xil/
    node_modules/
    build/

Ignored paths stay on each machine and are never deleted by a sync. `.wsignore` itself is synced. After you edit it, the next push deletes nothing on the SSD and a pull follows, so a path that one machine ignores is not deleted on another. `_ws-state`, `lost+found` and `.git/index.lock` are always ignored.

Keep rules to letters, digits and `. _ - * ? / @ % = , : ~`. Other rules work, but every sync becomes a full comparison. A rule that starts with `!` stops syncing.

## What it leaves on a machine

- systemd: `/usr/local/sbin/portable-ws`, `/etc/systemd/system/portable-ws.service`, `/etc/udev/rules.d/99-portable-ws.rules`, `/etc/default/portable-ws`, `/etc/portable-ws.key`, `/run/portable-ws/`.
- Docker: image `portable-ws:local`, container `portable-ws-<user>`, `~/.config/portable-ws/`.
- Both: `~/workspace/_ws-state/`, `~/.workspace.conflict/`. While running, `fs.inotify.max_user_watches` is raised to 524288 until the next reboot.
- On the SSD: `.ws-authority`, written after each complete push. A pull refuses an SSD without it.

## Known limits

- Deleting files while the SSD is connected deletes them on the SSD. Emptying the mirror while it is unplugged does not: it is refilled.
- After a crash or power cut, edits that were not synced yet go to the conflict buffer, not to the SSD.
- The buffer holds one conflict. The next one replaces it.
- If you unplug without `eject` within seconds of a save and then edit the SSD elsewhere, the next pull may report a conflict that is none.
- If you unplug without `eject` while a large file is being written, the SSD has its previous version.
- Sparse files, such as disk images, take their full size on the SSD.
- One copy runs at a time: a save made during a 20 GB copy waits for it.
- If the SSD has a file where the mirror has a folder with ignored content, pulls fail until you move the folder.
- Machines need roughly correct clocks.
- Docker mode needs Docker Hub and the Alpine package server during `install`. Membership in the `docker` group equals root.
- Tested in virtual machines only. With a real enclosure, check once that `cat /sys/block/sdX/queue/write_cache` says `write back`. If it says `write through`, use `eject` and wait 10 s before unplugging.

## Where it is in the code

| Step | Functions in `portable_ws_v2` |
|---|---|
| 2 mount, copy, unmount | `mount_ssd`, `mirror`, `unmount_ssd` |
| 3 push or pull | `token`, `save_token`, `known`, `reconcile`, `push` |
| 4 conflict buffer | `pull`, `changed` |
| 5 finding changes | `watch`, `collect`, `list_changes`, `sweep`, `session`, `read_ignores`, `find_unignored` |
| 6 unplugging | `eject`, `daemon`, `close_ssd` |
| 7 encryption, bridge | `open_ssd`, `find_uuid`, `format_ssd`, `force_bot`, `install_unit` |
| modes | `init_context`, `backend`, `build_image`, `dock` |

## Tests

Eight suites run the program in two QEMU virtual machines with an emulated USB SSD, about 75 min in all. See `tests/README.md`.
