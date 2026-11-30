"""Writes SanctuaryUI/AlertSpells.lua: the spell lists the Forge (Forge.lua) suggests from.

Per class:
  ids      every trainable spell ID on Forever, all ranks, from WhatsTraining's "Camelot" class
           files (github.com/fusionpit/WhatsTraining, Classes/Camelot/<Class>.lua). The addon
           names them from the client at runtime and groups ranks by name, so a buff or a cast
           matches every rank without a scan.
  suggest  curated below (CURATED): the moments worth an alert, by kind, with what the Forge
           fills in for you (a debuff's usual length, a reaction's outcomes and stance). Lengths
           are the top rank's. An ID the client doesn't have, or one it names differently, is
           dropped at runtime and the entry falls back to its name. Forever reworked the talent
           trees, so at runtime an entry shows only if it is one of the class's trainable spells
           or a talent the client lists (`from`: the talent that grants a proc of another name);
           ID 0 means "by name only".

Run: python3 tools/build_alert_spells.py <WhatsTraining dir>   (default: the Forever install's)
The weekly routine (tools/alert-spells-sources.md) runs it against a fresh clone.
"""
from __future__ import annotations

import datetime
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "SanctuaryUI" / "AlertSpells.lua"
DEFAULT_WT = Path("/mnt/d/Games/World of Warcraft/_forever_/Interface/AddOns/WhatsTraining")
CLASSES = ["Warrior", "Rogue", "Hunter", "Mage", "Warlock", "Priest", "Shaman", "Paladin", "Druid"]

# kind: reaction | usable | cast | buff. id: rank 1 (or the Forever ID). secs: a cast timer's
# length. note: a few words for the Forge. Reactions: outcomes, yours, stance.
R = lambda name, id, note, **kw: dict(kind="reaction", name=name, id=id, note=note, secs=5, **kw)
U = lambda name, id, note: dict(kind="usable", name=name, id=id, note=note)
C = lambda name, id, secs, note, **kw: dict(kind="cast", name=name, id=id, secs=secs, note=note, **kw)
B = lambda name, id, note, frm=None: dict(kind="buff", name=name, id=id, note=note, **({"from": frm} if frm else {}))
# The second set: a buff gone missing, the skill that answers a target's cast, a skill's range.
M = lambda name, id, note: dict(kind="missing", name=name, id=id, note=note)
I = lambda name, id, note: dict(kind="targetcast", name=name, id=id, note=note)
G = lambda name, id, note, rng="in": dict(kind="range", name=name, id=id, note=note, range=rng)

