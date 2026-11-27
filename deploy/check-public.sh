#!/usr/bin/env bash
set -euo pipefail
for host in trpg-chat.guyuemochen.tech dashboard.trpg-chat.guyuemochen.tech; do
  curl --fail --silent --show-error --retry 3 --max-time 15 "https://$host/" -o /dev/null
  status=$(curl --silent --show-error --retry 3 --max-time 15 -w '%{http_code}' -o /dev/null "https://$host/api/auth/me")
  test "$status" = 401
done
status=$(curl --silent --show-error --retry 3 --max-time 15 -w '%{http_code}' -o /dev/null \
  -H 'Accept: text/event-stream' 'https://trpg-chat.guyuemochen.tech/events?channelId=1')
test "$status" = 401
status=$(curl --silent --show-error --retry 3 --max-time 15 -w '%{http_code}' -o /dev/null \
  'https://trpg-chat.guyuemochen.tech/api/notifications')
test "$status" = 401
status=$(curl --silent --show-error --http1.1 --retry 3 --max-time 15 -w '%{http_code}' -o /dev/null \
  -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' \
  -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' 'https://trpg-chat.guyuemochen.tech/ws?channelId=1')
test "$status" = 401
curl --fail --silent --show-error --retry 3 --max-time 15 https://trpg-chat.guyuemochen.tech/download/ | grep -F '下载营火桌面端'
