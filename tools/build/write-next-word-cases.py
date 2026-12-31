#!/usr/bin/env python3
"""
==============================================================================
MODULE: Next Word Reader Cases Writer
DESCRIPTION:
Writes the cases every reader of a next-word model replays
(next_word_vectors.json of the dictionary's shared tests): a small model
written by train-next-word.py's own writer, the order of the words it gives
after a few sentences, and the models it must refuse, each with its line.

FEATURES & RATIONALE:
1. What a reader must answer is computed by torch's own recurrent layer, in
   double precision, from the 8-bit weights of the file: a reader that steps
   or mixes otherwise gives another order, or other shares.
2. The model is small (a few hundred weights) and written in the cases as
   hexadecimal: the cases stay one text file that every port reads.
3. The same command gives the same file: a fixed seed, and the cases keep only
   the orders whose neighbors differ by more than a reader's rounding.

USAGE:
    python3 write-next-word-cases.py
Needs torch 2.16 for the CPU, as train-next-word.py beside it, and the
repository's Node tools, which format the file.
==============================================================================
"""

from __future__ import annotations

import hashlib
import importlib.util
import json
import struct
import subprocess
import sys
from pathlib import Path

import torch

TOOL = Path(__file__).resolve().with_name("train-next-word.py")
SPEC = importlib.util.spec_from_file_location("train_next_word", TOOL)
TRAINER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(TRAINER)

TARGET = TRAINER.repo_root(Path(__file__).resolve().parent) / TRAINER.rel(
    "dictionary.package", "tests", "common", "unit", "next_word_vectors.json"
)
SEED = 7
EMBEDDING = 6
HIDDEN = 8
# The weights drawn by torch are small: scaled, the words differ enough for an order that rounding never changes.
SPREAD = 3.0
# Two neighbors of an order differ by more than this, else the case is not kept.
APART = 1e-6
WORDS = [
    "le",
    "la",
    "chat",
    "chienne",
    "mange",
    "dort",
    "et",
    "une",
    "souris",
    "pomme",
    "rouge",
    "noire",
]
# Shares of the counts, as an engine would give them; one word no list has, one that only counts may offer.
SENTENCES = [
    ("the start of a sentence", ["^"], ["le", "la", "une", "chat", "et"]),
    ("after one word", ["^", "le"], ["chat", "chienne", "rouge", "mange", "pomme"]),
    ("after two words", ["^", "le", "chat"], ["mange", "dort", "et", "noire", "la"]),
    ("after a cut", ["#", "une"], ["souris", "pomme", "chienne", "rouge"]),
    ("a word of no list in the sentence", ["^", "la", "zèbre"], ["mange", "dort", "et", "rouge"]),
    (
        "a candidate the model does not number keeps the share of the counts",
        ["^", "une"],
        ["pomme", "souris", "ergopti", "chienne"],
    ),
]
COUNTS = [0.4, 0.25, 0.15, 0.12, 0.08]
# Where the header holds the format: after the magic, the digest and three numbers.
VERSION_AT = len(TRAINER.MAGIC) + 32 + 4 * 3
# A model the reader must refuse: what is done to the bytes of the model, or the words it is read for, and the line.
REFUSED = [
    ("not a model", {"write": [0, "454e5730"]}, "not a next-word model"),
    (
        "a model of format 1",
        {"write": [VERSION_AT, "01000000"]},
        "a next-word model of format 1, this version reads format 3",
    ),
    (
        "a model of format 2",
        {"write": [VERSION_AT, "02000000"]},
        "a next-word model of format 2, this version reads format 3",
    ),
    ("cut short", {"keep": -1}, "a next-word model cut short or of other sizes"),
    ("too long", {"append": "00"}, "a next-word model cut short or of other sizes"),
    (
        "a list of one word fewer",
        {"words": WORDS[:-1]},
        "a next-word model cut short or of other sizes",
    ),
    (
        "a list of other words",
        {"words": WORDS[:-1] + ["noir"]},
        "a next-word model of other words than this language's",
    ),
    (
        "the same words in another order",
        {"words": [WORDS[1], WORDS[0]] + WORDS[2:]},
        "a next-word model of other words than this language's",
    ),
    ("a weight that is no number", {"write": [-4, "ffffff7f"]}, "a damaged next-word model"),
]


def drawn():
    """A small model of the words, drawn by chance with the seed."""
    torch.manual_seed(SEED)
    model = TRAINER.Model(len(TRAINER.MARKS) + len(WORDS), EMBEDDING, HIDDEN)
    with torch.no_grad():
        for weight in model.parameters():
            weight.copy_(torch.randn_like(weight) * SPREAD / weight.size(-1) ** 0.5)
    return model