CURATED = {
    "WARRIOR": [
        R("Overpower", 7384, "after your target dodges", outcomes=["target:DODGE"], yours=True, stance=2457),
        R("Revenge", 6572, "after you block, dodge or parry", outcomes=["player:BLOCK", "player:DODGE", "player:PARRY"], stance=71),
        U("Execute", 5308, "your target is low"),
        U("Victory Rush", 402927, "after a killing blow"),
        C("Sunder Armor", 7386, 30, "armor down on your target", targetBound=True),
        C("Demoralizing Shout", 1160, 30, "their attack power down"),
        C("Thunder Clap", 6343, 30, "their attacks slowed"),
        C("Rend", 772, 21, "the bleed", targetBound=True),
        C("Hamstring", 1715, 15, "they're slowed", targetBound=True),
        C("Mocking Blow", 694, 6, "taunted", targetBound=True),
        C("Intimidating Shout", 5246, 8, "they flee"),
        C("Disarm", 676, 10, "their weapon gone", targetBound=True),
        C("Recklessness", 1719, 15, "while it runs"),
        C("Shield Wall", 871, 10, "while it runs"),
        C("Retaliation", 20230, 15, "while it runs"),
        C("Bloodrage", 2687, 10, "rage over time"),
        C("Berserker Rage", 18499, 10, "fear immunity"),
        C("Death Wish", 12292, 30, "while it runs"),
        C("Last Stand", 12975, 20, "extra health"),
        C("Shield Block", 2565, 5, "blocking"),
        C("Sweeping Strikes", 12328, 10, "cleaving"),
        B("Enrage", 12880, "after a critical hit on you"),
        B("Flurry", 12966, "faster swings after a crit"),
        B("Battle Shout", 6673, "while it's up"),
        M("Battle Shout", 6673, "before the pull"),
        I("Pummel", 6552, "interrupt it"),
        I("Shield Bash", 72, "interrupt it"),
        G("Charge", 100, "in Charge range"),
        G("Intercept", 20252, "in Intercept range"),
        G("Heroic Strike", 78, "too far for melee", "out"),
    ],
    "ROGUE": [
        R("Riposte", 14251, "after you parry", outcomes=["player:PARRY"]),
        C("Expose Armor", 8647, 30, "armor down", targetBound=True),
        C("Rupture", 1943, 16, "the bleed", targetBound=True),
        C("Garrote", 703, 18, "the bleed", targetBound=True),
        C("Gouge", 1776, 4, "incapacitated", targetBound=True),
        C("Blind", 2094, 10, "blinded", targetBound=True),
        C("Sap", 6770, 45, "sapped", targetBound=True),
        C("Kidney Shot", 408, 6, "stunned", targetBound=True),
        C("Cheap Shot", 1833, 4, "stunned", targetBound=True),
        C("Adrenaline Rush", 13750, 15, "while it runs"),
        C("Blade Flurry", 13877, 15, "while it runs"),
        C("Evasion", 5277, 15, "while it runs"),
        C("Sprint", 2983, 15, "while it runs"),
        B("Slice and Dice", 5171, "while it's on you"),
        B("Remorseless", 14143, "after a kill", "Remorseless Attacks"),
        B("Cold Blood", 14177, "your next crit"),
        I("Kick", 1766, "interrupt it"),
        I("Gouge", 1776, "stop it"),
        G("Sinister Strike", 1752, "too far for melee", "out"),
        G("Throw", 2764, "in throwing range"),
    ],
    "HUNTER": [
        R("Counterattack", 19306, "after you parry", outcomes=["player:PARRY"]),
        R("Mongoose Bite", 1495, "after your target dodges", outcomes=["target:DODGE"], yours=True),
        C("Hunter's Mark", 1130, 120, "marked"),
        C("Serpent Sting", 1978, 15, "the poison", targetBound=True),
        C("Scorpid Sting", 3043, 20, "the sting", targetBound=True),
        C("Viper Sting", 3034, 8, "the mana drain", targetBound=True),
        C("Wyvern Sting", 19386, 12, "asleep", targetBound=True),
        C("Concussive Shot", 5116, 4, "dazed", targetBound=True),
        C("Wing Clip", 2974, 10, "slowed", targetBound=True),
        C("Rapid Fire", 3045, 15, "while it runs"),
        C("Bestial Wrath", 19574, 18, "your pet enraged"),
        C("Deterrence", 19263, 10, "while it runs"),
        B("Quick Shots", 6150, "faster shots", "Improved Aspect of the Hawk"),
        M("Aspect of the Hawk", 13165, "no aspect up"),
        G("Auto Shot", 75, "too close to shoot", "out"),
        G("Raptor Strike", 2973, "in melee range"),
        I("Scatter Shot", 19503, "stop it"),
    ],
    "MAGE": [
        C("Polymorph", 118, 50, "sheeped", targetBound=True),
        C("Frost Nova", 122, 8, "frozen in place"),
        C("Cone of Cold", 120, 8, "slowed"),
        C("Counterspell", 2139, 10, "locked out", targetBound=True),
        C("Ice Block", 11958, 10, "while it runs"),
        C("Evocation", 12051, 8, "channel"),
        C("Arcane Power", 12042, 15, "while it runs"),
        B("Clearcasting", 12536, "a free spell", "Arcane Concentration"),
        B("Presence of Mind", 12043, "an instant cast"),
        B("Combustion", 11129, "fire crits"),
        M("Arcane Intellect", 1459, "before the pull"),
        M("Frost Armor", 168, "no armor up"),
        I("Counterspell", 2139, "interrupt it"),
        G("Frostbolt", 116, "in casting range"),
    ],
    "WARLOCK": [
        C("Corruption", 172, 18, "the DoT", targetBound=True),
        C("Curse of Agony", 980, 24, "the curse", targetBound=True),
        C("Curse of the Elements", 1490, 300, "the curse", targetBound=True),
        C("Curse of Shadow", 17862, 300, "the curse", targetBound=True),
        C("Curse of Recklessness", 704, 120, "the curse", targetBound=True),
        C("Curse of Weakness", 702, 120, "the curse", targetBound=True),
        C("Immolate", 348, 15, "the burn", targetBound=True),
        C("Siphon Life", 18265, 30, "the drain", targetBound=True),
        C("Fear", 5782, 20, "feared", targetBound=True),
        C("Banish", 710, 30, "banished", targetBound=True),
        C("Howl of Terror", 5484, 15, "they flee"),
        C("Death Coil", 6789, 3, "horrified", targetBound=True),
        B("Shadow Trance", 17941, "an instant Shadow Bolt", "Nightfall"),
        M("Demon Skin", 687, "no armor up"),
        M("Demon Armor", 706, "no armor up"),
        G("Shadow Bolt", 686, "in casting range"),
    ],
    "PRIEST": [
        C("Shadow Word: Pain", 589, 18, "the DoT", targetBound=True),
        C("Vampiric Embrace", 15286, 60, "healing from your damage", targetBound=True),
        C("Devouring Plague", 2944, 24, "the plague", targetBound=True),
        C("Holy Fire", 14914, 10, "the burn", targetBound=True),
        C("Psychic Scream", 8122, 8, "they flee"),
        C("Shackle Undead", 9484, 50, "shackled", targetBound=True),
        C("Power Word: Shield", 17, 15, "until you can shield them again (Weakened Soul)"),
        B("Spirit Tap", 15271, "after a kill"),
        B("Inner Focus", 14751, "your next spell"),
        B("Power Infusion", 10060, "while it's on you"),
        B("Inner Fire", 588, "while it's up"),
        M("Inner Fire", 588, "before the pull"),
        M("Power Word: Fortitude", 1243, "before the pull"),
        G("Smite", 585, "in casting range"),
    ],
    "SHAMAN": [
        C("Flame Shock", 8050, 12, "the burn", targetBound=True),
        C("Frost Shock", 8056, 8, "slowed", targetBound=True),
        C("Stormstrike", 17364, 12, "nature damage up", targetBound=True),
        B("Clearcasting", 16246, "cheaper spells", "Elemental Focus"),
        # Forever: Lightning Mastery took Elemental Mastery's place (a tester, 2026-11-29: "Gain
        # mastery over Lightning ... Lasts 15 sec", 3 min cooldown); its ID isn't public, so by name.
        B("Lightning Mastery", 0, "faster Lightning Bolts, Chain Lightning off cooldown"),
        C("Lightning Mastery", 0, 15, "while it runs"),
        B("Nature's Swiftness", 16188, "an instant cast"),
        B("Flurry", 16257, "faster swings after a crit"),
        B("Lightning Shield", 324, "while it's up"),
        B("Maelstrom Weapon", 53817, "stacks toward an instant spell"),
        M("Lightning Shield", 324, "the shield fell off"),
        I("Earth Shock", 8042, "interrupt it"),
        G("Lightning Bolt", 403, "in casting range"),
    ],
    "PALADIN": [
        U("Hammer of Wrath", 24275, "your target is low"),
        C("Judgement", 20271, 10, "the judgement on your target", targetBound=True),
        C("Hammer of Justice", 853, 6, "stunned", targetBound=True),
        C("Repentance", 20066, 6, "incapacitated", targetBound=True),
        C("Consecration", 26573, 8, "the ground burns"),
        C("Divine Shield", 642, 12, "while it runs"),
        C("Blessing of Protection", 1022, 10, "while it runs"),
        C("Blessing of Freedom", 1044, 10, "while it runs"),
        B("Vengeance", 20050, "after a critical hit"),
        B("Divine Favor", 20216, "your next heal crits"),
        B("Seal of Command", 20375, "while it's up"),
        B("Seal of Righteousness", 21084, "while it's up"),
        M("Righteous Fury", 25780, "for tanking"),
        M("Devotion Aura", 465, "no aura up"),
        I("Hammer of Justice", 853, "stun it"),
        G("Judgement", 20271, "in Judgement range"),
    ],
    "DRUID": [
        C("Moonfire", 8921, 12, "the DoT", targetBound=True),
        C("Insect Swarm", 5570, 12, "the swarm", targetBound=True),
        C("Faerie Fire", 770, 40, "armor down", targetBound=True),
        C("Rake", 1822, 9, "the bleed", targetBound=True),
        C("Rip", 1079, 12, "the bleed", targetBound=True),
        C("Pounce", 9005, 18, "the bleed", targetBound=True),
        C("Entangling Roots", 339, 27, "rooted", targetBound=True),
        C("Hibernate", 2637, 40, "asleep", targetBound=True),
        C("Demoralizing Roar", 99, 30, "their attack power down"),
        C("Bash", 5211, 4, "stunned", targetBound=True),
        C("Barkskin", 22812, 15, "while it runs"),
        C("Innervate", 29166, 20, "mana back"),
        C("Dash", 1850, 15, "while it runs"),
        C("Tiger's Fury", 5217, 6, "while it runs"),
        C("Frenzied Regeneration", 22842, 10, "rage to health"),
        B("Clearcasting", 16870, "a free spell", "Omen of Clarity"),
        B("Nature's Grace", 16886, "a faster next cast"),
        B("Nature's Swiftness", 17116, "an instant cast"),
        M("Mark of the Wild", 1126, "before the pull"),
        M("Thorns", 467, "before the pull"),
        I("Bash", 5211, "stun it"),
        G("Wrath", 5176, "in casting range"),
    ],
}

