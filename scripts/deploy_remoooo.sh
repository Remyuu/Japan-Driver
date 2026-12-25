#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FLUTTER_BIN="${FLUTTER_BIN:-/Users/remosama/development/flutter/bin/flutter}"
SSH_KEY="${SSH_KEY:-/Users/remosama/project/remoooo_com/remo_mac_ssh.pem}"
REMOTE="${REMOTE:-remo@remoooo.com}"
REMOTE_DIR="${REMOTE_DIR:-/srv/remoooo/wordpress/jp-driver}"
REMOTE_STATIC_INCLUDE="${REMOTE_STATIC_INCLUDE:-/etc/nginx/snippets/jp-driver-static.conf}"
FIREBASE_CONFIG="${FIREBASE_CONFIG:-$ROOT_DIR/.firebase-config.json}"

build_args=(--release --base-href /jp-driver/)
has_firebase_args=false

for arg in "$@"; do
  if [[ "$arg" == --dart-define* ]]; then
    has_firebase_args=true
    break
  fi
done

if [[ -f "$FIREBASE_CONFIG" ]]; then
  build_args+=(--dart-define-from-file="$FIREBASE_CONFIG")
elif [[ "$has_firebase_args" == false ]]; then
  echo "Missing Firebase config: $FIREBASE_CONFIG" >&2
  echo "Create it from .firebase-config.example.json before deploying." >&2
  exit 1
fi

python3 "$ROOT_DIR/scripts/generate_question_bank_manifest.py"
"$FLUTTER_BIN" build web "${build_args[@]}" "$@"

# The server refuses root logins, so remote steps go through passwordless sudo.
ssh -i "$SSH_KEY" "$REMOTE" "sudo -n install -d -o www-data -g www-data '$REMOTE_DIR'"
rsync -az --delete --no-owner --no-group --rsync-path="sudo -n -u www-data rsync" \
  -e "ssh -i $SSH_KEY" "$ROOT_DIR/build/web/" "$REMOTE:$REMOTE_DIR/"
ssh -i "$SSH_KEY" "$REMOTE" "sudo -n tee '$REMOTE_STATIC_INCLUDE' >/dev/null" \
  <"$ROOT_DIR/server/nginx-jp-driver-static.inc"
ssh -i "$SSH_KEY" "$REMOTE" sudo -n bash -s -- "$REMOTE_DIR" "$REMOTE_STATIC_INCLUDE" <<'REMOTE_SCRIPT'
set -euo pipefail
remote_dir="$1"
static_include="$2"
apps_conf="/etc/nginx/snippets/remoooo-apps.conf"

if ! grep -Fq "include $static_include;" "$apps_conf"; then
  cp "$apps_conf" "$apps_conf.backup-jp-driver-static-$(date +%Y%m%d%H%M%S)"
  sed -i "1i include $static_include;" "$apps_conf"
fi

chown -R www-data:www-data "$remote_dir"
/usr/sbin/nginx -t
/usr/sbin/nginx -s reload
REMOTE_SCRIPT
