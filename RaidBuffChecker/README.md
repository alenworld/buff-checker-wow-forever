# RaidBuffChecker

Original class-aware raid buff and consumable checker for **World of Warcraft: Forever** (1.60.1).

## Install

1. Copy this folder to:
   `World of Warcraft\_forever_\Interface\AddOns\RaidBuffChecker`
2. The folder name must match the TOC name (`RaidBuffChecker`).
3. After client build changes, enable **Load out of date AddOns** if the game marks the addon outdated.
4. Restart the client (new files / TOC changes) or `/reload` after Lua-only edits.

## Features

- Checks only class buffs that classes currently in your party/raid can provide
- **Class Buffs** panel: per-player Ready / Not ready / Incomplete (class buffs only)
- Click a missing class buff row to post buff name + missing player names to **RAID** or **PARTY** chat
- **Consumables** panel: flask/elixir, food, weapon oil/stone (role-aware for tank/melee)
- Paladin blessings treated as one family (any valid blessing counts)
- Situational buffs off by default (Divine Spirit, Shadow Protection, Trueshot Aura, Blood Pact, Thorns, Dampen Magic, Amplify Magic) — toggles in Settings
- Incomplete scans when auras cannot be read — never claims full ready
- No sounds
- Movable window; Escape closes it

## Slash commands

| Command | Action |
| --- | --- |
| `/rbc` | Toggle main window |
| `/rbc scan` | Rescan the group |
| `/rbc buffs` | Open Class Buffs panel |
| `/rbc consumables` | Open Consumables panel |
| `/rbc settings` | Open Settings |
| `/rbc debug` | Toggle debug prints |
| `/rbc help` | List commands |

Aliases: `/raidbuffchecker`. Short forms: `/rbc class`, `/rbc cons`, `/rbc config`.

## Author / version

- Author: Alen Inal-Ipa
- Version: 1.0.0
- Interface: 16001 (Forever 1.60.1)
