#!/usr/bin/env bash
# Test both images together, as deployed, with throwaway keys and made-up files.
# Needs Linux, Docker, sudo, and x86_64-w64-mingw32-gcc (installed if missing).
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ENCRYPT_IMAGE:?}" "${BACKUP_IMAGE:?}"

W=$(mktemp -d)
export ENCRYPT_IMAGE BACKUP_IMAGE PLAIN=$W/plain DRIVE=$W/drive KEYS=$W/keys CONFIG=$W/config WEB=$W/web
E=gate-encrypt-1 B=gate-backup-1
compose() { docker compose -p gate -f compose.yaml "$@"; }
say() { printf '\n== %s\n' "$*"; }
ok() { echo "PASS: $*"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
app() { docker exec -u 568:568 "$B" "$@"; }

cleanup() {
    code=$?
    if [ "$code" != 0 ]; then
        docker logs "$E" 2>&1 | tail -30 || true
        docker logs "$B" 2>&1 | tail -60 || true
        sudo cat "$CONFIG/wine/drive_c/backblaze-wine-startapp.log" 2>/dev/null | tail -30 || true
    fi
    docker rm -f right >/dev/null 2>&1 || true
    compose down -t 20 >/dev/null 2>&1 || true
    grep -o " $W[^ ]*" /proc/self/mounts | sort -r | while read -r m; do sudo umount -l "$m"; done
    sudo rm -rf --one-file-system "$W"
}
trap cleanup EXIT

healthy() {
    for _ in $(seq 240); do
        [ "$(docker inspect -f '{{.State.Health.Status}}' "$E" 2>/dev/null)" = healthy ] && return
        sleep 0.25
    done
    fail "encrypt is not healthy"
}
# Every entry of the encrypted view with its type, size, and date, then checksums.
snapshot() {
    app sh -c 'cd /drive_d/encrypted && find . -printf "%y %s %T@ %p\n" | LC_ALL=C sort' > "$W/$1.list"
    app sh -c 'cd /drive_d/encrypted && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum' > "$W/$1.sums"
}
same() { cmp "$W/$1.list" "$W/$2.list" && cmp "$W/$1.sums" "$W/$2.sums"; }
# Decrypt a copy with the stock release and check every file against the plain list.
restore() {
    mkdir -p "$W/restored"
    sudo "$W/bin/gocryptfs" -q -ro "${@:2}" "$W/$1" "$W/restored"
    sudo sh -c 'cd "$1" && sha256sum --quiet -c SHA256SUMS' _ "$W/restored/files" || fail "restore of $1"
    [ "$(sudo find "$W/restored/files" -type f -printf x | wc -c)" = "$(sudo find "$PLAIN" -type f -printf x | wc -c)" ] || fail "file count of $1"
    sudo umount "$W/restored"
}

say "Environment"
uname -r; docker version -f 'Docker {{.Server.Version}}'; findmnt -no PROPAGATION -T "$W"
docker run --rm --entrypoint gocryptfs "$ENCRYPT_IMAGE" -version
docker run --rm --entrypoint cat "$BACKUP_IMAGE" /etc/bb-build
command -v x86_64-w64-mingw32-gcc >/dev/null || { sudo apt-get update -qq; sudo apt-get install -qq -y gcc-mingw-w64-x86-64 >/dev/null; }

say "Files and throwaway keys"
mkdir -p "$PLAIN" "$DRIVE/encrypted" "$KEYS" "$CONFIG" "$WEB" "$W/bin"
sudo python3 - "$PLAIN" <<'P'
import os, sys, unicodedata
root = sys.argv[1]
def write(name, data, when=1700000000):
    path = os.path.join(root, name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)
    os.utime(path, (when, when))
for i, name in enumerate(['What? *really*.txt', 'a:b<c>|d"e.txt', 'back\\slash.txt', ' leading.txt', 'trailing .', 'CON', 'NUL.txt',
        'emoji 🎬.txt', unicodedata.normalize('NFD', 'café.txt'), unicodedata.normalize('NFC', 'café.txt'), 'x' * 200 + '.mkv',
        '.hidden', '-dash', 'new\nline.txt', '100% & $HOME `x`.txt', 'Case.txt', 'case.txt']):
    write('names/' + name, os.urandom(1000 + i))
for size in 0, 1, 4095, 4096, 4097, 131072, 131073:
    write(f'sizes/{size}.bin', os.urandom(size))
for i in range(1500):
    write(f'small/file {i:04}.srt', os.urandom(4096))
for i in range(300):
    write(f'long names/{i:03} ' + 'n' * 190, os.urandom(300))
deep = 'deep'
for i in range(12):
    deep += f'/Folder number {i} with quite a long title'
    write(f'{deep}/an ordinary file name {i}.mkv', os.urandom(5000 + i))
write('large.bin', os.urandom(200 << 20))
write('owner only/secret.bin', os.urandom(5000))
os.chmod(root + '/owner only/secret.bin', 0o600)
os.chown(root + '/owner only/secret.bin', 1234, 1234)
write('links/first.bin', os.urandom(12 << 20))
os.link(root + '/links/first.bin', root + '/links/second.bin')
P
(cd "$PLAIN" && sudo find . -type f -print0 | LC_ALL=C sort -z | sudo xargs -0 sha256sum > "$W/SHA256SUMS") && sudo cp "$W/SHA256SUMS" "$PLAIN/"
head -c 33 /dev/urandom | base64 > "$KEYS/password"
docker run --rm --network none --entrypoint gocryptfs -v "$KEYS:/key" "$ENCRYPT_IMAGE" \
    -q -init -reverse -passfile /key/password -config /key/gocryptfs.conf /plain
sudo chown 568:568 "$DRIVE" "$CONFIG" "$WEB"; sudo chmod 0700 "$CONFIG"; sudo chmod 0755 "$W" "$DRIVE" "$WEB"
sudo chown root:root "$DRIVE/encrypted" "$KEYS" "$KEYS"/*; sudo chmod 0000 "$DRIVE/encrypted"
sudo chmod 0400 "$KEYS"/*; sudo chmod 0700 "$KEYS"
ok "made $(wc -l < "$W/SHA256SUMS") files"

say "Each right that encrypt has is needed"
rights=('--cap-add=SYS_ADMIN' '--cap-add=DAC_READ_SEARCH' '--device=/dev/fuse' '--security-opt=apparmor=unconfined')
for skip in none "${rights[@]}"; do
    args=(); for r in "${rights[@]}"; do [ "$r" = "$skip" ] || args+=("$r"); done
    docker run -d --name right --network none --read-only --cap-drop ALL --security-opt no-new-privileges:true "${args[@]}" \
        -v "$DRIVE:/drive:ro" -v "$PLAIN:/plain/files:ro" -v "$KEYS/password:/key/password:ro" -v "$KEYS/gocryptfs.conf:/plain/.gocryptfs.reverse.conf:ro" \
        "$ENCRYPT_IMAGE" gocryptfs -q -reverse -fg -force_owner 568:568 -passfile /key/password /plain /drive/encrypted >/dev/null 2>&1 || true
    sleep 4
    works=no
    docker exec right sh -c 'cat /drive/encrypted/gocryptfs.conf >/dev/null && find /drive/encrypted -type f -size -2000k -exec cat {} + >/dev/null' >/dev/null 2>&1 && works=yes
    docker rm -f right >/dev/null
    echo "without $skip: works $works"
    if [ "$skip" = none ]; then [ "$works" = yes ] || fail "the full set does not work"; else [ "$works" = no ] || fail "$skip is not needed"; fi
done
ok "none can be left out"

say "Start"
compose up -d --quiet-pull 2>&1 | tail -3
healthy
[ -z "$(docker port "$E")$(docker port "$B")" ] || fail "a port is published"
[ "$(docker inspect -f '{{.HostConfig.NetworkMode}}' "$E")" = none ] || fail "encrypt has a network"
[ "$(docker inspect -f '{{len .HostConfig.Devices}}' "$B")" = 0 ] || fail "backup has a device"
[ "$(docker inspect -f '{{.AppArmorProfile}}' "$B")" = docker-default ] || fail "backup has no AppArmor profile"
docker inspect -f 'backup capabilities: {{.HostConfig.CapAdd}}, dropped {{.HostConfig.CapDrop}}, {{.HostConfig.SecurityOpt}}' "$B"
docker exec "$B" sh -c '! test -e /dev/fuse && ! test -e /plain && ! test -e /key' || fail "backup can see too much"
app sh -c 'cd /drive_d/encrypted && find . -mindepth 1 -printf "%f\n"' | LC_ALL=C grep -vE '^[A-Za-z0-9_-]+$|^gocryptfs\.(conf|diriv|longname\.[A-Za-z0-9_-]+(\.name)?)$' && fail "a name is not encrypted"
[ "$(app find /drive_d/encrypted | tr A-Z a-z | sort | uniq -d | wc -l)" = 0 ] || fail "names clash when case is ignored"
snapshot one
app cp -r /drive_d/encrypted /config/copy
sudo mv "$CONFIG/copy" "$W/copy"
ok "backup sees $(wc -l < "$W/one.sums") encrypted files, only encrypted names, longest path $(awk '{print length($0)}' <(cut -c67- "$W/one.sums") | sort -n | tail -1)"
! sudo grep -rqlaF -m1 'Folder number' "$W/copy" || fail "a plain name is in the encrypted copy"

say "Wine and Backblaze's installer"
for _ in $(seq 240); do
    installer=$(app sh -c 'grep -la "bzdoinstall[.]exe" /proc/[0-9]*/cmdline 2>/dev/null | head -1 | cut -d/ -f3' || true)
    [ -n "$installer" ] && break
    [ "$(docker inspect -f '{{.RestartCount}}' "$B")" = 0 ] || fail "backup stopped by itself"
    sleep 5
done
[ -n "$installer" ] || fail "the installer did not start"
docker exec "$B" grep -F "matches the expected checksum" /config/wine/drive_c/backblaze-wine-startapp.log || fail "the installer was not checked"
x86_64-w64-mingw32-gcc -municode -O1 -o "$W/bin/probe.exe" test/probe.c
sudo install -o 568 -g 568 -m 0755 "$W/bin/probe.exe" "$CONFIG/probe.exe"
# Use the environment that Backblaze's own process has.
probe() {
    app bash -c 'mapfile -d "" -t env < /proc/$1/environ; cd /config; exec env -i "${env[@]}" "${@:3}" wine /config/probe.exe "D:\\" "D:\\encrypted" "C:\\$2"' _ "$installer" "$@" 2>/dev/null | tr -d '\r'
}
app sh -c 'tr "\0" "\n" < /proc/'"$installer"'/environ' | grep WINE_MOUNTPOINTS_AS_DIRS
echo "-- with the mount shown as a folder"
probe probe | tee "$W/probe.txt"
grep -q 'failures 0$' "$W/probe.txt" || fail "Wine cannot read the folder"
grep -q '^drive D:.*: fixed,' "$W/probe.txt" || fail "D: is not a fixed drive"
grep -q '^folder: device type 0x8 .*remote no,.*reparse point no' "$W/probe.txt" || fail "the folder does not look like an ordinary local folder"
grep -q '^file in folder: device type 0x8 .*remote no' "$W/probe.txt" || fail "files do not look local"
sudo diff -r "$W/copy" "$CONFIG/wine/drive_c/probe" || fail "Wine read something different"
sudo rm -rf "$CONFIG/wine/drive_c/probe"
echo "-- without the setting, for comparison"
probe probe2 WINE_MOUNTPOINTS_AS_DIRS= | grep -E '^folder' || true
sudo rm -rf "$CONFIG/wine/drive_c/probe2" "$CONFIG/probe.exe"
ok "Wine sees a local folder on a fixed drive and reads every file"

docker run -d --name right -e BACKBLAZE_SHA256="$(printf '0%.0s' {1..64})" "$BACKUP_IMAGE" >/dev/null
log=/config/wine/drive_c/backblaze-wine-startapp.log
for _ in $(seq 60); do docker exec right grep -qsF "does not match the expected checksum" "$log" && break; sleep 2; done
docker exec right grep -F "does not match the expected checksum" "$log" || fail "a changed installer was not noticed"
docker exec right sh -c '! ls -d /config/wine/drive_c/install_backblaze.exe /config/wine/drive_c/bzextract "/config/wine/drive_c/Program Files/Backblaze" 2>/dev/null' || fail "a changed installer was used"
docker rm -f right >/dev/null
ok "an installer with another checksum is deleted, not run"

say "Web page"
curl_web() { sudo curl -s -o /dev/null -w '%{http_code}' --unix-socket "$WEB/nginx.sock" "http://localhost$1"; }
for p in / /desktop/ /monitor/; do echo "$p $(curl_web "$p")"; [ "$(curl_web "$p")" = 200 ] || fail "$p"; done
docker exec -i "$B" python3 - <<'P' || fail "something listens beyond loopback"
import sys
bad = [l.split()[1] for f in ("/proc/net/tcp", "/proc/net/tcp6") for l in open(f).readlines()[1:]
       if l.split()[3] == "0A" and not l.split()[1].startswith(("0100007F", "0B00007F", "00000000000000000000000001000000"))]
print("listening beyond loopback:", bad or "nothing"); sys.exit(bool(bad))
P
ok "reachable only through the socket"

say "Restart"
compose restart 2>&1 | tail -2; healthy; snapshot two
same one two || fail "the encrypted view changed after a restart"
compose down 2>&1 | tail -1
! grep -q " $DRIVE/encrypted " /proc/self/mounts || fail "a mount was left on the host"
compose up -d 2>&1 | tail -1; healthy; snapshot three
same one three || fail "the encrypted view changed after new containers"
ok "names, sizes, dates, and contents are identical, and stopping leaves no mount"

say "Forced stop"
forced() {
    docker exec -i -u 568:568 "$B" python3 - > "$W/watch.txt" <<'P' &
import collections, os, time
path, seen, end = "/drive_d/encrypted", collections.Counter(), time.time() + 15
while time.time() < end:
    try:
        seen["listed" if os.listdir(path) else "EMPTY"] += 1
    except OSError as e:
        seen[e.strerror] += 1
    try:
        open(path + "/w", "w").close()
        seen["WROTE"] += 1
    except OSError:
        pass
    time.sleep(0.002)
print(dict(seen))
P
    watcher=$!
    sleep 2
    began=$(docker inspect -f '{{.State.StartedAt}}' "$E")
    sudo kill -9 "$1"
    for _ in $(seq 120); do [ "$(docker inspect -f '{{.State.StartedAt}}' "$E")" != "$began" ] && break; sleep 0.25; done
    [ "$(docker inspect -f '{{.State.StartedAt}}' "$E")" != "$began" ] || fail "encrypt did not start again"
    wait "$watcher"; cat "$W/watch.txt"
    ! grep -qE 'EMPTY|WROTE' "$W/watch.txt" || fail "backup saw an empty folder or wrote into it"
    grep -q listed "$W/watch.txt" || fail "nothing was listed"
    healthy; snapshot "$2"; same one "$2" || fail "the encrypted view changed after a forced stop"
    [ "$(grep -c " $DRIVE/encrypted " /proc/self/mounts)" = 1 ] || fail "mounts piled up on the host"
}
echo "-- the whole container"; forced "$(docker inspect -f '{{.State.Pid}}' "$E")" four
echo "-- only gocryptfs"; forced "$(pgrep -x gocryptfs | head -1)" five
[ "$(docker inspect -f '{{.RestartCount}} {{.State.Running}}' "$B")" = '0 true' ] || fail "backup did not keep running"
ok "backup recovers by itself, and never saw an empty folder"

say "Hard links"
mapfile -t pair < <(cut -c1-64 "$W/one.sums" | sort | uniq -d | grep -v ^e3b0c44298fc1c14 | grep -Ff - "$W/one.sums" | cut -c67-)
[ "${#pair[@]}" = 2 ] || fail "expected one pair, got ${#pair[@]}"
compose restart encrypt 2>&1 | tail -1; healthy
sudo cp -a "$W/copy" "$W/copy2"
for f in "${pair[1]}" "${pair[0]}"; do app cat "/drive_d/encrypted/$f" | sudo tee "$W/copy2/$f" >/dev/null; done
if sudo cmp -s "$W/copy/${pair[0]}" "$W/copy2/${pair[0]}"; then echo "contents after restart: same"; else echo "contents after restart: different, as expected"; fi

say "Restore with the unmodified gocryptfs release"
id=$(docker create "$ENCRYPT_IMAGE"); docker cp -q "$id:/usr/local/bin/gocryptfs" "$W/bin/"; docker cp -q "$id:/usr/local/bin/gocryptfs-xray" "$W/bin/"; docker rm "$id" >/dev/null
sha256sum "$W/bin/gocryptfs"
compose stop 2>&1 | tail -1
restore copy -passfile "$KEYS/password"; ok "password and gocryptfs.conf restore every file"
restore copy2 -passfile "$KEYS/password"; ok "both hard-linked names restore after a restart"
sudo mv "$W/copy/gocryptfs.conf" "$W/conf"
sudo sh -c '"$1" -dumpmasterkey "$2" < "$3"' _ "$W/bin/gocryptfs-xray" "$W/conf" "$KEYS/password" > "$W/master" 2>/dev/null
grep -oE '[0-9a-f-]{64,71}' "$W/master" | head -1 > "$W/master.key"
[ -s "$W/master.key" ] || fail "no master key"
restore copy -aessiv -masterkey stdin < "$W/master.key"; ok "the master key alone restores every file"
# An upload that a restart interrupts can join two versions of a hard-linked file.
half=$(($(sudo stat -c %s "$W/copy/${pair[0]}") / 2))
sudo sh -c "head -c $half '$W/copy/${pair[0]}' > '$W/mixed'; tail -c +$((half + 1)) '$W/copy2/${pair[0]}' >> '$W/mixed'; cp '$W/mixed' '$W/copy2/${pair[0]}'"
sudo "$W/bin/gocryptfs" -q -ro -passfile "$KEYS/password" "$W/copy2" "$W/restored"
bad=$(sudo sh -c 'cd "$1" && sha256sum --quiet -c SHA256SUMS 2>&1' _ "$W/restored/files" | grep -c 'FAILED open or read' || true)
sudo umount "$W/restored"
[ "$bad" = 1 ] || fail "a mixed file was not detected ($bad)"
ok "a file joined from two versions fails to read, instead of returning wrong data"

say "All checks passed"
