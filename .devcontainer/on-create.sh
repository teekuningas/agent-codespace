#!/usr/bin/env bash
# Tool installation. Runs once, before the repo is available.
set -euo pipefail

sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
# tmux: nothing here calls it, but a disconnect kills whatever is not inside a
#   multiplexer. Swap in screen if you prefer.
# ripgrep, fd: what Claude reaches for to search a tree.
# jq, direnv: `gh api` output; `use flake` in a project's .envrc.
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
  tmux ripgrep fd-find jq direnv
sudo rm -rf /var/lib/apt/lists/*
sudo ln -sf "$(command -v fdfind)" /usr/local/bin/fd

curl -fsSL https://claude.ai/install.sh | bash

# Appended after the interactive-shell guard in the stock .bashrc, so this only
# affects interactive shells.
if ! grep -q 'agent-codespace' "$HOME/.bashrc" 2>/dev/null; then
  cat >> "$HOME/.bashrc" <<'EOF'

# agent-codespace
export PATH="$HOME/.local/bin:/workspaces/agent-codespace/bin:$PATH"
. "$HOME/.nix-profile/etc/profile.d/nix.sh" 2>/dev/null || . /etc/profile.d/nix.sh 2>/dev/null || true
command -v direnv >/dev/null && eval "$(direnv hook bash)"
# Start in workspace/, but only when the shell opened at its default location.
if [ "$PWD" = "$HOME" ] || [ "$PWD" = /workspaces/agent-codespace ]; then
  cd /workspaces/agent-codespace/workspace 2>/dev/null || true
fi
EOF
fi
