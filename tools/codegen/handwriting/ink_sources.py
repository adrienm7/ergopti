"""
==============================================================================
MODULE: Free Ink
DESCRIPTION:
Reads the two free sets of ink the handwriting is learned from, and says which
writers and which words are never learned, but only measured.

FEATURES & RATIONALE:
1. « PluColl », L. Schomaker, https://doi.org/10.5281/zenodo.7894283, CC BY 4.0:
   210 words by 43 writers, letter by letter (its file Plucoll-hwr-lbl.tgz).
2. « UJI Pen Characters (Version 2) », F. Prat, M. Castro, D. Llorens, A. Marzal
   and J. Vilar, https://doi.org/10.24432/C5FG8S, CC BY 4.0: 97 characters, twice,
   by 60 writers.
3. Neither is kept here: their two files are the arguments, held to their SHA-256.
4. The text of a word of PluColl is that of its name: 16,869 of its lists of letters
   are broken, and then only the text is used.
==============================================================================
"""

from __future__ import annotations

import hashlib
import io
import tarfile
from pathlib import Path
from typing import NamedTuple

import numpy as np

PLUCOLL_SHA256 = "a1c84fb7ba8a87c8c775fa1283817d73760b022217406e6acd348208b855d07d"
UJI_SHA256 = "cc56f72f8477e763dd06a44746ba05a679e9232468aac93b3a7aad46a0300d61"
# Every seventh writer and every tenth word of the first set, every sixth writer of the second are only measured.
WRITERS = 7
WORDS = 10
HANDS = 6
LEAST_POINTS = 5


class Word(NamedTuple):
    """A word as it was written: its points hold x, y going up, and whether the pen touched."""

    writer: str
    text: str
    points: np.ndarray
    letters: list


class Character(NamedTuple):
    """A character alone, y going down."""

    sign: str
    writer: str
    strokes: list


def checked(file, expected):
    """The bytes of a source, once they are known to be the right ones."""
    data = Path(file).read_bytes()
    found = hashlib.sha256(data).hexdigest()
    if found != expected:
        raise ValueError(f"{file}: another file, its SHA-256 is {found}")
    return data


def words(file):
    """Every word of PluColl, in the order of their names."""
    pairs = {}
    with tarfile.open(fileobj=io.BytesIO(checked(file, PLUCOLL_SHA256))) as archive:
        for member in archive:
            name, _, kind = member.name.rpartition(".")
            if member.isfile() and kind in ("hwr", "lbl"):
                pairs.setdefault(name, {})[kind] = archive.extractfile(member).read()
    out = []
    for name in sorted(pairs):
        pair = pairs[name]
        if len(pair) < 2:
            continue
        points = np.array(
            [line.split() for line in pair["hwr"].split(b"\n") if line.strip()], np.float32
        )
        if len(points) < LEAST_POINTS:
            continue
        rows = [line.split() for line in pair["lbl"].decode("latin-1").split("\n")]
        letters = [(row[0], int(row[1]), int(row[2])) for row in rows if len(row) >= 3]
        text = name.rsplit("/", 1)[1].rsplit("-", 1)[-1]
        if "".join(letter for letter, _, _ in letters if letter != "_") != text:
            letters = []
        out.append(Word(name.split("/")[-3], text, points, letters))
    return out


def characters(file):
    """Every character of UJI."""
    lines = checked(file, UJI_SHA256).decode("utf8").split("\n")
    out = []
    for at, line in enumerate(lines):
        if not line.startswith("WORD"):
            continue
        _, sign, writer = line.split()
        count = int(lines[at + 1].split()[1])
        strokes = [
            np.array(row.split("#")[1].split(), np.float32).reshape(-1, 2)
            for row in lines[at + 2 : at + 2 + count]
        ]
        out.append(Character(sign, writer.split("-")[0], strokes))
    return out


def strokes_of(points):
    """The strokes of some points, y going down."""
    out = []
    now = []
    for x, y, touches in points:
        if touches > 0:
            now.append((x, -y))
        elif now:
            out.append(np.array(now))
            now = []
    if now:
        out.append(np.array(now))
    return out


class Kept(NamedTuple):
    """What is measured, and never learned."""

    writers: set
    texts: set
    hands: set


def kept(all_words, all_characters):
    """The writers and the words set apart, the same ones each time."""
    return Kept(
        set(sorted({word.writer for word in all_words})[::WRITERS]),
        set(sorted({word.text for word in all_words})[::WORDS]),
        set(sorted({one.writer for one in all_characters})[::HANDS]),
    )
