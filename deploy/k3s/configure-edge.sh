#!/usr/bin/env bash
set -euo pipefail

namespace=trpg-chat
chat_host=trpg-chat.guyuemochen.tech
if [[ "${1:-}" == --test ]]; then
  namespace=trpg-chat-test
  chat_host=test.trpg-chat.guyuemochen.tech
  shift
fi
if [[ $# -gt 1 || "${1:-}" == -* ]]; then
  echo "Usage: $0 [--test] [acme-email]" >&2
  exit 2
fi
admin_host=dashboard.$chat_host
connection_var=${namespace//-/_}_connection
email_args=()
if [[ -n "${1:-}" ]]; then email_args=(--email "$1"); fi
here=$(cd -- "$(dirname -- "$0")" && pwd)
chat_ip=$(kubectl -n "$namespace" get service chat -o jsonpath='{.spec.clusterIP}')
admin_ip=$(kubectl -n "$namespace" get service admin -o jsonpath='{.spec.clusterIP}')
for ip in "$chat_ip" "$admin_ip"; do
  if [[ ! "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo 'Expected an IPv4 ClusterIP in each Service.' >&2
    exit 1
  fi
done

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
site=/etc/nginx/sites-enabled/$namespace.conf
webroot=/var/www/$namespace-acme
cert=/etc/letsencrypt/live/$namespace
mkdir -p "$webroot"
cat > "$work/http.conf" <<NGINX
map \$http_upgrade \$$connection_var {
    default upgrade;
    '' close;
}

server {
    listen 80;
    server_name $chat_host $admin_host;

    location /.well-known/acme-challenge/ {
        root $webroot;
        try_files \$uri =404;
    }

    location / {
        return 308 https://\$host\$request_uri;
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
    --cert-name "$namespace" -d "$chat_host" -d "$admin_host"
fi

cp "$work/http.conf" "$work/site.conf"
append_https() {
  sed -e "s/__HOST__/$1/g" -e "s/__UPSTREAM__/$2/g" \
    -e "s|__CERT_DIR__|$cert|g" -e "s/__CONNECTION__/$connection_var/g" \
    "$here/edge-nginx.conf" >> "$work/site.conf"
}
append_https "$chat_host" "$chat_ip"
append_https "$admin_host" "$admin_ip"
load_site "$work/site.conf"

mkdir -p /etc/letsencrypt/renewal-hooks/deploy
cat > "$work/reload-nginx" <<HOOK
#!/bin/sh
[ "\${RENEWED_LINEAGE##*/}" = "$namespace" ] || exit 0
systemctl reload nginx
HOOK
install -m 755 "$work/reload-nginx" "/etc/letsencrypt/renewal-hooks/deploy/$namespace-reload-nginx"
