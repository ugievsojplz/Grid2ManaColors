# Grid2 Mana Colors

A small plugin for [Grid2](https://www.curseforge.com/wow/addons/grid2) that colours each mana bar by how much mana is left, so you can see at a glance who in your group is running low.

**Download:** [Grid2 Mana Colors on CurseForge](https://www.curseforge.com/wow/addons/grid2-mana-colors). Bugs and ideas: [GitHub issues](https://github.com/ugievsojplz/Grid2ManaColors/issues).

- **Works in combat.** The colour is worked out by the game client from the unit's mana percentage, so it keeps updating while combat values are restricted.
- **Only affects mana users.** Warriors, rogues and druids in bear or cat form keep Grid2's normal rage and energy colours.
- **Up to six colour stops.** Each stop has an on/off switch, a mana percentage and a colour. The defaults are blue at 90%, green at 60%, orange at 30% and red at 15%, with two spare stops (teal, purple) turned off.
- **Blended or hard bands.** Blended shifts smoothly from one stop to the next. Hard bands use each colour at or below its percentage.

## Setup

Install it next to Grid2. On first login it adds itself to each Grid2 profile's mana bar colour (the `power-bar-color` indicator), ranked above Grid2's own power colour. If you remove it there in `/grid2`, it stays removed; `/g2mc remap` puts it back.

## Settings

**Options › AddOns › Grid2 Mana Colors**, or `/g2mc`.

| Command | Does |
|---|---|
| `/g2mc` | Opens the settings page |
| `/g2mc on` / `off` / `toggle` | Turns the colouring on or off (off = Grid2's normal colour) |
| `/g2mc blend` / `bands` | Blended or hard bands |
| `/g2mc stop <1-6> on` / `off` | Turns a colour stop on or off |
| `/g2mc stop <1-6> <0-100>` | Sets a stop's mana percentage |
| `/g2mc reset` | Back to defaults |
| `/g2mc remap` | Re-adds it to the current Grid2 profile's mana bar |
| `/g2mc status` | Lists the active stops |

## Requirements

Grid2 with the restricted-combat-values API (`UnitPowerPercent` with curves). Built for World of Warcraft Forever (interface 16001).

## License

MIT. See `LICENSE`.
