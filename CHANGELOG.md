# Changelog

## 2.2.0

### Added

- Stable fog (Image tab, Light page, or `/evf fog stable`). At the low fog levels the game
  can show a seam near the top of the sky while the camera moves in misty zones. Stable keeps
  the fog at level 2, where it does not appear, in every profile and after restarting the
  game. It costs frame rate, so it is never chosen for you.
- `/evf diag` shows the fog level.

## 2.1.3

### Fixed

- The chat command answers even when another addon uses `/ef`. The short command is now
  `/evf`, `/evenframe` stays, and `/ef` is registered only when it is free. If it is taken,
  Evenframe says so once.
- The last row of the measurements table no longer touches the title under it.

## 2.1.2

### Fixed

- Automatic low sun never raises the bloom above your normal one. It used a bloom of its
  own (0.5), so with the normal one lower it brought back the white glare it is there to
  prevent.

### Changed

- Sun shadows start switched off in automatic low sun. They cost frame rate and the bloom is
  what reduces the glare. Turn them on with `/ef lowsun shadows basic` or `full`.

## 2.1.1

### Removed

- The Lab no longer tests volumetric fog (`volumeFog`). The game dropped that switch, so
  turning it off saved nothing. A saving kept by an earlier version is removed at login;
  the setting itself is left to the game.

### Added

- MIT License.

## 2.1.0

### Added

- Automatic low sun (Image tab and `/ef lowsun`), off by default. With the sun low, sunlit
  fog can turn the screen white. Inside two windows of game time, dawn 05:00-08:00 and dusk
  17:00-20:00, Evenframe uses an image of its own: the Low sun look, a lower bloom and,
  optionally, sun shadows. Outside them the normal image comes back exactly as it was.
- It works outdoors only. The City profile gets the image but not the shadows. In combat
  the change waits until the fight ends.
- The period you are in is the one the looks and sliders edit, as with automatic night.
  Where a window overlaps the night, low sun wins.
- The windows can be moved on the new Low sun page of the Image tab, or with
  `/ef lowsun dawn HH:MM HH:MM` and `/ef lowsun dusk HH:MM HH:MM`.
- Sun shadows while the sun is low: Off, Basic or Full (`/ef lowsun shadows ...`). They
  touch `shadowMode` only, they cost frame rate, and while low sun is in force they win
  over a Lab saving on that setting.
- Try now (`/ef lowsun try`) shows the whole mode at once, whatever the hour, with the
  keep-or-go-back countdown. Keeping it switches automatic low sun on.
- `/ef diag` prints the game time, the windows, the active period and the reason for it.

### Changed

- The Image tab has a third page, Low sun.
- Saved setups, undo steps and the restore of the original settings never store the
  low-sun image as the normal one.

## 2.0.0

First release under the name Evenframe.

### Added

- Quality tiers: Light, Medium and High, independent of the four profiles. Light is the
  leanest set; Medium and High raise shadows, ambient occlusion, depth effects, texture
  filtering, detail and the background frame rate towards the game's own defaults.
- First setup: saves the current settings, asks for the refresh rate of the screen,
  measures for 20 seconds, recommends a tier and applies it only after confirmation, with a
  keep-or-go-back countdown. It can be skipped, and run again from the Options tab or with
  `/ef setup`.
- Languages: English by default on every client, and Spanish. A selector in the Options tab
  and `/ef lang en|es`; missing translations fall back to English.
- Options tab: refresh rate, language, first setup, minimap button and the note about
  uninstalling.
- FPS caps for any refresh rate from 48 to 360 Hz, always the refresh rate divided by a
  whole number. On Medium and High they follow the measured frame rate.
- Optional raid and battleground values on Medium and High (`/ef raid on|off`).
- The measurement recognises when the frame rate is held by the refresh rate, vertical sync
  or an FPS cap, and says so instead of blaming the processor.
- A notice when another graphics addon is loaded at the same time.
- A test harness that runs outside the game, and a mutation check for it.

### Changed

- Commands are `/ef` and `/evenframe`; subcommands, saved data and the code are in English.
- The thresholds of the profile comparison and of the Lab are relative to the frame time
  instead of fixed in milliseconds. Between 40 and 75 ms per frame the verdicts are the
  same as before; on faster computers they scale down with the frame time.
- Character textures are pinned on the Light tier only; Medium and High leave them as the
  player had them, with the same value in every profile.
- Texts no longer assume a kind of computer; hints specific to one system appear only
  there.
- The automatic night look is driven by a general day-period scheduler.
- The layer that reads, compares and writes game settings was rewritten.
