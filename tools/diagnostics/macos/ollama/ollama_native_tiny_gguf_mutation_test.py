#!/usr/bin/env python3
# tools/diagnostics/macos/ollama/ollama_native_tiny_gguf_mutation_test.py
"""Read the tiny model back with an independent GGUF v3 reader and check every byte.

No native parser or inference runs here.
"""

import runpy
import struct
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import ollama_native_tiny_gguf as subject

# The GGUF specification's value types used by the file.
UINT32, INT32, FLOAT32, BOOL, STRING, ARRAY = 4, 5, 6, 7, 8, 9
VOCABULARY = 3 + 1 + 256


class Reader:
    def __init__(self, data):
        self.data, self.at = data, 0

    def take(self, layout):
        values = struct.unpack_from(layout, self.data, self.at)
        self.at += struct.calcsize(layout)
        return values[0] if len(values) == 1 else values

    def text(self):
        size = self.take("<Q")
        value = self.data[self.at : self.at + size].decode("utf-8")
        self.at += size
        return value

    def value(self, kind):
        if kind == STRING:
            return self.text()
        if kind == ARRAY:
            inner, count = self.take("<IQ")
            return (inner, [self.value(inner) for _ in range(count)])
        return self.take({UINT32: "<I", INT32: "<i", FLOAT32: "<f", BOOL: "<?"}[kind])


def parse(data):
    reader = Reader(data)
    magic, version, tensors, entries = reader.take("<4sIQQ")
    metadata = {}
    for _ in range(entries):
        name = reader.text()
        kind = reader.take("<I")
        metadata[name] = (kind, reader.value(kind))
    descriptors = []
    for _ in range(tensors):
        name = reader.text()
        rank = reader.take("<I")
        dimensions = [reader.take("<Q") for _ in range(rank)]
        kind, offset = reader.take("<IQ")
        descriptors.append((name, dimensions, kind, offset))
    start = reader.at + (-reader.at % 32)
    return magic, version, metadata, descriptors, reader.at, start


class Model(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data = bytes(subject.model_bytes())
        cls.magic, cls.version, cls.metadata, cls.tensors, cls.end, cls.start = parse(cls.data)

    def test_header_and_scalar_metadata(self):
        self.assertEqual((self.magic, self.version), (b"GGUF", 3))
        integers = {
            "general.alignment": 32,
            "general.file_type": 0,
            "llama.context_length": 64,
            "llama.embedding_length": 16,
            "llama.block_count": 1,
            "llama.feed_forward_length": 32,
            "llama.attention.head_count": 2,
            "llama.attention.head_count_kv": 2,
            "llama.rope.dimension_count": 8,
            "tokenizer.ggml.bos_token_id": 1,
            "tokenizer.ggml.eos_token_id": 2,
            "tokenizer.ggml.unknown_token_id": 0,
        }
        expected = {name: (UINT32, value) for name, value in integers.items()}
        expected |= {
            "general.architecture": (STRING, "llama"),
            "general.name": (STRING, "Ergopti native transport fixture"),
            "tokenizer.ggml.model": (STRING, "llama"),
            "tokenizer.ggml.add_bos_token": (BOOL, True),
            "tokenizer.ggml.add_eos_token": (BOOL, False),
        }
        epsilon = self.metadata["llama.attention.layer_norm_rms_epsilon"]
        self.assertEqual(epsilon[0], FLOAT32)
        self.assertAlmostEqual(epsilon[1], 0.00001, delta=1e-12)
        self.assertEqual({k: v for k, v in self.metadata.items() if k in expected}, expected)
        self.assertEqual(len(self.metadata), len(expected) + 4)

    def test_sentencepiece_vocabulary_with_byte_fallback(self):
        tokens = ["<unk>", "<s>", "</s>", "\u2581"] + [f"<0x{byte:02X}>" for byte in range(256)]
        self.assertEqual(self.metadata["tokenizer.ggml.tokens"], (ARRAY, (STRING, tokens)))
        self.assertEqual(
            self.metadata["tokenizer.ggml.scores"], (ARRAY, (FLOAT32, [0.0] * VOCABULARY))
        )
        # unknown, control, control, normal, then bytes.
        self.assertEqual(
            self.metadata["tokenizer.ggml.token_type"], (ARRAY, (INT32, [2, 3, 3, 1] + [6] * 256))
        )

    def test_tensor_shapes_and_contiguous_offsets(self):
        square = [16, 16]
        attention = {f"attn_{part}": square for part in ("q", "k", "v", "output")}
        block = {"attn_norm": [16], **attention, "ffn_norm": [16]}
        block |= {"ffn_gate": [16, 32], "ffn_down": [32, 16], "ffn_up": [16, 32]}
        embedding = [16, VOCABULARY]
        shapes = [("token_embd", embedding), ("output_norm", [16]), ("output", embedding)]
        shapes += [(f"blk.0.{name}", shape) for name, shape in block.items()]
        shapes = [(f"{name}.weight", shape) for name, shape in shapes]
        self.assertEqual([(t[0], t[1]) for t in self.tensors], shapes)
        offset = 0
        for _, dimensions, kind, at in self.tensors:
            self.assertEqual((kind, at), (0, offset))
            size = 4
            for n in dimensions:
                size *= n
            offset += size
        self.assertEqual(len(self.data), self.start + offset)
        self.assertEqual(self.data[self.end : self.start], b"\0" * (self.start - self.end))

    def weights(self, index):
        _, dimensions, _, offset = self.tensors[index]
        count = 1
        for n in dimensions:
            count *= n
        return list(struct.unpack_from(f"<{count}f", self.data, self.start + offset))

    def test_norms_are_one_and_the_other_weights_follow_their_fixed_sequence(self):
        for index, (name, _, _, _) in enumerate(self.tensors):
            values = self.weights(index)
            if name.endswith("norm.weight"):
                self.assertEqual(set(values), {1.0})
                continue
            # A step of 17 and a tensor offset of 31, folded into -63..63, over 1024.
            expected, state = [], (31 * index) % 127
            for _ in values:
                expected.append((state - 63) / 1024)
                state = (state + 17) % 127
            self.assertEqual(values, expected, name)
        self.assertEqual(self.weights(0)[:2], [-63 / 1024, -46 / 1024])
        self.assertEqual(self.weights(2)[0], -1 / 1024)

    def test_alignment_holds_even_when_the_header_already_ends_on_it(self):
        self.assertEqual(self.start % 32, 0)
        self.assertLess(self.start - self.end, 32)


class Writing(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "model.gguf"

    def test_the_model_is_written_once_and_never_overwritten(self):
        subject.write(str(self.path))
        self.assertEqual(self.path.read_bytes(), subject.model_bytes())
        with self.assertRaises(FileExistsError):
            subject.write(self.path)

    def test_the_command_line_writes_to_its_argument(self):
        with mock.patch("sys.argv", ["x", str(self.path)]):
            runpy.run_path(subject.__file__, run_name="__main__")
        self.assertEqual(self.path.read_bytes()[:4], b"GGUF")


if __name__ == "__main__":
    unittest.main()