def read_back(data, size):
    """The model as its 8-bit weights say, in double precision."""
    at = len(TRAINER.MAGIC) + 32 + 4 * 5

    def floats(n):
        nonlocal at
        values = struct.unpack_from(f"<{n}f", data, at)
        at += 4 * n
        return torch.tensor(values, dtype=torch.float64)

    def matrix(rows, cols):
        nonlocal at
        scales = floats(rows)
        values = torch.tensor(
            list(struct.unpack_from(f"<{rows * cols}b", data, at)), dtype=torch.float64
        )
        at += rows * cols
        return values.reshape(rows, cols) * scales[:, None]

    model = TRAINER.Model(size, EMBEDDING, HIDDEN).double()
    rnn = model.rnn
    with torch.no_grad():
        for weight, shape in (
            (model.embed.weight, (size, EMBEDDING)),
            (rnn.weight_ih_l0, (3 * HIDDEN, EMBEDDING)),
            (rnn.weight_hh_l0, (3 * HIDDEN, HIDDEN)),
            (model.project.weight, (EMBEDDING, HIDDEN)),
        ):
            weight.copy_(matrix(*shape))
        for bias in (rnn.bias_ih_l0, rnn.bias_hh_l0, model.project.bias, model.bias):
            bias.copy_(floats(bias.numel()))
    assert at == len(data), "the model read back to its end"
    return model


def weighed(model, places, tokens, candidates):
    """The candidates the likeliest first, as a reader must give them, with their shares."""
    ids = torch.tensor([[places.get(token, 0) for token in tokens]])
    with torch.no_grad():
        logits = model(ids)[0][0, -1]
    counts = {word: share for word, share in zip(candidates, COUNTS)}
    total = sum(counts.values())
    known = [word for word in candidates if word in places]
    known_share = sum(counts[word] for word in known) / total
    said = torch.softmax(torch.stack([logits[places[word]] for word in known]), 0) * known_share
    mixed = {word: counts[word] / total for word in candidates}
    for word, share in zip(known, said.tolist()):
        mixed[word] = TRAINER.MIXED * share + (1 - TRAINER.MIXED) * mixed[word]
    order = sorted(candidates, key=lambda word: -mixed[word])
    shares = [mixed[word] for word in order]
    assert all(a - b > APART for a, b in zip(shares, shares[1:])), f"{tokens}: two words too close"
    return [[word, round(mixed[word], 12)] for word in order]


def main():
    model = drawn()
    words = TRAINER.MARKS + WORDS
    data = TRAINER.written(model, TRAINER.words_digest(words).digest(), TRAINER.words_hash(words))
    places = {word: i for i, word in enumerate(words)}
    back = read_back(data, len(words))
    cases = {
        "description": (
            f"GENERATED by {Path(__file__).name}: what a reader of a next-word model answers "
            "(next-word-model.md of the dictionary's docs), replayed by the shared Lua of the computers and by each "
            "port. model is a next_word.bin in hexadecimal, for words; mixed is the model's share. weighed: after "
            "tokens (« ^ » the start of a sentence, « # » a cut), the candidates with the shares of the counts, then "
            "the order expected with each share (within 1e-9). Without a model, the order of the counts. refused: a "
            "change to the bytes (write at an offset, from the end when below 0; keep all but the last bytes; "
            "append) or other words to read it for, and the line of the refusal. Do not edit: run the script."
        ),
        "format": "next-word-vectors",
        "version": 1,
        "mixed": TRAINER.MIXED,
        "words": WORDS,
        "model": data.hex(),
        "sha256": hashlib.sha256(data).hexdigest(),
        "weighed": [
            {
                "name": name,
                "tokens": tokens,
                "candidates": [[word, share] for word, share in zip(candidates, COUNTS)],
                "expected": weighed(back, places, tokens, candidates),
            }
            for name, tokens, candidates in SENTENCES
        ],
        "refused": [
            {"name": name, "change": change, "line": line} for name, change, line in REFUSED
        ],
    }
    text = json.dumps(cases, indent="\t", ensure_ascii=False) + "\n"
    # Written as the repository's formatter writes JSON, so that the check of the formatting finds nothing to change.
    formatted = subprocess.run(
        ["npx", "prettier", "--stdin-filepath", str(TARGET)],
        input=text,
        text=True,
        capture_output=True,
        check=True,
        cwd=TARGET.parent,
    )
    TARGET.write_text(formatted.stdout, "utf8")
    print(
        f"{TARGET.name}: {len(cases['weighed'])} weighed, {len(cases['refused'])} refused, {len(data)} bytes of model"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
