#!/usr/bin/env bash
# Per-codespace setup. Runs once, with the extended GITHUB_TOKEN available.
set -euo pipefail

mkdir -p workspace

# Only /workspaces survives "Rebuild Container", so Claude's state lives there.
#
# Both halves must move together or not at all: ~/.claude holds the OAuth
# credentials (.credentials.json), ~/.claude.json holds project trust, MCP
# config and session state. Persisting only one leaves a codespace that is
# logged in but has forgotten every project, which reads as a broken install
# rather than as lost state.
#
# This buys exactly one scenario — Rebuild Container, which happens whenever
# devcontainer.json changes. A delete/recreate wipes /workspaces too.
#
# Symlinking a file is only safe because Claude writes through the link rather
# than replacing it with a rename(); verified, but worth re-checking if a
# future version starts losing settings across rebuilds.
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
