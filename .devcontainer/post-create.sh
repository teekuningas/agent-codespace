#!/usr/bin/env bash
# Per-codespace setup. Runs once, with the extended GITHUB_TOKEN available.
set -euo pipefail

mkdir -p workspace

# Rebuild Container wipes everything outside /workspaces, so Claude's state
# lives there. Both halves or neither: ~/.claude holds the credentials,
# ~/.claude.json holds project trust and MCP config, and persisting one without
# the other gives a codespace that is logged in but has forgotten every project.
#
# Symlinking a file works only because Claude writes through the link instead of
# renaming over it. Recheck that if settings ever start vanishing on rebuild.
PERSIST=/workspaces/.persist
mkdir -p "$PERSIST"

for item in .claude .claude.json; do
  target="$PERSIST/$item"
  # First run only: adopt whatever the image/installer left in $HOME.
  if [ -e "$HOME/$item" ] && [ ! -L "$HOME/$item" ]; then
    rm -rf "$target"
    mv "$HOME/$item" "$target"
  fi
  ln -sfn "$target" "$HOME/$item"
done

# Codespaces already sets user.name/user.email from the GitHub account, so
# only the preferences it does not set belong here.
git config --global init.defaultBranch main
git config --global pull.rebase true

echo "Ready.  get pnb docs"
