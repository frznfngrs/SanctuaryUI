# Skill alerts' spell lists: sources and update routine

The Forge (SanctuaryUI/Forge.lua) suggests spells from `SanctuaryUI/AlertSpells.lua`, which
`tools/build_alert_spells.py` generates. Never edit AlertSpells.lua by hand. This file lists the
sources, the versions last built from, and the steps an update follows. The weekly routine reads
and updates this file.

## Sources

| Source | Where | Covers | Last built from |
|---|---|---|---|
| WhatsTraining (fusionpit) | https://github.com/fusionpit/WhatsTraining, `Classes/Camelot/<Class>.lua` (Camelot is the Forever ruleset) | every trainable spell ID per class, all ranks, Forever-only IDs (Victory Rush 402927, Slam 1240193) | 11.4.11 (2026-11-29) |
| ElvUI (tukui-org) | https://github.com/tukui-org/ElvUI, `ElvUI/Game/Forever/Filters/Filters.lua` | Forever aura filters: buffs, HoTs and shields per class (a cross-check for buff IDs) | main, 2026-11-28 |

The curated suggestions (the `CURATED` table in build_alert_spells.py) are written by hand: the
moments worth an alert per class, with a debuff's usual length (top rank). Public lists say what
exists, not what matters; an update only corrects them against the sources, it never invents new
ones without a source that shows the spell on Forever.

## Forever, not classic

Forever (the "Camelot" ruleset) reworked classic's classes. Public classic data is wrong for it
in ways the sources above don't always show, so these rules hold over anything a source says:

- **Talents are checked in game, not here.** Forever's talents are a trait tree (C_Traits), read
  by `D.Talents()` in SanctuaryUI/AlertData.lua. A CURATED entry that isn't trainable (the build
  prints them as "talent-gated or by name") shows only when the player's talent tree has it, or
  its `from` talent. That's expected: don't remove such entries for not being trainable, and
  don't "fix" their IDs from classic databases.
- **`FOREVER_REMOVED`** in build_alert_spells.py lists classic spells Forever took out (Elemental
  Mastery, replaced by Lightning Mastery). The build stops if CURATED names one. Never add one
  back because ElvUI's filters or a classic list still carry it: those lists keep old IDs.
- **`NAME_ONLY`** lists Forever-only spells suggested by name, with ID 0 (Lightning Mastery). Keep
  them at 0. Only when Classes/Camelot or ElvUI/Game/Forever shows the spell's Forever ID (match
  by the name in a comment next to the ID, or by a talent's `requiredTalentId`), put that ID in
  and take the name out of NAME_ONLY, saying in the pull request where the ID came from.
- WhatsTraining's `requiredTalentId` marks spells a Forever talent grants (IDs over 1,000,000
  are Forever's own). A new one there is a reason to mention it in the pull request, not to add
  a suggestion: new suggestions need a person to decide they matter.

## How an update works

1. Look up the latest commit date touching `Classes/Camelot` in WhatsTraining and
   `ElvUI/Game/Forever` in ElvUI (`gh api repos/<repo>/commits?path=<path>&per_page=1`). If neither
   is newer than the dates above, stop: nothing to do.
2. Clone WhatsTraining (shallow) and run `python3 tools/build_alert_spells.py <clone dir>`.
3. If Camelot class files added or renamed a spell that a CURATED entry names, fix the entry's ID.
   If ElvUI's Forever filters show a buff ID that a CURATED buff entry gets wrong, fix it. Follow
   "Forever, not classic" above: the build stopping on FOREVER_REMOVED or NAME_ONLY means the
   change is wrong, never that the lists should be edited to let it through.
4. Check: `luac5.1 -p SanctuaryUI/AlertSpells.lua` (or `luac -p`), and the generated file has nine
   classes with a non-empty `ids` list each.
5. In the pull request, list the build's "talent-gated or by name" lines per class, so a person
   can check them against Forever. Update the "Last built from" column here, commit `SanctuaryUI/AlertSpells.lua`,
   `tools/build_alert_spells.py` (if CURATED changed) and this file on a branch
   `alert-spells-YYYY-MM-DD`, and open a pull request with a short summary of what changed. Touch
   no other file. No attribution lines.
