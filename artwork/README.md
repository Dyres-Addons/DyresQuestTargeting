# Dyre's Quest Targeting artwork

Publishing images for project pages and distribution listings (CurseForge
screenshots and the like). Keep this directory out of the runtime release
ZIP; the TOC uses a built-in client icon (Ability_Hunter_SniperShot).

## Logo

Original vector artwork: a gold targeting ring with a red aim point around a
glowing golden quest exclamation mark, on a rich dark-brown background. It
shares its frame and colors with the Mage Tools Forever, Warlock Tools
Forever, Weapon Sets Forever, Weapon Skills Forever, and Dyre's Shields Up
logos. The design has no font or external-image dependencies.

- `dyres-quest-targeting-logo.svg`: editable, resolution-independent source.
- `dyres-quest-targeting-logo.png`: 1024 x 1024 PNG master.
- `dyres-quest-targeting-logo-512.png`: 512 x 512 PNG for square project
  images.

The PNGs are rendered from the SVG with headless Chrome, for example:

```sh
chrome --headless=new --hide-scrollbars --window-size=1024,1024 --force-device-scale-factor=0.5 --screenshot=dyres-quest-targeting-logo-512.png dyres-quest-targeting-logo.svg
```

## Screenshots

In-game captures by the author on the Forever beta client, in `screenshots/`
(listing captions are in docs/CURSEFORGE_LISTING.md).

- `screenshots/target-button-and-box.png` (1.9.0, 2026-11-29): the target button beside the Target Box, "Buzzbox 525
  (Questie)" in Darkshore, two droppers at 40.0%, hit list 0, with Questie's
  tracker, the minimap, and TomTom's arrow. A Snipping Tool capture, kept as is.
- `screenshots/quest-mob-skulled.png` (1.9.0, 2026-11-29; the featured
  gallery image): after a press of
  the target button, a Grizzled Thistle Bear targeted with the skull on its
  target frame, the button and the Target Box ("Buzzbox 525 (Questie)") at
  the right. Uncropped. The bear is hard to see in the dark forest on
  purpose (John: "The point of the macro is it finds mobs you can barely
  see").
- `screenshots/hit-list-add.png` (1.9.0, 2026-11-29): the target button and the
  Target Box ("Buzzbox 525 (Questie)", hit list 0) with the "Mob name to add"
  panel open under it, "Onu" typed, Add and Cancel.
- `screenshots/hit-list-npc-marked.png` (1.9.0, 2026-11-29): after a press of
  the target button, Onu (the hit list's one name, "similar") targeted with
  the green triangle on the target frame and over the NPC, the button and
  the Target Box near it, a Hunter with the pet frame. Uncropped.
- `screenshots/settings-targeting.png` (1.9.0, 2026-11-29): the top of the
  settings page: "Target button size", "Mark targets", the markers, "On a
  mob, also", "Smart targeting mode", "Say targeting changes in chat", and the
  "Integrations" heading with the Follow switches and "Active guide". It
  replaces `settings-macro-and-markers.png` in the listing.
- `screenshots/settings-target-box.png` (1.9.0, 2026-11-29): the settings
  page, scrolled to "Target Box" (show, the two fold switches, Style, Width,
  Max height, Text size 90%, Opacity 70%) and "Key Bindings" (the target
  button on T). It replaces `settings-quest-target-box.png` in the listing.

Kept in the folder, not in the listing:

- `screenshots/world-map-and-box.jpg` (1.9.0, 2026-11-29): the world map and
  quest log in Darkshore with the Target Box and the button beside it. Its
  header says "(Questie)" for a quest picked in the game's quest log, the
  label bug fixed after 1.9.0, so it is not a gallery shot. A JPEG (quality
  92), since the PNG was 3.8 MB.
- `screenshots/target-box-westfall.png` (1.8.x, 2026-11-27, DQT-3): the box
  for Westfall Stew beside Questie's tracker and the minimap. It shows "Not in
  the macro", which 1.9.0 renamed, so it is not a gallery shot.

The 1.1.0 shots (`quest-target-box.png`, `settings-macro-and-markers.png`,
`settings-quest-target-box.png`) were deleted on 2026-11-29 (John); git
history keeps them.

Suggested later shots: `/dqt list` in chat. Retake a screenshot when the feature it shows changes
visibly.

This artwork is covered by the repository's MIT License. Copyright (c) 2026
John Bedworth. Include the applicable license notice with distributed copies.
