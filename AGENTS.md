# Nix Home Manager Configuration

This is a Home Manager flake for user "tianluo", shared by an Apple Silicon Mac
(`aarch64-darwin`) and headless NixOS machines (`x86_64-linux`, `aarch64-linux`).
It declaratively manages the shell environment, editor tooling, CLI packages, and dotfiles.

## Key files
- `flake.nix` — Flake entry point; pins `nixpkgs` (nixos-unstable), reaches `home-manager` and `nix-doom-emacs-unstraightened` through the `omniflake` index, takes `claude-code` (sadjow/claude-code-nix) as a direct input surfaced through an overlay, and takes `jolt` (jolt-lang/jolt) as a non-flake source whose outputs an overlay calls. `mkPkgs system` builds the package set and `mkHome { system, gui }` the configuration, so every machine shares one `home.nix`
- `home.nix` — The actual Home Manager module (programs, packages, dotfile symlinks); takes `gui` as a module argument
- `devenv.nix` / `devenv.yaml` — devenv dev environment (git, jq, pi-coding-agent)
- `dotfiles/nvim/` — Neovim config, symlinked into `~/.config/nvim`

## Commands

Run `devenv shell` to enter the dev environment, then use:
- `apply` — apply home config (`home-manager switch --flake ".#$(whoami)@$(nix eval --impure --raw --expr builtins.currentSystem)"`)
- `update` — refresh pinned inputs (`nix flake update`)
- `check` — validate config without applying (same attribute as `apply`, with `home-manager build`)

The scripts derive the attribute from `whoami` and `builtins.currentSystem` rather than
hardcoding one, so the same command is correct on every machine. Hardcoding
`.#tianluo` would silently build the *Darwin* configuration on a Linux box.

## Conventions
- Configurations are the cross product of two lists in `flake.nix`:
  `usernames = [ "tianluo" "admin" ]` and
  `systems = [ "aarch64-darwin" "x86_64-linux" "aarch64-linux" ]`, built with
  `lib.cartesianProduct` into `"<user>@<system>"` attributes, plus a bare
  `tianluo` for the Mac (that is what `home-manager switch --flake .` falls back
  to when no `<user>@<hostname>` attribute matches). `apply` resolves
  `<whoami>@<currentSystem>`, so a new machine needs no flake change as long as
  its pair is already listed. Adding a user is one word in `usernames`
- `pkgsBySystem = lib.genAttrs systems mkPkgs` gives one package set per system,
  imported at most once however many users share it. `genAttrs` is lazy, so
  systems nobody evaluates cost nothing
- Two independent axes, deliberately not conflated:
  - `gui`, passed through `extraSpecialArgs` — desktop vs headless. `gui = false`
    drops Ghostty and swaps Doom's Emacs for `emacs-nox`
  - `pkgs.stdenv.hostPlatform.isDarwin`, read inside `home.nix` — macOS vs Linux.
    It picks the home directory, chooses `ghostty-bin` over the source build, and
    gates the launchd block
  Which machines get a GUI is selected centrally by `guiFor` in `flake.nix`
  (today: `system == "aarch64-darwin"`), but `home.nix` still reads the two as
  separate axes, so a Linux desktop is a change to `guiFor` alone. Keep new
  conditionals on whichever axis actually applies
- `username` reaches `home.nix` through `extraSpecialArgs` alongside `gui`, and
  `home.username` and `home.homeDirectory` are both derived from it — the latter
  by prefixing `/Users/` or `/home/`, since standalone Home Manager gives
  `homeDirectory` no platform-derived default (it is undefined for
  `stateVersion >= 20.09`). Home Manager's activation script hard-fails on a
  mismatch (`checkStringEq USER "$USER" <home.username>` in
  `modules/home-environment.nix`), so an attribute built for the wrong user
  aborts rather than writing to someone else's home
- Platform differences live in `home.nix` behind those two guards, not in
  per-machine modules. The file is small enough that one copy with guards beats
  three files to keep in sync
- `home.packages` is one flat, order-preserving list filtered with
  `lib.filter (p: p != null)`, with conditional entries written inline as
  `(pkgs.jolt or null)` or `(if gui then pkgs.foo else null)`. Appending
  conditionals with `++ lib.optional` instead would reorder the list and churn
  the profile hash on every machine for no behavioural change
