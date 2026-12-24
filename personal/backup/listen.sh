#!/bin/sh
# Serve the web page only on a Unix socket. A reverse proxy that mounts
# /run/nginx decides who may open it.
set -eu
test "$WEB_LISTENING_PORT" = -1 && test "$VNC_LISTENING_PORT" = -1 || exit 1
chown app:app /run/nginx
rm -f /run/nginx/nginx.sock
printf '%s\n' 'listen unix:/var/run/nginx/nginx.sock default_server;' > /var/tmp/nginx/listen.conf
