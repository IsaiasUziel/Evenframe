# Changelog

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
