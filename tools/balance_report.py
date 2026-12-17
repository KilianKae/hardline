#!/usr/bin/env python3
"""Adds up the host's per-match balance lines ([baljson], scripts/game/balance_stats.gd).

    python3 tools/balance_report.py test-output/bal_*.log [--by=mode,map,skill] [--only=mode=ffa]

Prints one block per group: pace (match length, end reason, kills per minute
per player, life length, spawn deaths, time to the first real gun), fairness
(spread, margin, lead changes; TDM team margin; KOTH hill time; Gun Game
length) and the weapon table (share of kills, time to kill, kill distance,
damage per round, time held), pickups (taken per match, share of time left on
the floor), rocket launcher and power-ups, bot accuracy and stuck events.
"""
import json
import sys
from collections import defaultdict

ORDER = ["PISTOL", "SMG", "SHOTGUN", "SNIPER", "BURST", "LAUNCHER", "ROCKET", "GRENADE", "BARREL", "DASH"]


def load(paths):
    rows = []
    for p in paths:
        try:
            with open(p, errors="replace") as f:
                for line in f:
                    if line.startswith("[baljson] "):
                        try:
                            d = json.loads(line[len("[baljson] "):])
                        except ValueError:
                            continue
                        d["_file"] = p
                        d["selfskill"] = d.get("self", {}).get("skill", -1)
                        rows.append(d)
        except OSError:
            pass
    return rows


def avg(xs):
    xs = list(xs)
    return sum(xs) / len(xs) if xs else 0.0


