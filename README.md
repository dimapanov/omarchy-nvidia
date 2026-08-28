# NVIDIA GPU — Omarchy bar widget

A lightweight Omarchy shell bar widget that shows NVIDIA GPU stats straight from
`nvidia-smi`: utilization, memory, temperature and power draw.

## What you get

- **Bar glyph** — NVIDIA icon with the current GPU temperature (e.g. `󰢮 41°`).
- **Popup panel** (click the glyph) with animated meters:
  - **Utilization** — GPU core load (%)
  - **Memory** — used / total (GiB)
  - **Temperature** — °C (0–100 scale)
  - **Power** — draw vs. power limit (W)
- Stats refresh every 2 seconds via a single `nvidia-smi --query-gpu` call.
- The widget hides itself automatically when no NVIDIA GPU / `nvidia-smi` is found.

## Requirements

- [Omarchy](https://omarchy.org/) with the Omarchy shell (Quickshell)
- NVIDIA GPU with proprietary drivers and `nvidia-smi` on `PATH`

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

## License

MIT

## Preview

![NVIDIA GPU widget](preview.png)
