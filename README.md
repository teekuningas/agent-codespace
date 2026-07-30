# codespace-meta

A disposable dev sandbox for working from a phone: a GitHub Codespace with nix,
unix tooling and Claude Code, into which you pull whichever repos you need.

```
/workspaces/codespace-meta/
├── bin/get           clone repos into workspace/
├── workspace/        where they land (gitignored, empty on a fresh codespace)
├── client/up         runs on the laptop/phone: start + attach over the tailnet
├── tailscale/        acl.json — paste-in source of truth for the tailnet policy
└── .devcontainer/
```

The repo serves two audiences: `.devcontainer/` runs *in* the codespace,
`client/` runs on the machine you connect *from*.

## Status

**Verified end to end on 2026-07-30**, against a real codespace, from a Linux
client on the tailnet: the devcontainer builds, `gh codespace ssh` works,
Tailscale comes up tagged, the ACL denies the codespace outbound tailnet
access, and **mosh runs over the tailnet** — the one test the whole design
rests on.

The policy in [`tailscale/acl.json`](tailscale/acl.json) is pasted into the
admin console and confirmed working: the node registers with
`tags=tag:codespace`, which is only possible if `tagOwners` accepts it.

Four things this README previously claimed turned out to be wrong; all are
fixed in the config and corrected below. See
[Verified facts and gotchas](#verified-facts-and-gotchas).

Next session starts at [Next session](#next-session).

## Setup

**No secrets are required.** Both Tailscale and Claude authenticate
interactively, once per codespace, and both persist across stop/start *and*
Rebuild Container — so there is no auth key or OAuth token to store, rotate or
leak. See [Tailscale](#tailscale-how-it-works).

Optional, at <https://github.com/settings/codespaces> → Codespaces secrets
(each needs **Repository access** granted to `codespace-meta`, or it is silently
not injected):

- `CLAUDE_CODE_OAUTH_TOKEN` / `ANTHROPIC_API_KEY` — only if you want Claude
  pre-authenticated instead of logging in by hand. Set at most one.
- `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`.

Set idle timeout and retention on the same page. Recommended: **idle timeout
240 min, retention 30 days** — reasoning under [Cost](#cost).

**Phone client:** Termux (`pkg install gh openssh mosh`) on Android, Blink on iOS.

## Use

```sh
gh codespace create -R teekuningas/codespace-meta -m basicLinux32gb
gh codespace ssh
```

`-m` is not optional when there is no terminal — without it, `create` tries to
prompt for a machine type and fails with `error getting machine type: ... no
terminal`. That matters on the phone and in any script.

Shells open in `workspace/`, which starts empty:

```sh
get pnb docs        # clone; owner defaults to teekuningas
get nixos/nixpkgs   # or give one explicitly
get                 # list what's cloned
```

Then `tmux`, and run Claude inside it — a dropped connection won't kill the
session, and `tmux attach` gets you back. Mouse mode is on, so scrolling works
by touch.

Once Tailscale is up, [`client/up`](client/up) replaces all of that: it resolves
the codespace, starts it if stopped, waits for the tailnet node to appear, and
`mosh`es into `tmux new -A -s main`. It runs on the *client*, so it is the same
script on the laptop and the phone — which is the point of testing it from the
laptop first. It deliberately does **not** create a codespace; see
[Tailscale](#tailscale-how-it-works) for why creation can't be one-tap.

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
**mosh** — see below. Plus direct access to dev-server ports and a stable
hostname. But use both: gh for lifecycle, Tailscale for the session.

### What mosh is, and why it drives every other choice

Mobile shell. SSH runs over TCP, so a session is bound to an IP:port pair —
the phone sleeps or hops wifi↔cell, the address changes, the TCP connection
dies and takes the shell with it. That is not configurable away; it is what TCP
is.

mosh runs over **UDP** and identifies a session by a cryptographic key rather
than an address, so it survives suspend, roaming and IP changes. It also does
predictive local echo: keystrokes appear immediately, underlined until the
server confirms them, which on a laggy mobile link is the difference between
usable and unbearable.

The mechanism constrains the rest of this design. **mosh uses SSH exactly once**,
to log in and launch `mosh-server` on the remote; that server prints a UDP port
and a shared key, the SSH connection closes, and everything after is UDP.
Therefore:

- `mosh` must be installed **in the codespace** (`on-create.sh`), not just on
  the client
- UDP 60000–61000 must reach the codespace — covered by the owner's `*:*` rule
- Tailscale must run in **kernel mode** there; userspace networking cannot carry
  that UDP, which is why the feature's `capAdd` matters
- **`mosh --ssh="tailscale ssh"` does not work** (resolved 2026-07-30). mosh
  needs the peer's IP to set up the UDP leg, and `tailscale ssh` tunnels
  through a pipe to tailscaled, so mosh aborts with `Did not find remote IP
  address (is SSH ProxyCommand disabled?)`.

  This turned out not to matter, because **Tailscale SSH accepts standard SSH
  clients** and authenticates by tailnet identity. So plain
  `mosh vscode@codespace-meta` works, and the feared fallback — openssh with a
  key, reintroducing key management on the phone — is not needed. `client/up`
  defaults to plain `ssh` with a dedicated `known_hosts.codespace`, since the
  host key changes every time the codespace is recreated.

**mosh and tmux compose; they don't overlap.** tmux is server-side — processes
survive a disconnect. mosh is client-side — the connection survives roaming.
Without tmux a real failure (or a codespace stop) loses the session; without
mosh every tunnel ride drops you. Use both.

### Tailscale: how it works

We use `ghcr.io/tailscale/codespace/tailscale` and set **no `TS_AUTH_KEY`**.
Read `src/tailscale/tailscaled-devcontainer-start.sh` in that repo: it runs
`tailscale up` *only* inside `if [[ -n "$auth_key" ]]`. With no key, the feature
reduces to "install tailscale, start tailscaled" — which is exactly what we
want, and every objection to it lives in the auth-key path we don't use:

- hardcoded `--hostname=${CODESPACE_NAME}` — auth-key path only
- `--accept-routes` — auth-key path only
- issue #56, `TS_AUTH_KEY` not reliably present at entrypoint time — moot, no key
- DNS bugs from rewriting `/etc/resolv.conf` — we pass `--accept-dns=false`

Three properties of the feature carry the design:

- `capAdd: [NET_ADMIN, NET_RAW, MKNOD]` plus its own `mknod /dev/net/tun`, which
  is why **kernel mode** works. Kernel mode is required: userspace networking
  cannot carry mosh's UDP, and mosh is Tailscale's entire justification here.
- It registers an **`entrypoint`**, which re-runs on every container start. So
  `tailscaled` comes back on stop→start with no help from us;
  `.devcontainer/post-start.sh` is only a safety net.
- It mounts a named volume `tailscale-${devcontainerId}` at
  `/var/lib/tailscale`. `devcontainerId` is stable across rebuilds, so node
  identity survives stop/start **and Rebuild Container**.

Authentication is therefore a one-time manual step per codespace:

```sh
tailscale up --advertise-tags=tag:codespace --hostname=codespace-meta \
             --ssh --accept-dns=false --accept-routes=false
```

`sudo` **is** needed, unless the operator has been set. The socket really is
world-writable (`srw-rw-rw-`, from the feature's `umask 0`) — but that is not
what tailscaled checks. It authorises by the **calling process's uid**, so an
unprivileged `tailscale up` fails with `Access denied: checkprefs access
denied`. `post-start.sh` now runs `sudo tailscale set --operator=$USER` on
every start, which is what makes unprivileged `tailscale up/status/ping` work;
without it the status checks in `post-start.sh` and `.bashrc` silently degrade
too. Add `--qr` for a scannable code when doing this from a phone.

`--advertise-tags` works with interactive login because `tagOwners` lists
`autogroup:admin` and you are an admin; the device registers as the tag and
loses its user identity, exactly as a tagged auth key would. **Tagged devices
have no key expiry**, so this genuinely never needs repeating — only a
delete-and-recreate forces a new login.

The cost of this design: both auth events need a browser at *creation* time. If
the codespace is ever reaped while you are phone-only, re-creating it needs two
browser round trips. Android handles both fine, so this is degraded rather than
blocked.

### Tailnet policy

Lives in [`tailscale/acl.json`](tailscale/acl.json), which is the source of
truth: paste it **whole** into <https://login.tailscale.com/admin/acls>, and
re-export over it after any web-UI edit or the copy drifts from what is
enforced. Nothing pushes it automatically.

The existing policy was already **default-deny** — the blanket
`{"src":["*"],"dst":["*:*"]}` starter rule is commented out — which does most of
the work:

- `tag:codespace` appears as `src` in **no** rule → the codespace reaches
  nothing on the tailnet. The untrusted posture we want, for free. (ACLs govern
  tailnet traffic only; ordinary internet access is unaffected.)

  Confirmed on the data plane: from inside the codespace, TCP to a listening
  port on `procyon-nixos` hangs until timeout (packets dropped), while
  `github.com:443` connects in 17 ms.

  **Do not test this with `tailscale ping`** — it is a disco-level probe that
  bypasses ACL filtering and answers `pong` even when every data packet is
  denied. Testing that way reports a security failure that is not real. Use a
  real TCP connection and watch the timing: dropped shows as a full timeout,
  permitted-but-closed as an instant refusal.
- `erkkahe@gmail.com → *:*` already covers inbound from your devices, including
  mosh's UDP 60000–61000 and any dev-server ports.

Added: `tag:codespace` to `tagOwners`, and an `ssh` block — the latter
**required**, because Tailscale SSH is default-deny and `tailscale up --ssh`
without it locks out everyone including you.

A `tag:sandbox` for the Claude sandbox was designed and then **dropped**: every
test it would have enabled is either done inside the codespace via
`gh codespace ssh`, or subsumed by the mosh test, which has to come from the
laptop anyway. Reinstate it only if relaying commands becomes real friction —
it needs a `tagOwners` entry, a `tag:sandbox → tag:codespace:*` acl, a matching
`ssh` rule with `action: "accept"` (a tagged src has no user identity, so
`"check"` cannot be satisfied), and a reusable ephemeral key. It would run in
userspace mode: the sandbox has `CapEff` of 0 and no `/dev/net/tun`, so kernel
mode is out — meaning it could test SSH but never mosh.

**Do not reuse `tag:jyu`.** It carries an active grant letting two external
collaborators reach tagged hosts on ports 80/443; that would expose every dev
server in the codespace to them.

## Verified facts and gotchas

Checked against current docs, the `gh` source, Tailscale's feature source, and
— for everything dated 2026-07-30 — a real codespace. Several of these
contradict what this README used to claim.

**`gh codespace ssh` requires the `sshd` feature.** The base image
(`mcr.microsoft.com/devcontainers/base`) ships no SSH server, and Codespaces
only injects one into its own default image. Without
`ghcr.io/devcontainers/features/sshd:1`, every gh control-plane operation —
`ssh`, `logs`, `cp` — fails with `failed to start SSH server`, and `gh
codespace logs` fails the same way, so you cannot even read the build log to
diagnose it. This README previously claimed ssh worked; it never had, because
no codespace had ever been created against this config.

**`gh codespace ports` fails on a JSONC devcontainer.json** with `failed to
convert json to standard json` — gh cannot parse the comments. Harmless here
(Tailscale reaches ports directly) but it rules out `gh`-based port forwarding
while the comments stay.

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

**A `gh auth login` token is enough — no PAT needed.** The `/user/codespaces`
docs say *"OAuth app tokens and personal access tokens (classic) need the
`codespace` scope"*, which rules out **fine-grained** tokens but explicitly
allows the OAuth token `gh auth login` already gives you. So:

```sh
gh auth login -h github.com -p https -s codespace --skip-ssh-key
```

is the whole story — a device code, no settings UI, no scope grid. Verified
against `/user/codespaces`. The tradeoff versus a classic PAT is that an OAuth
token has no expiry to auto-revoke; `gh auth logout` is the manual equivalent.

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

**Done:** `.secrets/gh-token` holds a `gh auth login` OAuth token, scopes
`repo, gist, read:org, codespace`, verified against `/user/codespaces`. OAuth app
tokens *are* supported there — the docs line only rules out **fine-grained**
PATs — so no classic PAT was needed, and `gh auth login` needs no visit to the
settings UI beyond entering a device code.

**Also done** (2026-07-28), never yet run against a real codespace: the
Tailscale feature and `postStartCommand` in `devcontainer.json`,
`.devcontainer/post-start.sh`, `mosh` added to `on-create.sh`, `client/up`, and
`tailscale/acl.json` rewritten as a paste-whole policy.

**Blocking on you:** paste [`tailscale/acl.json`](tailscale/acl.json) whole into
<https://login.tailscale.com/admin/acls>. It is the only blocking item, and no
auth keys are needed — authentication is interactive now.

**Then, in order:**

0. **Commit and push.** The codespace is built from the GitHub repo, not from a
   local checkout, so none of the above takes effect until it is on `main`.

1. **Create a throwaway to test against**, with a browser to hand. Idle timeout
   is create-only, so a 5-minute one is the only way to answer the timeout
   question in minutes rather than hours — and every other test runs on it too:

   ```sh
   gh codespace create -R teekuningas/codespace-meta --default-permissions \
       --idle-timeout 5m --retention-period 1h -d throwaway
   gh codespace ssh -R teekuningas/codespace-meta
   # inside:
   tailscale up --advertise-tags=tag:codespace --hostname=codespace-meta \
                --ssh --accept-dns=false --accept-routes=false
   ```

2. **Verify it survives a restart** — `gh codespace stop`, then
   `gh codespace ssh -- tailscale status`. This tests the two claims the design
   rests on: that the feature's entrypoint re-runs on start, and that the
   `tailscale-${devcontainerId}` volume preserves node identity.

3. **ACL negative test** — `tailscale ping procyon-nixos` from inside must
   *fail*. Confirms `tag:codespace` is genuinely default-denied outbound.

4. **Client→codespace over the tailnet** —
   `tailscale ssh vscode@codespace-meta` from the laptop.

5. **Does mosh work over `tailscale ssh`?** Untested and load-bearing:
   `client/up` defaults to `mosh --ssh="tailscale ssh"`. If mosh cannot use it
   as a transport, the fallback is `CS_SSH=ssh` with openssh and a key — which
   reintroduces exactly the phone-side key management Tailscale SSH was chosen
   to avoid. Resolve early.

6. **The idle-timeout experiment.** Still unresolved, still
   architecture-deciding. Best run as: you hold a real mosh session open from
   the laptop for ~10 minutes against a codespace created with
   `--idle-timeout 5m`, while Claude polls
   `gh api /user/codespaces/$NAME --jq .state` from the sandbox. That exercises
   mosh itself rather than a proxy for it.
   Survives → tailnet sessions count as activity. Dies → confirmed invisible,
   and we design around it (240 min, `claude --continue` resumability, frequent
   pushes).

7. **Delete the throwaway, then create the keeper.** Delete first: two live
   codespaces both advertising `--hostname=codespace-meta` collide, and MagicDNS
   resolves that by silently naming the second one `codespace-meta-1`.

   ```sh
   gh codespace delete -c <throwaway-name>
   gh codespace create -R teekuningas/codespace-meta --default-permissions \
       --idle-timeout 240m --retention-period 720h
   ```

   Then authenticate Tailscale and `claude` once more. A new codespace means a
   new `devcontainerId`, so a new volume and a fresh login — the accepted cost
   of having no stored auth key. After this it should not recur.

8. **Only then: the phone.** Termux + `gh` + `mosh` + `tailscale`, `gh auth
   login` by device flow (no token to transfer), and `client/up` behind a
   Termux:Widget button.

**Headless creation gotcha:** `customizations.codespaces.repositories` triggers a
browser authorization prompt on *create*. Start/stop never re-prompts, so this
only bites on a cold re-create — another reason for 30-day retention. Use
`gh codespace create --default-permissions` to stay headless while testing, at
the cost of cross-repo access from `get`.
