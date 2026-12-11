"""Collect Skywire runs from the ntfy inbox, verify them by replay, publish boards.

usage: python3 verify/collect.py <data-dir> <godot-binary>
The data dir is a checkout of the `data` branch. Writes boards/*.json,
ghosts/*.json and state.json there; the workflow commits the result.
"""
import datetime as dt
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.request

INBOX = os.environ.get("SKYWIRE_INBOX", "https://ntfy.sh/skywire-runs-cf60c6f9517c5d05")
KEEP = 50
HERE = os.path.dirname(os.path.abspath(__file__))
NAME = re.compile(r"^[A-Z0-9_-]{1,12}$")
UID = re.compile(r"^[a-z0-9]{8,32}$")
GHOST = re.compile(r"^[0-9a-z.]{1,200000}$")


def get(url, tries=4):
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "skywire-ranks"})
            with urllib.request.urlopen(req, timeout=40) as r:
                return r.read().decode("utf-8", "replace")
        except Exception as e:  # network hiccup: retry with backoff
            print("fetch failed", url, e)
            time.sleep(3 + i * 5)
    raise SystemExit("inbox unreachable")


def load(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def save(path, value):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        json.dump(value, f, separators=(",", ":"))


def valid_board(b):
    if b == "all":
        return True
    if not re.fullmatch(r"d\d{8}", b):
        return False
    try:
        day = dt.datetime.strptime(b[1:], "%Y%m%d").date()
    except ValueError:
        return False
    today = dt.datetime.now(dt.timezone.utc).date()
    return abs((today - day).days) <= 1


def main():
    data, godot = sys.argv[1], sys.argv[2]
    state = load(os.path.join(data, "state.json"), {})
    # Poll with a 15 min overlap (ntfy can index a message late) and skip ids already seen.
    now = int(time.time())
    seen = {k: v for k, v in state.get("seen", {}).items() if v > now - 13 * 3600}
    since = max(0, state.get("polled", 0) - 900) or "all"
    raw = get(f"{INBOX}/json?poll=1&since={since}")
    subs, fresh = [], 0
    for line in raw.splitlines():
        try:
            ev = json.loads(line)
        except ValueError:
            continue
        if ev.get("event") != "message":
            continue
        if ev.get("id") in seen:
            continue
        seen[ev.get("id")] = int(ev.get("time", now))
        fresh += 1
        body = ev.get("message", "")
        att = ev.get("attachment") or {}
        if att.get("url") and att.get("size", 0) < 400_000:
            try:
                body = get(att["url"], tries=2)
            except SystemExit:
                continue
        try:
            m = json.loads(body)
        except ValueError:
            continue
        if not isinstance(m, dict):
            continue
        b, u, n, g = str(m.get("b", "")), str(m.get("u", "")), str(m.get("n", "")), str(m.get("g", ""))
        if not (valid_board(b) and UID.match(u) and NAME.match(n) and GHOST.match(g)):
            continue
        if not isinstance(m.get("s"), int):
            continue
        subs.append({"b": b, "u": u, "n": n, "s": m["s"], "g": g, "k": int(m.get("k", 0) or 0) % 16})
    print(f"{fresh} new messages, {len(subs)} valid runs (since {since})")

    changed = False
    if subs:
        with tempfile.TemporaryDirectory() as tmp:
            src, dst = os.path.join(tmp, "in.json"), os.path.join(tmp, "out.json")
            save(src, [{"b": s["b"], "s": s["s"], "g": s["g"]} for s in subs])
            subprocess.run([godot, "--headless", "--path", HERE, "-s", "verify.gd", "--", src, dst],
                           check=True, timeout=500)
            results = load(dst, [])
        boards = {}
        for s, res in zip(subs, results):
            if not res.get("ok") or res.get("score", 0) <= 0:
                print("rejected", s["b"], s["n"], res.get("why", "no score"))
                continue
            rows = boards.setdefault(s["b"], load(os.path.join(data, "boards", s["b"] + ".json"), {}).get("rows", []))
            mine = next((r for r in rows if r["id"] == s["u"]), None)
            if mine and mine["score"] >= res["score"]:
                mine["name"] = s["n"]
                continue
            if mine:
                rows.remove(mine)
            gid = f"{s['b']}_{s['u']}"
            rows.append({"id": s["u"], "name": s["n"], "score": res["score"], "meters": res["meters"],
                         "seed": s["s"], "skin": s["k"], "ghost": gid})
            save(os.path.join(data, "ghosts", gid + ".json"),
                 {"seed": s["s"], "score": res["score"], "meters": res["meters"], "name": s["n"], "data": s["g"]})
            print("verified", s["b"], s["n"], res["score"])
        for b, rows in boards.items():
            rows.sort(key=lambda r: -r["score"])
            for gone in rows[KEEP:]:
                try:
                    os.remove(os.path.join(data, "ghosts", gone["ghost"] + ".json"))
                except OSError:
                    pass
            save(os.path.join(data, "boards", b + ".json"),
                 {"updated": int(time.time()), "rows": rows[:KEEP]})
            changed = True
    if fresh or changed:
        save(os.path.join(data, "state.json"), {"polled": now, "seen": seen})


if __name__ == "__main__":
    main()
