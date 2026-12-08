{
  description = "My home manager configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Flake index: home-manager (and any future third-party flake) is reached
    # through omniflake instead of being a direct input.
    # https://omniflake.com/docs/using
    omniflake.url = "github:fzakaria/omniflake";
    omniflake.inputs.nixpkgs.follows = "nixpkgs";

    # Direct input: omniflake's "claude-code-nix" is a different (dead) fork,
    # and sadjow's is not in the index. Only its overlay is used, so the
    # package is built from our nixpkgs and the follows just avoids fetching
    # a second one.
    claude-code.url = "github:sadjow/claude-code-nix";
    claude-code.inputs.nixpkgs.follows = "nixpkgs";

    # Not a flake input: jolt's flake.nix sets `self.submodules = true`, which
    # Lix rejects unless the experimental `flake-self-attrs` feature is on.
    # Taking the source (with its vendor/ submodules) and calling its outputs
    # below keeps every machine on stock settings. Tracks `main` (jolt moves
    # fast), so `nix flake update` advances it; the lock pins the exact rev.
    jolt.url = "git+https://github.com/jolt-lang/jolt?ref=main&submodules=1";
    jolt.flake = false;
  };

  outputs = {nixpkgs, omniflake, claude-code, jolt, ...} :
    let
      inherit (nixpkgs) lib;

      # Machines differ by user and by system. `apply` resolves
      # <whoami>@<currentSystem>, so a new box needs no change here as long as
      # its pair is covered by these two lists.
      usernames = [ "tianluo" "admin" ];
      systems = [ "aarch64-darwin" "x86_64-linux" "aarch64-linux" ];

      mkPkgs = system: import nixpkgs {
        inherit system;
        # claude-code is unfree; allow it by name rather than everything
        config.allowUnfreePredicate = pkg: lib.getName pkg == "claude-code";
        overlays = [
          # claude-code tracks sadjow/claude-code-nix rather than nixpkgs
          claude-code.overlays.default
          # jolt's own outputs, built from this package set. Upstream lists
          # only x86_64-linux and aarch64-darwin, so elsewhere pkgs.jolt is
          # absent and home.nix skips it.
          (final: prev:
            let
              system = prev.stdenv.hostPlatform.system;
              outputs = (import "${jolt}/flake.nix").outputs {
                self = jolt;
                nixpkgs = { inherit lib; legacyPackages.${system} = final; };
                makes = null; # devShell only
              };
            in
            lib.optionalAttrs (outputs.packages ? ${system}) {
              jolt = outputs.packages.${system}.jolt;
            })
          # tuios 0.12.0 is on nixpkgs master but not yet nixos-unstable; the
          # hashes are master's. The guard retires this once nixpkgs catches up.
          # The test sits inside the value, not around the attribute set:
          # deciding which names an overlay returns from prev recurses.
          (final: prev: {
            tuios =
              if lib.versionOlder prev.tuios.version "0.12.0" then
                prev.tuios.overrideAttrs (finalAttrs: old: {
                  version = "0.12.0";
                  src = old.src.override {
                    tag = "v${finalAttrs.version}";
                    hash = "sha256-74V4F/xyDyWmJtmhIlpfSyAa0018SWw/dr2RsF4gGdM=";
                  };
                  vendorHash = "sha256-DtMxCwM/rv2JX72o7m5OEHVcvl+XZBgB9pvmRaPhUuU=";
                })
              else
                prev.tuios;
          })
        ];
      };

      # one package set per system, imported at most once each however many
      # users share it
      pkgsBySystem = lib.genAttrs systems mkPkgs;

      # nixpkgs follows above, so these evaluate against our package set
      home-manager = omniflake.flakes.home-manager;
      doom-emacs = omniflake.flakes.nix-doom-emacs-unstraightened;

      # gui is a property of the machine, not of the user. Only the Mac has a
      # screen today, so it tracks the system; a Linux desktop would override
      # this one line. home.nix still treats gui and isDarwin as separate axes.
      guiFor = system: system == "aarch64-darwin";

      mkHome = { system, username }:
        home-manager.lib.homeManagerConfiguration {
          pkgs = pkgsBySystem.${system};
          extraSpecialArgs = { inherit username; gui = guiFor system; };
          modules = [ ./home.nix doom-emacs.homeModule ];
        };
    in {
      # "<user>@<system>" for every pair, which is what `apply` builds. The bare
      # "tianluo" stays as the Mac's fallback, since that is where
      # `home-manager switch --flake .` lands when no <user>@<hostname> matches.
      homeConfigurations =
        lib.listToAttrs (
          map (c: lib.nameValuePair "${c.username}@${c.system}" (mkHome c)) (
            lib.cartesianProduct {
              username = usernames;
              system = systems;
            }
          )
        )
        // {
          "tianluo" = mkHome {
            username = "tianluo";
            system = "aarch64-darwin";
          };
        };
    };
}