def block(name, ms):
    n = len(ms)
    kills = sum(m["kills"] for m in ms)
    deaths = sum(m["deaths"] for m in ms)
    ends = defaultdict(int)
    for m in ms:
        ends[m["end"] or "?"] += 1
    print("== %s: %d matches" % (name, n))
    print("   length %.0fs (%s)   limit %s   kills/min/player %.2f   life %.1fs   dead share %.0f%%" % (
        avg(m["dur"] for m in ms), " ".join("%s %d" % kv for kv in sorted(ends.items())),
        ",".join(sorted({str(m["limit"]) for m in ms})), avg(m["kpm_pp"] for m in ms),
        sum(m["life"] * m["deaths"] for m in ms) / max(1, deaths),
        100.0 * avg(m["deaths"] * (2.0 if m["mode"] in ("gun", "koth") else 3.0) / (m["players"] * m["dur"]) for m in ms)))
    print("   first damage taken %.1fs after spawn   deaths with 2+ attackers %.0f%%" % (
        avg(m.get("contact", 0) for m in ms), 100.0 * sum(m.get("crossfire", 0) for m in ms) / max(1, deaths)))
    print("   spawn deaths (<2s) %.1f%% of deaths   unarmed deaths %.0f%%   first real gun after %.1fs   suicides %.1f/match" % (
        100.0 * sum(m["spawn_deaths"] for m in ms) / max(1, deaths),
        100.0 * sum(m["unarmed_deaths"] for m in ms) / max(1, deaths),
        sum(m["armed_after"] * m["armed_n"] for m in ms) / max(1, sum(m["armed_n"] for m in ms)),
        avg(m["suicides"] for m in ms)))
    print("   scores: top %.1f  spread %.1f  margin %.1f  lead changes %.1f  max lead %.1f  mercy %.1f  bounties %.1f  shutdowns %.1f" % (
        avg(m["scores"][0] for m in ms if m["scores"]), avg(m["spread"] for m in ms), avg(m["margin"] for m in ms),
        avg(m["lead_changes"] for m in ms), avg(m["max_lead"] for m in ms), avg(m["mercy"] for m in ms),
        avg(m["bounties"] for m in ms), avg(m["shutdowns"] for m in ms)))
    tdm = [m for m in ms if "teams" in m]
    if tdm:
        print("   TDM final %s   margin %.1f (%.0f%% of limit)   close (<25%%) %d/%d" % (
            " ".join("%d-%d" % tuple(m["teams"]) for m in tdm), avg(m["team_margin"] for m in tdm),
            100.0 * avg(m["team_margin"] / max(1, m["limit"]) for m in tdm),
            sum(1 for m in tdm if m["team_margin"] < 0.25 * m["limit"]), len(tdm)))
    koth = [m for m in ms if "hill" in m]
    if koth:
        print("   KOTH hill: held %.0f%%  contested %.0f%%  empty %.0f%%   winner points/min %.1f" % (
            100 * avg(m["hill"]["held"] for m in koth), 100 * avg(m["hill"]["contested"] for m in koth),
            100 * avg(m["hill"]["empty"] for m in koth), avg(m["scores"][0] / (m["dur"] / 60.0) for m in koth)))
    gun = [m for m in ms if m["mode"] == "gun"]
    if gun:
        print("   GUN tiers at end: %s" % "  ".join(",".join(str(t) for t in m["scores"]) for m in gun[:6]))
        tt = [m["tier_times"] for m in gun if m.get("tier_times")]
        if tt:
            depth = max(len(t) for t in tt)
            print("   GUN first to reach tier n after (s): %s" % " ".join(
                "%d:%.0f" % (i + 1, avg(t[i] for t in tt if len(t) > i)) for i in range(1, depth)))
    sel = [m["self"] for m in ms if m.get("self", {}).get("skill", -1) >= 0]
    if sel:
        print("   self (skill %s) vs the others: kills %.1f vs %.1f, deaths %.1f vs %.1f, rank %.1f of %d" % (
            ",".join(sorted({str(s["skill"]) for s in sel})), avg(s["k"] for s in sel), avg(s["others_k"] for s in sel),
            avg(s["d"] for s in sel), avg(s["others_d"] for s in sel), avg(s["rank"] for s in sel), ms[0]["players"]))
    print("   accuracy %.0f%%   stuck give-ups %.1f/match   unstick moves %.1f/match" % (
        100 * avg(m["accuracy"] for m in ms), avg(m["stuck"] for m in ms), avg(m["unstick"] for m in ms)))
    # Weapons.
    wk = defaultdict(int)
    wttk = defaultdict(float)
    wttk_n = defaultdict(int)
    wdist = defaultdict(float)
    wfired = defaultdict(int)
    wdmg = defaultdict(int)
    wheld = defaultdict(float)
    for m in ms:
        for key, e in m["weapons"].items():
            k = e.get("k", 0)
            wk[key] += k
            if k:
                wttk[key] += e.get("ttk", 0) * k
                wttk_n[key] += k
                wdist[key] += e.get("dist", 0) * k
            wfired[key] += e.get("fired", 0)
            wdmg[key] += e.get("dmg", 0)
            wheld[key] += e.get("held", 0.0)
    total_held = sum(wheld.values()) or 1.0
    print("   %-9s %6s %6s %6s %6s %8s %7s" % ("weapon", "kills", "share", "ttk", "dist", "dmg/rnd", "held"))
    for key in ORDER + sorted(k for k in wk if k not in ORDER):
        if key not in wk and key not in wfired:
            continue
        k = wk[key]
        print("   %-9s %6d %5.0f%% %6s %6s %8s %6.0f%%" % (
            key, k, 100.0 * k / max(1, kills), "%.2f" % (wttk[key] / wttk_n[key]) if wttk_n[key] else "-",
            "%d" % (wdist[key] / k) if k else "-", "%.1f" % (wdmg[key] / wfired[key]) if wfired[key] else "-",
            100.0 * wheld[key] / total_held if key in wheld else 0.0))
    # Pickups.
    kinds = sorted({k for m in ms for k in m["pickups"]})
    parts = []
    for kind in kinds:
        es = [m["pickups"][kind] for m in ms if kind in m["pickups"]]
        parts.append("%s x%d: %.1f/match idle %.0f%%" % (kind, es[0]["pads"], avg(e["taken"] for e in es),
                                                         100 * avg(e["idle"] for e in es)))
    print("   pickups " + " | ".join(parts))
    rp = sum(m["rocket"]["pickups"] for m in ms)
    pw = defaultdict(int)
    for m in ms:
        for k, v in m["powerups"].items():
            pw[k] += v
    print("   rocket: %.1f pickups/match, %.1f kills per pickup, held %.0fs per pickup   power-ups %s, %.1f kills while powered/match" % (
        rp / max(1, n), sum(m["rocket"]["kills"] for m in ms) / max(1, rp),
        sum(m["rocket"]["held"] for m in ms) / max(1, rp), dict(pw), avg(m["power_kills"] for m in ms)))
    print()


def main(argv):
    paths = [a for a in argv[1:] if not a.startswith("--")]
    by = ["mode", "map", "skill", "selfskill"]
    only = {}
    for a in argv[1:]:
        if a.startswith("--by="):
            by = [k for k in a[5:].split(",") if k]
        elif a.startswith("--only="):
            for kv in a[7:].split(","):
                k, _, v = kv.partition("=")
                only[k] = v
    rows = [r for r in load(paths) if all(str(r.get(k)) == v for k, v in only.items())]
    if not rows:
        print("no [baljson] lines")
        return 1
    groups = defaultdict(list)
    for r in rows:
        groups[tuple(str(r.get(k)) for k in by)].append(r)
    for key in sorted(groups):
        block(" ".join("%s=%s" % kv for kv in zip(by, key)), groups[key])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
