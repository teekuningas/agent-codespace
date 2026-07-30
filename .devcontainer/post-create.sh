#!/usr/bin/env bash
# Per-codespace setup. Has the secrets and the extended GITHUB_TOKEN.
set -euo pipefail

mkdir -p workspace

# Only /workspaces survives "Rebuild Container", so keep Claude's state there.
#
# Both halves must move together or not at all: ~/.claude holds the OAuth
# credentials (.credentials.json), while ~/.claude.json holds project trust,
# MCP config and session state. Persisting only the directory — as this script
# used to — leaves you authenticated after a rebuild but with every project
# forgotten, which looks like a broken install rather than lost state.
#
# Nothing here helps a delete/recreate (that wipes /workspaces too); it buys
# exactly one scenario, Rebuild Container, which is the one we actually hit
# whenever devcontainer.json changes.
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

git config --global init.defaultBranch main
git config --global pull.rebase true
if [ -n "${GIT_AUTHOR_NAME:-}" ]; then
  git config --global user.name "$GIT_AUTHOR_NAME"
fi
if [ -n "${GIT_AUTHOR_EMAIL:-}" ]; then
  git config --global user.email "$GIT_AUTHOR_EMAIL"
fi

if [ -z "${CLAUDE_CODE_OAUTH_TOKEN:-}${ANTHROPIC_API_KEY:-}" ]; then
  echo "WARNING: no Claude credentials. Add a secret at"
  echo "https://github.com/settings/codespaces and grant it to this repo."
fi

echo "Ready.  get pnb docs   then   tmux"
