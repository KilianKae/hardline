#!/usr/bin/env python3
"""QA runs for Hardline: headless hosts, clients and test scripts in parallel,
then checks on every log. Exit code 1 when any check fails.

    python3 tests/qa_run.py <suite> [...]      suites: proto leave fuzz cycle full phases
                                               export modes net soak, or all

    proto    the host's raw-packet checks (tests/proto_test.gd, no network)
    leave    leaving with the rocket, a power-up, a bounty, the hill; mid-vote
             (tests/leave_test.gd)
    overtime a tie at the top when time runs out: sudden death in every mode
             (tests/overtime_test.gd)
    modes    every mode x every map that lists it (`; modes:`), host + 7 bots,
             two full match cycles each (1-minute matches)
    net      host + 3 clients per mode at --net-sim=150,30,3 and 250,60,8:
             same match ends, results, maps and phases on every peer
    phases   clients join in every phase (countdown, playing, final minute,
             results, vote, around the map change), leave in others, one comes
             back under the same name
    full     8 humans (every bot replaced), a 9th refused with "The match is
             full", then the host quits under its clients (back to the menu)
    fuzz     forged and malformed messages (tests/net_fuzz_test.gd) against a
             host with an honest client watching
    soak     one host with 7 bots for 12 minutes (--soak: `[soak]` memory and
             node lines every 60 s); node counts must not grow per map
    cycle    host -> leave to the menu -> host again, several times in one
             process (tests/session_cycle_test.gd)
    export   the exported macOS build hosts 3 bots for 30 s

Options: --godot=<path> (or $GODOT), --app=<exported binary>, --jobs=<n>
(parallel runs), --soak-minutes=<n>, --only=<substring> (modes/net runs),
--ports=<lo>-<hi> (game ports of this invocation, to run two side by side).
Logs go to test-output/qa_<suite>/. Ports: games 24900-24905, LAN discovery
24906-24909 (the README's QA range).
"""

import os
import re
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = os.environ.get("GODOT", "/Applications/Godot.app/Contents/MacOS/Godot")
APP = str(ROOT / "builds/macos/Hardline.app/Contents/MacOS/Hardline")
PORTS = list(range(24900, 24906))
DISCOVERY = 24909
JOBS = 4
ONLY = ""
SOAK_MINUTES = 12.0

# Lines that fail a run wherever they appear.
ERROR_RE = re.compile(r"SCRIPT ERROR|USER ERROR|USER SCRIPT ERROR|^ERROR:|Parse Error|"
                      r"ObjectDB instances leaked|resources still in use at exit|Invalid access|"
                      r"Invalid call|Attempt to call|Out of bounds|Nonexistent function")

MODES = ["ffa", "tdm", "gun", "koth"]
# Short limits so two cycles fit in a run (Gun Game ends on its last gun).
LIMITS = {"ffa": 8, "tdm": 15, "gun": 0, "koth": 40}


def maps_by_mode():
    out = {m: [] for m in MODES}
    for f in sorted((ROOT / "maps").glob("*.txt")):
        modes = []
        for line in f.read_text().splitlines():
            if not line.startswith(";"):
                break
            body = line[1:].strip()
            if body.lower().startswith("modes:"):
                modes = [m.strip() for m in body.split(":", 1)[1].split(",") if m.strip()]
        for m in modes:
            if m in out:
                out[m].append(f.stem)
    return out


class Proc:
    def __init__(self, name, args, log, delay=0.0, cmd=None):
        self.name = name
        self.args = args
        self.log = log
        self.delay = delay
        self.cmd = cmd or [GODOT, "--headless", "--path", str(ROOT), "--"]
        self.p = None
        self.code = None

    def start(self):
        self.log.parent.mkdir(parents=True, exist_ok=True)
        self.fh = open(self.log, "w")
        self.p = subprocess.Popen(self.cmd + self.args, stdout=self.fh, stderr=subprocess.STDOUT, cwd=ROOT)

    def lines(self):
        try:
            return self.log.read_text(errors="replace").splitlines()
        except OSError:
            return []


