#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
net=$(docker network create "trpg-proxy-check-$$")
created=()
cleanup() {
  if (( $? != 0 )); then
    for container in "${created[@]}"; do docker logs "$container" >&2; done
  fi
  if (("${#created[@]}")); then docker rm -f "${created[@]}" >/dev/null; fi
  docker network rm "$net" >/dev/null
  rm -f "$tmp"/*.conf
  rmdir "$tmp"
}
trap cleanup EXIT
cat > "$tmp/backend.conf" <<'CONF'
map "$arg_channelId:$arg_scope" $pool {
    "42:" secondary;
    default default;
}
server {
    listen 8080;
    location = /internal/realtime-route {
        if ($arg_channelId = 500) { return 500; }
        add_header X-Realtime-Pool $pool;
        return 204;
    }
    location / {
        return 200 "backend $request_method $request_uri";
    }
}
CONF
for component in backend realtime realtime-secondary notifications; do
  if [[ $component != backend ]]; then
    printf 'server { listen 8080; location / { return 200 "%s $arg_channelId:$arg_scope"; } }\n' "$component" > "$tmp/$component.conf"
  fi
  created+=("$(docker run -d --network "$net" --network-alias "$component.trpg-chat-test.svc.cluster.local" \
    -v "$tmp/$component.conf:/etc/nginx/conf.d/default.conf:ro" nginx:alpine)")
done
for config in nginx.conf admin-nginx.conf; do
  created+=("$(docker run -d --network "$net" -p 127.0.0.1::80 \
      -e NGINX_ENTRYPOINT_LOCAL_RESOLVERS=1 \
      -e 'NGINX_ENVSUBST_FILTER=^(NGINX_LOCAL_RESOLVERS|TRPG_UPSTREAM_SCHEME|TRPG_BACKEND_HOST|TRPG_REALTIME_HOST|TRPG_NOTIFICATIONS_HOST|TRPG_PROXY_KEY)$' \
      -e TRPG_UPSTREAM_SCHEME=http -e TRPG_BACKEND_HOST=backend.trpg-chat-test.svc.cluster.local \
      -e TRPG_NOTIFICATIONS_HOST=notifications.trpg-chat-test.svc.cluster.local \
      -e TRPG_REALTIME_HOST=realtime.trpg-chat-test.svc.cluster.local \
      -e TRPG_PROXY_KEY= \
      -v "$PWD/deploy/login-nginx.conf:/etc/nginx/templates/login.conf.template:ro" \
      -v "$PWD/deploy/$config:/etc/nginx/templates/default.conf.template:ro" nginx:alpine)")
done
proxy=${created[4]}
url="http://$(docker port "$proxy" 80)"
admin_url="http://$(docker port "${created[5]}" 80)"
request() { curl --retry 3 --retry-delay 1 --retry-connrefused --max-time 12 -fsS "$url$1"; }
status() { curl --path-as-is --max-time 12 -sS -o /dev/null -w '%{http_code}' "$@"; }
docker exec "$proxy" nginx -t
[[ $(request '/events?channelId=42') == 'realtime-secondary 42:' ]]
[[ $(request '/events?channelId=42&scope=unread') == 'realtime 42:unread' ]]
[[ $(request '/events?channelId=1') == 'realtime 1:' ]]
[[ $(request '/events?channelId=500') == 'realtime 500:' ]]
[[ $(curl --max-time 12 -sS -o /dev/null -w '%{http_code}' "$url/__realtime_route") == 404 ]]
[[ $(request '/api/notifications') == 'notifications :' ]]
docker stop "${created[2]}" >/dev/null
[[ $(request '/events?channelId=42') == 'realtime 42:' ]]
echo 'Nginx placement, account scope, internal lookup, and fallback passed'

docker exec "${created[5]}" nginx -t
[[ $(request '/api/servers') == 'backend GET /api/servers' ]]
[[ $(request '/api/announcements/deployment-ready?version=0.2.0') == 'backend GET /api/announcements/deployment-ready?version=0.2.0' ]]
for path in /api/admin /api/admin/ /api/admin/users /api/admin%3Btag/users; do
  [[ $(status "$url$path") == 404 ]]
done
[[ $(status -X PATCH "$url/api/admin/users/1") == 404 ]]

[[ $(status "$admin_url/") == 200 ]]
[[ $(curl --max-time 12 -fsS "$admin_url/api/admin/users?q=a;b") == 'backend GET /api/admin/users?q=a;b' ]]
[[ $(curl --max-time 12 -fsS "$admin_url/api/auth/me") == 'backend GET /api/auth/me' ]]
for action in login logout; do
  [[ $(curl --max-time 12 -fsS -X POST "$admin_url/api/auth/$action") == "backend POST /api/auth/$action" ]]
done
for path in /api /api/servers /api/notifications /api/auth/register /api/auth/forgot /api/auth/reset /api/auth/me/extra /events /ws /__realtime_route /internal/realtime-route; do
  [[ $(status "$admin_url$path") == 404 ]]
done
echo 'Chat and admin API routing passed'
