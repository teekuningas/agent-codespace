#!/usr/bin/env bash
# Tool installation. Runs during prebuilds too, if one is ever enabled.
set -euo pipefail

sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
# mosh: the server half must live here, and it is the whole reason Tailscale
# earns its place — it survives phone sleep and cell<->wifi roaming, which the
# gh tunnel does not.
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
  tmux ripgrep fd-find jq direnv mosh
sudo rm -rf /var/lib/apt/lists/*
sudo ln -sf "$(command -v fdfind)" /usr/local/bin/fd

curl -fsSL https://claude.ai/install.sh | bash

# Appended after the interactive-shell guard in the stock .bashrc, so this only
# affects interactive shells.
if ! grep -q 'codespace-meta' "$HOME/.bashrc" 2>/dev/null; then
  cat >> "$HOME/.bashrc" <<'EOF'

# codespace-meta
export PATH="$HOME/.local/bin:/workspaces/codespace-meta/bin:$PATH"
. "$HOME/.nix-profile/etc/profile.d/nix.sh" 2>/dev/null || . /etc/profile.d/nix.sh 2>/dev/null || true
command -v direnv >/dev/null && eval "$(direnv hook bash)"
# Start in workspace/, but only when the shell opened at its default location.
if [ "$PWD" = "$HOME" ] || [ "$PWD" = /workspaces/codespace-meta ]; then
  cd /workspaces/codespace-meta/workspace 2>/dev/null || true
fi
# postStart's tailnet warning scrolls past in the creation log, so surface it
# where it is actually read. Socket check first so this cannot hang a shell.
if [ -S /var/run/tailscale/tailscaled.sock ] &&
   [ "$(tailscale status --json 2>/dev/null | jq -r '.BackendState // ""')" = "NeedsLogin" ]; then
  echo "tailscale: not logged in. See 'tailscale up' line in .devcontainer/post-start.sh"
fi
EOF
fi

cat > "$HOME/.tmux.conf" <<'EOF'
set -g mouse on
set -g history-limit 50000
set -g default-terminal "screen-256color"
set -g renumber-windows on
EOF
