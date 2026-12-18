# portable-ws

An encrypted USB SSD holds the authoritative copy of your workspace folder. Every Linux machine keeps a copy of it, the mirror, in `~/workspace`, and a background program keeps the two equal: plug the SSD in and the mirror is updated; save a file and the SSD has it seconds later. You can unplug at any time.

## How it works

- **You work on the mirror**, on the internal disk. Programs never open files on the SSD, so a pulled cable crashes nothing.
- **The SSD is mounted only while a copy runs**: mount, `rsync`, flush, unmount. In between it is unmounted, so unplugging loses nothing that was copied. A copy cut off by an unplug leaves the previous version of each file, never half a file.
- **On plug-in the program pushes or pulls.** ext4 records the SSD's last read-write mount time. If it matches the time this machine saved at its own last mount, no other machine wrote since: the mirror is pushed to the SSD. Otherwise the SSD is pulled into the mirror.
- **A pull keeps your offline edits.** Local files it replaces or deletes are moved to `~/.workspace.conflict/`, with `OFFLINE_EDITS.txt` listing what you changed here since the last sync. See [Restore an offline edit](#restore-an-offline-edit).
- **While connected**, file events push changes within seconds; a scan every minute catches anything events missed.
- **Encryption**: LUKS2. A random key file, the same on every machine, unlocks it automatically; a recovery passphrase, set at `init-ssd`, unlocks it if every key file is lost.

## Install

Two modes run the same script. Pick per machine:

| | Native (systemd) | Docker |
|---|---|---|
| Needs | `sudo`, packages `cryptsetup e2fsprogs rsync inotify-tools` | membership in the `docker` group, a Docker daemon that is not rootless |
| Run commands as | `sudo ./portable_ws …`, later `sudo portable-ws …` | `./portable_ws …`, no `sudo` |
| Key file | `/etc/portable-ws.key` | `~/.config/portable-ws/portable-ws.key` |

The mode follows from how you run `install`: with `sudo` native, without it Docker.

### First machine, new SSD

Plug in the SSD, find its name with `lsblk`, then:

    sudo ./portable_ws init-ssd /dev/sdX   # Docker: ./portable_ws init-ssd /dev/sdX
    sudo ./portable_ws install             # Docker: ./portable_ws install

`init-ssd` **erases the SSD**, creates the key file, asks for the recovery passphrase and copies `~/workspace` onto the SSD. The key file is stored on the SSD too, inside the encryption, and never synced into a mirror.

### Every other machine

1. Plug in the SSD and open it in the file manager. It asks for the recovery passphrase and mounts the SSD.
2. Run `install`, with or without `sudo`. It copies the key file from the mounted SSD and prints `Keyfile copied from …`.
3. Unmount the SSD in the file manager (replug it if it disappears) and run `install` again. The background program takes over.

Without a file manager, mount it by hand in step 1 and unmount it in step 3:

    # with sudo
    sudo cryptsetup open /dev/sdX ws && sudo mkdir -p /mnt/ws && sudo mount /dev/mapper/ws /mnt/ws
    sudo umount /mnt/ws && sudo cryptsetup close ws

    # without sudo: unlock prints the device to mount, e.g. /dev/dm-0
    udisksctl unlock -b /dev/sdX && udisksctl mount -b /dev/dm-0
    udisksctl unmount -b /dev/dm-0 && udisksctl lock -b /dev/sdX

## Use

| Command | Does |
|---|---|
| `status` | mode, SSD, USB driver, time of the last sync, and **Unconfirmed**: changes not on the SSD yet |
| `eject` | syncs, locks the SSD, prints `Synced and locked. Safe to unplug.` |
| `logs` | follows the log |
| `uninstall` | removes the service or container. Workspace, key and settings stay |
| `cleanup [--purge-workspace \| --keep-workspace]` | also removes key and settings; asks about the workspace, and keeps it if it has Unconfirmed changes |

## Restore an offline edit

Your replaced files are in `~/.workspace.conflict/<time of the pull>/`, complete and in the same folders as in the workspace. With the SSD attached:

    cd ~/.workspace.conflict/<time>
    diff -u ~/workspace/<file> <file>      # - the SSD's version, + yours
    cp -a --parents <file> ~/workspace/    # yours replaces the SSD's

Restore only files listed in `OFFLINE_EDITS.txt`; the others may be outdated. The next conflict replaces the buffer.

## Settings

Pass as variables to `install`, e.g. `sudo LOCAL_DIR=/data/ws ./portable_ws install`. They are saved; run `install` again to change one.

| Variable | Meaning |
|---|---|
| `LOCAL_DIR` | the mirror, default `~/workspace`. On a local disk, not NFS |
| `BRIDGE_MODE` | USB driver. `auto` (default) moves JMicron enclosures to the slower, stable `usb-storage`; `bot` moves every enclosure; `uas` keeps the faster driver for all |

## Ignoring files

A `.wsignore` at the top of the workspace lists `rsync` patterns, one per line. Ignored paths stay on each machine and are never deleted by a sync.

    node_modules/
    __pycache__/
    /data/raw/
    *.vcd

Keep rules to letters, digits and `. _ - * ? / @ % = , : ~`. Other rules work but make every sync a full comparison.

## Known limits

- Deleting files while the SSD is connected deletes them on the SSD.
- After a crash or power cut, unsynced edits go to the conflict buffer, not to the SSD.
- Unplugging without `eject` while a large file is being written leaves its previous version on the SSD.
- Machines need roughly correct clocks.
- Docker mode: `install` needs Docker Hub and the Alpine package server; the desktop may ask for the SSD's passphrase on plug-in, cancel it. Membership in the `docker` group equals root.
- Tested in virtual machines only (`tests/README.md`). With a real enclosure, check once that `cat /sys/block/sdX/queue/write_cache` says `write back`; if it says `write through`, use `eject` and wait 10 s before unplugging.
