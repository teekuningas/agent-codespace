# codespace-meta

A disposable dev sandbox for working from a phone: a GitHub Codespace with nix,
unix tooling and Claude Code, into which you pull whichever repos you need.

```
/workspaces/codespace-meta/
├── bin/get           clone repos into workspace/
├── workspace/        where they land (gitignored, empty on a fresh codespace)
└── .devcontainer/
```

## Status

The devcontainer works today and is usable via `gh codespace ssh` from any
machine with `gh`. **Tailscale is designed but not built** — see [The
plan](#the-plan). Nothing in `.devcontainer/` mentions Tailscale yet.

Next session starts at [Next session](#next-session).

## Setup

**Secrets** live in *account* settings, not repo settings:
<https://github.com/settings/codespaces> → Codespaces secrets. Each needs
**Repository access** granted to `codespace-meta` or it won't be injected.

- `CLAUDE_CODE_OAUTH_TOKEN` — from `claude setup-token` on a machine with a
  browser. Or `ANTHROPIC_API_KEY` for API billing.
- `TS_AUTH_KEY` — Tailscale auth key (planned, not yet used). Must be **tagged**.
- Optional: `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`.

Set idle timeout and retention on the same page. Recommended: **idle timeout
240 min, retention 30 days** — reasoning under [Cost](#cost).

**Phone client:** Termux (`pkg install gh openssh mosh`) on Android, Blink on iOS.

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

Then `tmux`, and run Claude inside it — a dropped connection won't kill the
session, and `tmux attach` gets you back. Mouse mode is on, so scrolling works
by touch.

Repos outside the `teekuningas` account need adding to
`customizations.codespaces.repositories` in
[`devcontainer.json`](.devcontainer/devcontainer.json); permission changes only
apply to codespaces created afterwards.

## The plan

### Two planes, and why Tailscale can't do it alone

The single structural fact of this design:

| Plane | Mechanism | Purpose |
|-------|-----------|---------|
| **Control** | GitHub API / `gh` | find, create, **start**, stop |
| **Data** | Tailscale | mosh / ssh / port access |

**Tailscale can never wake a stopped codespace** — a stopped codespace runs no
processes, so there is no `tailscaled` to reach. Waking is always GitHub's job.

This answers the original question: **no browser needed**. `gh codespace ssh`
auto-starts a stopped codespace (verified in `cli/cli`,
`internal/codespaces/codespaces.go` — it detects `CodespaceStateShutdown` and
calls `StartCodespace`, polling until ready). There is no `gh codespace start`
subcommand, but `gh api --method POST /user/codespaces/{name}/start` works too.

So the phone flow is one script, not three manual steps: Tailscale on Android is
always-on and isn't a step; the script starts the codespace, waits for the tailnet
node, then `mosh`es in. One tap via Termux:Widget.

**Is Tailscale worth it, given `gh codespace ssh` already works?** Yes, for
**mosh** — surviving phone sleep, cell↔wifi roaming and IP changes is
transformative on mobile, and the gh tunnel gives none of it. Plus direct access
to dev-server ports and a stable hostname. But use both: gh for lifecycle,
Tailscale for the session.

### Tailscale: what to build

Add `ghcr.io/tailscale/codespace/tailscale` (it declares
`capAdd: [NET_ADMIN, NET_RAW, MKNOD]` and mknods `/dev/net/tun` itself), but
**do not use its built-in auth.** Reasons, from its source and issue tracker:

- hardcodes `--hostname=${CODESPACE_NAME}` — random per codespace, so the ssh
  target changes on every re-create and stale nodes accumulate
- passes `--accept-routes` — unnecessary surface on an untrusted box
- open DNS bugs when it rewrites `/etc/resolv.conf` (issues #11, #57)
- issue #56: `TS_AUTH_KEY` is not reliably present at entrypoint time in
  Codespaces, because secrets are injected later

Do it ourselves instead, from `postStartCommand` (the repo currently has **no**
`postStartCommand` — only `onCreate`/`postCreate` — so nothing runs on
stop→start, which is the common case):

```sh
tailscale up --authkey="$TS_AUTH_KEY" --hostname=codespace-meta \
             --ssh --accept-dns=false --accept-routes=false
```

Stable MagicDNS name, Tailscale SSH so the phone needs no key management, and
the DNS bugs sidestepped. Make it idempotent (check `tailscale status` first).

**Auth key:** reusable + **ephemeral** + pre-approved + tagged `tag:codespace`.
Ephemeral is what auto-reaps nodes when the codespace stops, so they don't pile
up. Register with a *tagged key* — never a bare `tailscale up`.

### Tailnet policy

The existing policy (`.secrets/acl.json`) is already **default-deny** — the
blanket `{"src":["*"],"dst":["*:*"]}` starter rule is commented out. That does
most of the work for us:

- A tagged codespace has identity `tag:codespace`, which appears as `src` in **no
  rule** → the codespace can reach nothing on the tailnet. Exactly the untrusted
  posture wanted, for free.
- Rule 1 (`erkkahe@gmail.com → *:*`) already covers inbound from your devices,
  including mosh's UDP 60000–61000 and any dev-server ports.

So only two additions are needed:

```hujson
"tagOwners": {
	"tag:jyu":       ["autogroup:admin"],
	"tag:codespace": ["autogroup:admin"],   // add
},

"ssh": [                                    // add — currently missing entirely
	{
		"action": "accept",
		"src":    ["erkkahe@gmail.com"],
		"dst":    ["tag:codespace"],
		"users":  ["vscode"],
	},
],
```

The `ssh` block is **required**: Tailscale SSH is default-deny, so
`tailscale up --ssh` without it locks everyone out including you. `"accept"`
rather than `"check"` deliberately — `check` forces periodic browser re-auth,
which is miserable on a phone.

**Do not reuse `tag:jyu`.** It carries an active grant letting two external
collaborators reach tagged hosts on ports 80/443; that would expose every dev
server in the codespace to them.

## Verified facts and gotchas

Checked against current docs, the `gh` source, and Tailscale's feature source —
several of these contradict what this README used to claim.

**Idle timeout is the big risk.** The docs say terminal I/O resets the timer, but
activity is detected **by a connected client**. GitHub staff, on this exact
complaint: *"Even if the codespace is still executing a process, the client will
not detect activity on the user side and will eventually become idle and stop."*

The consequence: **a Tailscale/mosh session is probably invisible to GitHub's
activity tracker**, so the codespace may stop while you are actively typing into
it. This is unresolved and is the first thing to test — see
[Next session](#next-session).

**Idle timeout is create-only.** `gh codespace edit` accepts only
`--display-name` and `--machine`. You cannot raise it later for a long job.
Range 5–240 min, default 30.

**Rebuild vs. stop.** Stop/start keeps the whole disk including `/nix`. "Rebuild
Container" wipes everything outside `/workspaces`, which is why `~/.claude` is
symlinked into `/workspaces/.persist`.

**Deletion** comes only after the retention period elapses *while stopped*
(0–30 days). Nothing in `workspace/` is backed up — commit and push often.

**Design for stops, don't just fight them.** A stop kills processes but not
files. `~/.claude` persists, so `claude --continue` resumes. That turns a
mid-task stop from disaster into annoyance.

**Use a classic PAT**, not fine-grained. The `/user/codespaces` endpoints and the
codespaces-secrets endpoints both say only *"OAuth app tokens and personal access
tokens (classic) need the `codespace` scope"* — fine-grained tokens aren't
supported for these user-level resources. Scopes: `repo`, `codespace`,
`codespace:secrets`.

**`gh secret set NAME --user --repos codespace-meta`** sets codespace secrets from
the CLI, so secrets can be piped from a file without ever being printed.

## Cost

2-core $0.18/h, 4-core $0.36/h, storage $0.07/GB-month. Free accounts include
120 core-hours + 15 GB-month; Pro 180 + 20.

The allowance is **core-hours, not hours**: 120 core-hours is 60 real hours on
2-core but 30 on 4-core. You're billed while the codespace *runs*, used or not,
so the dominant cost is forgetting `gh codespace stop`.

**Storage is billed while the codespace exists, including while stopped**,
measured hourly on actual disk use. A nix-laden codespace at ~20 GB is about
**$0.35/month** over the free tier — which is why the old "retention 1 day"
advice was wrong. It fought the goal of "a codespace always exists" to save
pennies, at the cost of a multi-minute cold rebuild every time. Keep one
codespace at 30-day retention.

Tension worth knowing: 240 min idle protects long agentic runs but bills up to
4 hours after you walk away (~$0.72, ~8 of 120 core-hours). Since it can't be
changed after creation, take 240 and make the phone script always offer
`gh codespace stop` on exit.

**No prebuild, deliberately.** It would cut cold boot to under a minute, but
skipping it costs ~3.4 core-hours/month out of 120, while a nix-containing
template sits in storage permanently at maybe a third of the 15 GB allowance —
trading the abundant resource for the scarce one. With 30-day retention and rare
re-creation it matters even less.

If you do enable it (`Settings → Codespaces → Set up prebuild`), change three
defaults: regions → yours only, template history → 1, trigger → on configuration
change.

## Nix

Single-user install, flakes enabled. `direnv` is present, so `use flake` in a
repo's `.envrc` works after one `direnv allow`.

## Next session

Test from the laptop first; leave the phone until the end.

**Blocking on you:**

1. **Classic PAT** → `.secrets/gh-token` (scopes `repo`, `codespace`,
   `codespace:secrets`; 7-day expiry, revoke after). Everything else waits on
   this. Consume with `gh auth login --with-token`, then shred.
2. **Policy additions** above pasted into the admin panel, then a **tagged,
   reusable, ephemeral, pre-approved** `tag:codespace` auth key →
   `.secrets/ts-authkey`.

**Two open decisions:**

- Whether to hand over a Tailscale API token (OAuth client with policy + auth-key
  write) so ACL iteration doesn't need a round-trip each time. Default: no, paste
  manually — it's only a few iterations.
- Whether this sandbox joins the tailnet as a test client (userspace mode, no TUN
  or caps needed — verified) so the client→codespace path can be tested without
  relaying commands. Recommended yes; it would need its own tag and inbound-SSH
  grant, not `tag:codespace`. Note mosh needs UDP and won't work in userspace
  mode, so mosh stays a host-side check.

**Then, in order:**

1. **The idle-timeout experiment** — this decides the architecture, so do it
   first. Create with `--idle-timeout 5m`, connect *only* over Tailscale, type
   continuously for 10 minutes. Survives → tailnet sessions register as activity.
   Dies → confirmed invisible, and we design around it (240 min + resumability +
   frequent pushes; a keepalive from an always-on tailnet box if one exists).
2. Add the Tailscale feature and a `postStartCommand` doing our own
   `tailscale up`; verify `tailscale status` from inside via `gh codespace ssh`.
3. Confirm the codespace can reach *nothing* outbound (`tailscale ping
   procyon-nixos` should fail) — the ACL negative test.
4. Client→codespace SSH over the tailnet.
5. Only then: the phone. Termux + `gh` + `mosh`, and a one-tap Termux:Widget
   script that starts the codespace, waits for the node, and `mosh`es into
   `tmux new -A -s main`.

**Note on scripts:** the phone-side `up` script runs on the *client*, not in the
codespace, so this repo serves two audiences. A `client/` directory alongside
`.devcontainer/` is the natural home for it.

**Headless creation gotcha:** `customizations.codespaces.repositories` triggers a
browser authorization prompt on *create*. Start/stop never re-prompts, so this
only bites on a cold re-create — another reason for 30-day retention. Use
`gh codespace create --default-permissions` to stay headless while testing, at
the cost of cross-repo access from `get`.
