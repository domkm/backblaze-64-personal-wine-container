# Unmodified gocryptfs. It shows the files under /plain, encrypted, at
# /drive/encrypted.
FROM alpine:3.23@sha256:469c9ea410b9215eaee7976ba6c0639039b444be8e5d638f7abbada189971eb2

LABEL org.opencontainers.image.source="https://github.com/domkm/backblaze-64-personal-wine-container" \
      org.opencontainers.image.licenses="MIT"

ARG GOCRYPTFS_VERSION=2.7.0
ARG GOCRYPTFS_SHA256=3e2e2a5270921e01bfbb46ebc39b614d0146d6961a28de4ba9cc5d43534b8dcf
ADD --checksum=sha256:${GOCRYPTFS_SHA256} \
    https://github.com/rfjakob/gocryptfs/releases/download/v${GOCRYPTFS_VERSION}/gocryptfs_v${GOCRYPTFS_VERSION}_linux-static_amd64.tar.gz \
    /tmp/gocryptfs.tar.gz
RUN tar -xzf /tmp/gocryptfs.tar.gz -C /usr/local/bin gocryptfs gocryptfs-xray \
    && rm /tmp/gocryptfs.tar.gz \
    && mkdir -p /plain/files /key /drive \
    && touch /plain/.gocryptfs.reverse.conf \
    && touch -d '2026-01-01 00:00' /plain
# Both mount points in /plain exist and its date is fixed. Otherwise each new
# container would change the date of the encrypted view's top folder.

COPY --chmod=0555 start.sh /start.sh
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --start-interval=1s --retries=2 \
    CMD mountpoint -q /drive/encrypted && cat /drive/encrypted/gocryptfs.conf >/dev/null
ENTRYPOINT ["/start.sh"]
