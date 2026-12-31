#!/usr/bin/env python3
"""
==============================================================================
MODULE: Next Word Model Trainer
DESCRIPTION:
Learns, for one language, a small recurrent model of the next word: the words
of context.txt, read one after the other, give the likelihood of each word to
come. The engine mixes it with the counts of context.txt (half and half was best
in the study, next-word-model.md of the dictionary's docs).

FEATURES & RATIONALE:
1. It learns from the very sentences build-word-context.cjs learns from, written
   by « npm run word-context:build -- --inputs <folder> --learned <folder> », and
   measures on those it keeps aside, never learned.
2. The same command gives the same file on the same machine: a fixed seed, a
   fixed number of steps and threads, deterministic operations.
3. next_word.bin holds 8-bit weights, each row with its scale, the SHA-256 of the
   words of context.txt it numbers, for the build's check, and a hash of them
   that every engine computes alike (words_hash), to refuse one of other words.

USAGE:
    python3 train-next-word.py --language fr --learned <folder> [--steps N]
Needs torch 2.16 for the CPU, pinned in train-next-word.requirements.txt beside it.
==============================================================================
"""

from __future__ import annotations

import argparse
import collections
import hashlib
import json
import random
import struct
import sys
import time
import tomllib
from pathlib import Path

import torch
from torch import nn

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "lib" / "_generated"))
from repo_paths import rel, repo_root  # noqa: E402  (the generated path projection)

LANGUAGES = repo_root(Path(__file__).resolve().parent) / rel(
    "dictionary.package", "catalog", "languages"
)
FOLDERS = dict(
    fr="french", en="english", de="german", es="spanish", it="italian", pt="portuguese", nl="dutch"
)
# The first numbers of the vocabulary: a word no list has, the start of a sentence, what cuts it (Context.java).
MARKS = ["", "^", "#"]
EMBEDDING = 64
HIDDEN = 192
BATCH = 64
LENGTH = 32
RATE = 3e-3
SEED = 1
THREADS = 4
MAGIC = b"ENW1"
# 2: the header pins the words, not the whole context.txt, whose other sections a model never reads.
# 3: and holds words_hash, which a reader without SHA-256 (the Lua of every computer) computes.
FORMAT_VERSION = 3
# words_hash: each byte of the words added to 257 times the hash, modulo the largest prime under 2^32: exact in a
# double, so in every Lua, and in Java and Swift.
HASH_BASE = 257
HASH_PRIME = 4294967291
# How the counts back off, roughly as the engine does: the usual words alone, then pairs, then triples.
USUAL = 2000
ALONE = 0.16
PAIR = 0.4
# The sentences kept aside that are measured, as many as held_out_<language>.txt holds.
MEASURED = 2000
# The share of the model when mixed with the counts, as every engine reads it.
MIXED = tomllib.loads((LANGUAGES / "context.toml").read_text("utf8"))["next_word"]["mixed"] / 100


def vocabulary(context):
    """The words of context.txt in their order, after the marks."""
    words = []
    inside = False
    for line in context.decode("utf8").split("\n"):
        if line == "@words":
            inside = True
        elif line.startswith("@"):
            if inside:
                break
        elif inside and line:
            words += line.split(":", 1)[1].split(" ")
    return MARKS + words


def words_digest(words):
    """The SHA-256 of the words context.txt numbers after the marks, one a line: what a model depends on."""
    return hashlib.sha256("\n".join(words[len(MARKS) :]).encode("utf8"))


def words_hash(words):
    """The hash of the words after the marks, one a line, that a reader computes to refuse a model of other words."""
    value = 0
    for byte in "\n".join(words[len(MARKS) :]).encode("utf8"):
        value = (value * HASH_BASE + byte) % HASH_PRIME
    return value


def numbered(lines, places, weighted):
    """The tokens of the sentences as numbers; each learned sentence as often as it counts, the rest by chance."""
    chance = random.Random(SEED)
    out = []
    for line in lines:
        weight, _, text = line.partition("\t") if weighted else ("1", "", line)
        ids = [places.get(token.lower(), places.get(token, 0)) for token in text.split(" ")]
        share = float(weight)
        for _ in range(int(share) + (chance.random() < share - int(share))):
            out.append(ids)
    if weighted:
        chance.shuffle(out)
    return out


class Model(nn.Module):
    """Embeddings tied to the output, one recurrent layer."""

    def __init__(self, size, embedding=EMBEDDING, hidden=HIDDEN):
        super().__init__()
        self.embed = nn.Embedding(size, embedding)
        self.rnn = nn.GRU(embedding, hidden, batch_first=True)
        self.project = nn.Linear(hidden, embedding)
        self.bias = nn.Parameter(torch.zeros(size))

    def forward(self, ids, state=None):
        out, state = self.rnn(self.embed(ids), state)
        return self.project(out) @ self.embed.weight.T + self.bias, state


def train(model, stream, steps):
    """Fixed steps over the stream cut in rows, the state carried from one window to the next."""
    rows = (len(stream) - 1) // BATCH
    inputs = stream[: rows * BATCH].view(BATCH, rows)
    targets = stream[1 : rows * BATCH + 1].view(BATCH, rows)
    optimizer = torch.optim.Adam(model.parameters(), RATE)
    state = None
    at = 0
    start = time.time()
    for step in range(steps):
        if at + LENGTH >= rows:
            at = 0
            state = None
        x, y = inputs[:, at : at + LENGTH], targets[:, at : at + LENGTH]
        at += LENGTH
        state = None if state is None else state.detach()
        out, state = model(x, state)
        loss = nn.functional.cross_entropy(out.reshape(-1, out.size(-1)), y.reshape(-1))
        optimizer.zero_grad()
        loss.backward()
        nn.utils.clip_grad_norm_(model.parameters(), 1)
        optimizer.step()
        if step % 1000 == 0:
            print(f"  step {step}: loss {loss.item():.3f}, {time.time() - start:.0f} s", flush=True)


