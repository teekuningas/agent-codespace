#!/usr/bin/env bash
# Tool installation. Runs during prebuilds too, if one is ever enabled.
set -euo pipefail

sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
# tmux: not used by any script here, but a disconnect kills whatever is not
#   inside a multiplexer, so long work belongs in one. screen is not installed;
#   swap it in if you prefer.
# ripgrep, fd: what Claude reaches for to search a tree.
# jq: for `gh api` output and general JSON.
# direnv: `use flake` in a project's .envrc.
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

# No .tmux.conf, .vimrc or similar here. Personal config belongs in a dotfiles
# repository (github.com/settings/codespaces), which Codespaces applies to
# every codespace automatically, rather than being baked into this repo.
