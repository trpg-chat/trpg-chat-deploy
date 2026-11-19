#!/usr/bin/env bash
set -euo pipefail

email_args=()
if [[ -n "${1:-}" ]]; then email_args=(--email "$1"); fi
here=$(cd -- "$(dirname -- "$0")" && pwd)
chat_ip=$(kubectl -n trpg-chat get service chat -o jsonpath='{.spec.clusterIP}')
admin_ip=$(kubectl -n trpg-chat get service admin -o jsonpath='{.spec.clusterIP}')
for ip in "$chat_ip" "$admin_ip"; do
  if [[ ! "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo 'Expected an IPv4 ClusterIP in each Service.' >&2
    exit 1
  fi
done

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
site=/etc/nginx/sites-enabled/trpg-chat.conf
webroot=/var/www/trpg-chat-acme
cert=/etc/letsencrypt/live/trpg-chat
mkdir -p "$webroot"
cat > "$work/http.conf" <<'NGINX'
map $http_upgrade $trpg_chat_connection {
    default upgrade;
    '' close;
}

server {
    listen 80;
    server_name trpg-chat.guyuemochen.tech dashboard.trpg-chat.guyuemochen.tech;

    location /.well-known/acme-challenge/ {
        root /var/www/trpg-chat-acme;
        try_files $uri =404;
    }

    location / {
        return 308 https://$host$request_uri;
    }
}
NGINX

load_site() {
  if [[ -f "$site" ]]; then cp -L -- "$site" "$work/previous.conf"; fi
  install -m 644 "$1" "$site"
  if ! nginx -t || ! systemctl reload nginx; then
    if [[ -f "$work/previous.conf" ]]; then
      install -m 644 "$work/previous.conf" "$site"
    else
      rm -f -- "$site"
    fi
    return 1
  fi
}

if [[ ! -s "$cert/fullchain.pem" || ! -s "$cert/privkey.pem" ]]; then
  load_site "$work/http.conf"
  certbot certonly --non-interactive --agree-tos ${email_args[@]+"${email_args[@]}"} --webroot -w "$webroot" \
    --cert-name trpg-chat -d trpg-chat.guyuemochen.tech -d dashboard.trpg-chat.guyuemochen.tech
fi

cp "$work/http.conf" "$work/site.conf"
sed -e 's/__HOST__/trpg-chat.guyuemochen.tech/g' -e "s/__UPSTREAM__/$chat_ip/g" "$here/edge-nginx.conf" >> "$work/site.conf"
sed -e 's/__HOST__/dashboard.trpg-chat.guyuemochen.tech/g' -e "s/__UPSTREAM__/$admin_ip/g" "$here/edge-nginx.conf" >> "$work/site.conf"
load_site "$work/site.conf"

mkdir -p /etc/letsencrypt/renewal-hooks/deploy
cat > "$work/reload-nginx" <<'HOOK'
#!/bin/sh
[ "${RENEWED_LINEAGE##*/}" = trpg-chat ] || exit 0
systemctl reload nginx
HOOK
install -m 755 "$work/reload-nginx" /etc/letsencrypt/renewal-hooks/deploy/trpg-chat-reload-nginx
