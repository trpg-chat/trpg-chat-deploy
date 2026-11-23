#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
net=$(docker network create "trpg-proxy-check-$$")
created=()
cleanup() {
  if (( $? != 0 )) && [[ -n ${proxy:-} ]]; then docker logs "$proxy" >&2; fi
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
}
CONF
for component in backend realtime realtime-secondary notifications; do
  if [[ $component != backend ]]; then
    printf 'server { listen 8080; location / { return 200 "%s $arg_channelId:$arg_scope"; } }\n' "$component" > "$tmp/$component.conf"
  fi
  created+=("$(docker run -d --network "$net" --network-alias "$component.trpg-chat-test.svc.cluster.local" \
    -v "$tmp/$component.conf:/etc/nginx/conf.d/default.conf:ro" nginx:alpine)")
done
created+=("$(docker run -d --network "$net" -p 127.0.0.1::80 \
    -e NGINX_ENTRYPOINT_LOCAL_RESOLVERS=1 \
    -e 'NGINX_ENVSUBST_FILTER=^(NGINX_LOCAL_RESOLVERS|TRPG_UPSTREAM_SCHEME|TRPG_BACKEND_HOST|TRPG_REALTIME_HOST|TRPG_NOTIFICATIONS_HOST)$' \
    -e TRPG_UPSTREAM_SCHEME=http -e TRPG_BACKEND_HOST=backend.trpg-chat-test.svc.cluster.local \
    -e TRPG_NOTIFICATIONS_HOST=notifications.trpg-chat-test.svc.cluster.local \
    -e TRPG_REALTIME_HOST=realtime.trpg-chat-test.svc.cluster.local \
    -v "$PWD/deploy/nginx.conf:/etc/nginx/templates/default.conf.template:ro" nginx:alpine)")
proxy=${created[4]}
url="http://$(docker port "$proxy" 80)"
request() { curl --retry 3 --retry-delay 1 --retry-connrefused --max-time 12 -fsS "$url$1"; }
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