class Run:
    """A host and its clients (each a Proc started `delay` s after the run)."""

    def __init__(self, name, outdir, procs, timeout, checks):
        self.name = name
        self.outdir = outdir
        self.procs = procs
        self.timeout = timeout
        self.checks = checks
        self.problems = []
        self.notes = []
        self.t0 = None

    def start(self):
        self.t0 = time.time()
        for pr in self.procs:
            if pr.delay <= 0.0:
                pr.start()

    def poll(self):
        """True while something is still running (or yet to start)."""
        busy = False
        el = time.time() - self.t0
        for pr in self.procs:
            if pr.p is None:
                if el >= pr.delay:
                    pr.start()
                busy = True
                continue
            if pr.p.poll() is None:
                if el > self.timeout:
                    pr.p.kill()
                    self.problems.append("%s: killed after %.0f s (hung?)" % (pr.name, el))
                busy = True
            elif pr.code is None:
                pr.code = pr.p.returncode
                pr.fh.close()
        return busy

    def finish(self):
        for pr in self.procs:
            for i, line in enumerate(pr.lines()):
                if ERROR_RE.search(line):
                    self.problems.append("%s:%d: %s" % (pr.log.name, i + 1, line.strip()[:220]))
        for check in self.checks:
            check(self)


def run_all(runs, jobs=None):
    jobs = jobs or JOBS
    pending = list(runs)
    active = []
    ports = list(PORTS)
    while pending or active:
        while pending and len(active) < jobs and ports:
            r = pending.pop(0)
            port = ports.pop(0)
            for pr in r.procs:
                pr.args = [a.replace("{port}", str(port)) for a in pr.args]
            r.port = port
            r.start()
            active.append(r)
            print("[qa] start %s (port %d)" % (r.name, port), flush=True)
        time.sleep(0.5)
        for r in list(active):
            if not r.poll():
                active.remove(r)
                ports.append(r.port)
                r.finish()
                status = "ok" if not r.problems else "FAIL (%d)" % len(r.problems)
                print("[qa] done %s: %s %s" % (r.name, status, " ".join(r.notes)), flush=True)
                for p in r.problems[:12]:
                    print("    " + p, flush=True)
    return [r for r in runs if r.problems]


# --- Log helpers ----------------------------------------------------------------

def grep(proc, pattern):
    rx = re.compile(pattern)
    return [l for l in proc.lines() if rx.search(l)]


def strip_id(line):
    return re.sub(r"id=-?\d+ ", "", line).strip()


def host_rejections(run):
    host = run.procs[0]
    lines = grep(host, r"^\[host\] rejected")
    summary = grep(host, r"^\[summary\] rows_per_snap.*role=host")
    total = None
    if summary:
        m = re.search(r"rejected=(-?\d+)", summary[-1])
        total = int(m.group(1)) if m else None
    return lines, total


def check_no_rejections(run):
    lines, total = host_rejections(run)
    run.notes.append("rejected=%s" % total)
    if total is None:
        run.problems.append("host printed no [summary] (crashed or quit early?)")
    elif total != 0:
        reasons = {}
        for l in lines:
            key = re.sub(r"[-\d.]+", "#", l.split("rejected", 1)[1].strip())[:70]
            reasons[key] = reasons.get(key, 0) + 1
        run.problems.append("host rejected %d report(s): %s" % (total, "; ".join(
            "%dx %s" % (n, k) for k, n in sorted(reasons.items(), key=lambda kv: -kv[1]))))


def check_summaries(run):
    """Every proc that should reach its quit printed a summary line."""
    for pr in run.procs:
        if getattr(pr, "expect_summary", True) and not grep(pr, r"^\[summary\]"):
            run.problems.append("%s: no [summary] line" % pr.name)


def check_cycles(min_matches):
    def check(run):
        host = run.procs[0]
        ends = grep(host, r"^\[host\] match over")
        maps = grep(host, r"^\[loop\] id=\d+ map ")
        run.notes.append("matches=%d map_changes=%d" % (len(ends), len(maps)))
        if len(ends) < min_matches:
            run.problems.append("only %d match(es) ended (want %d)" % (len(ends), min_matches))
    return check


def check_peers_agree(run):
    """Peers present for the whole run saw the same match ends, results, maps."""
    peers = [pr for pr in run.procs if getattr(pr, "whole_run", False)]
    if len(peers) < 2:
        return
    def events(pr):
        out = []
        for l in pr.lines():
            if l.startswith("[mode-end]") or re.match(r"\[loop\] id=-?\d+ (results|map) ", l):
                out.append(strip_id(l))
        return out
    base = events(peers[0])
    run.notes.append("events=%d" % len(base))
    for pr in peers[1:]:
        ev = events(pr)
        n = min(len(base), len(ev))
        if n == 0:
            run.problems.append("%s saw no match events" % pr.name)
            continue
        for i in range(n):
            if base[i] != ev[i]:
                run.problems.append("%s differs from %s at event %d:\n      %s\n      %s" % (
                    pr.name, peers[0].name, i, base[i][:200], ev[i][:200]))
                break
        if abs(len(base) - len(ev)) > 1:
            run.problems.append("%s saw %d match events, %s %d" % (pr.name, len(ev), peers[0].name, len(base)))


