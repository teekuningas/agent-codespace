#!/usr/bin/env bash
# Per-codespace setup. Runs once, with the extended GITHUB_TOKEN available.
set -euo pipefail

mkdir -p workspace

# Nothing persists Claude's login: a session is a whole codespace, so there is
# no rebuild to survive. Expect to run `claude` and log in once per session.
#
# Codespaces already sets user.name/user.email from the GitHub account, so
# only the preferences it does not set belong here.
git config --global init.defaultBranch main
git config --global pull.rebase true

echo "Ready.  get pnb docs"
