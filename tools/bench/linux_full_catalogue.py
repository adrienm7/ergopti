# tools/bench/linux_full_catalogue.py
"""The Linux session bench's phase with every shipped trigger enabled.

The other phases type against five pinned triggers, so on 2026-12-22 they saw
neither of the two stalls every user with the shipped catalogue had: a round
trip to the accessibility worker on each character, and a child process on each
preview drawn. This phase enables every category, types at a person's uneven
pace, overlaps two keys as fast typists do, then leaves the machine alone.

A module, not a script: linux-session-bench.py, beside it, runs it.
"""

import os
import random
import subprocess
import time

import container_session as cs

KEY_SPACE = 57
CODES = dict(
    zip(
        "abcdefghijklmnopqrstuvwxyz ",
        (30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38, 50, 49, 24, 25, 16, 19, 31, 20, 22, 47)
        + (17, 45, 21, 44, KEY_SPACE),
    )
)
# Prefixes of many shipped triggers, so previews are offered while it is typed,
# and no trigger itself: an expansion waits for the application, and pastes a
# character the layout lacks, which says nothing of a plain key. « the » left
# this text on 2026-12-22, when the French accent rules made it « thé ».
TEXT = "this quick brown fox jumps over that lazy dog "
# Seconds between two key frames of one person's typing; seeded, so two trees
# are compared on the same rhythm.
PACE = (0.03, 0.12)
SEED = 7
# How soon a fast typist's second key follows the first, still held.
ROLLOVER = 0.003
# Longer than [adapters] idle_quiet_after_ms, after which the loop sleeps.
QUIET_SECONDS = 7

# A trigger of the shipped catalogue that fires on its own last letter.
TRIGGER = "tldr"
# A shipped word trigger whose text no US key types, so it is pasted, and the
# key a fast typist presses next.
PASTED_TRIGGER, PASTED_WORD, NEXT_KEY = "the", "thé", "k"

ENABLE_ALL = """
require("core.lifecycle.engine.compat.utf8").install()
local catalogue = require("hotstrings.engine.catalogue.config")
catalogue.init(require("hotstrings.engine.engine").new(), nil)
catalogue.load_all(nil, true)
local changed, reason = catalogue.enable_all()
assert(changed and changed ~= 0, reason)
"""


def enable_every_category(session):
    """Writes the choice as the menu's « enable every category » does."""
    subprocess.run(["luajit", "-e", ENABLE_ALL], cwd=cs.DRIVER, env=session.env, check=True)


def _type(session, bench, count):
    """Press and release latencies in milliseconds at a person's pace."""
    pace, presses, releases = random.Random(SEED), [], []
    for index in range(count):
        code = CODES[TEXT[index % len(TEXT)]]
        for value, latencies in ((1, presses), (0, releases)):
            cursor = session.cursor()
            written = session.press_at(code, value)
            arrived = bench.wait_row(session, cursor, "K %d %d" % (code, value))
            if arrived is not None:
                latencies.append((arrived - written) * 1000)
            time.sleep(pace.uniform(*PACE) / 2)
    return presses, releases


def _roll(session, bench, count):
    """Latency of a key pressed while the one before it is being handled."""
    latencies = []
    for index in range(count):
        first, second = (CODES[TEXT[(2 * index + offset) % len(TEXT)]] for offset in (0, 1))
        if first == second:
            continue
        cursor = session.cursor()
        session.press_at(first, 1)
        time.sleep(ROLLOVER)
        written = session.press_at(second, 1)
        arrived = bench.wait_row(session, cursor, "K %d 1" % second)
        if arrived is not None:
            latencies.append((arrived - written) * 1000)
        time.sleep(PACE[0])
        session.press_at(first, 0)
        session.press_at(second, 0)
        time.sleep(PACE[1] / 2)
    return latencies


def _expand(session, bench, count):
    """A shipped trigger's last key to the first and to the last character sent.

    The two waits for the application (the field is confirmed before the erase
    and again before the text) are most of it.
    """
    first, last = [], []
    for _ in range(count):
        session.tap(bench.KEYBOARD, KEY_SPACE, hold=0.02, gap=0.12)
        for letter in TRIGGER[:-1]:
            session.tap(bench.KEYBOARD, CODES[letter], hold=0.02, gap=0.1)
        cursor = session.cursor()
        written = session.press_at(CODES[TRIGGER[-1]], 1)
        time.sleep(0.02)
        session.press_at(CODES[TRIGGER[-1]], 0)
        bench.wait_quiet(session, cursor, quiet=0.2)
        rows = session.rows_after(cursor)
        erased = [index for index, (_, row) in enumerate(rows) if row == "K 14 0"]
        if erased and erased[-1] + 1 < len(rows):
            first.append((rows[erased[-1] + 1][0] - written) * 1000)
            last.append((rows[-1][0] - written) * 1000)
    return first, last


