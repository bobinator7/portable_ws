# Tests for portable_ws_v2

The script is tested in two QEMU virtual machines with an emulated USB SSD. QEMU runs without root inside a container, so nothing touches the disks or USB devices of your computer.

You need Docker, `/dev/kvm`, an x86_64 computer and about 5 GB of free disk space. The guests use the same kernel version as your computer. If the Ubuntu 24.04 archive does not have that version, set `KVER` to one it has.

    ./vm up          # start the container
    ./prepare        # once, about 5 min: build the guest image
    ./run_all        # all suites, about 75 min
    ./test_core      # or a single one
    ./vm down        # stop and remove the container

`vm down` keeps the disk images. To remove everything: `docker rmi pws-simbox; rm -rf ~/.cache/portable-ws-sim`.

| Variable | Meaning | Default |
|---|---|---|
| `V2` | script under test (path from this folder) | `../portable_ws_v2` |
| `SIM_DIR` | disk images, logs | `~/.cache/portable-ws-sim` |
| `KVER` | kernel for the guests | the host's |
| `MIRROR` | Ubuntu mirror for `prepare` | `http://archive.ubuntu.com` |

| File | Purpose |
|---|---|
| `test_*` | the suites. The first lines of each say what it covers |
| `vm` | start, stop, plug, unplug, cut the power. Its header lists the commands |
| `lib.sh` | shared helpers |
| `qmp.py` | talks to QEMU |
| `jm152d` | imitates a JMicron USB bridge inside a guest |
| `forge.py` | writes a forged LUKS header |

`test_modes` also needs `../portable_ws` (v1), for the upgrade and the mixed use of both versions.
