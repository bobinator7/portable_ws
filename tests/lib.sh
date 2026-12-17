# Helpers for the suites. Source it. V2 = script under test.
export SIM_DIR="${SIM_DIR:-$HOME/.cache/portable-ws-sim}"
if [[ $0 == *test_* ]]; then exec 9>"$SIM_DIR/suite.lock"; flock -n 9 || { echo "another suite is running" >&2; exit 1; }; fi # they share the guests
cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
V2=${V2:-../portable_ws_v2}; PASSN=0; FAILN=0; UUID=
r() { local h=$1; shift; AS=root ./vm sh "$h" "$*" 2>&1; }          # as root
u() { local h=$1; shift; AS=${U:-dev} ./vm sh "$h" "$*" 2>&1; }      # as the workspace user
ok() { # ok NAME CONDITION-COMMAND...: evaluates on the test host
  local n=$1; shift
  if eval "$*"; then PASSN=$((PASSN+1)); echo "PASS $n"
  else FAILN=$((FAILN+1)); echo "FAIL $n   [$*]"; fi; }
deploy() { ./vm put "$1" "$V2" /usr/local/bin/pws; r "$1" 'chmod 755 /usr/local/bin/pws'; }
init_install() { # host A systemd, fresh disk
  ./vm plug "$1" "${2:-bot}" ssd; sleep 3
  printf 'y\npw-recovery\npw-recovery\n' | AS=dev ./vm sh "$1" 'sudo pws init-ssd /dev/sda' 2>&1
  u "$1" 'sudo pws install'; UUID=$(r "$1" "sed -n 's/^LUKS_UUID=\"\(.*\)\"/\1/p' /etc/default/portable-ws"); }
key_to() { r A 'cat /etc/portable-ws.key' | ./vm sh "$1" 'install -m 400 /dev/stdin /etc/portable-ws.key'; }
# read a file on the SSD without changing its token; only while the daemon has it closed (after eject)
ssd() { r "$1" "cryptsetup open --readonly --key-file /etc/portable-ws.key /dev/disk/by-uuid/$UUID t && mkdir -p /mnt/t && mount -o ro,noload /dev/mapper/t /mnt/t; cd /mnt/t; $2; cd /; umount /mnt/t; cryptsetup close t"; }
synced() { # wait until host has no unsynced paths
  local i; for i in $(seq "${2:-40}"); do [[ $(u "$1" 'sudo pws status' | sed -n 's/^Unconfirmed: *//p') == 0* ]] && return 0; sleep 1; done; return 1; }
logs() { r "$1" 'journalctl -u portable-ws --no-pager -o cat'; }
summary() { echo "== $PASSN passed, $FAILN failed"; ((FAILN == 0)); }
