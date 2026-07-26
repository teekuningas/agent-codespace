#!/usr/bin/env bash
# Runs once per codespace (not during prebuilds). Has access to secrets and
# the extended GITHUB_TOKEN, so repo cloning and auth setup belong here.
set -euo pipefail

PERSIST=/workspaces/.persist
mkdir -p "$PERSIST"

# Only /workspaces survives a "Rebuild Container". Keep Claude's config,
# credentials and session history there so a rebuild doesn't lose them.
link_persistent() {
  local name="$1" target="$PERSIST/$1" link="$HOME/$1"
  mkdir -p "$target"
  if [ -e "$link" ] && [ ! -L "$link" ]; then
    cp -a "$link/." "$target/" 2>/dev/null || true
    rm -rf "$link"
  fi
  ln -sfn "$target" "$link"
}
link_persistent .claude

echo "==> git identity"
git config --global init.defaultBranch main
git config --global pull.rebase true
if [ -n "${GIT_AUTHOR_NAME:-}" ]; then
  git config --global user.name "$GIT_AUTHOR_NAME"
fi
if [ -n "${GIT_AUTHOR_EMAIL:-}" ]; then
  git config --global user.email "$GIT_AUTHOR_EMAIL"
fi

echo "==> auth check"
if [ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]; then
  echo "    claude: using CLAUDE_CODE_OAUTH_TOKEN"
elif [ -n "${ANTHROPIC_API_KEY:-}" ]; then
  echo "    claude: using ANTHROPIC_API_KEY"
else
  echo "    WARNING: no Claude credentials found. Set CLAUDE_CODE_OAUTH_TOKEN or"
  echo "    ANTHROPIC_API_KEY at https://github.com/settings/codespaces, then"
  echo "    stop and restart this codespace. Or run 'claude' and use /login."
fi

# cwd is the workspace folder during lifecycle commands.
# A clone failure must not fail creation — the codespace is still usable, and
# you can fix repos.txt and re-run `sync-repos` by hand.
echo "==> cloning repos"
bash bin/sync-repos || echo "    WARNING: some repos did not sync (see above)"

echo
echo "Ready. Start work with:  work"
