"""
==============================================================================
MODULE: Frames Of The Ink
DESCRIPTION:
Turns strokes into what the network of the handwriting reads: one row of numbers
for each quarter of a small letter the pen went. Frames.java and Frames.swift of
the handwriting package do the same from the same figures.json, and the shared
cases hold the three to the same answers.

FEATURES & RATIONALE:
1. The size of the writing is measured from the ink itself, so that nobody has to
   write between lines.
2. Each row says how the pen moved, and what the ink around it looks like: a dot
   or an accent drawn later is seen where it stands.
3. The accents are signs of their own, after their letter: é is learned from every
   e and every accent.
==============================================================================
"""

from __future__ import annotations

import json
import sys
import unicodedata
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from repo_paths import rel, repo_root

CATALOG = repo_root(Path(__file__).resolve().parent) / rel(
    "handwriting.package", "catalog", "common"
)
FIGURES = json.loads((CATALOG / "figures.json").read_text(encoding="utf-8"))
FRAMES = FIGURES["frames"]

# The distance between two rows, and the cells around the pen, in heights of a small letter.
STEP = FRAMES["step"]
COLUMNS = FRAMES["columns"]
ROWS = FRAMES["rows"]
WIDE = FRAMES["cellWide"]
HIGH = FRAMES["cellHigh"]
MOVES = FRAMES["moves"]
INPUTS = MOVES + COLUMNS * ROWS
# How much of a small letter the ink spreads around its middle, and the least share of its longest stroke.
SPREAD = FRAMES["spread"]
LONGEST = FRAMES["longest"]
FAR = FRAMES["far"]
FULL = FRAMES["full"]
# Acute, grave, circumflex, dots, tilde, cedilla, ring, caron, double acute, ogonek, dot, breve.
MARKS = "\u0301\u0300\u0302\u0308\u0303\u0327\u030a\u030c\u030b\u0328\u0307\u0306"
SIGNS = (
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
    ".,;:!?'\"()-@%$€<>¡¿«»ßæøœłđıÆØŒŁĐ " + MARKS
)
# 0 is « no sign here ».
NUMBERS = {sign: number + 1 for number, sign in enumerate(SIGNS)}
OUTPUTS = len(SIGNS) + 1


def encode(text):
    """The numbers of the signs of a text, or None when one is not learned."""
    signs = [NUMBERS.get(sign) for sign in unicodedata.normalize("NFD", text)]
    return None if None in signs else signs


def needed(signs):
    """How many rows these signs take at least: two alike are parted by one."""
    return len(signs) + sum(a == b for a, b in zip(signs, signs[1:]))


def lengths(stroke):
    """How far the pen went between each point and the next."""
    return np.hypot(*np.diff(stroke, axis=0).T)


def resampled(stroke, step):
    """The stroke with a point at each step along it."""
    if len(stroke) < 2:
        return stroke[:1]
    along = np.concatenate([[0], np.cumsum(lengths(stroke))])
    count = int(along[-1] / step)
    if count < 1:
        return stroke[[0, -1]] if along[-1] > step * 0.3 else stroke[:1]
    at = np.arange(count + 1) * step
    if along[-1] - at[-1] > step * 0.5:
        at = np.append(at, along[-1])
    return np.stack([np.interp(at, along, stroke[:, axis]) for axis in (0, 1)], 1)


def measured(strokes, least):
    """The height of a small letter, and the middle of the ink."""
    drawn = [stroke for stroke in strokes if len(stroke) > 1]
    weights = np.concatenate([lengths(stroke) for stroke in drawn]) if drawn else np.zeros(1)
    if weights.sum() <= 0:
        return least, float(np.mean([stroke[0, 1] for stroke in strokes]))
    heights = np.concatenate([(stroke[1:, 1] + stroke[:-1, 1]) / 2 for stroke in drawn])
    middle = (heights * weights).sum() / weights.sum()
    spread = np.sqrt((weights * (heights - middle) ** 2).sum() / weights.sum())
    longest = max(np.hypot(*np.ptp(stroke, axis=0)) for stroke in drawn)
    return max(float(spread) / SPREAD, LONGEST * longest, least), float(middle)


def frames(strokes, least=1e-3):
    """
    The rows of some strokes, y going down as on a screen.

    Columns 0 and 1: the last step; 2: the height; 3 and 4: the jump to the next
    stroke; 5 and 6: the start and the end of a stroke; 7: whether the pen is up;
    then the ink in each cell around.
    """
    unit, middle = measured(strokes, least)
    moves = []
    places = []
    last = None
    for stroke in strokes:
        points = resampled(stroke, STEP * unit)
        if last is not None:
            jump = np.zeros((1, MOVES), np.float32)
            jump[0, 3:5] = np.clip((points[0] - last) / unit / FAR, -1, 1)
            jump[0, 7] = 1
            moves.append(jump)
            places.append(((points[0] + last) / 2)[None])
        rows = np.zeros((len(points), MOVES), np.float32)
        rows[1:, :2] = np.diff(points, axis=0) / (STEP * unit)
        rows[:, 2] = np.clip((points[:, 1] - middle) / unit / 2, -2, 2)
        rows[0, 5] = 1
        rows[-1, 6] = 1
        moves.append(rows)
        places.append(points)
        last = points[-1]
    moves = np.concatenate(moves)
    places = np.concatenate(places)
    ink = places[moves[:, 7] == 0]
    across = np.floor((ink[None, :, 0] - places[:, None, 0]) / (WIDE * unit) + COLUMNS / 2)
    down = np.floor((ink[None, :, 1] - places[:, None, 1]) / (HIGH * unit) + ROWS / 2)
    inside = (across >= 0) & (across < COLUMNS) & (down >= 0) & (down < ROWS)
    row = np.broadcast_to(np.arange(len(places))[:, None], inside.shape)
    cells = ((row * ROWS + down) * COLUMNS + across)[inside].astype(int)
    seen = np.bincount(cells, minlength=len(places) * COLUMNS * ROWS).reshape(len(places), -1)
    return np.concatenate([moves, np.minimum(seen / FULL, 1)], 1).astype(np.float32)