def check_mode_counters(run):
    """Friendly-fire DAMAGE and wrong Gun Game guns must stay 0 on every peer."""
    for pr in run.procs:
        for l in grep(pr, r"^\[mode\] "):
            for key in ("ff_damage", "wrong_gun_s"):
                m = re.search(key + r"=([\d.]+)", l)
                if m and float(m.group(1)) > 0.0:
                    run.problems.append("%s: %s=%s" % (pr.name, key, m.group(1)))


# --- Suites -----------------------------------------------------------------------

def host_args(mode, mapid, bots=7, extra=()):
    a = ["--host", "--bot", "--port={port}", "--discovery-port=%d" % DISCOVERY, "--bots=%d" % bots,
         "--mode=%s" % mode, "--map=%s" % mapid, "--time-limit=1"]
    if LIMITS[mode] > 0:
        a.append("--frag-limit=%d" % LIMITS[mode])
    return a + list(extra)


def suite_modes():
    out = ROOT / "test-output/qa_modes"
    runs = []
    for mode, maps in maps_by_mode().items():
        for mapid in maps:
            name = "%s-%s" % (mode, mapid)
            if ONLY and ONLY not in name:
                continue
            host = Proc("host", host_args(mode, mapid, extra=["--quit-after=178"]), out / ("%s.txt" % name))
            runs.append(Run(name, out, [host], 230, [check_summaries, check_no_rejections, check_cycles(2),
                                                     check_mode_counters]))
    return run_all(runs)


def suite_net():
    out = ROOT / "test-output/qa_net"
    runs = []
    sims = [("150,30,3", "sim150"), ("250,60,8", "sim250")]
    first_map = {"ffa": "reactor", "tdm": "yard", "gun": "blackout", "koth": "chasm"}
    for mode in MODES:
        for sim, tag in sims:
            name = "%s-%s" % (mode, tag)
            if ONLY and ONLY not in name:
                continue
            host = Proc("host", host_args(mode, first_map[mode], bots=7, extra=["--quit-after=182"]),
                        out / ("%s_host.txt" % name))
            host.whole_run = True
            procs = [host]
            for i, cname in enumerate(["CliA", "CliB", "CliC"]):
                c = Proc(cname, ["--join=127.0.0.1", "--port={port}", "--bot", "--name=%s" % cname,
                                 "--net-sim=%s" % sim, "--quit-after=%d" % (176 - i)],
                         out / ("%s_%s.txt" % (name, cname)), delay=0.4 + 0.2 * i)
                c.whole_run = True
                procs.append(c)
            runs.append(Run(name, out, procs, 240, [check_summaries, check_no_rejections, check_cycles(2),
                                                    check_peers_agree, check_mode_counters]))
    return run_all(runs)


