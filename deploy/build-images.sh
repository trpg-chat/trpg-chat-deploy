#!/usr/bin/env bash
set -euo pipefail
if [[ ! -f realtime/pom.xml ]]; then
  echo 'The realtime submodule must reference a released service revision.' >&2
  exit 1
fi
printf '%s' "$GHCR_TOKEN" | docker login ghcr.io --username "$GITHUB_ACTOR" --password-stdin
image_namespace="ghcr.io/${GITHUB_REPOSITORY,,}"
echo "IMAGE_NAMESPACE=$image_namespace" >> "$GITHUB_ENV"
source_label="org.opencontainers.image.source=$GITHUB_SERVER_URL/$GITHUB_REPOSITORY"
docker buildx build --push --platform linux/amd64 --label "$source_label" \
  --tag "$image_namespace-backend:${IMAGE_TAG:-$GITHUB_SHA}" --metadata-file "$RUNNER_TEMP/trpg-backend.json" backend
docker buildx build --push --platform linux/amd64 --label "$source_label" \
  --tag "$image_namespace-realtime:${IMAGE_TAG:-$GITHUB_SHA}" --metadata-file "$RUNNER_TEMP/trpg-realtime.json" realtime
if [[ ${BUILD_NOTIFICATIONS:-false} == true ]]; then
  docker buildx build --push --platform linux/amd64 --label "$source_label" \
    --tag "$image_namespace-notifications:${IMAGE_TAG:-$GITHUB_SHA}" --metadata-file "$RUNNER_TEMP/trpg-notifications.json" notifications
fi
docker buildx build --push --platform linux/amd64 --label "$source_label" \
  --tag "$image_namespace-chat:${IMAGE_TAG:-$GITHUB_SHA}" --metadata-file "$RUNNER_TEMP/trpg-chat.json" \
  --file deploy/frontend.Dockerfile --target chat --build-arg APP=chat \
  --build-arg "VITE_ADMIN_URL=$ADMIN_URL" --build-arg "VITE_NOTIFICATIONS=${BUILD_NOTIFICATIONS:-false}" \
  --build-arg DESKTOP_DOWNLOAD_URL --build-arg DESKTOP_RELEASE_BASE_URL .
docker buildx build --push --platform linux/amd64 --label "$source_label" \
  --tag "$image_namespace-admin:${IMAGE_TAG:-$GITHUB_SHA}" --metadata-file "$RUNNER_TEMP/trpg-admin.json" \
  --file deploy/frontend.Dockerfile --target runtime --build-arg APP=admin \
  --build-arg "VITE_CHAT_URL=$CHAT_URL" .
