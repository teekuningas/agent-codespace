{
  description = "A disposable GitHub Codespace as an agent dev box";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = f:
        nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (pkgs: rec {
        default = agent-codespace;

        # The script is installed verbatim and only wrapped, so `nix run` and a
        # git clone on a phone run byte-identical code. gh is the whole runtime
        # dependency; the rest is what a wrapped PATH must not lose.
        agent-codespace = pkgs.stdenv.mkDerivation {
          pname = "agent-codespace";
          version = "0.1.0";
          src = ./.;
          nativeBuildInputs = [ pkgs.makeWrapper ];
          dontBuild = true;
          installPhase = ''
            runHook preInstall
            install -Dm755 bin/agent-codespace $out/bin/agent-codespace
            wrapProgram $out/bin/agent-codespace --prefix PATH : ${
              pkgs.lib.makeBinPath [
                pkgs.gh
                pkgs.coreutils
                pkgs.gnugrep
                pkgs.gnused
                pkgs.bash
              ]
            }
            runHook postInstall
          '';
          meta = {
            description = "Create and attach to disposable agent codespaces";
            mainProgram = "agent-codespace";
            platforms = systems;
          };
        };
      });

      apps = forAllSystems (pkgs: {
        default = {
          type = "app";
          program = nixpkgs.lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.agent-codespace;
        };
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [ pkgs.gh pkgs.shellcheck pkgs.shfmt ];
        };
      });
    };
}
