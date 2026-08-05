# agent-codespace

A disposable dev box with nix, unix tooling and Claude Code, into which you
pull whichever repos you need. The isolation is that it is a GitHub Codespace —
not your machine — so the client needs nothing but `gh`, and it works from a
phone.

## Install

Every channel ships the same script; they differ only in who puts it on `PATH`.

```sh
nix profile add github:teekuningas/agent-codespace     # or: nix run github:…
```

```sh
git clone https://github.com/teekuningas/agent-codespace   # anywhere, incl. Termux
./agent-codespace/bin/agent-codespace
```

`gh` is the only runtime dependency, and the nix package bundles it. Any
command logs you in on first use.

## Use

```sh
agent-codespace          # attach to a codespace, creating one if there are none
```

That is the whole normal path, at the start of a session and after your phone
sleeps alike. With several alive you get a numbered menu; with one it just
goes. Nothing ever requires typing a name.

```sh
agent-codespace new      # a fresh one even if others exist
agent-codespace ls       # what exists, and how long since you used each
agent-codespace stop     # free the compute now; the disk survives
agent-codespace rm       # delete for good
```

`stop`, `rm` and `resume` take an optional name, and otherwise offer the menu.
`--help` lists the options — `--repo`, `--machine`, `--idle-timeout`,
`--retention` — and shows the defaults your build was wrapped with.

You land in `workspace/`, empty:

```sh
get pnb docs          # owner defaults to teekuningas
get someone/theirs    # or give one explicitly
get                   # list what is cloned
```

Then run `claude` yourself. It can push to any `teekuningas/*` repo; git
identity comes from your GitHub account automatically.

**Commit and push before you stop.** Codespaces here are disposable and
retention deletes them; nothing in `workspace/` is backed up.

**The very first create stops** and prints an `allow_permissions` URL.
Authorize it in a browser and run the command again unchanged.

## Forking it

Change `REPO` in `bin/agent-codespace` to your fork, and the
`customizations.codespaces.repositories` block in
`.devcontainer/devcontainer.json` to your own `owner/*` — that block is what
lets the codespace reach your other repos. Everything else is defaults.