def suite_phases():
    """Host: 2-minute matches, frag limit out of reach, so the phases fall at
    known times: countdown 0.7-3.7 s, playing to ~123.7 s (final minute from
    ~63.7 s), results to ~135.7 s, vote to ~140-146 s, countdown, playing."""
    out = ROOT / "test-output/qa_phases"
    host = Proc("host", ["--host", "--bot", "--port={port}", "--discovery-port=%d" % DISCOVERY, "--bots=7",
                         "--time-limit=2", "--frag-limit=999", "--map=arena", "--quit-after=200"], out / "host.txt")
    def client(name, start, stop, label, sim=""):
        args = ["--join=127.0.0.1", "--port={port}", "--bot", "--name=%s" % name, "--quit-after=%.1f" % (stop - start)]
        if sim:
            args.append("--net-sim=%s" % sim)
        c = Proc(name, args, out / ("%s.txt" % label), delay=start)
        c.label = label
        return c
    procs = [host,
             client("Cd", 1.2, 60.0, "join_countdown_leave_playing"),
             client("Pl", 20.0, 130.0, "join_playing_leave_results"),
             client("Cd", 66.0, 139.0, "rejoin_same_name_final_minute_leave_vote", "120,20,2"),
             client("Fm", 80.0, 198.0, "join_final_minute"),
             client("Rs", 126.0, 155.0, "join_results_leave_next_countdown"),
             client("Vt", 137.0, 190.0, "join_vote"),
             client("Mc", 139.5, 192.0, "join_around_map_change_a"),
             client("Md", 141.0, 193.0, "join_around_map_change_b"),
             client("Me", 143.0, 194.0, "join_around_map_change_c")]
    def check(run):
        h = run.procs[0]
        run.notes.append("joins=%d leaves=%d" % (len(grep(h, r"^\[host\] .* joined")), len(grep(h, r"^\[net\] player .* left"))))
        for pr in run.procs[1:]:
            welcome = grep(pr, r"\[net\] welcomed as")
            if not welcome:
                if not grep(pr, r"The match is full"):
                    run.problems.append("%s: never welcomed" % pr.label)
                continue
            phase = grep(pr, r"\[loop\] id=\d+ phase ")
            run.notes.append("%s:%s" % (pr.label.split("_")[1] if "_" in pr.label else pr.label,
                                        phase[0].split(" phase ")[1].split(" ")[0] if phase else "?"))
    run = Run("phases", out, procs, 240, [check_summaries, check_no_rejections, check_cycles(1), check])
    return run_all([run], jobs=1)


def suite_full():
    out = ROOT / "test-output/qa_full"
    host = Proc("host", ["--host", "--bot", "--port={port}", "--discovery-port=%d" % DISCOVERY, "--bots=7",
                         "--map=reactor", "--frag-limit=10", "--quit-after=70"], out / "host.txt")
    host.whole_run = True
    procs = [host]
    for i in range(7):
        c = Proc("H%d" % (i + 2), ["--join=127.0.0.1", "--port={port}", "--bot", "--name=H%d" % (i + 2),
                                   "--quit-after=90"], out / ("human%d.txt" % (i + 2)), delay=1.0 + 0.4 * i)
        c.expect_summary = False  # the host quits first: they end in the menu
        procs.append(c)
    ninth = Proc("ninth", ["--join=127.0.0.1", "--port={port}", "--bot", "--name=Ninth", "--quit-after=25"],
                 out / "ninth.txt", delay=12.0)
    ninth.expect_summary = False
    procs.append(ninth)
    def check(run):
        h = run.procs[0]
        players = grep(h, r"^\[summary\].*role=host")
        m = re.search(r"players=(\d+)", players[-1]) if players else None
        run.notes.append("host_players=%s" % (m.group(1) if m else "?"))
        bots_left = grep(h, r"\(bot\) left to free a seat")
        run.notes.append("bots_replaced=%d" % len(bots_left))
        if len(bots_left) != 7:
            run.problems.append("expected 7 bots to give up their seats, saw %d" % len(bots_left))
        if not grep(run.procs[-1], r"session ended.*The match is full"):
            run.problems.append("the 9th player was not refused with 'The match is full'")
        for pr in run.procs[1:-1]:
            if not grep(pr, r"\[net\] welcomed as"):
                run.problems.append("%s was never welcomed" % pr.name)
            if not grep(pr, r"session ended.*(The host closed the match|The host left the match)"):
                run.problems.append("%s did not see the host close the match" % pr.name)
    return run_all([Run("full", out, procs, 120, [check_summaries, check_no_rejections, check])], jobs=1)


def suite_fuzz():
    out = ROOT / "test-output/qa_fuzz"
    host = Proc("host", ["--host", "--bot", "--port={port}", "--discovery-port=%d" % DISCOVERY, "--bots=6",
                         "--frag-limit=2", "--quit-after=95"], out / "host.txt")
    watcher = Proc("watcher", ["--join=127.0.0.1", "--port={port}", "--bot", "--name=Watcher", "--quit-after=90"],
                   out / "watcher.txt", delay=1.5)
    fuzz = Proc("fuzz", ["--port={port}"], out / "fuzz.txt", delay=2.5,
                cmd=[GODOT, "--headless", "--path", str(ROOT), "-s", "res://tests/net_fuzz_test.gd", "--"])
    fuzz.expect_summary = False
    def check(run):
        f = run.procs[2]
        line = grep(f, r"^\[fuzz\] id=")
        run.notes.append(line[-1][7:160] if line else "no [fuzz] line")
        if f.code != 0:
            run.problems.append("fuzz client exit code %s" % f.code)
        h = run.procs[0]
        if grep(h, r"sent undecodable data"):
            run.problems.append("a framed buffer reached the decoder (Proto.client_layout let it through)")
        m = grep(h, r"^\[summary\].*role=host")
        if m:
            run.notes.append(re.search(r"dropped=\d+", m[-1]).group(0))
    # Forged reports are rejected on purpose here: no check_no_rejections.
    return run_all([Run("fuzz", out, [host, watcher, fuzz], 150, [check_summaries, check])], jobs=1)


