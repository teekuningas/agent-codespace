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

1. **Credentials.** These are *account* settings, not repository settings:

   <https://github.com/settings/codespaces> → "Codespaces secrets" → New secret.

   Each secret needs **Repository access** granted to `codespace-meta`
   explicitly, or it will not be injected.

   - `CLAUDE_CODE_OAUTH_TOKEN` — for a Pro/Max subscription. Generate it on a
     machine with a browser: `claude setup-token`, then copy the printed token.
   - or `ANTHROPIC_API_KEY` — for pay-per-token API billing.

   Optionally also `GIT_AUTHOR_NAME` and `GIT_AUTHOR_EMAIL`.

   The same page also holds the **defaults** worth setting once so you don't
   need flags on every create: idle timeout `60 minutes`, retention `1 day`,
   and your region.

   Don't confuse it with the repo's own
   `Settings → Codespaces` page, which contains prebuild configuration and
   nothing else.

2. **Prebuild — leave it off.** See [Cost](#cost) for why, and for the exact
   minimum-cost settings if you later decide the cold boot is too slow.

3. **Phone client.** Install a terminal with `gh`:
   - Android: Termux → `pkg install gh`
   - iOS: Blink Shell, or use the browser editor at `github.dev`

## Daily use

Create or resume a codespace:

```sh
# The cheap default: smallest machine, short leash, cleans itself up.
gh codespace create -r teekuningas/codespace-meta \
  --idle-timeout 60m \
  --retention-period 24h

gh codespace ssh              # picks from a list if you have several
gh codespace list             # what exists, and whether it's running
gh codespace stop             # stop paying now rather than at the timeout
```

Scale up only when a particular job needs it — it is a per-codespace choice,
nothing here needs changing:

```sh
# -m standardLinux32gb  = 4-core, twice the hourly rate
# --idle-timeout 240m   = for a long job that may go quiet
gh codespace create -r teekuningas/codespace-meta \
  -m standardLinux32gb \
  --idle-timeout 240m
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

## Cost

Prices as of July 2026, US list — check
[the billing docs](https://docs.github.com/en/billing/managing-billing-for-your-products/managing-billing-for-github-codespaces/about-billing-for-github-codespaces)
for current numbers.

| | rate | core-hours per wall-clock hour |
|---|---|---|
| 2-core | $0.18/h | 2 |
| 4-core | $0.36/h | 4 |
| 8-core | $0.72/h | 8 |

Storage is $0.07 per GB-month. Free personal accounts include **120 core-hours
+ 15 GB-month**; Pro includes 180 core-hours + 20 GB-month.

The allowance is in **core-hours, not hours**. 120 core-hours is 60 real hours
on 2-core but only 30 on 4-core — a bigger machine both costs more per hour and
halves your ceiling.

You are billed for wall-clock time the codespace is *running*, whether or not
you are using it. That makes the dominant cost **forgetting to stop**, not the
work itself: an hour of work with a 240 min idle timeout can bill five hours.
`gh codespace stop` when you finish.

At roughly an hour a day on 2-core, stopping deliberately, this lands around 40
core-hours a month — comfortably free.

### Why there is no prebuild

A prebuild would cut cold boot from a few minutes to under a minute. It is not
worth it here:

- Skipping it costs ~5 min of 2-core compute per create. At 20 creates a month
  that is **~3.4 core-hours out of 120** — noise.
- A prebuild template containing nix is several GB held in storage
  *permanently*, plausibly **a third of the 15 GB free allowance**.

Compute is abundant here and storage is scarce, so a prebuild trades the cheap
resource for the expensive one. It buys waiting time, not money.

If the cold boot does start to annoy you, enable it at
`Settings → Codespaces → Set up prebuild` and change three defaults, or it gets
expensive fast:

| setting | default | use |
|---|---|---|
| Regions | **all** | just your own — storage is billed per region |
| Template history | 2 | **1** |
| Trigger | every push | **on configuration change** |

"Every push" is pure waste here — your actual code lives in the other repos, so
pushes to this one are rare and only the dev container config matters.

## Nix

Installed single-user (no systemd in the container), with flakes enabled.
`direnv` is installed, so a repo with a `.envrc` containing `use flake` works;
run `direnv allow` once per repo.