# Classic spells Forever took out or replaced. The build stops if CURATED names one: public
# lists (ElvUI's filters, classic databases) still carry them, and the client still names
# their old IDs, so nothing else keeps them out. Add to this when a tester or a Forever source
# shows a spell gone; never remove an entry without a source showing it back on Forever.
FOREVER_REMOVED = {
    "SHAMAN": {"Elemental Mastery": "Lightning Mastery replaced it (a tester's tooltip, 2026-11-29)"},
}

# Forever-only spells whose IDs aren't in any public source yet: suggested by name (ID 0). Keep
# them at 0 until a source (Classes/Camelot, ElvUI/Game/Forever) shows the Forever ID; never put
# a classic ID in their place.
NAME_ONLY = {"Lightning Mastery"}


def check_curated() -> None:
    problems = []
    for cls, removed in FOREVER_REMOVED.items():
        for entry in CURATED.get(cls, []):
            if entry["name"] in removed:
                problems.append(f"{cls}: {entry['name']} is gone on Forever ({removed[entry['name']]})")
    for cls, entries in CURATED.items():
        for entry in entries:
            if entry["name"] in NAME_ONLY and entry["id"] != 0:
                problems.append(f"{cls}: {entry['name']} must stay ID 0 until a Forever source shows its ID "
                                f"(then take it out of NAME_ONLY in the same change)")
    if problems:
        sys.exit("CURATED breaks Forever's rules:\n  " + "\n  ".join(problems))


