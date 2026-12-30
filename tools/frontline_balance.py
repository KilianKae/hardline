#!/usr/bin/env python3
"""Frontline balance report: win rates per faction, matchup and card.

  tools/frontline_balance.py [--pilots hard,expert] [--games 40] [--jobs 8] [--seed 1] [--cards] [--draft] [--only 2]
  tools/frontline_balance.py --conquest
  tools/frontline_balance.py --war [--seconds 60] [--grade 1] [--heroes 1,4] [--path greedy|safe|random] [--detail]

Runs tests/frontline_balance.gd headless in parallel. --games is matches per ordered pair
per job, so a matchup gets 2 x games x jobs matches.
"""
import argparse, json, math, os, pathlib, re, subprocess
from concurrent.futures import ThreadPoolExecutor

ROOT = pathlib.Path(__file__).resolve().parent.parent
GODOT = os.environ.get("GODOT_BIN", "/Applications/Godot.app/Contents/MacOS/Godot")
NAMES = ["SUNS", "TIDES", "LEAVES", "STARS"]


def lab(script, *args):
    p = subprocess.run([GODOT, "--headless", "--path", str(ROOT), "--script", f"tests/{script}.gd", "--", *args],
                       capture_output=True, text=True)
    for line in p.stdout.splitlines():
        if line.startswith("LAB "):
            if "SCRIPT ERROR" in p.stderr:
                raise SystemExit(p.stderr[-3000:])
            return json.loads(line[4:])
    raise SystemExit(p.stdout[-2000:] + p.stderr[-3000:])


def run(pilot, games, seed, draft, only):
    return lab("frontline_balance", f"--pilot={pilot}", f"--games={games}", f"--seed={seed}", f"--draft={draft}", f"--only={only}")


def conquest(jobs, seed):
    with ThreadPoolExecutor(jobs) as ex:
        parts = list(ex.map(lambda j: lab("frontline_conquest", f"--seed={seed * 100 + j}"), range(jobs)))
    t = parts[0]
    for p in parts[1:]:
        t = add(t, p)
    pct = lambda won, n: " ".join(f"{100 * w / max(1, k):.0f}%" for w, k in zip(won, n))
    print(f"Conquest, Hard bot: {sum(t['runs'])} runs, {100 * sum(t['runs_won']) / sum(t['runs']):.0f}% won")
    print(f"  by rival    {pct(t['won'], t['played'])}\n  by faction  {pct(t['runs_won'], t['runs'])}  ({', '.join(NAMES)})")


