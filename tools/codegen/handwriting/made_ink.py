"""
==============================================================================
MODULE: Ink Made By The Machine
DESCRIPTION:
Writes any text with the letters of one real writer, so that the handwriting
learns words, accents, capitals and signs that no free set of ink holds.

FEATURES & RATIONALE:
1. Every letter was drawn by a hand; only their places, the accents and a few
   signs are drawn here. A joined letter stays joined to the next.
2. The texts are the words of the dictionaries the phone reads with, then letters
   by chance, so that a name no dictionary has can be read too.
3. A seed gives the same ink.
==============================================================================
"""

from __future__ import annotations

import collections
import sys
import unicodedata
from pathlib import Path

import numpy as np
from ink_frames import encode
from ink_sources import strokes_of

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))
from repo_paths import rel, repo_root

CATALOG = repo_root(Path(__file__).resolve().parent) / rel("dictionary.package", "catalog")
LISTS = {
    "french": "common/dictionaries/fr.txt",
    "english": "common/dictionaries/en.txt",
    **{
        name: f"languages/{name}/words.txt"
        for name in ("dutch", "german", "italian", "portuguese", "spanish")
    },
}
LONGEST_WORD = 14
# The letters without a part above or below: they give the line and the height of a writing.
SMALL = set("acemnorsuvwxz")
PLAIN = "abcdefghijklmnopqrstuvwxyz"
ACCENTED = "áàâäãåąčçćďéèêëęěğíìîïıłñńňóòôöõőøřšśşťúùûüůýžźżæœßđ"
FRENCH = "éèêàçùâîôûëïœ"
ELIDED = ["l", "d", "qu", "n", "s", "c", "j", "m", "L", "D", "C", "J"]
# What is also written by itself, a pause before and after.
ALONE = ".,;:!?'\"()-@%$€¡¿«»0123456789" + PLAIN + PLAIN.upper() + "éèàùç"
# How wide a space is, in heights of a small letter.
SPACE = (1.0, 4.0)
BELOW = "\u0327\u0328"
TWO = {"æ": "ae", "œ": "oe", "Æ": "AE", "Œ": "OE"}
BARRED = {"ø": "o", "Ø": "O", "ł": "l", "Ł": "L", "đ": "d", "Đ": "D"}
# A writing whose small letters are under this height, in the unit of PluColl, was measured wrong.
LEAST_HEIGHT = 20
TALLEST = 5


class Library:
    """The letters of every writer: strokes on a line at 0, small letters 1 high, and whether the next one is joined."""

    def __init__(self, words, characters, kept):
        self.letters = collections.defaultdict(lambda: collections.defaultdict(list))
        self.kept = kept
        for word in words:
            self._cursive(word)
        self._printed(characters)

    def _cursive(self, word):
        parts = [(sign, word.points[at : at + count]) for sign, at, count in word.letters]
        inked = [(sign, part, part[part[:, 2] > 0]) for sign, part in parts]
        small = [ink for sign, _, ink in inked if sign in SMALL and len(ink)]
        if len(small) < 2:
            return
        line = np.median([-ink[:, 1].min() for ink in small])
        high = line - np.median([-ink[:, 1].max() for ink in small])
        if high <= LEAST_HEIGHT:
            return
        for at, (sign, part, ink) in enumerate(inked):
            if sign == "_" or not len(ink):
                continue
            joined = at + 1 < len(parts) and part[-1, 2] > 0
            whole = part
            if at + 1 < len(parts) and parts[at + 1][0] == "_":
                whole = np.concatenate([part, parts[at + 1][1]])
            strokes = strokes_of(whole)
            if any(np.ptp(stroke[:, 1]) > TALLEST * high for stroke in strokes):
                continue
            left = ink[:, 0].min()
            placed = [(stroke - [left, line]) / high for stroke in strokes]
            self.letters["P" + word.writer][sign].append(
                (placed, bool(joined and whole[-1, 2] > 0))
            )

    def _printed(self, characters):
        by_writer = collections.defaultdict(list)
        for one in characters:
            by_writer[one.writer].append(one)
        for writer, own in by_writer.items():
            small = [one.strokes for one in own if one.sign in SMALL]
            line = np.median([max(stroke[:, 1].max() for stroke in strokes) for strokes in small])
            top = np.median([min(stroke[:, 1].min() for stroke in strokes) for strokes in small])
            for one in own:
                left = min(stroke[:, 0].min() for stroke in one.strokes)
                placed = [(stroke - [left, line]) / (line - top) for stroke in one.strokes]
                self.letters["U" + writer][one.sign].append((placed, False))

    def writers(self, measured):
        """The writers of cursive and those of printed letters, learned or only measured."""
        chosen = [
            name
            for name in self.letters
            if (name[1:] in (self.kept.writers if name[0] == "P" else self.kept.hands)) == measured
        ]
        return [[name for name in chosen if name[0] == kind] for kind in "PU"]