def counted(sentences, size):
    """Pairs and triples seen at least twice, and the words alone: the counts, as the engine reads them roughly."""
    alone = collections.Counter()
    pairs = collections.defaultdict(collections.Counter)
    triples = collections.defaultdict(collections.Counter)
    for ids in sentences:
        for i, word in enumerate(ids):
            alone[word] += 1
            if i > 0:
                pairs[ids[i - 1]][word] += 1
            if i > 1:
                triples[(ids[i - 2], ids[i - 1])][word] += 1
    total = sum(alone.values())
    usual = torch.zeros(size)
    for word, count in alone.most_common(USUAL):
        usual[word] = ALONE * count / total

    def likelihood(older, previous):
        share = usual.clone()
        for table, key, weight in ((pairs, previous, PAIR), (triples, (older, previous), 1.0)):
            seen = {word: count for word, count in table.get(key, {}).items() if count >= 2}
            whole = sum(seen.values()) or 1
            for word, count in seen.items():
                share[word] = max(share[word], weight * count / whole)
        return share / share.sum()

    return likelihood


def measure(model, aside, likelihood):
    """The first word and the three of the bar, for the model, the counts and both mixed; then the time of a step."""
    found = collections.Counter()
    times = []
    model.eval()
    torch.set_num_threads(1)
    with torch.no_grad():
        for ids in aside:
            x = torch.tensor([ids])
            state = None
            for i in range(len(ids) - 1):
                start = time.perf_counter()
                out, state = model(x[:, i : i + 1], state)
                times.append(time.perf_counter() - start)
                word = ids[i + 1]
                if word < len(MARKS):
                    continue
                found["words"] += 1
                own = torch.softmax(out[0, -1], -1)
                counts = likelihood(ids[i - 1] if i else 1, ids[i])
                for name, share in (
                    ("model", own),
                    ("counts", counts),
                    ("mixed", MIXED * own + (1 - MIXED) * counts),
                ):
                    share = share.clone()
                    share[: len(MARKS)] = 0
                    top = share.topk(3).indices.tolist()
                    found[name, "first"] += top[0] == word
                    found[name, "three"] += word in top
    times.sort()
    figures = {
        name: {
            part: round(100 * found[name, part] / found["words"], 1) for part in ("first", "three")
        }
        for name in ("model", "counts", "mixed")
    }
    figures["words"] = found["words"]
    figures["step_ms"] = {
        "median": round(1000 * times[len(times) // 2], 2),
        "99": round(1000 * times[len(times) * 99 // 100], 2),
    }
    return figures


def quantised(tensor):
    """A matrix as one float scale per row and bytes from -127 to 127."""
    matrix = tensor.detach().reshape(tensor.size(0), -1)
    scales = matrix.abs().amax(1).clamp(min=1e-8) / 127
    return scales, torch.round(matrix / scales[:, None]).to(torch.int8)


def written(model, digest, hashed):
    """next_word.bin: a header, then each matrix with its scales, then the biases as floats."""
    rnn = model.rnn
    sizes = (
        model.bias.numel(),
        model.embed.weight.size(1),
        rnn.hidden_size,
        FORMAT_VERSION,
        hashed,
    )
    parts = [MAGIC, digest, struct.pack("<5I", *sizes)]
    for matrix in (model.embed.weight, rnn.weight_ih_l0, rnn.weight_hh_l0, model.project.weight):
        scales, values = quantised(matrix)
        parts += [scales.numpy().astype("<f4").tobytes(), values.numpy().tobytes()]
    for bias in (rnn.bias_ih_l0, rnn.bias_hh_l0, model.project.bias, model.bias):
        parts.append(bias.detach().numpy().astype("<f4").tobytes())
    return b"".join(parts)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--language", required=True, choices=sorted(FOLDERS))
    parser.add_argument("--learned", required=True, type=Path)
    parser.add_argument("--steps", type=int, default=20000)
    options = parser.parse_args()
    torch.manual_seed(SEED)
    torch.set_num_threads(THREADS)
    torch.use_deterministic_algorithms(True)
    folder = LANGUAGES / FOLDERS[options.language]
    context = (folder / "context.txt").read_bytes()
    words = vocabulary(context)
    places = {word: i for i, word in enumerate(words)}
    learned = (options.learned / f"{options.language}.txt").read_text("utf8").splitlines()
    sentences = numbered(learned, places, True)
    stream = torch.tensor([word for ids in sentences for word in ids], dtype=torch.long)
    print(f"{options.language}: {len(words)} words, {len(stream)} tokens to learn from", flush=True)
    model = Model(len(words))
    train(model, stream, options.steps)
    lines = (options.learned / f"{options.language}.aside.txt").read_text("utf8").splitlines()
    aside = numbered(lines[:MEASURED], places, False)
    figures = measure(model, aside, counted(sentences, len(words)))
    data = written(model, words_digest(words).digest(), words_hash(words))
    (folder / "next_word.bin").write_bytes(data)
    record = {
        "language": options.language,
        "steps": options.steps,
        "weights": sum(p.numel() for p in model.parameters()),
        "bytes": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
        "words_sha256": words_digest(words).hexdigest(),
        "words_hash": words_hash(words),
        "figures": figures,
        "torch": torch.__version__,
    }
    (folder / "next_word.json").write_text(json.dumps(record, indent="\t") + "\n", "utf8")
    print(json.dumps(record), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
