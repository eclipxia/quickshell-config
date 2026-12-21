{
  description = "Quickshell bar (niri) with its runtime dependencies";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      lib = nixpkgs.lib;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      # Tools the helper scripts call. niri, rofi, dolphin, kdeconnect and nvidia-smi are
      # deliberately left to the system PATH so they match the running compositor/driver.
      runtimeDeps =
        pkgs: with pkgs; [
          quickshell
          coreutils
          findutils
          gawk
          gnugrep
          gnused
          procps
          jq
          ddcutil
          systemd
          libnotify
          (python3.withPackages (ps: [ ps.python-dateutil ]))
        ];

      mkConfig =
        pkgs:
        pkgs.stdenvNoCC.mkDerivation {
          pname = "quickshell-config";
          version = "0.1";
          src = lib.cleanSourceWith {
            src = ./.;
            filter =
              path: _type:
              let
                n = baseNameOf path;
              in
              !(
                lib.hasPrefix "flake." n
                || lib.hasInfix ".pre-" n
                || builtins.elem n [
                  ".git"
                  ".gitignore"
                  "result"
                  "proton.ics.url"
                  "local-events.txt"
                ]
              );
          };
          buildInputs = [ pkgs.bash ];
          dontBuild = true;
          installPhase = ''
            runHook preInstall
            mkdir -p $out/share/quickshell
            cp -r . $out/share/quickshell
            patchShebangs $out/share/quickshell/*.sh
            # helper scripts are referenced through $HOME/.config/quickshell; point them at the store copy
            for f in $out/share/quickshell/*.qml; do
              substituteInPlace "$f" \
                --replace-quiet 'Quickshell.env("HOME") + "/.config/quickshell/' "\"$out/share/quickshell/"
            done
            runHook postInstall
          '';
        };

      mkBar =
        pkgs:
        let
          config = mkConfig pkgs;
        in
        pkgs.writeShellScriptBin "qs-bar" ''
          export PATH=${lib.makeBinPath (runtimeDeps pkgs)}:$PATH
          # calendar links / local events stay writable in the normal config dir
          export QS_DATA_DIR="''${QS_DATA_DIR:-''${XDG_CONFIG_HOME:-$HOME/.config}/quickshell}"
          exec ${pkgs.quickshell}/bin/quickshell -p ${config}/share/quickshell "$@"
        '';
    in
    {
      packages = forAllSystems (pkgs: {
        config = mkConfig pkgs;
        default = mkBar pkgs;
      });

      apps = forAllSystems (pkgs: {
        default = {
          type = "app";
          program = "${mkBar pkgs}/bin/qs-bar";
        };
      });

      devShells = forAllSystems (pkgs: {
        # `nix develop`, then `quickshell -p .` runs the working copy live
        default = pkgs.mkShell {
          packages = runtimeDeps pkgs ++ [ pkgs.nixfmt-tree ];
          QS_DATA_DIR = toString ./.;
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);

      # programs.qs-bar.enable = true;  then start it with: spawn-at-startup "qs-bar" in niri
      nixosModules.default =
        {
          config,
          lib,
          pkgs,
          ...
        }:
        {
          options.programs.qs-bar.enable = lib.mkEnableOption "the quickshell bar";
          config = lib.mkIf config.programs.qs-bar.enable {
            environment.systemPackages = [ self.packages.${pkgs.stdenv.hostPlatform.system}.default ];
            fonts.packages = [ pkgs.nerd-fonts.jetbrains-mono ];
          };
        };
    };
}
