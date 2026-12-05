# Changelog

## v0.10.12

- **Mouse pointer:** Reassert the native terminal mouse pointer during runtime, while respecting `--no-mouse`.
- **Tree and Table:** Improve context-menu dismissal, row selection and hover behavior. Add **Speak** to the Table context menu.
- **Audio settings:** Replace the Beeps setting with one **Sounds** setting for audio feedback. Add `sounds` command and `--no-sounds` startup option; preserve legacy saved preferences.
- **Status feedback:** Informational status messages are silent by default; warnings and errors beep by default. Explicit per-message overrides remain supported.
- **Menu bar:** Closing the Help submenu with a mouse click or Escape returns the selection to **SlovoKlad**. Closing the Help/About popup also restores focus to **SlovoKlad**.
- **Play Memory:** Incorrect pairs cross out both revealed cards and both corresponding headers.
- **Tree and Table context menus:** Improve focus handling, prevent accidental Table selection, and preserve selection/status indicators while menus are open.
- **Startup and navigation:** Improve startup focus behavior and keyboard handling.
