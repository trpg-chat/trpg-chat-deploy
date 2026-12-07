#!/usr/bin/env bash
set -euo pipefail
umask 077

directory=$(cd -- "$(dirname -- "$0")" && pwd)
public_key=${1:?Provide the test GitHub Actions SSH public key file}
ssh-keygen -l -f "$public_key" > /dev/null
read -r key_type key_body _ < "$public_key"

account=trpg-test-deploy
home=/home/$account
namespace=trpg-chat-test
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

kubectl apply -f "$directory/test-chat-rbac.yaml"
kubectl -n "$namespace" wait secret/github-test-chat-token --for=jsonpath='{.data.token}' --timeout=30s > /dev/null
kubectl config view --minify --flatten --raw -o jsonpath='{.clusters[0]}' > "$work/cluster.json"
kubectl -n "$namespace" get secret github-test-chat-token -o json > "$work/token.json"
python3 - "$work" "$namespace" > "$work/kubeconfig" << 'PY'
import base64
import json
from pathlib import Path
import sys

work = Path(sys.argv[1])
cluster = json.loads((work / 'cluster.json').read_text())
secret = json.loads((work / 'token.json').read_text())
token = base64.b64decode(secret['data']['token']).decode()
json.dump({
    'apiVersion': 'v1',
    'kind': 'Config',
    'clusters': [cluster],
    'users': [{'name': 'test-chat', 'user': {'token': token}}],
    'contexts': [{'name': 'test-chat', 'context': {
        'cluster': cluster['name'], 'user': 'test-chat', 'namespace': sys.argv[2],
    }}],
    'current-context': 'test-chat',
}, sys.stdout)
PY

if ! id -u "$account" > /dev/null 2>&1; then
  useradd --home-dir "$home" --create-home --user-group --shell /bin/bash "$account"
fi
install -d -m 0700 -o "$account" -g "$account" "$home/.ssh" "$home/.kube"
install -m 0755 "$directory/test-chat-rollout.sh" /usr/local/bin/trpg-test-chat-rollout
install -m 0600 -o "$account" -g "$account" "$work/kubeconfig" "$home/.kube/config"
printf 'restrict,command="/usr/local/bin/trpg-test-chat-rollout" %s %s\n' "$key_type" "$key_body" > "$work/authorized_keys"
install -m 0600 -o "$account" -g "$account" "$work/authorized_keys" "$home/.ssh/authorized_keys"

ssh_config=/etc/ssh/sshd_config.d/90-trpg-test-chat.conf
cat > "$work/sshd.conf" << 'SSH'
Match User trpg-test-deploy
    PubkeyAuthentication yes
    AuthenticationMethods publickey
    PasswordAuthentication no
    KbdInteractiveAuthentication no
    PermitTTY no
SSH
if ! cmp -s "$work/sshd.conf" "$ssh_config"; then
  if [[ -f "$ssh_config" ]]; then cp -p "$ssh_config" "$work/previous-sshd.conf"; fi
  install -m 0644 "$work/sshd.conf" "$ssh_config"
  if ! /usr/sbin/sshd -t || ! systemctl reload ssh.service; then
    if [[ -f "$work/previous-sshd.conf" ]]; then
      mv "$work/previous-sshd.conf" "$ssh_config"
    else
      rm -f -- "$ssh_config"
    fi
    exit 1
  fi
fi