def points(*all_points):
    """Points as an array."""
    return np.array(all_points, float)


def curve(chance, wide, high, turns):
    """A small wave, as wide as this on each side."""
    at = np.linspace(0, 1, 9)
    return np.stack([(2 * at - 1) * wide, np.sin(at * turns * np.pi) * high], 1)


def accent(mark, chance):
    """The strokes of one accent, its middle at 0, 0."""
    wide = chance.uniform(0.18, 0.38)
    high = chance.uniform(0.15, 0.3)
    if mark in "\u0301\u0300\u030b":
        line = points((wide, -high), (0, 0), (-wide, high))
        if chance.random() < 0.4:
            line = line[::-1]
        if mark == "\u0300":
            line = line * [-1, 1]
        return [line * 0.7 - [0.2, 0], line * 0.7 + [0.2, 0]] if mark == "\u030b" else [line]
    if mark in "\u0302\u030c":
        roof = points((-wide, high), (0, -high), (wide, high))
        return [roof * [1, -1] if mark == "\u030c" else roof]
    if mark == "\u0308":
        long = chance.uniform(0, 0.12)
        return [points((side, 0), (side * 0.9, long)) for side in (-wide, wide)]
    if mark == "\u0307":
        return [points((0, 0), (0.03, 0.05))]
    if mark == "\u0303":
        return [curve(chance, wide * 1.2, -chance.uniform(0.08, 0.18), 2)]
    if mark == "\u0306":
        return [curve(chance, wide, chance.uniform(0.12, 0.25), 1)]
    if mark == "\u030a":
        around = np.linspace(0, 2 * np.pi, 9) + chance.uniform(0, 6)
        return [np.stack([np.cos(around), np.sin(around)], 1) * wide * 0.7]
    if mark == "\u0327":
        return [points((0, 0), (-0.03, 0.12), (0.12, 0.2), (0.1, 0.35), (-0.12, 0.4))]
    if mark == "\u0328":
        return [points((0.1, 0), (-0.05, 0.15), (-0.02, 0.32), (0.15, 0.33))]
    raise ValueError(f"no drawing of the accent {mark!r}")


def is_dot(stroke):
    """Whether a stroke is the dot of an i, which an accent takes the place of."""
    return np.ptp(stroke[:, 0]) < 0.5 and np.ptp(stroke[:, 1]) < 0.5 and stroke[:, 1].max() < -0.9


def undotted(strokes):
    """The letter without its dot."""
    return [stroke for stroke in strokes if not is_dot(stroke)] or strokes


def quotes(sign, chance):
    """« or », each of its two parts in one stroke."""
    wide = chance.uniform(0.25, 0.4)
    high = chance.uniform(0.3, 0.5)
    apart = chance.uniform(0.3, 0.45)
    part = points((wide, -high), (0, 0), (wide, high)) + [0, -0.5]
    if sign == "»":
        part = part * [-1, 1] + [wide, 0]
    return [part, part + [apart, 0]]


