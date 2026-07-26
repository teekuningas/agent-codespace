# codespace-meta

A throwaway dev sandbox for working from a phone. Creates a GitHub Codespace
with nix, standard unix tooling and Claude Code, then clones the repos listed
in [`repos.txt`](repos.txt) as siblings under `/workspaces`.

```
/workspaces/
├── codespace-meta/   <- this repo (the codespace is created from it)
├── docs/
├── pnb/
└── .persist/         <- survives "Rebuild Container"; holds ~/.claude
```

No submodules: the repos are independent clones, added or removed by editing
`repos.txt`.

## One-time setup

1. **Credentials.** At <https://github.com/settings/codespaces> add a secret and
   grant it to this repo:
   - `CLAUDE_CODE_OAUTH_TOKEN` — for a Pro/Max subscription. Generate it on a
     machine with a browser: `claude setup-token`, then copy the printed token.
   - or `ANTHROPIC_API_KEY` — for pay-per-token API billing.

   Optionally also `GIT_AUTHOR_NAME` and `GIT_AUTHOR_EMAIL`.

2. **Prebuild** (optional but worth it). Repo Settings → Codespaces → Set up
   prebuild, on `main`. Without it, first boot takes several minutes while nix
   and the apt packages install; with it, well under a minute.

3. **Phone client.** Install a terminal with `gh`:
   - Android: Termux → `pkg install gh`
   - iOS: Blink Shell, or use the browser editor at `github.dev`

## Daily use

Create or resume a codespace:

```sh
gh codespace create -r teekuningas/codespace-meta \
  --idle-timeout 240m \
  --retention-period 72h \
  -m standardLinux32gb        # 4-core; omit for the cheaper 2-core

gh codespace ssh              # picks from a list if you have several
gh codespace list             # what exists, and whether it's running
gh codespace stop             # stop paying for it now rather than at timeout
```

Then inside it:

```sh
work            # attach to the persistent tmux session
work pnb        # a second session, starting in /workspaces/pnb
```

Run Claude inside tmux, always. Detach with `Ctrl-b d`, close your phone, come
back later and `gh codespace ssh` → `work` puts you back exactly where you were.

Handy tmux keys: `Ctrl-b c` new window, `Ctrl-b n`/`p` next/prev window,
`Ctrl-b d` detach, `Ctrl-b [` scroll back (`q` to exit scroll).

## Adding a repo

Edit `repos.txt`, then:

```sh
sync-repos
```

No rebuild needed. Repos outside the `teekuningas` account additionally need an
entry under `customizations.codespaces.repositories` in
[`.devcontainer/devcontainer.json`](.devcontainer/devcontainer.json), and that
*does* require a new codespace — permission changes only apply to codespaces
created after the change is committed.

## Things that will bite you

**Idle timeout.** A codespace stops after its idle timeout (default 30 min, max
240 min, set with `--idle-timeout` at creation or in your personal settings).
Terminal *output* counts as activity, so a Claude session that is actively
printing keeps it alive — but a task that goes quiet does not. The container
disk survives a stop, so you resume rather than start over.

Note this is about the *codespace*, not your connection: tmux means your phone
screen going off, the SSH session dropping, or the browser tab closing costs
you nothing. Detached tmux keeps running.

**Billing.** You are billed for wall-clock time the codespace is *running*, not
time you are using it — so a 240 min idle timeout can quietly bill four hours
for ten minutes of work. Stop it explicitly when done: `gh codespace stop`.
Machine size multiplies the rate: 4-core burns the monthly allowance twice as
fast as 2-core. Stopped codespaces still cost a little for storage.

**Rebuild vs. stop.** Stop/start keeps the whole disk, including `/nix`.
"Rebuild Container" wipes everything outside `/workspaces` — which is why
`~/.claude` is symlinked into `/workspaces/.persist`.

**Auto-deletion.** A codespace is *not* deleted just for being untouched for a
day — it stops, and stays on disk. Deletion happens after the retention period
has elapsed *while stopped*, and reopening resets that clock. The default is 30
days; the range is 0–30, set per codespace at creation with
`--retention-period` (the gh flag takes a duration such as `24h` or `72h`; the
web UI takes whole days). `0` deletes the codespace the moment it stops, which
is maximally tidy and will eventually eat uncommitted work — `72h` is a saner
"cleans itself up" setting. You can also change the default for all new
codespaces at <https://github.com/settings/codespaces>.

Either way: commit and push often. This is a sandbox, not storage.

## Nix

Installed single-user (no systemd in the container), with flakes enabled.
`direnv` is installed, so a repo with a `.envrc` containing `use flake` works;
run `direnv allow` once per repo.
