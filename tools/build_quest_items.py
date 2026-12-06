#!/usr/bin/env python3
"""Builds SanctuaryUI/QuestItemData.lua: which quests use each quest item, for spotting
leftover quest items in the bags (QuestLeftovers.lua).

From QuestieDB on the game install (the same baked store the Cookbook reads):
  * a quest's item objectives, the item its giver hands over (sourceItemId) and the items it
    needs without counting them (requiredSourceItems)
  * an item's relatedQuests and the quest it starts
and, for each of those quests, what keeps it from being yours to do: faction / race / class,
being repeatable, an exclusive group, a breadcrumb's target, a top level, a quest that shuts it.

Only items QuestieDB files as quest items (class 12) are kept; trade goods a quest also asks
for (cloth, meat) are never called leftovers.

    python3 tools/build_quest_items.py [path to the _forever_ install]
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_cookbook_data import DEFAULT_WOW, questie  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "SanctuaryUI" / "QuestItemData.lua"

QUEST_CLASS = 12
# Questie's race masks use ChrRaces.PlayableRaceBit. Forever: the four classic races per side
# plus a Skyborne race each (bits 32 / 33).
ALLIANCE = 1 + 4 + 8 + 64 + 2 ** 32
HORDE = 2 + 16 + 32 + 128 + 2 ** 33
DAILY, WEEKLY = 4096, 32768


def field(value, index):
    """Element `index` (1-based) of a Lua array that CBOR gave as a list or, when sparse, a map."""
    if isinstance(value, list):
        return value[index - 1] if len(value) >= index else None
    if isinstance(value, dict):
        return value.get(index)
    return None


def ids(value):
    """A number or a list of numbers -> list of positive ints."""
    if isinstance(value, (int, float)) and value > 0:
        return [int(value)]
    if isinstance(value, list):
        return [int(v) for v in value if isinstance(v, (int, float)) and v > 0]
    if isinstance(value, dict):
        return ids(list(value.values()))
    return []


def main():
    wow = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_WOW
    toc = wow / "Interface" / "AddOns" / "QuestieDB" / "QuestieDB_Forever.toc"
    if not toc.exists():
        sys.exit(f"no QuestieDB at {toc}")
    db = questie(toc)
    items, quests = db["Item"], db["Quest"]

    uses: dict[int, set[int]] = {}
    starts: dict[int, int] = {}

    def use(item, quest):
        uses.setdefault(item, set()).add(quest)

    for qid, row in quests.items():
        for obj in field(row.get(10), 3) or []:
            item = field(obj, 1)
            if isinstance(item, int) and item > 0:
                use(item, qid)
        for item in ids(row.get(11)) + ids(row.get(21)):
            use(item, qid)
    for iid, row in items.items():
        for qid in ids(row.get(15)):
            use(iid, qid)
        start = ids(row.get(5))
        if start:
            starts[iid] = start[0]
            use(iid, start[0])

    # Follow-ups: a quest that comes after one using the item may need it carried on (take the
    # shipment back, hand the head in) without QuestieDB listing it (Ruzzgot's Shipment, done
    # with The Big Payback, still wanted by All's Well That Ends Well). So an item also waits for
    # the quests after its quests: the next one always, and on through any that follow with no
    # objectives of their own (talk-to and hand-in steps).
    after: dict[int, set[int]] = {}
    for qid, row in quests.items():
        for pre in ids(row.get(12)) + ids(row.get(13)):
            after.setdefault(pre, set()).add(qid)
        for nxt in ids(row.get(22)):
            after.setdefault(qid, set()).add(nxt)

    def bare(qid):
        obj = quests.get(qid, {}).get(10)
        return not obj or not any(field(obj, i) for i in range(1, 7))

    for iid, qs in uses.items():
        todo, depth = list(qs), {q: 0 for q in qs}
        while todo:
            q = todo.pop()
            for nxt in after.get(q, ()):
                if nxt in depth or nxt not in quests:
                    continue
                depth[nxt] = depth[q] + 1
                qs.add(nxt)
                if bare(nxt) and depth[nxt] < 6:
                    todo.append(nxt)

    def is_quest_item(iid):
        row = items.get(iid)
        return row is not None and row.get(12) == QUEST_CLASS

    kept = {i: sorted(q for q in qs if q in quests) for i, qs in uses.items() if is_quest_item(i)}
    kept = {i: qs for i, qs in kept.items() if qs}

    gates = {}
    for qid in sorted({q for qs in kept.values() for q in qs}):
        row = quests[qid]
        g = {}
        races = row.get(6) or 0
        if races:
            a, h = races & ALLIANCE, races & HORDE
            if a and not h:
                g["f"] = '"Alliance"'
            elif h and not a:
                g["f"] = '"Horde"'
            if races not in (ALLIANCE, HORDE, ALLIANCE | HORDE):
                g["r"] = str(races)
        classes = row.get(7) or 0
        if classes:
            g["c"] = str(classes)
        special, flags = row.get(24) or 0, row.get(23) or 0
        if special & 1 or flags & DAILY or flags & WEEKLY:
            g["rep"] = "true"
        excl = [q for q in ids(row.get(16)) if q != qid]
        if excl:
            g["x"] = "{" + ",".join(map(str, excl)) + "}"
        crumb = ids(row.get(27))
        if crumb:
            g["b"] = str(crumb[0])
        top = row.get(32)
        if isinstance(top, int) and top > 0:
            g["ml"] = str(top)
        shut = ids(row.get(36)) + ids(row.get(33))
        if shut:
            g["d"] = "{" + ",".join(map(str, shut)) + "}"
        if g:
            gates[qid] = g

    out = [
        "-- GENERATED by tools/build_quest_items.py from QuestieDB on the game; do not edit.",
        "-- items[itemID] = quests that use it (objectives, handed over, needed, started by it);",
        "-- starts[itemID] = the quest it starts; quests[questID] = what keeps it from being yours:",
        "-- f faction, r race mask (PlayableRaceBit), c class mask, rep repeatable, x exclusive",
        "-- group, b breadcrumb for, ml top level, d quests that shut it.",
        "SanctuaryUI = SanctuaryUI or {}",
        "local ns = SanctuaryUI",
        "ns.QuestItemData = {",
        "\titems = {",
    ]
    for iid in sorted(kept):
        out.append(f"\t\t[{iid}] = {{{','.join(map(str, kept[iid]))}}},")
    out.append("\t},")
    out.append("\tstarts = {")
    for iid in sorted(i for i in starts if i in kept):
        out.append(f"\t\t[{iid}] = {starts[iid]},")
    out.append("\t},")
    out.append("\tquests = {")
    for qid in sorted(gates):
        g = gates[qid]
        out.append(f"\t\t[{qid}] = {{ " + ", ".join(f"{k} = {v}" for k, v in g.items()) + " },")
    out.append("\t},")
    out.append("}")
    OUT.write_text("\n".join(out) + "\n", encoding="utf8")
    print(f"{OUT.relative_to(ROOT)}: {len(kept)} quest items, {len(starts)} starters seen, {len(gates)} gated quests")


if __name__ == "__main__":
    main()