def suite_soak():
    out = ROOT / "test-output/qa_soak"
    secs = int(SOAK_MINUTES * 60)
    host = Proc("host", ["--host", "--bot", "--port={port}", "--discovery-port=%d" % DISCOVERY, "--bots=7",
                         "--time-limit=1", "--frag-limit=10", "--soak", "--quit-after=%d" % secs], out / "host.txt")
    def check(run):
        h = run.procs[0]
        soak = grep(h, r"^\[soak\]")
        run.notes.append("soak_lines=%d" % len(soak))
        if len(soak) < max(1, int(SOAK_MINUTES) - 1):
            run.problems.append("only %d [soak] lines" % len(soak))
        # Node count right after each rebuild, per map: must not grow. The
        # run's first line (the startup map, before the HUD, effect pools and
        # kill feed fill in) is not a rebuild and is left out.
        per_map = {}
        for i, l in enumerate(grep(h, r"^\[soak\] map ")):
            m = re.search(r"map (\w+) nodes=(\d+) objects=(\d+)", l)
            if m and i > 0:
                per_map.setdefault(m.group(1), []).append((int(m.group(2)), int(m.group(3))))
        for mapid, counts in per_map.items():
            nodes = [c[0] for c in counts]
            run.notes.append("%s:%s" % (mapid, "/".join(str(n) for n in nodes)))
            if len(nodes) > 1 and max(nodes[1:]) > nodes[0] + 40:
                run.problems.append("map %s: nodes grew %s" % (mapid, nodes))
        fps = [int(x) for l in soak for x in re.findall(r"fps=(\d+)", l)]
        if fps:
            run.notes.append("fps_min=%d" % min(fps))
        mem = [float(x) for l in soak for x in re.findall(r"mem_mb=([\d.]+)", l)]
        if len(mem) >= 4:
            run.notes.append("mem_mb=%.1f..%.1f" % (min(mem), max(mem)))
            # Warm-up (caches, each map's assets) fills the first minutes;
            # the second half of the run must stay flat.
            half = mem[len(mem) // 2]
            if mem[-1] > half + 8.0:
                run.problems.append("static memory grew from %.1f to %.1f MB in the second half" % (half, mem[-1]))
    return run_all([Run("soak", out, [host], secs + 60, [check_summaries, check_no_rejections, check_cycles(4), check])],
                   jobs=1)


def suite_cycle():
    out = ROOT / "test-output/qa_cycle"
    t = Proc("cycle", ["--port={port}", "--discovery-port=%d" % DISCOVERY, "--bots=3", "--frag-limit=1", "--cycles=5"],
             out / "cycle.txt",
             cmd=[GODOT, "--headless", "--path", str(ROOT), "-s", "res://tests/session_cycle_test.gd", "--"])
    t.expect_summary = False
    def check(run):
        line = grep(run.procs[0], r"^\[cycle\] ")
        run.notes.append(line[-1][8:200] if line else "no [cycle] line")
        if run.procs[0].code != 0:
            run.problems.append("session cycle test exit code %s" % run.procs[0].code)
    return run_all([Run("cycle", out, [t], 240, [check])], jobs=1)


def suite_export():
    out = ROOT / "test-output/qa_export"
    if not Path(APP).exists():
        print("[qa] no exported build at %s: run `$GODOT --headless --path . --export-release \"macOS\" "
              "builds/macos/Hardline.app` first" % APP)
        return ["export"]
    host = Proc("app", ["--host", "--port={port}", "--discovery-port=%d" % DISCOVERY, "--bots=3", "--frag-limit=2",
                        "--quit-after=50"], out / "app.txt", cmd=[APP, "--headless", "--"])
    def check(run):
        h = run.procs[0]
        maps = grep(h, r"^\[loop\] id=\d+ (phases|map )")
        run.notes.append(" | ".join(m[7:90] for m in maps))
        if not grep(h, r"^\[flow\] vote options: \w+"):
            run.problems.append("no vote options (maps missing from the export?)")
    return run_all([Run("export", out, [host], 90, [check_summaries, check_no_rejections, check_cycles(1), check])],
                   jobs=1)


def suite_proto():
    out = ROOT / "test-output/qa_proto"
    t = Proc("proto", [], out / "proto.txt",
             cmd=[GODOT, "--headless", "--path", str(ROOT), "-s", "res://tests/proto_test.gd"])
    t.expect_summary = False
    def check(run):
        line = grep(run.procs[0], r"^\[proto\] ")
        run.notes.append(line[-1][8:120] if line else "no [proto] line")
        if run.procs[0].code != 0:
            run.problems.append("proto test exit code %s" % run.procs[0].code)
    return run_all([Run("proto", out, [t], 60, [check])], jobs=1)


def suite_leave():
    out = ROOT / "test-output/qa_leave"
    port = PORTS[0]
    t = Proc("leave", [], out / "leave.txt",
             cmd=[GODOT, "--headless", "--path", str(ROOT), "-s", "res://tests/leave_test.gd", "--",
                  "--mode=koth", "--map=arena", "--port=%d" % port, "--discovery-port=%d" % DISCOVERY, "--bots=4"])
    t.expect_summary = False
    def check(run):
        line = grep(run.procs[0], r"^\[leave\] ")
        run.notes.append(line[-1][8:60] if line else "no [leave] line")
        if run.procs[0].code != 0:
            run.problems.append("leave test exit code %s: %s" % (run.procs[0].code, line[-1] if line else ""))
    return run_all([Run("leave", out, [t], 150, [check])], jobs=1)


def suite_overtime():
    out = ROOT / "test-output/qa_overtime"
    runs = []
    for m, map_id in [("ffa", "arena"), ("tdm", "yard"), ("gun", "reactor"), ("koth", "chasm")]:
        t = Proc(m, ["-s", "res://tests/overtime_test.gd", "--", "--mode=" + m, "--map=" + map_id, "--port={port}",
                     "--discovery-port=%d" % DISCOVERY, "--bots=3"], out / ("overtime_%s.txt" % m),
                 cmd=[GODOT, "--headless", "--path", str(ROOT)])
        t.expect_summary = False
        def check(run, m=m):
            line = grep(run.procs[0], r"^\[overtime\] ")
            run.notes.append(line[-1][11:60] if line else "no [overtime] line")
            if run.procs[0].code != 0:
                run.problems.append("overtime %s exit code %s: %s" % (m, run.procs[0].code, line[-1] if line else ""))
        runs.append(Run("overtime_" + m, out, [t], 150, [check]))
    return run_all(runs)


SUITES = {"proto": suite_proto, "leave": suite_leave, "overtime": suite_overtime, "modes": suite_modes, "net": suite_net, "phases": suite_phases, "full": suite_full,
          "fuzz": suite_fuzz, "soak": suite_soak, "cycle": suite_cycle, "export": suite_export}


def main():
    global GODOT, APP, JOBS, ONLY, SOAK_MINUTES
    names = []
    for a in sys.argv[1:]:
        if a.startswith("--godot="):
            GODOT = a.split("=", 1)[1]
        elif a.startswith("--app="):
            APP = a.split("=", 1)[1]
        elif a.startswith("--jobs="):
            JOBS = max(1, min(len(PORTS), int(a.split("=", 1)[1])))
        elif a.startswith("--only="):
            ONLY = a.split("=", 1)[1]
        elif a.startswith("--ports="):
            lo, hi = a.split("=", 1)[1].split("-")
            PORTS[:] = list(range(int(lo), int(hi) + 1))
        elif a.startswith("--soak-minutes="):
            SOAK_MINUTES = float(a.split("=", 1)[1])
        elif a in ("-h", "--help"):
            print(__doc__)
            return 0
        else:
            names.append(a)
    if not names:
        print(__doc__)
        return 2
    if names == ["all"]:
        names = ["proto", "leave", "overtime", "fuzz", "cycle", "full", "phases", "export", "modes", "net", "soak"]
    failed = []
    for n in names:
        if n not in SUITES:
            print("unknown suite %s" % n)
            return 2
        t = time.time()
        bad = SUITES[n]()
        print("[qa] suite %s: %s in %.0f s" % (n, "FAIL" if bad else "ok", time.time() - t), flush=True)
        if bad:
            failed.append(n)
    print("[qa] %s" % ("all passed" if not failed else "failed: " + ", ".join(failed)))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
