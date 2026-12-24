#!/bin/sh
# List pinned versions that have a newer release. Print nothing if all are current.
set -eu
cd "$(dirname "$0")"

pinned=$(sed -n 's/^FROM .*@//p' backup/Dockerfile)
latest=$(docker buildx imagetools inspect ghcr.io/iamfoz/backblaze-personal-wine:beta --format '{{.Manifest.Digest}}')
[ "$pinned" = "$latest" ] || echo "- Upstream beta image: \`$pinned\` is pinned, \`$latest\` is current"

pinned=$(sed -n 's/^ARG GOCRYPTFS_VERSION=//p' encrypt/Dockerfile)
latest=$(gh api repos/rfjakob/gocryptfs/releases/latest --jq .tag_name)
[ "v$pinned" = "$latest" ] || echo "- gocryptfs: \`v$pinned\` is pinned, \`$latest\` is current"

pinned=$(sed -n 's/^ENV BACKBLAZE_VERSION=\([0-9.]*\).*/\1/p' backup/Dockerfile)
latest=$(curl -fsS https://ca000.backblaze.com/api/clientversion.xml | sed -n 's/.*<release win32_version="\([0-9.]*\)".*/\1/p')
[ "$pinned" = "${latest:?}" ] || echo "- Backblaze client: \`$pinned\` is pinned, \`$latest\` is current"
