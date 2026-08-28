# NVIDIA GPU — Omarchy bar widget

A lightweight Omarchy shell bar widget that shows NVIDIA GPU stats straight from
`nvidia-smi`: utilization, memory, temperature and power draw.

## What you get

- **Bar glyph** — NVIDIA icon with the current GPU temperature (e.g. `󰢮 41°`).
- **Popup panel** (click the glyph) with animated meters:
  - **Utilization** — GPU core load (%)
  - **Memory** — used / total (GiB)
  - **Temperature** — °C (0–100 scale)
  - **Power** — draw vs. power limit (W), or **Core clock** on cards that report
    no power telemetry (GP10x parts such as the MX150 return `[N/A]` for both
    `power.draw` and `power.limit`, which would otherwise leave a dead meter)
- Stats refresh every 2 seconds via a single `nvidia-smi --query-gpu` call.
- The widget hides itself automatically when no NVIDIA GPU / `nvidia-smi` is found.

### On hybrid laptops

On a machine that also has a second (non-NVIDIA) display device, the widget adds
an at-a-glance answer to "is the discrete card actually doing anything right
now?" — the question PRIME render offload otherwise leaves invisible:

![Bar glyph asleep and rendering](docs/bar-states.png)

- **The bar glyph dims** while the card is asleep, and turns the theme's urgent
  colour with a slow breathing pulse while it is rendering.
- **ACTIVE RENDERER** — two pills naming both GPUs, the live one lit.
- **GPU FOR NEW APPS** — `AUTO` / `INTEL` / `NVIDIA`. Sets the PRIME offload
  variables in the systemd user environment, which `uwsm-app` hands to every
  application Omarchy launches, so the choice applies without root and without
  restarting the session. Already-running apps and the compositor keep the GPU
  they started on. `AUTO` forces nothing: Linux has no per-application
  arbitration, so each app picks for itself.

![Panel asleep and rendering](docs/panel-states.png)

Detecting whether the card is busy uses three signals, because none is reliable
alone: `--query-compute-apps` does not list OpenGL clients, `utilization.gpu`
reads 0% under a light Vulkan load, and the core clock stays boosted for a few
seconds after the last client exits. The idle VRAM floor is learned at runtime
rather than assumed, so a card that also drives a display is not reported as
permanently busy.

None of this appears on single-GPU machines — there the widget behaves exactly
as it always has.

## Requirements

- [Omarchy](https://omarchy.org/) with the Omarchy shell (Quickshell)
- NVIDIA GPU with proprietary drivers and `nvidia-smi` on `PATH`
- `lspci` (pciutils) for the hybrid-laptop features; without it the widget
  simply omits them
- Verified on Omarchy 4.x / Hyprland 0.56.2, GeForce MX150 + Intel UHD 620

## Install

```bash
omarchy plugin add https://github.com/hidimapanov/omarchy-nvidia --enable
```

or clone manually:

```bash
git clone https://github.com/hidimapanov/omarchy-nvidia ~/.config/omarchy/plugins/dimapanov.nvidia
omarchy plugin enable dimapanov.nvidia
```

## Remove

```bash
omarchy plugin remove dimapanov.nvidia
```

## Configuration

No configuration needed. To move the widget between bar sections:

```bash
omarchy bar move dimapanov.nvidia --section left
```

The GPU selector is also usable from a terminal or a keybinding — handy for
launching a single game on the discrete card without leaving the mode on:

```bash
scripts/gpu-mode status          # auto | intel | nvidia
scripts/gpu-mode nvidia          # force OpenGL and Vulkan onto the dGPU
scripts/gpu-mode intel           # keep the dGPU out of it entirely
scripts/gpu-mode auto            # force nothing
scripts/gpu-mode path            # where the persistent setting is written
```

The chosen mode is written to `~/.config/environment.d/95-omarchy-gpu-mode.conf`
so it survives a reboot; `auto` deletes that file and restores the value the
session started with, which is recorded once before any mode is applied.

## License

MIT

## Preview

![NVIDIA GPU widget](preview.png)
