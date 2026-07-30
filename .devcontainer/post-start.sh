#!/usr/bin/env bash
# Runs on every container start, including stop->start.
#
# The Tailscale feature starts tailscaled from a container entrypoint, so this
# is a safety net rather than the primary mechanism. It never authenticates:
# that is a one-time manual step per codespace (see README "Tailscale").
set -uo pipefail

# post-create symlinks these into /workspaces/.persist so they survive Rebuild
# Container. A program that saves by writing a temp file and rename()ing it
# over the target would replace the symlink with a regular file and silently
# stop persisting — you would only find out after a rebuild, by being logged
# out. Cheap to check, so check every start.
for item in .claude .claude.json; do
  if [ -e "$HOME/$item" ] && [ ! -L "$HOME/$item" ]; then
    echo "WARNING: ~/$item is no longer a symlink into /workspaces/.persist;"
    echo "  it will NOT survive Rebuild Container. Re-run post-create.sh."
  fi
done

SOCK=/var/run/tailscale/tailscaled.sock

# Reuse the feature's own start script rather than reimplementing the mknod,
# umask and setsid dance it does.
if [ ! -S "$SOCK" ] && [ -x /usr/local/sbin/tailscaled-devcontainer-start ]; then
  echo "tailscaled not running after entrypoint; starting it."
  sudo --non-interactive /usr/local/sbin/tailscaled-devcontainer-start || true
fi

for _ in $(seq 50); do
  [ -S "$SOCK" ] && break
  sleep 0.1
done

if [ ! -S "$SOCK" ]; then
  echo "WARNING: tailscaled is not running. Tailnet access is unavailable."
  echo "  Logs: /var/log/tailscaled.log"
  exit 0
fi

# tailscaled authorises clients by the calling uid, not by socket permissions —
# the socket is 0666 (the feature runs it under umask 0) and unprivileged calls
# still fail with "checkprefs access denied". Granting operator once per start
# is what actually makes `tailscale up/status/ping` work as this user; it is
# idempotent and cheap.
sudo --non-interactive tailscale set --operator="$USER" 2>/dev/null ||
  echo "WARNING: could not set tailscale operator; use 'sudo tailscale ...'"

state=$(tailscale status --json 2>/dev/null | jq -r '.BackendState // "Unknown"')
echo "tailscale: $state"

# Persisted node state lives in the tailscale-<devcontainerId> volume, which
# survives stop/start and Rebuild Container. So NeedsLogin here normally means
# a freshly created codespace, not a lost session.
if [ "$state" = "NeedsLogin" ] || [ "$state" = "Stopped" ]; then
  cat <<'EOF'
  Not on the tailnet yet. Authenticate once, then it persists:

    tailscale up --advertise-tags=tag:codespace --hostname=codespace-meta \
                 --ssh --accept-dns=false --accept-routes=false

  Open the printed URL in a browser (add --qr for a scannable code).
EOF
fi