- Keep `home.stateVersion` in sync with the Home Manager release
- Third-party flakes come from [omniflake](https://omniflake.com/docs/using) as
  `omniflake.flakes.<name>`, not direct inputs. `omniflake.inputs.nixpkgs.follows = "nixpkgs"`
  makes every indexed flake evaluate against our `nixpkgs`
- `nixpkgs` and `claude-code` stay direct inputs: the first is the one
  omniflake substitutes into indexed flakes, and the second is absent
  from the index — omniflake's `claude-code-nix` name belongs to an unrelated
  fork whose source 404s. Only its overlay is used, so `claude-code` builds
  against our `nixpkgs`, and `mkPkgs` admits it through an
  `allowUnfreePredicate` naming that one package rather than `allowUnfree`
- `jolt` is not in the index either, and is a `flake = false` input
  (`git+https://…?ref=main&submodules=1`, since the build needs its
  `vendor/` submodules). It tracks the `main` branch rather than a release tag,
  because jolt moves quickly: `nix flake update` (or `nix flake update jolt`
  alone) advances it to the branch tip, and the lock records the exact rev. Its `flake.nix` declares `self.submodules = true`, which Lix
  refuses without the experimental `flake-self-attrs` feature, so the overlay
  imports that file and calls `outputs` itself, handing it our package set as
  `nixpkgs.legacyPackages`. Upstream builds only `x86_64-linux` and
  `aarch64-darwin`; the overlay adds `pkgs.jolt` only there, and `home.nix`
  lists it as `(pkgs.jolt or null)`
- tuios is pinned ahead of nixos-unstable by an overlay in `mkPkgs` (0.12.0,
  with nixpkgs master's hashes). It applies only while `prev.tuios.version` is
  older, so it goes inert once nixpkgs catches up; delete it then. The version
  test sits inside the `tuios` value: an overlay whose attribute *names* depend
  on `prev` recurses
- `nix flake update` advances `home-manager` by advancing `omniflake`, whose index
  carries the pin — so the rev tracks omniflake's pinning cadence, not `master` tip
- Neovim comes from `nixpkgs` unpinned (0.12 series). The config tracks
  AstroNvim `^6` (`dotfiles/nvim/lua/lazy_setup.lua`), whose nvim-treesitter is
  the `main` branch: it requires Neovim 0.12 and compiles parsers with the
  `tree-sitter` CLI and a C compiler, hence `pkgs.tree-sitter` in
  `home.packages`. AstroNvim v5's nvim-treesitter `master` branch breaks on 0.12
  (render-markdown errors in `treesitter.lua` `get_range`), so the AstroNvim
  major and the Neovim series move together — do not pin one without the other
- Launchd agents do not source `hm-session-vars.sh`, so
  `launchd.agents.emacs.config.EnvironmentVariables` hands the daemon
  `home.sessionVariables` plus `TERMINFO_DIRS`. Without the latter a tty frame
  in Ghostty dies on "Terminal type xterm-ghostty is not defined" — the entry
  lives in the profile's `share/terminfo`, off the compiled-in ncurses path, and
  the client's own environment does not help because the lookup happens in the
  daemon. The block is `lib.mkIf isDarwin` and has no Linux counterpart on
  purpose: Home Manager's systemd user unit runs `ExecStart` through a login
  shell (`$SHELL -l -c`), which sources the session variables already. Setting
  `launchd.agents.*` on Linux would be inert rather than an error —
  `launchd.enable` defaults to `isDarwin` — but the guard says why
- The tuios daemon is owned by the service manager — `launchd.agents.tuios`
  (`KeepAlive`) on Darwin, `systemd.user.services.tuios` (`Restart=always`)
  on Linux — so it never inherits a shell's environment. Panes inherit the
  daemon's env; one auto-spawned from inside a devenv shell hands every pane
  that `DEVENV_ROOT`, and devenv's hook then treats each pane as already
  active and never switches projects. A second daemon exits 1 while the socket
  is held, so the service retries every 10s until a stale daemon is killed.
  Both run `${config.home.profileDirectory}/bin/tuios`, not a store path, and
  the systemd unit sets `X-RestartIfChanged = false`: a switch must never
  restart the daemon, since that closes every pane, including the one running
  `apply`. After a tuios upgrade, `tuios kill-server` picks up the new binary.
  Headless boxes also need `loginctl enable-linger`, or the daemon and every
  pane go away with the last SSH session
- tuios settings that Nix owns go in a `config.d/nix.toml` drop-in
  (`home.file`, under `~/Library/Application Support/tuios` on macOS and
  `$XDG_CONFIG_HOME/tuios` elsewhere, which is adrg/xdg's config home), never
  `config.toml`: that file stays writable for the settings page and
  `tuios set-config`, and wins over every drop-in. The drop-in sets the rail's
  agent row to show `$context`, `$cost` and `$model` on every row. Those values
  come from the Claude Code status line feed
  (`tuios integration install claude-code --statusline`), which lives in the
  mutable `~/.claude/settings.json` and is not managed here
- On NixOS the machine's own `configuration.nix` must carry
  `programs.fish.enable = true` and `users.users.tianluo.shell = pkgs.fish`;
  standalone Home Manager cannot register a login shell in `/etc/shells`.
  Headless boxes also need `loginctl enable-linger tianluo`, or the Emacs daemon
  exits with the SSH session that started it
- Fish is the primary shell; bash is available as a fallback
- `~/.omlx/bin` is on `home.sessionPath` (Darwin only) because oMLX's installer
  otherwise appends a PATH block to `~/.zshrc`. That turns the managed symlink
  into a regular file, and the next switch aborts with "would be clobbered".
  If that happens again, move the file aside and switch
- `home.nix` wraps devenv's zsh `_devenv_hook` (`lib.mkAfter`, so it follows
  the integration's `eval`) to re-run it until `PWD` settles. Upstream, a direct
  project→project `cd` makes the nested shell exit and the parent follow, but
  the parent's precmd has already run, so the new project only activates on the
  next prompt (cachix/devenv#3129, open as of 2.4.0). Drop the wrapper once
  that is fixed
- apple/container (`pkgs.container`, for running OCI images in lightweight
  VMs) comes from nixpkgs, which marks it `aarch64-darwin` only; `home.nix`
  lists it behind `lib.meta.availableOn`, so Linux profiles drop it. It was
  not in the binary cache at the time it was added, so a switch can end up
  compiling it with Swift.
  `container system start` registers the API server with launchd itself,
  using the store path it was started from (`CONTAINER_INSTALL_ROOT`), so
  after an upgrade run `container system stop && container system start`.
  Otherwise the service stays on the old path until GC deletes it
- Tailscale prefers a **system** tailscaled (root, real utun/tun device),
  which Home Manager cannot install, so it belongs to the host: nix-darwin's
  `services.tailscale.enable` on the Mac (`/etc/nix-darwin/flake.nix`, outside
  this repo), NixOS's `services.tailscale.enable` in `configuration.nix`, or
  a distro package. Only with one can every program reach *other* tailnet
  hosts; `tailscale ping` working while ssh/VNC fail is the symptom of its
  absence. Nothing here assumes which hosts have one: `home.nix` checks at
  runtime for the unit file (`/Library/LaunchDaemons/com.tailscale.tailscaled.plist`,
  shared by nix-darwin and `tailscaled install-system-daemon`; on Linux
  `tailscaled.service` under `/etc/systemd/system` or `/usr/lib/systemd/system`)
- Without one, the fallback is `pkgs.tailscale` run as an unprivileged user
  daemon (`launchd.agents.tailscaled` / `systemd.user.services.tailscaled`)
  with `--tun=userspace-networking`, state and socket in
  `$XDG_STATE_HOME/tailscale`. It stands down when the unit file exists — the
  launchd agent exits 0 (`KeepAlive.SuccessfulExit = false`), the systemd
  unit has negated `ConditionPathExists` — since two daemons would be two
  tailnet nodes. Userspace mode is enough for `tailscale serve` (publishing
  localhost-only servers over HTTPS, e.g. for the iPad), not for outbound
  connections. The CLI has no socket env var, so `home.packages` carries a
  `symlinkJoin` whose `bin/tailscale` is a script that adds `--socket` unless
  the system unit exists. Do not use `wrapProgram`: tailscale and tailscaled
  are one binary dispatching on argv[0], and the renamed `.tailscale-wrapped`
  would start the daemon. The socket path must stay under macOS's 104-byte
  `sun_path` limit. Log a user daemon in with `tailscale up --accept-dns=false`:
  it cannot write the system resolver config (`scutil` is denied). HTTPS for
  `serve` needs MagicDNS and HTTPS certificates enabled in the tailnet's
  admin console
- Ghostty is the default terminal emulator on the GUI profile; `ghostty-bin` is
  the prebuilt macOS app and is `aarch64-darwin` only, so `home.nix` selects the
  source build off Darwin
