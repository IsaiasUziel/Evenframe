<p align="center"><img src="media/logo.png" width="128" height="128" alt="Evenframe logo"></p>

# Evenframe

Sharp, smooth graphics that fit your computer, for World of Warcraft.

Evenframe is an addon that manages the game's graphics settings for you. It keeps a copy of
the settings you had, measures what your computer can do, and then offers four profiles you
can switch between with one click, each with an FPS cap that divides your screen's refresh
rate evenly, so frames arrive at a steady pace instead of in bursts.

It is written for the `_forever_` client (interface 16001).

## What it does

- **Profiles**: Sharp, Balanced, Performance and City. One click, or automatically when you
  enter a capital city.
- **Quality tiers**: Light, Medium and High decide how far those profiles go on your
  computer. A short measurement recommends one.
- **Even FPS caps**: every cap is your refresh rate divided by a whole number (at 144 Hz:
  144, 72, 48, 36...), so each frame stays on screen for the same number of refreshes.
- **Image**: brightness, contrast and gamma looks, automatic night and low-sun looks, fog, bloom,
  sharpening, antialiasing and a few effects the game's own menu does not show.
- **Measure**: an FPS measurement with averages, 1% lows and stutter, and a comparison of
  the profiles that tells you what is limiting your frame rate.
- **Lab**: tries settings one at a time and tells you how much each one saves here.
- **Safety net**: your original settings are saved before anything is written, every change
  can be undone, and whole setups can be saved and loaded.
- English and Spanish, switchable in the panel.

## Install

1. Download this repository and put the folder in
   `World of Warcraft/_forever_/Interface/AddOns/`. The folder must be called `Evenframe`:
   GitHub's ZIP unpacks as `Evenframe-main`, so rename it. The `tests/` and `tools/` folders
   are not needed in the game.
2. If you use another addon that manages graphics settings, disable it first. Two addons
   writing the same settings undo each other's work.
3. Start the game, or type `/reload` if it is already running.

## First setup

On the first login Evenframe saves your current graphics settings and changes **nothing**
until you accept. The setup window then:

1. asks for the refresh rate of your screen (60, 75, 120, 144, 165, 240, 360 or another
   one), because the game does not report it and the caps are computed from it;
2. measures the frame rate for 20 seconds with the settings you already have;
3. recommends a tier and says why in plain words. If vertical sync or an FPS cap was
   holding the frame rate, it says so instead of guessing;
4. applies the tier when you confirm, and asks whether to keep it. With no answer in 15
   seconds everything goes back to how it was.

"Skip and choose by hand" leaves everything untouched and lets you pick a profile and a
tier in the panel. Run the setup again at any time from the Options tab or with
`/evf setup`; that is also how to adapt Evenframe to a different computer or screen.

## Profiles and tiers

The **profile** is what you switch while playing:

| Profile | Meant for |
| --- | --- |
| Sharp | Questing and exploring: the most detail the tier allows. |
| Balanced | Everyday play. |
| Performance | Busy fights and crowded events. |
| City | Capitals and other crowded places. Applied by itself with Automatic City. |

The **tier** is chosen once per computer and decides how far the profiles go:

| | Light | Medium | High |
| --- | --- | --- | --- |
| Shadows | flat | good (level 2) | the game's own quality (level 3) |
| Ambient occlusion | off | light (level 1) | level 3 |
| Depth effects | off | level 1 | level 3 |
| Compute effects | level 1 | level 1 | level 2 |
| Texture filtering | 8x | 16x | 16x |
| View distance, Sharp / Balanced / Performance / City | 5 / 4 / 3 / 2 | 6 / 5 / 4 / 3 | 7 / 6 / 5 / 4 |
| Render scale | follows the pixel count of your screen (75% to 100%) | 100% | 100% |
| FPS caps | near 50 (Sharp, Balanced) and 35 (Performance, City) | from your measured frame rate | from your measured frame rate |
| Character textures | pinned to one value | left as you had them | left as you had them |
| Raid and battleground values | always | optional | optional |
| Background FPS | 15 | 30 | 30 |

Whatever the tier, a cap is always your refresh rate divided by a whole number. On Medium
and High, Performance never caps lower than Sharp, a value the game says your computer does
not support is stepped down to one it does, and the render scale is never lowered just
because the screen has many pixels. Only a first setup that measured under 30 fps makes the
Performance profile draw at a reduced scale.

Medium and High have only been tested against a simulated client so far, not on a range of
real computers. If one of them does not suit yours, go back with `/evf undo`.

## Image

The Image tab has three pages.

If bright fog turns the screen white, lower **Bloom** on the Light page first: it works at
any hour and costs nothing to try.

If the sky shows a seam near the top of the screen while you turn the camera in a misty zone,
choose **Stable** fog. The game draws that seam at its low fog levels. Stable holds level 2
in every profile, and it costs frame rate, so measure before and after.

**Light**: brightness, contrast, gamma, bloom and fog (full, minimal or stable), with ready-made
looks (Neutral, Vivid, Night, Low sun) and your own Custom values. A look is applied on
trial: keep it within 15 seconds or it goes back by itself. *Automatic night* switches to a
second look when night falls in the game and back in the morning, and each period remembers
its own values.

