#!/usr/bin/env bash
# Tool installation. Runs during prebuilds too, if one is ever enabled.
set -euo pipefail

sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
  tmux ripgrep fd-find jq direnv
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
EOF
fi

cat > "$HOME/.tmux.conf" <<'EOF'
set -g mouse on
set -g history-limit 50000
set -g default-terminal "screen-256color"
set -g renumber-windows on
EOF
