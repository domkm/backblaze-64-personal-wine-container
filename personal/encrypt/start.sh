#!/bin/sh
# Run the given gocryptfs command and leave no mount behind. A forced stop leaves
# a dead mount on the host, which must go before gocryptfs can mount again.
set -u
mount=/drive/encrypted

clear_mount() {
    while grep -q " $mount " /proc/self/mounts; do
        umount -l "$mount" || exit 1
    done
}

clear_mount
"$@" &
pid=$!
trap 'kill -TERM "$pid" 2>/dev/null' TERM INT
# A signal ends wait early, so wait again until gocryptfs has gone.
while :; do
    wait "$pid"
    code=$?
    kill -0 "$pid" 2>/dev/null || break
done
clear_mount
exit "$code"