def sharp_s(chance):
    """The ß, which no writer of the two sets drew."""
    at = np.linspace(0, 1, 8)
    top = [(0.35 - 0.35 * np.cos(np.pi * v), -1.4 - 0.4 * np.sin(np.pi * v)) for v in at]
    end = [(0.3, -0.95), (0.65, -0.7), (0.7, -0.3), (0.45, 0), (0.15, -0.05)]
    return [points((0, 0.6 * chance.random()), (0, -1.4), *top, *end)]


def glyph(letters, sign, chance):
    """The strokes of a sign, whether it is joined to the next, and how many of the last are its accent; None without any."""
    if sign in letters:
        strokes, joined = letters[sign][chance.integers(len(letters[sign]))]
        return [stroke.copy() for stroke in strokes], joined, 0
    if sign in "«»":
        return quotes(sign, chance), False, 0
    if sign == "ß":
        return sharp_s(chance), False, 0
    parts = unicodedata.normalize("NFD", sign)
    if len(parts) > 1:
        return accented(letters, parts, chance)
    if sign in TWO:
        both = [glyph(letters, one, chance) for one in TWO[sign]]
        if None in both:
            return None
        (first, _, _), (second, _, _) = both
        right = max(stroke[:, 0].max() for stroke in first) * chance.uniform(0.8, 0.95)
        left = min(stroke[:, 0].min() for stroke in second)
        return first + [stroke + [right - left, 0] for stroke in second], False, 0
    if sign == "ı":
        base = glyph(letters, "i", chance)
        return base and (undotted(base[0]), base[1], 0)
    if sign not in BARRED:
        return None
    base = glyph(letters, BARRED[sign], chance)
    return base and (base[0] + [bar(sign, np.concatenate(base[0]), chance)], False, 1)


def accented(letters, parts, chance):
    """A letter with its accent, drawn after it."""
    base = glyph(letters, parts[0], chance)
    if base is None:
        return None
    strokes, joined, _ = base
    below = parts[1] in BELOW
    if parts[0] in "ij" and not below:
        strokes = undotted(strokes)
    ink = np.concatenate(strokes)
    middle = (ink[:, 0].min() + ink[:, 0].max()) / 2 + chance.uniform(-0.15, 0.15)
    high = -0.02 if below else ink[:, 1].min() - chance.uniform(0.3, 0.6)
    drawn = [stroke + [middle, high] for stroke in accent(parts[1], chance)]
    return strokes + drawn, joined and not below, len(drawn)


def bar(sign, ink, chance):
    """The bar of ø, ł or đ."""
    (left, top), (right, bottom) = ink.min(0), ink.max(0)
    x, y = (left + right) / 2, (top + bottom) / 2
    line = {
        "o": ((right + 0.1, top - 0.1), (left - 0.1, bottom + 0.1)),
        "l": ((x - 0.25, y + 0.12), (x + 0.3, y - 0.15)),
        "d": ((right - 0.35, top + 0.3), (right + 0.3, top + 0.25)),
        "D": ((left - 0.25, y), (left + 0.35, y)),
    }[BARRED[sign] if sign == "Đ" else BARRED[sign].lower()]
    return points(*line) + chance.normal(0, 0.03, (2, 2))


