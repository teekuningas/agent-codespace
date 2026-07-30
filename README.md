# codespace-meta

A disposable dev sandbox for working from a phone: a GitHub Codespace with nix,
unix tooling and Claude Code, into which you pull whichever repos you need.

```
/workspaces/codespace-meta/
├── bin/get           clone repos into workspace/
├── workspace/        where they land (gitignored, empty on a fresh codespace)
└── .devcontainer/
```

There is no client-side software to install beyond `gh`. Reaching the codespace
is one command from anywhere, including Termux on Android.

## Create

Once, per codespace:

```sh
gh codespace create -R teekuningas/codespace-meta -m basicLinux32gb \
    --idle-timeout 240m --retention-period 720h
```

`-m` is required whenever there is no terminal: without it `create` tries to
prompt for a machine type and fails with `error getting machine type: … no
terminal`.

The first ever create stops and prints an `allow_permissions` URL. Authorize it
in a browser and re-run the command unchanged. That grant is what lets `get`
clone your other repos and lets you and Claude push back to them; it is
remembered, so later creates do not re-prompt. `--default-permissions` skips it
at the cost of a codespace that can only see `codespace-meta`.

Then run `claude` once inside and log in. Both the login and everything under
`workspace/` survive stop/start and Rebuild Container.

Choose the timeouts at creation — **`--idle-timeout` cannot be changed later**
(`gh codespace edit` takes only `--display-name` and `--machine`). 240m is the
maximum. See [Idle timeout](#idle-timeout).

## Use

```sh
gh codespace ssh -R teekuningas/codespace-meta
```

That finds the codespace, **starts it if stopped**, and connects — no codespace
name needed. Measured: ~3 s when it is already running, ~20 s from stopped.

Shells open in `workspace/`, which starts empty:

```sh
get pnb docs        # owner defaults to teekuningas
get nixos/nixpkgs   # or give one explicitly
get                 # list what is cloned
```

`get` needs `GITHUB_TOKEN`, which Codespaces exports through the login shell.
Interactive sessions have it; `gh codespace ssh -- <cmd>` does not, so scripted
use needs `gh codespace ssh -- bash -lc '…'`.

**Start long work inside `tmux`** (`tmux a`, or `tmux` if there is no session
yet). This matters: if your connection dies, anything not inside a multiplexer
dies with it — measured, not folklore. tmux is installed but nothing here
assumes it; use `screen` instead if you prefer.

Then run Claude inside that session. It can commit and push to any
`teekuningas/*` repo; git identity is configured automatically from your GitHub
account.

When you are done, `gh codespace stop -R teekuningas/codespace-meta`. Billing
runs while the codespace is up whether you are using it or not.

## Phone (Termux)

```sh
pkg install gh git
gh auth login -h github.com -p https -s codespace --skip-ssh-key
gh codespace ssh -R teekuningas/codespace-meta
```

That is the whole setup. No SSH key, no VPN, no client script — `gh` tunnels
the connection itself. A device-code login means nothing has to be copied from
another machine.

If the codespace was reaped while you are phone-only, `create` needs a browser
for the Claude login. Android handles that fine.

## Personal config

Dotfiles belong in a dotfiles repository, not in this repo: set one at
<https://github.com/settings/codespaces> and Codespaces applies it to every
codespace. That is the right home for `.tmux.conf`, shell aliases and the like.

## How it works

### One plane, not two

`gh` is both the control plane and the data plane: it finds, creates, starts,
stops and connects. `gh codespace ssh` auto-starts a stopped codespace (it
detects `CodespaceStateShutdown` and calls `StartCodespace`, polling until
ready), so waking and connecting are the same command.

The connection is a tunnel through GitHub's infrastructure to an `sshd` inside
the container. That `sshd` comes from the `sshd` feature and is **required**:
the base image ships without one, and Codespaces only injects an SSH server
into its own default image. Without it every `gh` operation — `ssh`, `logs`,
`cp` — fails with `failed to start SSH server`, including `gh codespace logs`,
so you cannot even read the build log to find out why.

### Idle timeout

A codespace stops after `--idle-timeout` of inactivity, and **activity means a
connected client through GitHub's tunnel**. A live `gh codespace ssh` session
counts: one held open with traffic kept a 5-minute-timeout codespace alive for
over 34 minutes. Polling the REST API does not count.

Two consequences:

- A codespace you are connected to will not stop under you.
- One you have disconnected from stops after the timeout, whatever is still
  running inside it. Design for that: commit and push often, and rely on
  `claude --continue` to resume after a stop.

The ceiling is 240 minutes and it is chosen at creation, so take the maximum.

### What survives what

| | `workspace/`, `.persist` | `$HOME` | Claude login |
|---|---|---|---|
| Stop → start | kept | kept | kept |
| Rebuild Container | kept | **wiped** | kept, via `.persist` |
| Delete / retention reap | gone | gone | gone |

`~/.claude` and `~/.claude.json` are symlinked into `/workspaces/.persist`
because only `/workspaces` survives a rebuild. Both must be persisted or
neither: the first holds the OAuth credentials, the second holds project trust,
MCP config and session state.

Nothing in `workspace/` is backed up. Commit and push.

### Cost

2-core $0.18/h, 4-core $0.36/h, storage $0.07/GB-month. Free accounts include
120 core-hours + 15 GB-month; Pro 180 + 20. The allowance is **core-hours**, so
120 is 60 real hours on 2-core and 30 on 4-core.

You are billed while it runs, used or not, so the dominant cost is forgetting to
stop it. Storage is billed while the codespace exists, including while stopped:
a nix-laden codespace at ~20 GB is about $0.35/month over the free tier, which
is why 30-day retention is the right choice — a cold rebuild costs minutes,
keeping it costs pennies.

No prebuild, deliberately: it would cut cold boot to under a minute but costs
storage permanently, trading the abundant resource for the scarce one.

### Nix

Single-user install, flakes enabled. `direnv` is present, so `use flake` in a
repo's `.envrc` works after one `direnv allow`. Language toolchains belong in
each project's flake, not in this image.

## If you ever want roaming: mosh over Tailscale

This design deliberately has no VPN. The one thing it cannot do is survive a
network change: a phone that sleeps, or moves wifi↔cell, drops the connection,
and you reconnect and `tmux a`. If that becomes annoying enough, mosh fixes it —
but mosh needs UDP to the container, which GitHub's tunnel cannot carry, so it
requires Tailscale underneath. That was built and measured before being removed;
what it costs, so the trade is clear if you revisit it:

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
  codespace silently becomes `codespace-meta-1` and anything using the old name
  hangs against a dead host. Codespace and node must be deleted as a pair.
- **Your codespace stops while you are working.** Tailnet traffic never touches
  GitHub's infrastructure, so GitHub cannot see it: a mosh session with 89
  heartbeats over 30 minutes did not delay the idle stop by one second, while a
  `gh` session kept a 5-minute codespace alive for 34 minutes.

What it buys: roaming tolerance, ~0.33 s reconnects instead of ~3.2 s, and
direct access to container ports. That last one is not exclusive —
`gh codespace ports forward <remote>:<local>` reaches them at comparable speed.

Use plain `ssh` as mosh's transport if you rebuild this: `mosh
--ssh="tailscale ssh"` fails, because `tailscale ssh` tunnels through a pipe and
mosh cannot learn the peer IP it needs for the UDP leg. Tailscale SSH accepts
standard SSH clients, so no key is needed on the phone either way.
