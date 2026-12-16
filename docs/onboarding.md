# Welcome, presets and customizing

## The welcome wizard

![The welcome wizard on its Desktop theme step, with HUD previewed](images/onboarding.webp)

The first time AnoShell starts with an empty user config, a short wizard
opens beside the shell. Its steps:

1. **Welcome**: what the wizard does.
2. **Panels**: the panel family (Ano, Hefty, Clean, Minimal).
3. **Bar**: the pill or a full bar, and which edge.
4. **Look**: Liquid, Ink, Neo-tech or Clay, light or dark.
5. **Desktop theme**: None, HUD, Mainframe, Neon Noir or Broadsheet (and
   any of yours), as in Settings → Appearance. A theme is a layer over your
   settings: it never overwrites them.
6. **Launcher**: List, Wheel, Trie or Cards (`search.style`).
7. **Sidebars**: the edge each sidebar opens from (AI & notifications,
   Controls).
8. **Wallpapers**: the folder the picker deals from.
9. **Display & cursor**: the cursor, and a way to Settings → Displays.
10. **AI** (optional): Plain chat or pi as the default engine, or Not now,
    which changes nothing. Only the engine changes: your chat or work mode
    stays. Run again, it shows the engine you have. The wizard never asks for an API key: keys and
    providers are in Settings → Services → AI.
11. **Keybinds**: a check of your binds on the running compositor.
12. **Where things are**: the keys for the launcher, Settings, both
    sidebars and the cheatsheet, read from the running compositor's binds
    (through anod; "no key" when nothing binds one), how to move panels and
    bar groups, and how to run the wizard again.

Each choice shows on your real shell as you pick it, and nothing is saved
until **Finish**. Enter moves to the next step. The card fits each step up to a
height, and a longer step scrolls inside it.

**Skip** (or Esc) puts back everything the wizard previewed, a desktop
theme included, and only records that you've seen the wizard
(`onboarding.seen`), so it won't open again. Run it again any time with
`anos welcome` or Settings → Home → **Run welcome again**.

## Presets

Settings → Home → **Presets** holds whole setups: family, bar style, look and
glass.

| Preset | |
|---|---|
| Liquid Pill | the pill is the bar, in the Liquid look |
| Classic | a full bar along the edge, in the Ink look |
| Minimal | bar and essential overlays only |
| Glass | the pill bar, with panels and cards in glass |

**Preview** shows a preset live without writing anything. **Cancel** puts
everything back exactly, and **Apply** keeps it. Leaving the page while
previewing also cancels.

- **Export my settings** saves every key you have changed as a preset in
  `~/.config/anoshell/presets/`. Keys that look like credentials are left out
  (API keys live in `secrets/` anyway).
- **Import** takes a preset file's path, checks it, and copies it in.

A preset is plain JSON. Here is the bundled Glass preset:

```json
{
  "name": "Glass",
  "description": "The pill bar, with panels and cards in glass over your wallpaper",
  "icon": "blur_on",
  "values": {
    "panelFamily": "ano",
    "bar.style": "pill",
    "appearance.look": "liquid",
    "appearance.glass.enable": true
  }
}
```

The bundled presets live in `ano/presets/`. Yours sit next to them in the
list, marked "yours".

## Displays

See [Displays and cursor](displays.md).
