export default defineAppConfig({
  /*
   * Off: the layer builds "Edit this page" as <repo>/edit/<branch>/content/<file>,
   * and the pages are in docs/. DocsAsideRightBottom links the right file.
   */
  // @ts-expect-error the layer tests it for truthiness; its type only describes the object
  github: false,

  header: { title: "AnoShell" },

  seo: {
    title: "AnoShell documentation",
    description:
      "AnoShell: a Quickshell desktop shell for Hyprland and niri, with its companion daemon anod and the anos CLI.",
  },

  toc: { title: "On this page" },

  ui: {
    colors: { primary: "violet", neutral: "zinc" },
  },

  /** Sidebar order and the front page's cards. A page in docs/ not listed here lands under "More". */
  anoshell: {
    groups: [
      { id: "guide", title: "Guide", icon: "i-lucide-book-open" },
      { id: "internals", title: "Internals", icon: "i-lucide-cpu" },
    ],
    pages: [
      { slug: "overview", group: "guide", title: "Overview", description: "What AnoShell is: panel families, the connected frame and the pill." },
      { slug: "installation", group: "guide", title: "Installation", description: "Clone the shell, install anod and the anos CLI, pick a release channel." },
      { slug: "updates", group: "guide", title: "Updates and the changelog", description: "Update from Settings or anos update: channels, the daily check, what an update needs afterwards, the searchable changelog." },
      { slug: "onboarding", group: "guide", title: "Welcome and presets", description: "The first-start wizard, layout presets and customizing from there." },
      { slug: "configuration", group: "guide", title: "Configuration", description: "Your config delta, the Settings pages, bar forms and groups." },
      { slug: "keybinds", group: "guide", title: "Keybinds", description: "One keybind set for every compositor, edited in Settings or the file." },
      { slug: "gestures", group: "guide", title: "Gestures", description: "Touchpad swipes and pinches: workspaces, windows, panels or your own commands." },
      { slug: "displays", group: "guide", title: "Displays and cursor", description: "Arrange monitors, modes, scale, rotation, VRR, display profiles and the cursor." },
      { slug: "anospot", group: "guide", title: "The pill", description: "AnoSpot: pill bar style, faces, grow-into, transients, every setting." },
      { slug: "wallpaper", group: "guide", title: "Wallpapers", description: "The wallpaper pipeline, rotation, hooks and migrating from awww scripts." },
      { slug: "looks", group: "guide", title: "Looks and colours", description: "Liquid, Ink, Neo-tech, Clay; your own looks; colour modes." },
      { slug: "atelier", group: "guide", title: "The Atelier", description: "Themes, looks, pieces, plugins, lock screens, power menus, desktop themes, wallpapers and rices: built-in, yours and from catalogs." },
      { slug: "sidebars", group: "guide", title: "Sidebars", description: "Which edge each sidebar opens from; moving panels between tabs, sidebars and the shelf; resizing within limits." },
      { slug: "ai", group: "guide", title: "AI sidebar", description: "Chats with HTTP providers, pi or your own agents; work mode, approval cards, keys and the security wall." },
      { slug: "pieces", group: "guide", title: "Pieces", description: "Desktop widgets: pages, the grid, writing your own." },
      { slug: "scratchpad", group: "guide", title: "Scratchpad & Pins", description: "Notes, to-do, clipboard and calendar in one panel, pinned commands and the prompt bar." },
      { slug: "actions", group: "guide", title: "Actions", description: "Macros: steps that launch apps, set the volume, apply a look or wallpaper, wait, run a command; the ring and IPC." },
      { slug: "plugins", group: "guide", title: "Launcher plugins", description: "Extra launcher results: the bundled ones and writing your own." },
      { slug: "extras", group: "guide", title: "Launcher providers and productivity", description: "Optional launcher results and productivity tools, all off until you turn them on." },
      { slug: "lockscreens", group: "guide", title: "Lock screens", description: "The shell's lock on every compositor, 17 themed lock screens, intros, the layout editor and writing your own." },
      { slug: "powermenus", group: "guide", title: "Power menus", description: "The built-in ring and 18 themed power menus: the ceremony as confirmation, hibernate, writing your own." },
      { slug: "desktop-themes", group: "guide", title: "Desktop themes", description: "HUD, Mainframe, Neon Noir and Broadsheet: whole-desktop looks over your settings, part by part, and making your own." },
      { slug: "game", group: "guide", title: "The game layer", description: "Level, XP, rank, streak, trophies and live stats from real use of the machine; the Player page." },
      { slug: "terminal", group: "guide", title: "Terminal looks and prompts", description: "Translucency, padding and cursor for kitty, foot, Ghostty and Alacritty; prompt styles for zsh, bash and fish." },
      { slug: "workspaces", group: "guide", title: "Scrolling and the infinite desktop", description: "Scrolling workspaces and per-app column widths; a canvas of floating windows you pan around." },
      { slug: "reader", group: "guide", title: "Reader", description: "Novels, manga and anime: sources, library, playback and the Airing tab." },
      { slug: "cli", group: "guide", title: "The anos CLI", description: "status, doctor, config, setup, backup, looks, wallpaper, keybinds and the Atelier from a terminal." },
      { slug: "compositors", group: "guide", title: "Compositors", description: "Hyprland, niri, sway, mango, labwc and Umbriel, and the experimental generic backend." },
      { slug: "anod", group: "internals", title: "anod", description: "The companion daemon: supervision, event hooks, socket protocol." },
      { slug: "contributing", group: "internals", title: "Contributing", description: "Checks, tests, running a test shell safely, and the conventions." },
      { slug: "testing", group: "internals", title: "Testing", description: "Headless and nested compositor rigs, screenshots, frame timing, the lock, power menu and game tests, and the safety rules." },
      { slug: "architecture", group: "internals", title: "Architecture", description: "How the shell is put together and the constraints that shaped it." },
    ],
  },
});
