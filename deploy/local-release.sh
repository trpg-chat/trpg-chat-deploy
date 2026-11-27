#!/usr/bin/env bash
set -euo pipefail

repository=trpg-chat/trpg-chat-deploy
mode=${1:-}
case "$mode" in
  production)
    [[ $# == 2 && $2 =~ ^[1-9][0-9]*$ ]] || { echo 'Usage: local-release.sh production MERGED_PR_NUMBER' >&2; exit 2; }
    branch=main
    : "${K3S_HOST:?}" "${K3S_USER:?}" "${K3S_SSH_KEY:?}" "${K3S_KNOWN_HOSTS:?}"
    # Run production releases on one designated host, under the same account.
    exec 9>"${HOME}/.trpg-chat-production.lock"
    python3 -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX | fcntl.LOCK_NB)' || { echo 'Production release lock unavailable' >&2; exit 1; }
    ;;
  test)
    [[ $# == 2 ]] || { echo 'Usage: local-release.sh test OUTPUT.yaml' >&2; exit 2; }
    output=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")
    branch=dev
    ;;
  *) echo 'Expected production or test' >&2; exit 2 ;;
esac

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
git clone --quiet --branch "$branch" --single-branch "https://github.com/$repository.git" "$work/source"
cd "$work/source"
export IMAGE_NAMESPACE="ghcr.io/$repository" BUILD_NOTIFICATIONS=true RUNNER_TEMP="$work"
IMAGE_TAG=$(git rev-parse HEAD)
export IMAGE_TAG
check_release_pr() {
  gh api "repos/$repository/pulls/$1" > "$work/pr.json"
  jq -e --arg sha "$IMAGE_TAG" --arg repo "$repository" \
    '.merged and .base.ref=="main" and .head.ref=="dev" and .head.repo.full_name==$repo and .merge_commit_sha==$sha' "$work/pr.json" >/dev/null
}
if [[ $mode == production ]]; then
  check_release_pr "$2"
  git submodule update --init --recursive
  git clone --quiet https://github.com/trpg-chat/trpg-chat-notifications.git notifications
  git -C notifications checkout --quiet 6f82beed7e8fb9a2fdd218c79b2eb30cb5ef92d6
  export CHAT_URL=https://trpg-chat.guyuemochen.tech ADMIN_URL=https://dashboard.trpg-chat.guyuemochen.tech
else
  bash deploy/test-realtime-routing.sh
  for path in backend realtime apps/chat apps/admin notifications; do
    if [[ $path == notifications ]]; then url=https://github.com/trpg-chat/trpg-chat-notifications.git
    else url=$(git config -f .gitmodules --get "submodule.$path.url"); fi
    git clone --quiet --branch dev --single-branch --depth 1 "$url" "$path"
    echo "$path $(git -C "$path" rev-parse HEAD)"
  done
  export IMAGE_TAG="test-$IMAGE_TAG-$(basename "$work")"
  export CHAT_URL=https://test.trpg-chat.guyuemochen.tech ADMIN_URL=https://dashboard.test.trpg-chat.guyuemochen.tech
fi
export DESKTOP_RELEASE_BASE_URL=${DESKTOP_RELEASE_BASE_URL:-https://github.com/trpg-chat/trpg-chat-downloads/releases/latest/download}
bash deploy/build-images.sh
if [[ $mode == production ]]; then
  git fetch --quiet origin main
  [[ $(git rev-parse FETCH_HEAD) == "$IMAGE_TAG" ]] || { echo 'main advanced during the build' >&2; exit 1; }
  check_release_pr "$2"
  bash deploy/check-release-notice.sh "$work/pr.json"
  bash deploy/deploy.sh
  bash deploy/check-public.sh
else
  bash deploy/render-test.sh "$work/test.yaml"
  cp "$work/test.yaml" "$output"
fi
