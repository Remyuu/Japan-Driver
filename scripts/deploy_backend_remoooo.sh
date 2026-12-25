#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SSH_KEY="${SSH_KEY:-/Users/remosama/project/remoooo_com/remo_mac_ssh.pem}"
REMOTE="${REMOTE:-remo@remoooo.com}"
FIREBASE_CONFIG="${FIREBASE_CONFIG:-$ROOT_DIR/.firebase-config.json}"
REMOTE_ROOT="${REMOTE_ROOT:-/srv/remoooo/jp-driver-api}"

if [[ ! -f "$FIREBASE_CONFIG" ]]; then
  echo "Missing Firebase config: $FIREBASE_CONFIG" >&2
  exit 1
fi

project_id="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["FIREBASE_PROJECT_ID"])' "$FIREBASE_CONFIG")"

# With a wrong path the backend would start with an empty database.
if ! ssh -i "$SSH_KEY" "$REMOTE" "sudo -n test -f '$REMOTE_ROOT/data/jp_driver.sqlite3'"; then
  echo "No database at $REMOTE:$REMOTE_ROOT/data" >&2
  exit 1
fi

# The server refuses root logins, so remote steps go through passwordless sudo.
rsync -az --delete --no-owner --no-group --exclude '__pycache__' \
  --rsync-path="sudo -n rsync" \
  -e "ssh -i $SSH_KEY" "$ROOT_DIR/server/" "$REMOTE:$REMOTE_ROOT/source/"

ssh -i "$SSH_KEY" "$REMOTE" sudo -n bash -s -- "$REMOTE_ROOT" "$project_id" <<'REMOTE_SCRIPT'
set -euo pipefail
remote_root="$1"
project_id="$2"
name="jp-driver-api"
version="$(date +%Y%m%d%H%M%S)"
options=(
  --read-only
  --tmpfs /tmp:rw,nosuid,nodev,noexec,size=64m
  --cap-drop ALL
  --security-opt no-new-privileges:true
  --memory 256m
  --memory-swap 512m
  --cpus 0.5
  -e "FIREBASE_PROJECT_ID=$project_id"
)

docker build -t "$name:$version" "$remote_root/source"
docker run --rm "${options[@]}" "$name:$version" \
  python -m unittest -v test_app.py

# A copy of the file would miss the changes that are still in its -wal file.
install -d -m 700 "$remote_root/backups"
docker run --rm "${options[@]}" \
  -v "$remote_root/data:/data" \
  -v "$remote_root/backups:/backups" \
  "$name:$version" python -c '
import sqlite3, sys

source = sqlite3.connect("/data/jp_driver.sqlite3")
backup = sqlite3.connect(sys.argv[1])
source.backup(backup)
assert backup.execute("PRAGMA integrity_check").fetchone() == ("ok",)
users = backup.execute("SELECT COUNT(*) FROM user_progress").fetchone()[0]
print(f"Backed up the progress of {users} users to {sys.argv[1]}")
' "/backups/jp_driver-$version.sqlite3"

is_healthy() {
  for _ in $(seq 1 20); do
    if curl -fsS http://127.0.0.1:8092/health >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  return 1
}

# The stopped container stays until the next deployment, to go back to it.
docker rm "$name-previous" >/dev/null 2>&1 || true
docker rename "$name" "$name-previous"
docker stop "$name-previous" >/dev/null
if docker run -d \
  --name "$name" \
  --restart unless-stopped \
  "${options[@]}" \
  --log-driver json-file \
  --log-opt max-size=10m \
  --log-opt max-file=3 \
  -p 127.0.0.1:8092:8080 \
  -v "$remote_root/data:/data" \
  "$name:$version" && is_healthy; then
  docker tag "$name:$version" "$name:latest"
else
  echo "The new version does not start. Going back to the previous one." >&2
  docker logs --tail 50 "$name" >&2 || true
  docker rm -f "$name" >/dev/null 2>&1 || true
  docker rename "$name-previous" "$name"
  docker start "$name" >/dev/null
  exit 1
fi
REMOTE_SCRIPT

curl -fsS https://remoooo.com/jp-driver-api/health
printf '\nBackend deployed successfully.\n'
