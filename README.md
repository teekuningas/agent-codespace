# agent-codespace

A poor man's [agent-sandbox](https://github.com/teekuningas/agent-sandbox): a
disposable dev box with nix, unix tooling and Claude Code, into which you pull
whichever repos you need. The isolation comes from being a GitHub Codespace
rather than from a container built to be locked down, which makes it much
simpler and lets it run from a phone.

**A session is a codespace.** Every run creates a new one; nothing carries over
from the last. Retention deletes them for you.

```
/workspaces/agent-codespace/
├── bin/agent-codespace   client-side launcher — the only thing you run locally
├── bin/get               clone repos into workspace/, from inside the codespace
├── workspace/            where they land (gitignored, empty on a fresh codespace)
└── .devcontainer/
```

## Install

`gh` is the only dependency, so there is nothing to build:

```sh
git clone https://github.com/teekuningas/agent-codespace
./agent-codespace/bin/agent-codespace
```

Put `bin/` on `PATH` if you would rather type `agent-codespace`. On a phone:

```sh
pkg install gh git
gh auth login -h github.com -p https -s codespace --skip-ssh-key
```

A device-code login means nothing has to be copied from another machine.

## Use

```sh
agent-codespace                 # new codespace, drops you in a shell
agent-codespace --resume NAME   # back into one that already exists
```

Creating prints the name and the exact command to get back in. Keep it if you
plan to step away; otherwise ignore it and make a new one next time.

You land in `workspace/`, which starts empty:

```sh
get pnb docs          # owner defaults to teekuningas
get someone/theirs    # or give one explicitly
get                   # list what is cloned
```

Then run `claude` (or whatever else) yourself. It can commit and push to any
`teekuningas/*` repo; git identity is configured automatically from your GitHub
account.