def _paste(session, bench, count):
    """A shipped word whose accent the US layout lacks: the space that ends it to
    the paste chord, and how long a key pressed meanwhile waits for the text.

    The field tells whether each key still landed after its pasted word.
    """
    pasted, held = [], []
    for _ in range(count):
        session.tap(bench.KEYBOARD, KEY_SPACE, hold=0.02, gap=0.12)
        for letter in PASTED_TRIGGER:
            session.tap(bench.KEYBOARD, CODES[letter], hold=0.02, gap=0.1)
        cursor = session.cursor()
        written = session.press_at(KEY_SPACE, 1)
        time.sleep(ROLLOVER)
        pressed = session.press_at(CODES[NEXT_KEY], 1)
        time.sleep(0.02)
        session.press_at(KEY_SPACE, 0)
        session.press_at(CODES[NEXT_KEY], 0)
        bench.wait_quiet(session, cursor, quiet=0.3)
        rows = {row: at for at, row in reversed(session.rows_after(cursor))}
        if "K %d 1" % CODES["v"] in rows and "K %d 1" % CODES[NEXT_KEY] in rows:
            pasted.append((rows["K %d 1" % CODES["v"]] - written) * 1000)
            held.append((rows["K %d 1" % CODES[NEXT_KEY]] - pressed) * 1000)
    text, _ = session.editor_state()
    return {
        "word_end_to_paste_ms": bench.summarize(pasted),
        "next_key_held_ms": bench.summarize(held),
        "words_in_order": (text or "").count("%s %s" % (PASTED_WORD, NEXT_KEY)),
        "words_typed": count,
    }


def _usage(pid):
    """(CPU seconds, voluntary context switches) of the daemon so far."""
    with open("/proc/%d/stat" % pid) as handle:
        fields = handle.read().rsplit(")", 1)[1].split()
    with open("/proc/%d/status" % pid) as handle:
        switches = next(line for line in handle if line.startswith("voluntary_ctxt_switches"))
    ticks = int(fields[11]) + int(fields[12])
    return ticks / os.sysconf("SC_CLK_TCK"), int(switches.split()[1])


def _idle(session, seconds):
    """What an untouched daemon costs once it has gone quiet."""
    time.sleep(QUIET_SECONDS)
    cpu, wakes = _usage(session.daemon.pid)
    time.sleep(seconds)
    later_cpu, later_wakes = _usage(session.daemon.pid)
    return {
        "wakes_per_s": round((later_wakes - wakes) / seconds, 1),
        "cpu_percent": round((later_cpu - cpu) / seconds * 100, 2),
    }


def _boot(session, bench):
    """A daemon with every trigger on, past its first focus answer."""
    ready = bench.start_daemon(session, every_trigger=True)
    time.sleep(1.0)
    session.tap(bench.KEYBOARD, KEY_SPACE)
    time.sleep(1.0)
    return ready


def run(session, bench, keys):
    """Runs the phase and returns its section of the report.

    The pasted expansions come last, on a daemon of their own: each waits for
    the application, and the first one's spans judge the cost of plain keys.

    `bench` is the session bench module: its daemon, row and summary helpers.
    """
    enable_every_category(session)
    session.daemon_flags = []
    ready = _boot(session, bench)
    presses, releases = _type(session, bench, keys)
    triggers = max(10, keys // 10)
    first, last = _expand(session, bench, triggers)
    report = {
        "spawn_to_ready_ms": round(ready, 1),
        "press_to_output_ms": bench.summarize(presses),
        "release_to_output_ms": bench.summarize(releases),
        "rollover_to_output_ms": bench.summarize(_roll(session, bench, keys // 2)),
        "trigger_to_first_character_ms": bench.summarize(first),
        "trigger_to_last_character_ms": bench.summarize(last),
        "idle": _idle(session, 8),
    }
    bench.stop_daemon(session)
    spans = report["daemon_spans"] = bench.daemon_spans(session.log_text())
    # What the prose itself expanded: none, or the character callback is judged
    # on a transaction with the application instead of on plain keys.
    report["prose_expansions"] = spans.get("hotstring.expand", {}).get("n", 0) - triggers
    _boot(session, bench)
    report["pasted_expansion"] = _paste(session, bench, triggers)
    bench.stop_daemon(session)
    return report
