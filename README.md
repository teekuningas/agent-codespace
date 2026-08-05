# agent-codespace

A disposable dev box with nix, unix tooling and Claude Code, into which you
pull whichever repos you need. The isolation comes from being a GitHub
Codespace rather than from a container built to be locked down.

It is [agent-sandbox](https://github.com/datakurre/agent-sandbox)'s trade taken
the other way round. There, rootless podman confines an agent on *your*
machine: your repo is bind-mounted, your ssh and gpg agents are forwarded
through sockets, and the security question is which of those you let it pierce.
Here there is no host to protect — the box is GitHub's, repos are cloned rather
than mounted, and the only capability in play is a `GITHUB_TOKEN` scoped to
`teekuningas/*`. What that buys is a client requirement of `gh` and nothing
else, so it runs from a phone, which podman and nix structurally cannot. What
it costs is money per hour and the certainty that unpushed work is gone.

**A session is a codespace.** Within one you reattach freely; across them
nothing carries over. Retention deletes them for you.

```
/workspaces/agent-codespace/
├── bin/agent-codespace   client-side launcher — the only thing you run locally
├── bin/get               clone repos into workspace/, from inside the codespace
├── workspace/            where they land (gitignored, empty on a fresh codespace)
└── .devcontainer/
```

## Install

`gh` is the only dependency and there is nothing to build, so every channel
ships the same script and differs only in who puts it on your `PATH`.

**With nix**, the same one-liner shape as agent-sandbox:

```sh
nix profile add github:teekuningas/agent-codespace   # or: nix run github:…
```

The flake wraps the script with `gh` on its own `PATH`, so this is the one
route that needs nothing else installed.

**On a phone**, where there is no nix:

```sh
pkg install gh git
git clone https://github.com/teekuningas/agent-codespace
./agent-codespace/bin/agent-codespace
```

which is also the escape hatch anywhere else, and needs no packaging at all.

> **Planned:** `gh extension install` is the better phone answer — `gh` is
> already the only dependency, so its own extension mechanism is the natural
> package manager: one command, no clone, no `PATH` editing, and
> `gh extension upgrade --all` for updates. It costs one rename, since an
> extension repo must be named `gh-agent-codespace` and carry an executable of
> that name at its root.

Any of them will offer to log you in on first use, including asking for the
`codespace` scope that a plain `gh auth login` leaves out. It is a device-code
login, so nothing has to be copied from another machine.

Four settings are read from the environment, for a wrapper or an alias that
wants different defaults: `AGENT_CODESPACE_REPO`, `_MACHINE`, `_IDLE_TIMEOUT`
and `_RETENTION`.

## Use

```sh
agent-codespace       # attach to what you have; create one if you have none
```

That is the whole normal path — it is the same command whether this is the
start of a session or a reconnect after your phone slept, and it never asks you
to know a codespace name. With more than one alive you get a numbered menu;
with exactly one it just goes.

The rest exists for when you mean something specific:

```sh
agent-codespace new     # always fresh, even if one is alive
agent-codespace ls      # what exists, with state and how long since you used it
agent-codespace stop    # free the compute now; the disk survives
agent-codespace rm      # delete for good
```

`stop`, `rm` and `resume` take an optional name and otherwise offer the same
menu, so nothing here ever needs `shiny-memory-9x79666v5429ppx` typed out.

If you are not logged in, or your token predates this and lacks the `codespace`
scope, the first command that needs it says so and runs the login for you — a
device code, which works the same on a desktop and a phone.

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

Plain `gh` remains underneath all of it, for anything the launcher does not
cover:

```sh
gh codespace list
gh codespace ports forward 3000:3000 -c NAME
gh codespace cp -c NAME remote:file .
```

**Consider `tmux`** for long work. Nothing here enforces it, and it is not
needed as often as it sounds: if the connection dies the codespace keeps
running, so you re-run `agent-codespace` and pick up with `claude --continue`.
What tmux buys is a command that was still running and a live scrollback — not
survival of the session itself.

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
stops and connects. The launcher adds no plane of its own — every command is a
`gh` call underneath, and dropping the launcher costs you convenience, not
capability.

What it does add is that **you never type or copy a codespace name.** Names are
generated and unguessable, so raw `gh` means reading one off a list and
retyping it into the next command — tolerable on a desktop, miserable on a
phone. Every command therefore takes a number off a menu instead, and the
no-argument default guesses the case that is true nearly always: the codespace
you want is the one you last used. Retention deletes yesterday's, so the list
is short by construction.

Two flags' worth of judgement stay hidden on purpose: `--idle-timeout` and
`--retention-period` are irreversible at create, and are chosen below rather
than exposed.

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
the dominant cost of forgetting it. 60m costs a ~20 s restart when you reattach,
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
why it is 60m rather than the 240m maximum; `agent-codespace stop` when you
know you are done trims even that.

### Cold boot

Creating pays 3-5 minutes of apt, nix and the Claude installer, every time.
Three ways out, cheapest first:

**Reattach instead of recreating.** `stop` keeps the disk, so coming back is
~20 s against 3-5 minutes. This is what the no-argument default already does,
and it costs nothing — which makes the other two worth it only if you genuinely
want fresh boxes rather than one that lasts the day. Raise `RETENTION` if you
want that to span more than one.

**A prebaked image.** A workflow running `devcontainer build --push` bakes the
features into an image on `ghcr.io`, and `devcontainer.json` points `image` at
it, collapsing create to a pull. On a public repo both the Actions minutes and
the GHCR storage are free, which makes this strictly cheaper than the next
option.

**GitHub prebuilds.** Built with Actions minutes — free on a public repo,
billed against the included 2 000/3 000 on a private one — but the template's
storage counts against the same Codespaces allowance the codespaces use
(15 GB-month Free, 20 Pro), continuously rather than only while a codespace
exists. At 5-15 GB for this image that is most of the allowance. **Restrict it
to one region**: the default is to build in every region, each billed
separately.

Worth measuring which of apt, nix and the Claude installer actually dominates
before choosing — only the image approach fixes the nix feature.

Not worth it: a bigger machine. 4-core halves the setup but doubles the rate
for the whole session, to save two minutes once.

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
and you reattach. If that becomes annoying enough, mosh fixes it — but mosh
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