The first ever create stops and prints an `allow_permissions` URL. Authorize it
in a browser and run the command again unchanged — see
[Repository access](#repository-access).

Everything else is plain `gh` and needs no wrapper:

```sh
gh codespace list
gh codespace stop -c NAME
gh codespace delete -c NAME
```

**Consider `tmux`** for long work. Nothing here enforces it, and it is not
needed as often as it sounds: if the connection dies the codespace keeps
running, so you `--resume` and pick up with `claude --continue`. What tmux buys
is a command that was still running and a live scrollback — not survival of the
session itself.

## What does not survive

Nothing, by design. Each session is a fresh codespace, so:

- **You log into Claude every session.** There is no shortcut in place yet;
  Codespaces user secrets are the obvious fix if it gets old.
- **Work exists only until retention reaps it.** Nothing in `workspace/` is
  backed up. Commit and push — this is a requirement, not a habit.
- Dotfiles are the one exception, and they need no machinery here: set a
  dotfiles repository at <https://github.com/settings/codespaces> and Codespaces
  applies it to every codespace. That is the right home for `.tmux.conf`, shell
  aliases and the like.

## How it works

### One plane, not two

`gh` is both the control plane and the data plane: it finds, creates, starts,
stops and connects. The launcher only wraps `create` — four flags, one of them
irreversible — and `ssh -c`, so both paths end in the same place. Everything
else is left as raw `gh`, which already does the right thing.

`gh codespace ssh -c NAME` auto-starts a stopped codespace (it detects
`CodespaceStateShutdown` and calls `StartCodespace`, polling until ready), so
waking and connecting are the same command. Measured: ~3 s when it is already
running, ~20 s from stopped.

Addressing by name with `-c` rather than by repo with `-R` is what lets several
codespaces exist at once without `gh` stopping to ask which one you meant.

The connection is a tunnel through GitHub's infrastructure to an `sshd` inside
the container. That `sshd` comes from the `sshd` feature and is **required**:
the base image ships without one, and Codespaces only injects an SSH server
into its own default image. Without it every `gh` operation — `ssh`, `logs`,
`cp` — fails with `failed to start SSH server`, including `gh codespace logs`,
so you cannot even read the build log to find out why.

### Repository access

By default a codespace's `GITHUB_TOKEN` reaches only the repo it was created
from. `customizations.codespaces.repositories` in `devcontainer.json` extends it
to `teekuningas/*` with `contents`, `pull_requests` and `issues` write — which
is what lets `get` clone your other repos and lets you and Claude push back.

Approving it is a one-off browser step at first create; the grant is remembered.
Editing that block invalidates it and re-prompts, and only applies to codespaces
created afterwards.

Two things about the shape of it:

- The permissions are fixed when the codespace is created. There is no way to
  widen them on a running one, so there is no "elevate when needed".
- They are repo-scoped, with no branch granularity — `contents: write` means
  every branch. If you want an agent kept off a default branch, that is a
  **ruleset on the target repo**, not something expressible here.

`administration` is deliberately not granted, so the token cannot edit the
rulesets that constrain it.

### Idle timeout

A codespace stops after `--idle-timeout` of inactivity, and **activity means a
connected client through GitHub's tunnel**. A live `gh codespace ssh` session
counts: one held open with traffic kept a 5-minute-timeout codespace alive for
45 minutes. Polling the REST API does not count.

Two consequences:

- A codespace you are connected to will not stop under you.
- One you have disconnected from stops after the timeout, whatever is still
  running inside it.

The ceiling is 240 minutes and it is chosen at creation — **`--idle-timeout`
cannot be changed later** (`gh codespace edit` takes only `--display-name` and
`--machine`). The launcher sets **60m**, not the maximum.

The maximum made sense when a codespace was long-lived and you wanted it to
survive your absence. One codespace per session inverts that: you are connected
while working, and being connected already prevents a stop, so the timeout
governs only how long one you have *walked away from* keeps billing — which is
the dominant cost of forgetting it. 60m costs a ~20 s restart on `--resume`,
since stop/start keeps the disk. What it breaks is detached long-running work:
a build left in tmux dies when the codespace stops.

### Cost and retention

2-core $0.18/h, 4-core $0.36/h, storage $0.07/GB-month. Free accounts include
120 core-hours + 15 GB-month; Pro 180 + 20. The allowance is **core-hours**, so
120 is 60 real hours on 2-core and 30 on 4-core.

Because nothing deletes the old codespace, `--retention-period` is the cleanup.
It is set to 24h: enough to cover continuity within one few-hour session —
reconnecting after a dropped connection, or picking up the next morning — and
not meant for multi-day work, which should be pushed instead.

Retention only starts counting once a codespace has **stopped**, so a forgotten
one costs at most 1 hour of compute (the idle timeout) and then 24 hours of
storage at ~20 GB — $0.18 + $0.05. The idle timeout still dominates, which is
why it is 60m rather than the 240m maximum; `gh codespace stop -c NAME` when
you know you are done trims even that.

No prebuild — but this is worth revisiting. It would cut cold boot to under a
minute at the cost of permanent storage, a bad trade when a codespace was
long-lived and creation was rare. Creating one per session inverts that, and
the 3-5 minutes of apt, nix and Claude installer is now paid every time.

### Nix

Single-user install, flakes enabled. `direnv` is present, so `use flake` in a
repo's `.envrc` works after one `direnv allow`. Language toolchains belong in
each project's flake, not in this image.

### From the browser

Creating a codespace at github.com works and gives the same environment —
everything that makes it functional lives in `devcontainer.json` and the create
scripts, and the launcher only ever does control-plane work. What you lose is
the flags: machine type, idle timeout and retention fall back to your account
defaults at <https://github.com/settings/codespaces>, and those cannot be pinned
per repository on a personal account. Fine as a fallback, not the normal path.

## If you ever want roaming: mosh over Tailscale

This design deliberately has no VPN. The one thing it cannot do is survive a
network change: a phone that sleeps, or moves wifi↔cell, drops the connection,
and you `--resume`. If that becomes annoying enough, mosh fixes it — but mosh
needs UDP to the container, which GitHub's tunnel cannot carry, so it requires
Tailscale underneath. What that costs, so the trade is clear:

- The Tailscale devcontainer feature, running in **kernel mode**
  (`capAdd NET_ADMIN/NET_RAW/MKNOD`, `/dev/net/tun`) — userspace networking
  cannot carry mosh's UDP.
- A tailnet ACL granting yourself access and an `ssh` block (Tailscale SSH is
  default-deny; `tailscale up --ssh` without one locks everybody out). The
  codespace should appear as `src` in no rule, so it can reach nothing.
- An interactive `tailscale up --advertise-tags=…` per codespace — a second
  browser login. `tailscaled` authorises by **uid**, not socket permissions, so
  this also needs `sudo tailscale set --operator=$USER` first.
- Deleting a codespace does **not** delete its tailnet node. The stale node
  keeps the hostname forever (tagged devices never expire), so the next
  codespace silently becomes `agent-codespace-1` and anything using the old name
  hangs against a dead host. Codespace and node must be deleted as a pair —
  which is considerably worse now that a session is a codespace.
- **Your codespace stops while you are working.** Tailnet traffic never touches
  GitHub's infrastructure, so GitHub cannot see it: a mosh session with 89
  heartbeats over 30 minutes did not delay the idle stop by one second, while a
  `gh` session kept a 5-minute codespace alive for 45.

What it buys: roaming tolerance, ~0.33 s reconnects instead of ~3.2 s, and
direct access to container ports. That last one is not exclusive —
`gh codespace ports forward <remote>:<local>` reaches them at comparable speed.

Use plain `ssh` as mosh's transport if you rebuild this: `mosh
--ssh="tailscale ssh"` fails, because `tailscale ssh` tunnels through a pipe and
mosh cannot learn the peer IP it needs for the UDP leg. Tailscale SSH accepts
standard SSH clients, so no key is needed on the phone either way.
