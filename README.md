# quickshell-config

A [Quickshell](https://quickshell.org) bar and app launcher for niri.

## Run it without NixOS

You need Nix with flakes enabled, and a running niri session.

```sh
nix run github:eclipxia/quickshell-config        # try it
nix profile add github:eclipxia/quickshell-config  # install `qs-bar`
```

In `~/.config/niri/config.kdl`:

```kdl
spawn-at-startup "qs-bar"
binds {
    Mod+Space { spawn "qs-bar" "ipc" "call" "launcher" "toggle"; }
    Mod+V     { spawn "qs-bar" "ipc" "call" "clipboard" "toggle"; }
}
```

- **Graphics:** Intel and AMD work as is. With NVIDIA's driver, start it
  through [nixGL](https://github.com/nix-community/nixGL).
- **Lock:** install your distro's `swaylock`; the built-in lock screen is only
  used on NixOS.
- **Launcher commands:** `/tmux`, `/fzg` and `/run` open `kitty` (some through
  `zsh`). `/fzg`, `/fzp` and `/fzsp` appear with
  [fzg](https://github.com/eclipxia/fzg) set up. Set `QS_FLAKE_DIR` to a system
  flake for `/pkg`, `/option` and `/update`.

## NixOS

Import `nixosModules.default` and set `programs.qs-bar.enable = true;`.
