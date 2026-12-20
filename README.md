# Forever Co-Tank Glow

A small addon for **World of Warcraft: Forever** for tanks who share mobs with another tank.

Blizzard's enemy nameplates show tanks a progressive aggro glow: **yellow** while your threat lead is shrinking, **red** once you are no longer first on threat. With two tanks, that red often just means "the other tank has it". Forever Co-Tank Glow keeps Blizzard's nameplates and its glow, and recolors that same glow only when it can confirm that the other tank is involved:

| Blizzard's glow | Becomes | When |
| --- | --- | --- |
| Red | **Blue** | You are no longer tanking the mob, and exactly one other group member assigned **Tank** is tanking it. |
| Yellow (late part) | **Teal** | You are still tanking the mob, but exactly one other assigned tank has passed your threat, and nobody else in your group (players or pets) has. |

In every other case the glow stays exactly as Blizzard draws it. A DPS, healer, pet or unknown unit pulling aggro still shows red, even when a second tank is in the group. Nothing is recolored if you are solo, not in tank mode, or the only tank.

> **Test build.** `0.x` releases are prereleases that have passed the offline tests but are not yet verified in game. See the [live test checklist](#live-test-checklist).

## Install

Download the newest zip from [Releases](https://github.com/oskar-v-karlsson/forever-cotank-glow/releases) (the asset `ForeverCoTankGlow-v<version>.zip`; test builds are marked *Pre-release*). Unzip it into your Forever client's `Interface/AddOns/` folder: it holds the `ForeverCoTankGlow/` folder at the top level. Then restart the game or `/reload`. From a checkout, copy the `ForeverCoTankGlow/` folder there instead.

The TOC targets Forever only, with `## Interface: 16001` and `## AllowLoadGameType: forever`.

## Requirements

- **Blizzard's enemy nameplates** must be on. The addon recolors Blizzard's own glow and does nothing with other nameplate addons (Plater, ElvUI, Threat Plates, ...).
- **The progressive threat warning** must be on: *Options > Interface > Nameplates*, the threat display setting that shows the aggro glow. The addon never turns it on, never changes CVars, and never shows a glow Blizzard hid.
- **You must be in tank mode** as Blizzard sees it (your specialization or assigned role makes you the tank), so that Blizzard shows the tank version of the warning.
- **Group roles must be assigned.** The other tank must have the **Tank** role in the party or raid (role check, raid frames or Dungeon Finder). The addon never guesses who is a tank from class, spec or gear.

## Colors and how they are decided

Blizzard draws the tank glow from your threat lead on the mob (`UnitThreatLeadSituation`), which says how worried you should be but not who is challenging you. The addon asks the game about each group member's own threat status on that mob (`UnitThreatSituation`) and only recolors when the answer is unambiguous.

**Blue (instead of red):** you are no longer tanking the mob (your status is 0 or 1), exactly one other assigned tank reports tanking it (status 2 or 3), and that tank's status could be read. If no group tank is tanking it, if two other tanks both report tanking it, or if any tank's status is unreadable, it stays red.

**Teal (instead of yellow):** you are tanking the mob insecurely (status 2: someone has more threat than you but has not pulled it yet), exactly one other assigned tank reports having more threat than you (status 1), and every other group member and group pet returned a readable status that is not 1. Otherwise it stays yellow.

- **Teal only covers the late part of yellow.** Blizzard's tank yellow starts while you are still ahead on threat and your lead is shrinking. At that point the game does not say who is closing in, so that early part stays yellow. Teal appears only once the other tank has actually passed your threat, between passing you and pulling the mob (110% in melee range, 130% at range).
- **Teal can be skipped.** A taunt swap jumps straight to red/blue without the in-between state.
- Plater-style "you are about to pull the mob back from the other tank" warnings are not part of this addon.

## Unsupported cases

- **Units outside your group** (allied NPCs, escorts, players not in your party or raid) cannot be checked. When one of them holds or challenges the mob, the glow stays red or yellow, or, for teal, an outside unit above your threat cannot be ruled out.
- **Secret or restricted data.** Forever can restrict unit and threat data in some content. Anything unreadable keeps Blizzard's color.
- **Forbidden nameplates** (protected frames) are left alone.
- **Other nameplate addons** that replace Blizzard's plates: nothing to recolor.
- **Mob target, taunt history and threat percentages** are never used to guess who has the mob.

## Commands

| Command | What it does |
| --- | --- |
| `/cotankglow` (or `/cotankglow status`) | Print the version, whether debug mode is on, whether you are in tank mode and in a group, the other assigned tanks, and how many enemy plates are tracked |
| `/cotankglow debug` | Toggle debug mode (off by default, saved per character) |

### Debug mode

With debug mode on, the addon prints one chat line per nameplate whenever its decision changes, not on every update. Each line names the plate (its unit token, raid marker and mob name when readable) and why the glow was or wasn't recolored. Changes on the same plate within half a second are combined and printed once the half second is over, showing the latest state. Debug output never changes the colors.

| Message | Meaning |
| --- | --- |
| `recolored blue: <tank> is tanking it` | Blue |
| `recolored teal: <tank> is the only one above your threat` | Teal |
| `kept red: you are still tanking it` | You still hold the mob (Blizzard shows red because you are not first on threat) |
| `kept red: a non-tank holds aggro` | A DPS, healer or pet in your group is tanking it |
| `kept red: no group tank is tanking it` | Nobody in your group with the Tank role reports tanking it (for example, an NPC outside the group has it) |
| `kept stock: more than one other tank, ambiguous` | Two or more other tanks qualify |
| `kept stock: no other assigned tank in the group` | Nobody else in the group has the Tank role |
| `kept stock: threat data missing or restricted` | A status the decision needs was secret or unavailable |
| `kept stock: forbidden frame` | The nameplate is protected |
| `kept stock: glow not active` | Blizzard is not showing a glow on this plate |
| `kept stock: glow color not recognised` | Something else colored Blizzard's glow |
| `kept stock: not in a party or raid` / `you are not in tank mode` | The addon is idle |
| `kept yellow: nobody has passed your threat yet` | Early yellow: the challenger is unknown |
| `kept yellow: a non-tank is above your threat` | A DPS, healer or pet has passed your threat |
| `kept yellow: nobody in the group is above your threat` | Only someone outside the group can be above you |
| `kept yellow: you are not tanking it` | Your own status doesn't match a yellow tank warning |

## Live test checklist

Record the client build (`/dump GetBuildInfo()`) and the addon version (`/cotankglow`). Turn on `/cotankglow debug` so every unexpected color comes with a reason.

1. In a **party with two tanks** (both with the Tank role), pull several mobs. Let the other tank taunt one: it should go from your red to **blue**, and the other mobs stay untouched. Taunt it back: the glow goes back to Blizzard's color or disappears.
2. Let the other tank build threat on a mob you hold without taunting: once they pass your threat, yellow should turn **teal**, then blue when they pull it.
3. Let a **DPS or healer** pull a mob: it must stay **red**. Let a DPS pass your threat: it must stay **yellow**. Let a DPS and the other tank both pass your threat: **yellow**.
4. Repeat in a **raid** with two tanks, including with a third player assigned Tank.
5. Change roles mid-session (remove the other tank's role): blue and teal go back to Blizzard's colors without a reload.
6. Mobs whose plates go off screen and come back (plate reuse), mobs under scripted targeting, and mobs held by NPCs outside the group: no wrong blue or teal.
7. **Solo**, in **non-tank mode**, and in a group with **no other tank**: Blizzard's warnings are unchanged.
8. Turn off Blizzard's progressive threat warning: no glow appears.
9. Raid combat: no Lua errors (`/console scriptErrors 1`), no "blocked action" or taint messages.

## Development

Tests are plain Lua 5.1, the same version WoW uses, and need no game client. `tests/harness.lua` is a fake Forever client with the unit, threat and nameplate APIs and Blizzard's nameplate glow code. Run them from the repository root:

```sh
lua5.1 tests/run.lua
# or, as CI does (pip install lupa, which bundles Lua 5.1): TOC checks + the tests
make check
make zip            # dist/ForeverCoTankGlow-v<version>.zip
```

The tests cover party and raid handoffs, teal versus yellow for each kind of challenger, secret and restricted values, role and group changes, plate removal and frame reuse, forbidden plates, the debug reasons and throttle, and that debug mode never changes colors.

## Releases

Every push to `main` makes a release automatically (`.github/workflows/release.yml`). The workflow runs `make check`, builds the zip and publishes it as a GitHub Release. If the checks fail, no release is made.

- **`0.x` versions are prereleases** for in-game testing, with a notice listing what is unverified. From `1.0.0` on, each release is marked **Latest**. To publish a stable build once the live checks pass, raise `## Version` in `ForeverCoTankGlow/ForeverCoTankGlow.toc` (and `ns.VERSION` in `Glow.lua`) to `1.0.0`.
- **Version numbers:** each release bumps the patch: `v0.1.1`, `v0.1.2`, ... (`tools/release_version.py` takes the higher of the newest `vX.Y.Z` tag and the `.toc` `## Version`, plus one). A `.toc` version above the newest tag is used as is.
- **The zip carries the real version.** Nothing is committed back to `main`; the zipped `.toc` gets the release version, which `/cotankglow` shows.
- Re-running the workflow for a commit that already has a release does nothing.

## License

GPL-2.0-or-later. See [LICENSE](LICENSE).
