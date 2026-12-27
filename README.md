<h1 align="center">JEEBIS / dotfiles</h1>

<p align="center">NixOS · Niri · Quickshell · Home Manager</p>

![Afterglow desktop with a small clock above a lighthouse casting six bands of light over the sea](docs/media/afterglow.webp)

<p align="center">
  <a href="#desktop">Desktop</a> ·
  <a href="#jeebis-island">Jeebis Island</a> ·
  <a href="#themes">Themes</a> ·
  <a href="#setup">Setup</a> ·
  <a href="docs/README.md">日本語ドキュメント</a>
</p>

## Desktop

**余光 · Afterglow** takes its colors from the lighthouse at dusk. The six colors in its beam reappear in the terminal and flash across the Island when a task finishes.

![Niri tiling three Ghostty windows with Helix editing the Mejiro module, a wallpaper preview in Yazi and a fish prompt](docs/media/workspace.webp)

Three Ghostty windows share the screen. [Helix](docs/helix-keybindings.md) is open to the [Mejiro IME configuration](nixos/input-method.nix) on the left, with [Yazi](docs/yazi-keybindings.md) above [fish](docs/terminal-keybindings.md) on the right. In [Niri](docs/niri-keybindings.md), the four-pixel focus ring fits the gap between windows.

## Jeebis Island

<p align="center">
  <a href="docs/media/progress.mp4"><img src="docs/media/activity.webp" alt="The clock turns into a progress ring and a check mark appears when the archive finishes"></a>
</p>

Pull [Control Center](docs/media/motion/drawer.mp4) down from the top right. On the left, [Notification Center](docs/media/motion/peek.mp4) peeks out and slips away if you leave it alone.

**[Motion Gallery](docs/motion-gallery.md)** · [Timer](docs/media/timer.mp4) · [Agents](docs/media/agents.mp4) · [Progress](docs/media/progress.mp4) · [Island controls](docs/tide-island.md)

| Notifications · `Super+N` | Control Center · `Super+Space` |
| :---: | :---: |
| ![Three completed tasks grouped by app in the notification panel](docs/media/notifications.webp) | ![Idle media controls above blue volume and gold brightness sliders](docs/media/controls.webp) |

Both panels share a 340-pixel width. [Watch the notification panel resize](docs/media/notifications.mp4) as messages arrive, a group opens and a search narrows the list. In Control Center, the media row stays in place between tracks. The cloud beside the date opens the forecast. The sun on the gold slider shows brightness. A slash means the display has no brightness control available.

The screenshots and recordings come from an isolated Niri session running the same shell. Task events, weather and the 65% brightness reading are examples. Available controls depend on the hardware.

## Themes

![Amane lock screen with the clock above a train crossing a bridge in the rain](docs/media/amane-lock.webp)

**雨音 · Amane** on the lock screen. Each [preset](files/desktop/presets.json) pairs a palette with desktop and lock wallpapers. I use `jeebis-desktop theme menu` to preview them and mix colors and wallpapers separately in the [theme settings](docs/theme-tooling.md).

| 余光 · Afterglow | 雨音 · Amane |
| :---: | :---: |
| ![Blue twilight and a lighthouse](docs/media/themes/afterglow.webp) | ![A train in violet rain](docs/media/themes/amane.webp) |
| **白磁 · Hakuji** | **残火 · Ember** |
| ![Snowy mountains in a pale daylight palette](docs/media/themes/hakuji.webp) | ![Amber sunlight over harbor cranes](docs/media/themes/ember.webp) |
| **深翠 · Shinsui** | **Kanagawa** |
| ![A moonlit green forest and waterfall](docs/media/themes/shinsui.webp) | ![A wave breaking over a coffee cup](docs/media/themes/kanagawa.webp) |
| **Tokyo Night** | **Catppuccin** |
| ![A blue city skyline at night](docs/media/themes/tokyonight.webp) | ![A prism splitting light on a dark background](docs/media/themes/catppuccin.webp) |

## Setup

This is my personal configuration. The PC profiles assume an x86_64 machine, the user `jeebis` and a checkout at `/home/jeebis/dotfiles`. Review the [host settings](docs/machine-profiles.md) before applying them. On NixOS the first run can create an integration flake under `/etc/nixos` and activate a system generation.

- **[NixOS](docs/nixos-install.md)** runs the desktop shown above.
- **[Omarchy](hosts/omarchy.nix)** keeps the host's Hyprland session and input method.
- **[Nix-on-Droid](docs/android-install.md)** shares the command-line tools and uses upstream Helix on aarch64.

With Git and Nix available, I use a clean checkout for the first install.

```sh
git clone https://github.com/JEEBIS27/dotfiles.git ~/dotfiles
cd ~/dotfiles
nix --extra-experimental-features 'nix-command flakes' run "git+file://$PWD#just" -- host
```

After checking the detected host, replace `host` with `switch` to apply the configuration. On an existing installation, `just sync` pulls the current branch and applies its pinned inputs. Account sign-ins are [machine-local](docs/authentication.md).

## Documentation

[日本語ガイド](docs/README.md) · [Desktop modules](docs/desktop-architecture.md) · [Packages](docs/managed-items.md) · [Development](docs/development.md)

## Credits

Jeebis Island grew out of [Tide Island](vendor/jeebis-tide-shell/PROVENANCE.md) ([GPLv3](vendor/jeebis-tide-shell/LICENSE)). The [desktop helpers](vendor/desktop-runtime/PROVENANCE.md) come from [Omarchy](https://github.com/basecamp/omarchy) ([MIT](vendor/desktop-runtime/LICENSE)). The bundled Yazi themes include their own notices for [Kanagawa](files/yazi/flavors/kanagawa.yazi/LICENSE) and [Tokyo Night](files/yazi/flavors/tokyonight-night.yazi/LICENSE).

The bundled fonts are [Inter Variable](vendor/jeebis-tide-shell/Tide-island-app/RES/InterVariable.ttf) (Copyright 2016 The Inter Project Authors) and [Lora](vendor/jeebis-tide-shell/Tide-island-app/RES/Lora-Regular.ttf) (Copyright 2011 The Lora Project Authors). Both use the [SIL Open Font License 1.1](vendor/jeebis-tide-shell/Tide-island-app/RES/OFL.txt).