**Effects**: sharpening, antialiasing, resampling, rain and snow, camera distance and the
grey filter on death. Evenframe leaves each of these alone until you change it.

**Low sun**: *Automatic low sun*, off by default. At dawn and dusk, with the sun low, sunlit
fog can turn the screen white. Inside two windows of game time (05:00-08:00 and 17:00-20:00
until you move them) Evenframe uses an image of its own: the Low sun look, less bloom (never
more than your normal one) and, if you want, sun shadows, which start off. Outside the
windows your normal image comes back exactly as it was. It works outdoors only, and what you
adjust inside a window stays for low sun. The sun shadows cost frame rate; `/evf measure`
with and without them tells you how much. *Try now* shows the whole mode at once, whatever
the hour, with the same keep-or-go-back countdown.

## Measure

`/evf measure` records 20 seconds (5 to 120) and reports the average, the 1% low and the
share of stuttering frames. `/evf compare` runs every profile in turn and explains the
result: the frame rate reaches your refresh rate or a cap, the processor is the limit, the
number of pixels is the limit, or the runs were too uneven to tell. The last measurements
are kept in `/evf history`.

## Lab

The Lab tests a list of settings one at a time while you stand still: it measures before,
with the change, and before again, and tells you how many milliseconds per frame each one
saves on your computer. Nothing stays changed at the end. Savings that are both clear and
visually mild come ticked; the ones you apply stay on top of every profile, are listed in
the panel and can be undone.

## Commands

`/evf` opens the panel; `/evenframe` is the same command, and so is `/ef` when no other addon
uses it. Everything below is in the panel too.

| Command | What it does |
| --- | --- |
| `/evf sharp`, `balanced`, `performance`, `city` | Applies a profile |
| `/evf tier light`, `medium`, `high` | Quality tier; with no name it shows the current one |
| `/evf raid on`, `off` | City values in raids and battlegrounds (always on for Light) |
| `/evf setup` | Runs the first setup again |
| `/evf auto` | Automatic City in capitals |
| `/evf hz <n>` | Refresh rate of your screen; recomputes the caps |
| `/evf cap <n>`, `auto` | FPS cap of the current profile |
| `/evf look <name>` | Image look: `custom`, `neutral`, `vivid`, `night`, `lowsun` |
| `/evf night` | Automatic night look |
| `/evf lowsun`, `on`, `off`, `try`, `status` | Automatic low sun |
| `/evf lowsun shadows off`, `basic`, `full` | Sun shadows while the sun is low |
| `/evf lowsun dawn HH:MM HH:MM`, `dusk HH:MM HH:MM` | The two low-sun windows, in game time |
| `/evf fog minimal`, `full`, `stable` | Fog |
| `/evf image` | Neutral image values |
| `/evf measure [seconds]`, `compare`, `stop`, `history` | Measurements |
| `/evf lab`, `lab stop` | The Lab |
| `/evf undo` | Undoes the last change |
| `/evf save [name]` | Saves the current setup |
| `/evf restore` | Goes back to your original settings |
| `/evf fps`, `minimap`, `memory`, `dynamic`, `diag` | Counter, minimap button, addon memory, dynamic scale, diagnosis |
| `/evf lang en`, `es` | Language |
| `/evf help` | The list in the game |

## Language

Evenframe is in English by default on every client, whatever the language of the game.
Spanish is included: choose it in the Options tab or with `/evf lang es`. Chat messages
change at once and the panel after reloading the interface (there is a button for it). A
text missing in Spanish is shown in English. The Spanish words for the commands work in
both languages.

Translations live in `Locales/`. To add a language, copy `Locales/enUS.lua`, translate the
texts and register the new language the way `Locales/esES.lua` does.

## What it does not touch

Some settings are never written, because changing them from an addon is risky or needs a
restart of the game: vertical sync, the window mode, the graphics API, the HDR output and
the game's overall quality presets. A few renderer options are written only if you ask for
them with `/evf experimental`. In combat Evenframe waits and applies the change afterwards.

## Uninstall

Graphics settings are stored by the game, not by the addon, so they stay as they are after
Evenframe is disabled or deleted. To get your own settings back:

1. run `/evf restore` (or use the button in the Saved or Options tab) **first**;
2. then disable or delete the `Evenframe` folder.

## Development

The addon is plain Lua with no libraries. The tests run outside the game with LuaJIT or
Lua 5.1, against a simulated client:

```
luajit tests/run.lua              # every suite
luajit tests/run.lua tiers setup  # some of them
luajit tests/mutations.lua        # breaks a copy of the addon on purpose; the suites must notice
python3 tools/make_logo.py        # redraws media/logo.png and media/icon.tga
```

## Credits

Prior art and inspiration: the graphics addons Mac-ever and Panorama showed which settings
are worth managing. Evenframe's code is its own.

## License

Released under the [MIT License](LICENSE).

World of Warcraft is a trademark of Blizzard Entertainment. Evenframe is an independent
project, not affiliated with or endorsed by Blizzard Entertainment.
