#!/usr/bin/env bash
set -euo pipefail

version=${MANUAL_MAINTENANCE_VERSION:-}
if [[ "${GITHUB_EVENT_NAME:-}" == pull_request ]]; then
  label=$(jq -er '[.pull_request.labels[].name | select(startswith("maintenance:"))]
    | if length > 1 then error("Use one maintenance:<version> label") else .[0] // "" end' "$GITHUB_EVENT_PATH")
  if [[ -z "$label" ]]; then exit 0; fi
  version=${label#maintenance:}
elif [[ -z "$version" ]]; then
  exit 0
fi

if [[ ! "$version" =~ ^[a-zA-Z0-9][a-zA-Z0-9._+-]{0,63}$ ]]; then
  echo 'The maintenance label or input needs a valid project version.' >&2
  exit 1
fi

status=$(curl --silent --show-error --retry 3 --max-time 15 --write-out '%{http_code}' --output /dev/null \
  --get --data-urlencode "version=$version" 'https://trpg-chat.guyuemochen.tech/api/announcements/deployment-ready')
if [[ "$status" != 204 ]]; then
  echo 'Publish the matching version announcement in the admin console before deploying.' >&2
  exit 1
fi