def war(jobs, seed, seconds, skill, grade, sizes, path, detail):
    """The campaign for 1 to 4 heroes: the jobs are shared between the sizes."""
    todo = [(n, k) for k in range(max(1, jobs // len(sizes))) for n in sizes]
    with ThreadPoolExecutor(min(jobs, len(todo))) as ex:
        parts = list(ex.map(lambda t: lab("frontline_warband", "--lab", f"--heroes={t[0]}", f"--seconds={seconds}", f"--path={path}",
                                          f"--skill={skill}", f"--grade={grade}", f"--seed={seed * 1000 + t[1] * 4 + t[0]}"), todo))
    pct = lambda won, n: f"{100 * won / n:3.0f}%" if n else "   -"
    total = {}
    print(f"{['Story', 'Normal', 'Heroic'][grade]}, {path} path. Battles won by act, as skirmish / lieutenant / Warlord.")
    for n in sizes:
        t = {}
        for (m, _), p in zip(todo, parts):
            if m == n:
                t = add(t, p)
                total = add(total, p)
        b = max(1, sum(map(sum, t["played"])))
        w = t["wars"]
        hw = max(1, w * n)
        print(f"{n} heroes: {pct(t['wars_won'], w)} of {w} wars won (+-{196 * math.sqrt(.25 / max(1, w)):.0f}), lost in act " + "/".join(map(str, t["fell"])) + "; battles  " +
              "   ".join(" /".join(pct(x, y) for x, y in zip(won, played)) for won, played in zip(t["won"], t["played"])))
        print(f"          {b / max(1, w):.1f} battles a war; a battle: {t['rounds'] / b:.1f} rounds, {t['turns'] / b:.0f} actions, {t['fired'] / b:.1f} powers, "
              f"{t['broke'] / b:.1f} broken, {t['cries'] / b:.1f} cries; oaths kept " + " ".join(pct(k, s).strip() for k, s in zip(t["oaths"], t["sworn"])))
        print(f"          gold a hero: " + ", ".join(f"{k} {v / hw:.0f}" for k, v in sorted(t["spent"].items())) + f", left {t['left'] / hw:.0f}; deck {t['cards'] / hw:.0f} cards" +
              ("; wars won by faction: " + " ".join(f"{x} {pct(a, c).strip()}" for x, a, c in zip(NAMES, t["faction_won"], t["faction"])) if n == 1 else ""))
        print("          a battle's rounds, turns, foe's cards left, rounds run dry within 2 turns, powers fired and broken: " + "; ".join(
            f"{x} " + " ".join(f"{v / max(1, r[0]):.1f}" for v in r[1:]) for x, r in zip(["skirmish", "lieutenant", "Warlord", "Hollow King"], t["length"])))
        if n == 1:
            print("          by faction, battles won, powers broken and Warcries a battle: " +
                  ", ".join(f"{x} {pct(r[1], r[0]).strip()} {r[2] / max(1, r[0]):.1f} {r[3] / max(1, r[0]):.1f}" for x, r in zip(NAMES, t["solo"])))
    if detail:
        src = (ROOT / "scripts/frontline/front_warband.gd").read_text()
        relics = re.findall(r'"name": "([^"]+)"', src[src.index("const RELICS"):src.index("var heroes")])
        rate = [sum(total["won"][a]) / max(1, sum(total["played"][a])) for a in range(3)]
        rows = []
        for r, name in enumerate(relics):
            got = [(a, *total["relics"].get(f"{r}/{a}", [0, 0])) for a in range(3)]
            n = sum(p for _, p, _ in got)
            if n:
                rows.append((100 * sum(w - p * rate[a] for a, p, w in got) / n, name, n))
        print("Relics, battles won more often than the average of the same act: " + ", ".join(f"{name} {d:+.0f} ({n})" for d, name, n in sorted(rows, reverse=True)))
        for kind, title in enumerate(["Captains", "Lieutenants", "Warlords"]):
            rows = sorted((-100 * w / p, k, p) for k, (p, w) in total["foes"].items() if k.split()[1] == str(kind))
            print(f"{title} (act): " + ", ".join(f"{k.split(' ', 2)[2]} ({int(k[0]) + 1}) {-r:.0f}% of {p}" for r, k, p in rows))


def add(a, b):
    if isinstance(b, dict):
        return {k: add(a[k], b[k]) if k in a and k in b else a.get(k, b.get(k)) for k in {**a, **b}}
    if isinstance(b, list):
        return [add(x, y) for x, y in zip(a, b)]
    return a + b


def p95(scores):
    left = 0.05 * sum(scores.values())
    for p in sorted(map(int, scores), reverse=True):
        left -= scores[str(p)]
        if left <= 0:
            return p


def card_names():
    src = (ROOT / "scripts/frontline/front_cards.gd").read_text()
    ids = dict(re.findall(r"const (C_\w+) := (\d+)", src))
    return {ids[c]: n for c, n in re.findall(r'_c\((C_\w+), Faction\.\w+, "([^"]+)"', src)}


ap = argparse.ArgumentParser()
ap.add_argument("--pilots", default="easy,normal,hard,expert")
ap.add_argument("--games", type=int, default=40)
ap.add_argument("--jobs", type=int, default=8)
ap.add_argument("--seed", type=int, default=1)
ap.add_argument("--cards", action="store_true")
ap.add_argument("--only", type=int, default=-1, help="only matches with this faction (0-3) in them")
ap.add_argument("--draft", action="store_true", help="draft at random and print FrontBot.DRAFT_WORTH")
ap.add_argument("--conquest", action="store_true", help="measure Conquest's rivals instead")
ap.add_argument("--war", action="store_true", help="measure the campaign for 1 to 4 heroes instead")
ap.add_argument("--heroes", default="1,2,3,4", help="warband sizes for --war")
ap.add_argument("--path", default="greedy", choices=["greedy", "safe", "random"], help="which roads the bots take in --war")
ap.add_argument("--detail", action="store_true", help="every relic and foe of --war as well")
ap.add_argument("--seconds", type=int, default=40)
ap.add_argument("--skill", type=int, default=2, help="the heroes' bot skill for --war")
ap.add_argument("--grade", type=int, default=1, help="0 Story, 1 Normal, 2 Heroic for --war")
args = ap.parse_args()
if args.war:
    war(args.jobs, args.seed, args.seconds, args.skill, args.grade, [int(n) for n in args.heroes.split(",")], args.path, args.detail)
    raise SystemExit
if args.conquest:
    conquest(args.jobs, args.seed)
    raise SystemExit
for pilot in args.pilots.split(","):
    # An expert match costs hundreds of ordinary ones.
    games = max(1, args.games // 10) if pilot == "expert" else args.games
    with ThreadPoolExecutor(args.jobs) as ex:
        parts = list(ex.map(lambda j: run(pilot, games, args.seed * 100 + j, "random" if args.draft else "bot", args.only), range(args.jobs)))
    peak = [max(p["peak"][f] for p in parts) for f in range(4)]
    tot = parts[0]
    for p in parts[1:]:
        tot = add(tot, p)
    n = tot["total"]
    vs = 2 * games * args.jobs
    print(f"\n== {pilot}: {n} matches, {vs} per matchup (+-{196 * math.sqrt(.25 / vs):.1f}), "
          f"{n and tot['rounds'] / n:.2f} rounds, {tot['plays'] / n:.1f} cards, first seat {100 * tot['first'] / n:.1f}%")
    print(f"{'':8}{'overall':>9}" + "".join(f"{'v ' + x:>10}" for x in NAMES) + f"{'power':>8}{'p95':>5}{'peak':>6}")
    for a in range(4):
        w = {b: tot["wins"][f"{a}{b}"] + tot["games"][f"{b}{a}"] - tot["wins"][f"{b}{a}"] for b in range(4) if f"{a}{b}" in tot["wins"]}
        print(f"{NAMES[a]:8}{100 * sum(w.values()) / (len(w) * vs):8.1f}%" +
              "".join(f"{100 * w[b] / vs:9.1f}%" if b in w else f"{'-':>10}" for b in range(4)) +
              f"{tot['power'][a] / tot['power_n'][a]:8.1f}{p95(tot['scores'][a]):5}{peak[a]:6}")
    if args.cards:
        names = card_names()
        for f in range(4):
            row = sorted(((100 * tot["played_won"][c] / tot["played"][c], c) for c in tot["played"] if int(c) // 10 == f), reverse=True)
            print(f"  {NAMES[f]:7}" + "  ".join(f"{names[c]} {r:.0f}% ({100 * tot['played'][c] / (6 * games * args.jobs):.0f})" for r, c in row))
    if args.draft:
        names = {i: c for c, i in re.findall(r"const (C_\w+) := (\d+)", (ROOT / "scripts/frontline/front_cards.gd").read_text())}
        worth = sorted(((round(100 * tot["draft_won"][c] / tot["draft"][c]), c) for c in tot["draft"]), reverse=True)
        for r, c in worth:
            print(f"\tFrontCards.{names[c]}: {r},")
