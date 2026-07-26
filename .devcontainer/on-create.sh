#!/usr/bin/env bash
# Runs once at container creation, and during prebuilds — so everything here
# gets baked into the prebuilt image. Keep tool installation in this file.
set -euo pipefail

echo "==> apt packages"
sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
# Keep this list short — it is cold-boot time you pay for on every create.
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
  tmux \
  ripgrep \
  fd-find \
  jq \
  direnv
sudo rm -rf /var/lib/apt/lists/*

# Ubuntu ships fd as fdfind
sudo ln -sf "$(command -v fdfind)" /usr/local/bin/fd

echo "==> claude code"
curl -fsSL https://claude.ai/install.sh | bash

echo "==> shell integration"
BASHRC="$HOME/.bashrc"
if ! grep -q 'codespace-meta:bashrc' "$BASHRC" 2>/dev/null; then
  cat >> "$BASHRC" <<'EOF'

# --- codespace-meta:bashrc ---
export PATH="$HOME/.local/bin:/workspaces/codespace-meta/bin:$PATH"
# nix (single-user install)
if [ -e "$HOME/.nix-profile/etc/profile.d/nix.sh" ]; then
  . "$HOME/.nix-profile/etc/profile.d/nix.sh"
fi
command -v direnv >/dev/null && eval "$(direnv hook bash)"
# --- end codespace-meta:bashrc ---
EOF
fi

echo "==> tmux config"
cat > "$HOME/.tmux.conf" <<'EOF'
set -g mouse on
set -g history-limit 50000
set -g default-terminal "screen-256color"
set -g status-interval 5
set -g status-right '#{?client_prefix,#[reverse]PREFIX#[noreverse] ,}%H:%M'
# renumber windows when one closes
set -g renumber-windows on
EOF

echo "==> on-create done"
