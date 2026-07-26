#!/usr/bin/env bash
# Per-codespace setup. Has the secrets and the extended GITHUB_TOKEN.
set -euo pipefail

mkdir -p workspace

# Only /workspaces survives "Rebuild Container", so keep Claude's config there.
PERSIST=/workspaces/.persist/.claude
mkdir -p "$PERSIST"
if [ -e "$HOME/.claude" ] && [ ! -L "$HOME/.claude" ]; then
  cp -a "$HOME/.claude/." "$PERSIST/" 2>/dev/null || true
  rm -rf "$HOME/.claude"
fi
ln -sfn "$PERSIST" "$HOME/.claude"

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
