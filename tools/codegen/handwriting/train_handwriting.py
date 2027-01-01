#!/usr/bin/env python3
"""
==============================================================================
MODULE: Training Of The Handwriting
DESCRIPTION:
Learns the network that reads the writing area of the phones, and writes it as
model.bin of the handwriting package, with its figures in model.json.

FEATURES & RATIONALE:
1. It learns only from the two free sets of ink_sources.py and from what
   made_ink.py writes with their letters: no model of anyone else, no ink of a
   user.
2. The writers and the words of ink_sources.kept are measured, never learned.
3. Convolutions alone: each row of the ink is read with those around it, with no
   state to carry, so that Java and Swift read a word in a few milliseconds.
4. The same command gives the same file on the same machine: a fixed seed, a
   fixed number of steps and threads.
5. The weights are kept in 8 bits, each output with its scale; what normalizes
   them is folded into them.

USAGE:
    python3 train_handwriting.py <Plucoll-hwr-lbl.tgz> <ujipenchars2.txt> [--steps N] [--made N]
                                 [--ink <file to write what is measured to>]
Needs torch 2.16 for the CPU, pinned in train_handwriting.requirements.txt beside it.
==============================================================================
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import multiprocessing
import random
import struct
import time
from pathlib import Path

import ink_sources
import made_ink
import numpy as np
import torch
from ink_frames import CATALOG, FIGURES, INPUTS, OUTPUTS, SIGNS, encode, frames, needed
from torch import nn

# « EHW1 », read as a number: changes with the layout of the file.
FORMAT = FIGURES["net"]["format"]
WIDTH = 96
FIRST = FIGURES["net"]["near"]
NEAR = FIGURES["net"]["wide"]
# How far apart the rows each block reads are: together they see about eight letters.
SPREADS = [1, 1, 2, 4, 1, 2, 4, 8]
STEPS = 30_000
MADE = 240_000
BATCH = 48
THREADS = 4
SEED = 1
RATE = 4e-3
WARMING = 300
DROPPED = 0.15
# The share of the inputs of a word left out, so that it is not read from one of them alone.
BLIND = 0.03
# The share of the batches made by the machine.
SHARE = 0.45
# Each real word is learned this many times, each time bent otherwise.
BENT = 2
# A small letter is about a third of the height of a word.
WORD_HIGH = 3
MOST_ROWS = 330
PART = 500
MEASURED = 4
EVERY = 2000


class Block(nn.Module):
    """Reads the rows around each one, then mixes what they say."""

    def __init__(self, spread):
        super().__init__()
        around = NEAR // 2 * spread
        self.near = nn.Conv1d(
            WIDTH, WIDTH, NEAR, padding=around, dilation=spread, groups=WIDTH, bias=False
        )
        self.norm = nn.BatchNorm1d(WIDTH)
        self.wider = nn.Conv1d(WIDTH, 2 * WIDTH, 1)
        self.back = nn.Conv1d(2 * WIDTH, WIDTH, 1)

    def forward(self, rows):
        return rows + self.back(torch.relu(self.wider(self.norm(self.near(rows)))))


class Net(nn.Module):
    """From the rows of the ink to how likely each sign is at each of them."""

    def __init__(self):
        super().__init__()
        self.first = nn.Conv1d(INPUTS, WIDTH, FIRST, padding=FIRST // 2)
        self.blocks = nn.ModuleList(Block(spread) for spread in SPREADS)
        self.norm = nn.BatchNorm1d(WIDTH)
        self.last = nn.Conv1d(WIDTH, OUTPUTS, 1)

    def forward(self, rows, mask):
        rows = torch.relu(self.first(rows)) * mask
        for block in self.blocks:
            rows = block(rows) * mask
        rows = nn.functional.dropout(self.norm(rows), DROPPED, self.training)
        return self.last(rows)


# What the processes that make the ink share: read once, before they part.
SHARED = {}


def made_part(task):
    """Some made texts: their rows and their signs."""
    seed, count, measured = task
    chance = np.random.default_rng(seed)
    out = []
    while len(out) < count:
        text, strokes = made_ink.made(SHARED["library"], SHARED["lists"], chance, measured)
        add(out, text, strokes)
    return out


def real_part(task):
    """Some real words: their rows and their signs."""
    seed, words, times = task
    chance = np.random.default_rng(seed)
    out = []
    for word in words:
        strokes = scaled(word)
        for _ in range(times):
            if strokes:
                add(out, word.text, made_ink.bent(strokes, chance) if times > 1 else strokes)
    return out


def scaled(word):
    """The strokes of a real word, small letters about 1 high."""
    strokes = ink_sources.strokes_of(word.points)
    if not strokes:
        return strokes
    high = np.ptp(np.concatenate(strokes)[:, 1])
    return [stroke / high * WORD_HIGH for stroke in strokes] if high > 0 else []


def add(out, text, strokes):
    """Keeps a text when its rows are enough to say it, and not too many to learn at once."""
    rows = frames(strokes)
    signs = encode(text)
    if needed(signs) < len(rows) <= MOST_ROWS:
        out.append((rows.astype(np.float16), signs))


def together(parts):
    """The results of the processes, in the order they were asked."""
    return [one for part in parts for one in part]


def padded(batch):
    """The rows of several words side by side, and which of them exist."""
    longest = max(len(rows) for rows, _ in batch)
    out = np.zeros((len(batch), INPUTS, longest), np.float32)
    mask = np.zeros((len(batch), 1, longest), np.float32)
    for at, (rows, _) in enumerate(batch):
        out[at, :, : len(rows)] = rows.T
        mask[at, 0, : len(rows)] = 1
    return torch.from_numpy(out), torch.from_numpy(mask)


def distance(a, b):
    """How many signs to change, add or remove from one to the other."""
    row = list(range(len(b) + 1))
    for i, left in enumerate(a, 1):
        corner, row[0] = row[0], i
        for j, right in enumerate(b, 1):
            corner, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, corner + (left != right))
    return row[-1]


def figures(net, sets):
    """The percent of signs and of whole words read right, without any dictionary."""
    net.eval()
    out = {}
    with torch.no_grad():
        for name, words in sets.items():
            wrong = signs = right = 0
            for at in range(0, len(words), 64):
                batch = words[at : at + 64]
                best = net(*padded(batch)).argmax(1).numpy()
                for row, (rows, truth) in zip(best, batch):
                    row = row[: len(rows)]
                    read = [int(s) for i, s in enumerate(row) if s and (i == 0 or row[i - 1] != s)]
                    wrong += distance(read, truth)
                    signs += len(truth)
                    right += read == truth
            out[name] = dict(
                letters=round(100 * (1 - wrong / signs), 1),
                words=round(100 * right / len(words), 1),
            )
    net.train()
    return out


def batches(made, real):
    """Words of about the same length together, the two kinds mixed."""
    while True:
        pools = []
        for words in (made, real):
            order = sorted(range(len(words)), key=lambda i: len(words[i][0]) + random.random() * 25)
            pool = [order[at : at + BATCH] for at in range(0, len(order), BATCH)]
            random.shuffle(pool)
            pools.append(pool)
        while all(pools):
            kind = random.random() < SHARE
            words, pool = (made, pools[0]) if kind else (real, pools[1])
            yield [words[i] for i in pool.pop()]


def train(net, made, real, sets, steps):
    """The steps of the training; the pace falls along half a cosine."""
    weights = [p for p in net.parameters() if p.ndim > 1]
    others = [p for p in net.parameters() if p.ndim < 2]
    groups = [dict(params=weights, weight_decay=0.02), dict(params=others, weight_decay=0)]
    optimizer = torch.optim.AdamW(groups, lr=RATE)
    start = time.time()
    for step, batch in enumerate(batches(made, real)):
        if step == steps:
            return
        pace = min(1, (step + 1) / WARMING) * (
            0.01 + 0.99 * (1 + math.cos(math.pi * step / steps)) / 2
        )
        for group in optimizer.param_groups:
            group["lr"] = RATE * pace
        rows, mask = padded(batch)
        rows = rows * (torch.rand(len(batch), INPUTS, 1) > BLIND)
        told = net(rows, mask).permute(2, 0, 1).log_softmax(2)
        loss = nn.functional.ctc_loss(
            told,
            torch.tensor([sign for _, signs in batch for sign in signs]),
            torch.tensor([len(rows) for rows, _ in batch]),
            torch.tensor([len(signs) for _, signs in batch]),
            zero_infinity=True,
        )
        optimizer.zero_grad()
        loss.backward()
        nn.utils.clip_grad_norm_(net.parameters(), 1)
        optimizer.step()
        if step % EVERY == EVERY - 1:
            print(f"step {step + 1}: loss {loss.item():.3f}, {time.time() - start:.0f} s", end=" ")
            print(figures(net, sets), flush=True)


def layer(weights, bias):
    """One layer in 8 bits: a scale for each output, where it starts, then its weights, input after input."""
    scales = np.maximum(np.abs(weights).max(1), 1e-9) / 127
    small = np.clip(np.round(weights / scales[:, None]), -127, 127).astype(np.int8)
    return scales.astype("<f4").tobytes() + bias.astype("<f4").tobytes() + small.T.tobytes()


def packed(net):
    """The bytes the two phones read."""
    values = {name: value.double().numpy() for name, value in net.state_dict().items()}

    def folded(name):
        """What normalizes a layer, as a factor and a start."""
        factor = values[name + ".weight"] / np.sqrt(values[name + ".running_var"] + 1e-5)
        return factor, values[name + ".bias"] - values[name + ".running_mean"] * factor

    signs = SIGNS.encode("utf8")
    out = struct.pack("<4i", FORMAT, INPUTS, WIDTH, len(SPREADS))
    out += struct.pack(f"<{len(SPREADS)}i", *SPREADS) + struct.pack("<i", len(signs)) + signs
    first = values["first.weight"].transpose(0, 2, 1).reshape(WIDTH, -1)
    out += layer(first, values["first.bias"])
    for at in range(len(SPREADS)):
        block = f"blocks.{at}."
        factor, start = folded(block + "norm")
        out += layer(values[block + "near.weight"][:, 0] * factor[:, None], start)
        for name in ("wider", "back"):
            out += layer(values[f"{block}{name}.weight"][:, :, 0], values[f"{block}{name}.bias"])
    factor, start = folded("norm")
    last = values["last.weight"][:, :, 0]
    return out + layer(last * factor[None], values["last.bias"] + last @ start)


def written(text, strokes):
    """A line of ink: what it says, then its strokes « x,y x,y;… »."""
    drawn = ";".join(" ".join(f"{x:.3f},{y:.3f}" for x, y in stroke) for stroke in strokes)
    return f"{text}\t{drawn}\n"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("plucoll", type=Path)
    parser.add_argument("uji", type=Path)
    parser.add_argument("--steps", type=int, default=STEPS)
    parser.add_argument("--made", type=int, default=MADE)
    parser.add_argument("--ink", type=Path)
    parser.add_argument("--out", type=Path, default=CATALOG)
    asked = parser.parse_args()
    torch.set_num_threads(THREADS)
    torch.manual_seed(SEED)
    random.seed(SEED)

    words = ink_sources.words(asked.plucoll)
    characters = ink_sources.characters(asked.uji)
    kept = ink_sources.kept(words, characters)
    SHARED.update(library=made_ink.Library(words, characters, kept), lists=made_ink.dictionaries())
    learned = [w for w in words if w.writer not in kept.writers and w.text not in kept.texts]
    new = [w for w in words if w.writer in kept.writers and w.text in kept.texts]
    known = [w for w in words if w.writer in kept.writers and w.text not in kept.texts][::5]
    with multiprocessing.get_context("fork").Pool(THREADS) as pool:
        tasks = [(seed, PART, False) for seed in range(asked.made // PART)]
        made = together(pool.imap(made_part, tasks))
        real = together(pool.imap(real_part, [(k, learned[k::40], BENT) for k in range(40)]))
        # Their seeds follow those of what is learned.
        tasks = [(MADE + k, PART // 2, True) for k in range(MEASURED)]
        sets = dict(
            newWord=real_part((0, new, 1)),
            knownWord=real_part((0, known, 1)),
            made=together(pool.imap(made_part, tasks)),
        )
    print(f"{len(made)} made, {len(real)} real", {k: len(v) for k, v in sets.items()}, flush=True)
    if asked.ink:
        with asked.ink.open("w", encoding="utf8") as out:
            out.writelines(written(word.text, scaled(word)) for word in new)

    net = Net()
    train(net, made, real, sets, asked.steps)
    asked.out.mkdir(parents=True, exist_ok=True)
    model = packed(net)
    (asked.out / "model.bin").write_bytes(model)
    about = dict(
        _comment="Written by train_handwriting.py with model.bin. The figures are the percent read right, "
        "without any dictionary, of writers it did not learn from: words it never saw, words it saw "
        "from others, and texts made with the letters of these writers.",
        sha256=hashlib.sha256(model).hexdigest(),
        steps=asked.steps,
        made=asked.made,
        figures=figures(net, sets),
    )
    text = json.dumps(about, ensure_ascii=False, indent="\t") + "\n"
    (asked.out / "model.json").write_text(text, "utf8")
    print(about["figures"])


if __name__ == "__main__":
    main()
