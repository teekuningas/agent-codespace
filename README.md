# codespace-meta

A disposable dev sandbox for working from a phone: a GitHub Codespace with nix,
unix tooling and Claude Code, into which you pull whichever repos you need.

```
/workspaces/codespace-meta/
├── bin/get           clone repos into workspace/
├── workspace/        where they land (gitignored, empty on a fresh codespace)
└── .devcontainer/
```

## Setup

**Secrets** live in *account* settings, not repo settings:
<https://github.com/settings/codespaces> → Codespaces secrets. Each needs
**Repository access** granted to `codespace-meta` or it won't be injected.

- `CLAUDE_CODE_OAUTH_TOKEN` — from `claude setup-token` on a machine with a
  browser. Or `ANTHROPIC_API_KEY` for API billing.
- Optional: `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`.

The same page sets the defaults worth having: idle timeout 60 min, retention
1 day.

**Phone client:** Termux (`pkg install gh`) on Android, Blink on iOS.

## Use

```sh
gh codespace create -r teekuningas/codespace-meta
gh codespace ssh
```

Shells open in `workspace/`, which starts empty:

```sh
get pnb docs        # clone; owner defaults to teekuningas
get nixos/nixpkgs   # or give one explicitly
get                 # list what's cloned
```

Then `tmux`, and run Claude inside it — a dropped phone connection won't kill
the session, and `tmux attach` gets you back. Mouse mode is on, so scrolling
works by touch.

Scale up per codespace when a job needs it:

```sh
gh codespace create -r teekuningas/codespace-meta -m standardLinux32gb --idle-timeout 240m
```

Repos outside the `teekuningas` account need adding to
`customizations.codespaces.repositories` in
[`devcontainer.json`](.devcontainer/devcontainer.json); permission changes only
apply to codespaces created afterwards.

## Gotchas

**Idle timeout** stops the codespace (default 30 min, max 240). Terminal output
counts as activity, so an actively printing Claude session keeps it alive; a
quiet one doesn't. tmux protects you from disconnects, *not* from the codespace
stopping — that kills your sessions, though files survive.

**Rebuild vs. stop.** Stop/start keeps the whole disk including `/nix`. "Rebuild
Container" wipes everything outside `/workspaces`, which is why `~/.claude` is
symlinked into `/workspaces/.persist`.

**Deletion.** A codespace isn't deleted for sitting idle a day — it stops and
stays. Deletion comes after the retention period elapses *while stopped*
(default 30 days, range 0–30, `--retention-period 24h`). Nothing in `workspace/`
is backed up. Commit and push often.

## Cost

2-core $0.18/h, 4-core $0.36/h, storage $0.07/GB-month. Free accounts include
120 core-hours + 15 GB-month; Pro 180 + 20.

The allowance is **core-hours, not hours**: 120 core-hours is 60 real hours on
2-core but 30 on 4-core. You're billed while the codespace *runs*, used or not,
so the dominant cost is forgetting `gh codespace stop`. An hour a day on 2-core
is ~40 core-hours/month — free.

**No prebuild, deliberately.** It would cut cold boot to under a minute, but
skipping it costs ~3.4 core-hours/month out of 120, while a nix-containing
template sits in storage permanently at maybe a third of the 15 GB allowance —
trading the abundant resource for the scarce one.

If you do enable it (`Settings → Codespaces → Set up prebuild`), change three
defaults: regions → yours only (storage is billed per region), template history
→ 1, trigger → on configuration change.

## Nix

Single-user install, flakes enabled. `direnv` is present, so `use flake` in a
repo's `.envrc` works after one `direnv allow`.
