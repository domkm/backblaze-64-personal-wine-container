# iamfoz's tested beta, built from upstream commit 30b0c37, with three additions:
# the Backblaze installer is checked before it runs, the web page answers only on
# a Unix socket, and the client version is pinned.
FROM ghcr.io/iamfoz/backblaze-personal-wine:beta@sha256:678194f41a19b2df59dc22d20ad03e3bc91b8803f9c021e684498356a0371e95

LABEL org.opencontainers.image.source="https://github.com/domkm/backblaze-64-personal-wine-container" \
      org.opencontainers.image.licenses="AGPL-3.0-only"

# Change both together. The checksum is of the installer that Backblaze serves
# for this version.
ENV BACKBLAZE_VERSION=10.0.4.1081 \
    BACKBLAZE_SHA256=c580bf3ee65e5cc80f0cac447ac7017476ece05867fa7a61b85aecb4130c0709 \
    WEB_LISTENING_PORT=-1 \
    VNC_LISTENING_PORT=-1 \
    WEB_LOCALHOST_ONLY=1 \
    VNC_LOCALHOST_ONLY=1

COPY --chmod=0555 listen.sh /etc/cont-init.d/99-bb-listen.sh

RUN python3 - <<'PATCH'
path = "/startapp.sh"
download = '--output "install_backblaze.exe" || handle_error "INSTALLER: failed to download installer"\n'
check = """    echo "${BACKBLAZE_SHA256:?}  install_backblaze.exe" | sha256sum -c - || {
        rm -f install_backblaze.exe
        handle_error "INSTALLER: the download does not match the expected checksum"
        return 1
    }
    log_message "INSTALLER: the download matches the expected checksum"
"""
text = open(path).read()
assert text.count(download) == 1, "startapp.sh changed: check the installer download"
open(path, "w").write(text.replace(download, download + check))
PATCH
RUN bash -n /startapp.sh

# nginx carries a file capability for ports below 1024, and Linux refuses to run
# it in a container without that right. It needs none for a Unix socket. A plain
# copy leaves the capability behind.
RUN cp /opt/base/sbin/nginx /tmp/nginx && mv /tmp/nginx /opt/base/sbin/nginx