def write(letters, text, chance):
    """The strokes of a text by one writer, or None when a sign is missing."""
    out = []
    late = []
    right = edge = 0
    join = None
    waits = chance.random() < 0.35
    gap = chance.uniform(0.12, 0.5)
    for sign in text:
        if sign == " ":
            right += chance.uniform(*SPACE)
            join = None
            continue
        one = glyph(letters, sign, chance)
        if one is None:
            return None
        strokes, joined, marks = one
        ink = np.concatenate(strokes)[:, 0]
        left = ink.min()
        # A tail to the next letter is not the width of this one.
        width = float(np.quantile(ink, 0.9))
        if join is None:
            by = right - left + gap * chance.uniform(0.6, 1.4)
            strokes = [stroke + [by, 0] for stroke in strokes]
            body = np.concatenate(strokes)
        else:
            by = max(join[0] - strokes[0][0, 0], edge - left + chance.uniform(-0.12, 0.2))
            strokes = [stroke + [by, 0] for stroke in strokes]
            out[-1] = np.concatenate([out[-1], strokes[0]])
            body = np.concatenate(strokes)
            strokes = strokes[1:]
        if marks and waits:
            late += strokes[len(strokes) - marks :]
            strokes = strokes[: len(strokes) - marks]
        out += strokes
        right = max(right, body[:, 0].max())
        edge = by + width
        join = out[-1][-1] if joined else None
    return out + late


def bent(strokes, chance):
    """The ink turned, leaned, stretched and shaken a little."""
    angle = chance.normal(0, 0.05)
    wide = np.exp(chance.normal(0, 0.12))
    turned = np.array(
        [[np.cos(angle) * wide, -np.sin(angle)], [np.sin(angle) * wide, np.cos(angle)]]
    ) @ np.array([[1, chance.normal(0, 0.2)], [0, 1]])
    out = []
    for stroke in strokes:
        stroke = stroke @ turned.T
        shaken = chance.normal(0, 0.008, stroke.shape) * np.ptp(stroke[:, 1]).clip(0.2, 1)
        out.append(stroke + shaken)
    return out


def dictionaries():
    """The words of each language that can be written."""
    out = {}
    for name, file in LISTS.items():
        words = set()
        for line in (CATALOG / file).read_text("utf8").split("\n"):
            if line.startswith("#") or "\t" not in line:
                continue
            for part in line.split("\t")[1:]:
                words.update(part.split(" "))
        out[name] = sorted(
            word for word in words if 1 <= len(word) <= LONGEST_WORD and encode(word)
        )
    return out


def chosen_text(lists, chance):
    """A text to write: mostly a word, with the capitals and the signs around it that words have."""

    def pick(signs):
        return signs[chance.integers(len(signs))]

    def word():
        return pick(lists[pick(list(lists))])

    kind = chance.random()
    if kind < 0.05:
        return pick(ALONE)
    if kind < 0.1:
        return "".join(pick(PLAIN + FRENCH) for _ in range(chance.integers(1, 5)))
    if kind < 0.16:
        return "".join(pick(PLAIN + ACCENTED) for _ in range(chance.integers(1, 8)))
    if kind < 0.24:
        text = "".join(pick("0123456789") for _ in range(chance.integers(1, 7)))
        return (
            text[:2] + pick(",.:-% €$") + text[2:] if chance.random() < 0.4 and text[2:] else text
        )
    text = word()
    case = chance.random()
    if case < 0.25:
        text = text[0].upper() + text[1:]
    elif case < 0.33:
        text = text.upper()
    if chance.random() < 0.12:
        text += pick(".,;:!?")
    if chance.random() < 0.06:
        text = pick('("¡¿«') + text + pick(')"!?»')
    if chance.random() < 0.06:
        text = pick(ELIDED) + "'" + text
    if chance.random() < 0.05:
        text = text + "-" + word()[:6]
    if chance.random() < 0.22:
        text = text[:9] + " " + word()[:8]
    return text.strip()


def made(library, lists, chance, measured):
    """A text and its ink, by a writer who has its signs."""
    cursive, printed = library.writers(measured)
    while True:
        text = chosen_text(lists, chance)
        if encode(text) is None:
            continue
        low = all(sign in PLAIN + ACCENTED + " " for sign in text)
        group = cursive if low and chance.random() < 0.75 else printed
        strokes = write(library.letters[group[chance.integers(len(group))]], text, chance)
        if strokes:
            return text, bent(strokes, chance)