def trainable_ids(wt: Path, cls: str) -> list[int]:
    path = wt / "Classes" / "Camelot" / f"{cls}.lua"
    text = path.read_text()
    ids = set(int(x) for x in re.findall(r"\bid\s*=\s*(\d+)", text))
    for body in re.findall(r"^local \w+ = \{([\d,\s]+)\}", text, re.M):
        ids.update(int(x) for x in re.findall(r"\d+", body))
    return sorted(ids)


def lua(v, indent=""):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(v)
    if isinstance(v, str):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"') + '"'
    if isinstance(v, list):
        return "{ " + ", ".join(lua(x) for x in v) + " }"
    if isinstance(v, dict):
        order = ["kind", "name", "id", "secs", "note", "from", "range", "outcomes", "yours", "stance", "targetBound"]
        keys = [k for k in order if k in v] + [k for k in v if k not in order]
        return "{ " + ", ".join(f"{k} = {lua(v[k])}" for k in keys) + " }"
    raise TypeError(v)


def main() -> None:
    check_curated()
    wt = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_WT
    version = "?"
    toc = wt / "WhatsTraining.toc"
    if toc.exists():
        m = re.search(r"^## Version:\s*(.+)$", toc.read_text(), re.M)
        if m:
            version = m.group(1).strip()
    lines = [
        "-- Generated by tools/build_alert_spells.py: do not edit by hand (change CURATED there).",
        f"-- Trainable IDs from WhatsTraining {version} (Classes/Camelot), {datetime.date.today().isoformat()}.",
        "SanctuaryUI = SanctuaryUI or {}",
        "SanctuaryUI.AlertSpells = {",
        f'\tsource = {{ whatsTraining = {lua(version)}, built = "{datetime.date.today().isoformat()}" }},',
    ]
    for cls in CLASSES:
        token = cls.upper()
        ids = trainable_ids(wt, cls)
        lines.append(f"\t{token} = {{")
        lines.append("\t\tids = {")
        for i in range(0, len(ids), 16):
            lines.append("\t\t\t" + ", ".join(str(x) for x in ids[i:i + 16]) + ",")
        lines.append("\t\t},")
        lines.append("\t\tsuggest = {")
        for entry in CURATED.get(token, []):
            lines.append("\t\t\t" + lua(entry) + ",")
        lines.append("\t\t},")
        lines.append("\t},")
        print(f"{cls}: {len(ids)} trainable IDs, {len(CURATED.get(token, []))} suggestions")
        # Not trainable by ID: talents (or Forever-only spells), which the addon shows only when
        # the player's own talent tree lists them. Normal; listed for the pull request.
        gated = [e["name"] for e in CURATED.get(token, []) if e["id"] not in ids]
        if gated:
            print("   talent-gated or by name:", ", ".join(sorted(set(gated))))
    lines.append("}")
    OUT.write_text("\n".join(lines) + "\n")
    print("wrote", OUT)


if __name__ == "__main__":
    main()
