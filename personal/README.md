# Encrypt files before Backblaze sees them

Two images built on [iamfoz's Backblaze container](../README.md). Nothing outside this folder and `.github/workflows/personal.yml` differs from upstream.

- **`gocryptfs-reverse`** runs an unmodified [gocryptfs](https://github.com/rfjakob/gocryptfs) release. It reads the plain files read-only, has no network, and shows an encrypted view of them.
- **`backblaze-personal-wine`** is upstream's beta image, pinned by digest. It checks Backblaze's installer against a known SHA-256 before running it, and serves its web page only on a Unix socket.

[`compose.yaml`](compose.yaml) connects them. The Backblaze client sees encrypted names and contents, never the plain files or the key. Backblaze can still see file sizes, dates, counts, and the folder layout.

`encrypt` needs `SYS_ADMIN`, `/dev/fuse`, and no AppArmor profile. Treat it as having root on the host.

## Folders

| Variable | Holds | Owner and mode |
|---|---|---|
| `PLAIN` | Files to back up | Any |
| `DRIVE` | Backblaze's `D:` drive | `568:568` |
| `DRIVE/encrypted` | Mount point for the encrypted view | `root:root`, `0700` or stricter, so Backblaze cannot use the empty folder while the view is missing |
| `KEYS` | `password` and `gocryptfs.conf` | `root:root`, `0700`; files `0400` |
| `CONFIG` | Backblaze client and sign-in | `568:568`, `0700` |
| `WEB` | Web page socket | `568:568`, `0755` |

`DRIVE` must be on a mount with shared propagation. Create `gocryptfs.conf` with `gocryptfs -init -reverse`.

## Restore

Download the backup, then mount it with any gocryptfs 2.x release: `gocryptfs -ro <downloaded folder> <empty folder>`. It needs the password and the `gocryptfs.conf` in the backup, or the master key alone.

Lose both the password and the master key, and the backup cannot be read.

## Update

1. Run **Personal images** with `check`, or wait for its monthly issue.
2. Change the versions and checksums in the two Dockerfiles.
3. Run **Personal images** with `build`. It publishes the images only after [`test/gate.sh`](test/gate.sh) passes.
4. Deploy the new digests from the run's summary.

Keep upstream's own workflow disabled in this repository.

## Licences

The scripts are AGPL-3.0, like upstream. Wine is LGPL. Upstream's image was built from [commit `30b0c37`](https://github.com/iamfoz/backblaze-64-personal-wine-container/tree/30b0c37), which holds the Wine patches and build script for [Wine 11.22](https://gitlab.winehq.org/wine/wine/-/tree/wine-11.22). gocryptfs is MIT. Backblaze's client is not in the images; the container downloads it from Backblaze.
