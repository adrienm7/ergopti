"""What the trainer of the next word learns, measures and writes, without torch.

Covers: Refusals, Counts, Figures, Written, Read, Windows, Layers, Command of train-next-word.py. The
operations are those of tiny_torch.py. Where torch is installed, NEXT_WORD_TORCH=real holds
the same figures to it: the stand-in and torch 2.16.0 gave the same answers.
"""

import contextlib
import hashlib
import importlib.util
import io
import json
import os
import random
import runpy
import struct
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import tiny_torch  # noqa: E402

TOOL = Path(__file__).resolve().with_name("train-next-word.py")
SETTINGS = []


class Layer:
    """A layer that only notes how it was made."""

    def __init__(self, *sizes, **named):
        self.made = (sizes, named)


class Base:
    """A module as torch wants it: made before anything is put in it."""

    def __init__(self):
        self.ready = True


class Spoken(io.StringIO):
    """What a training says, and how often it is let out: one lasts over an hour."""

    let_out = 0

    def flush(self):
        self.let_out += 1


LAYERS = types.SimpleNamespace(
    Module=Base, Embedding=Layer, GRU=Layer, Linear=Layer, Parameter=lambda values: values
)
TINY = tiny_torch.module(SETTINGS, types.SimpleNamespace(), LAYERS)


def load():
    """The trainer over the stand-in, or over torch itself when it is asked."""
    # Torch keeps modules of its own there: they must stay once it is loaded.
    is_real = os.environ.get("NEXT_WORD_TORCH") == "real"
    given = contextlib.nullcontext() if is_real else mock.patch.dict(sys.modules, {"torch": TINY})
    spec = importlib.util.spec_from_file_location("train_next_word_model", TOOL)
    module = importlib.util.module_from_spec(spec)
    with given:
        spec.loader.exec_module(module)
    return module


TRAINER = load()
TORCH = TRAINER.torch


def numbers(tensor):
    """The numbers of a row, to five decimals: torch keeps seven digits."""
    return [round(float(one), 5) for one in tensor.tolist()]


class Refusals(unittest.TestCase):
    """What torch would do otherwise, the stand-in refuses instead of answering wrong."""

    def test_sides_that_do_not_go_together_are_refused(self):
        row, matrix = tiny_torch.Tensor([1.0, 2.0]), tiny_torch.Tensor([[1.0, 2.0], [3.0, 4.0]])
        self.assertEqual((matrix * row).tolist(), [[1.0, 4.0], [3.0, 8.0]])
        with self.assertRaisesRegex(ValueError, r"sides \[2\] before \[2, 2\]"):
            row * matrix
        with self.assertRaisesRegex(ValueError, "sides of 2 and 3"):
            row + tiny_torch.Tensor([1.0, 2.0, 3.0])

    def test_numbers_take_only_sides_that_hold_them_all(self):
        six = tiny_torch.Tensor([1, 2, 3, 4, 5, 6])
        self.assertEqual(six.reshape(2, -1).tolist(), [[1, 2, 3], [4, 5, 6]])
        self.assertEqual(six.reshape(3, 2).tolist(), [[1, 2], [3, 4], [5, 6]])
        for sides in ((4, -1), (2, 2), (-2, 3)):
            with self.subTest(sides=sides), self.assertRaisesRegex(ValueError, "6 numbers are no"):
                six.reshape(*sides)

    def test_only_the_side_the_trainer_asks_for_is_known(self):
        matrix = tiny_torch.Tensor([[1.0, 5.0], [7.0, 2.0]])
        self.assertEqual(matrix.amax(1).tolist(), [5.0, 7.0])
        with self.assertRaisesRegex(ValueError, "only the rows of a matrix"):
            matrix.amax(0)
        for tensor, side in ((matrix, -1), (tiny_torch.Tensor([1.0, 2.0]), 0)):
            with self.subTest(side=side), self.assertRaisesRegex(ValueError, "only one row"):
                tiny_torch.softmax(tensor, side)

    def test_the_bytes_are_those_of_four_byte_floats(self):
        row = tiny_torch.Tensor([1.0, 2.0])
        self.assertEqual(row.astype("<f4").tobytes(), struct.pack("<2f", 1.0, 2.0))
        with self.assertRaisesRegex(ValueError, "<f8"):
            row.astype("<f8")


class Counts(unittest.TestCase):
    """1 begins a sentence and 2 cuts it; the words are 3, 4 and 5."""

    SENTENCES = [[1, 3, 4, 2], [1, 3, 4, 2], [1, 3, 5, 2]]

    def share(self, older, previous, sentences=None):
        return numbers(TRAINER.counted(sentences or self.SENTENCES, 6)(older, previous))

    def expected(self, raised):
        """The words alone at 0.16 of their share, some raised, then all to one."""
        alone = [0.16 * count / 12 for count in (0, 3, 3, 3, 2, 1)]
        for word, share in raised.items():
            alone[word] = share
        return [round(one / sum(alone), 5) for one in alone]

    def test_three_words_seen_twice_say_the_next_one_whole(self):
        self.assertEqual(self.share(1, 3), self.expected({4: 1.0}), "5 came once: chance")

    def test_two_words_say_it_for_less(self):
        self.assertEqual(self.share(5, 3), self.expected({4: 0.4}))
        self.assertEqual(self.share(5, 4), self.expected({2: 0.4}))

    def test_a_word_nothing_follows_leaves_the_usual_ones(self):
        # The first word of a sentence follows nothing, not the end of the one before.
        self.assertEqual(self.share(4, 2), self.expected({}))
        self.assertEqual(self.share(2, 1), self.expected({3: 0.4}), "nor do its first two")

    def test_a_share_is_that_among_what_was_seen_twice(self):
        sentences = [[3, 4], [3, 4], [3, 4], [3, 5], [3, 5]]
        alone = [0.0, 0.0, 0.0, 0.16 * 5 / 10, 0.4 * 3 / 5, 0.4 * 2 / 5]
        self.assertEqual(self.share(0, 3, sentences), [round(one / sum(alone), 5) for one in alone])

    def test_the_usual_words_are_two_thousand(self):
        sentences = [list(range(2001)), [2000]]
        share = TRAINER.counted(sentences, 2001)(0, 0).tolist()
        self.assertGreater(share[2000], share[1998], "the most frequent of all")
        self.assertGreater(share[1998], 0)
        self.assertEqual(share[1999], 0, "of those seen once, the last")


class Figures(unittest.TestCase):
    """What the bar would have offered, for a model that answers what the test says."""

    def measured(self, sentences, model, counts, times=None):
        """The figures; model and counts give the likelihoods after a word."""
        asked = []
        states = []

        class Model:
            def eval(self):
                asked.append("eval")

            def __call__(self, x, state):
                ((word,),) = x.tolist()
                states.append(state)
                return TORCH.tensor([[model[word]]], dtype=float), (state or 0) + 1

        def likelihood(older, previous):
            asked.append((older, previous))
            return TORCH.tensor(counts[previous], dtype=float)

        clock = iter(times or [])
        ticks = mock.patch.object(
            TRAINER.time, "perf_counter", side_effect=lambda: next(clock, 0.0)
        )
        SETTINGS.clear()
        with ticks:
            return TRAINER.measure(Model(), sentences, likelihood), asked, states

    EVEN = [0.0] * 8

    def after(self, **strong):
        """Eight likelihoods, those named by their word raised."""
        return [float(strong.get(f"w{word}", 0)) for word in range(8)]

    def test_each_word_is_asked_from_the_two_before_it(self):
        figures, asked, states = self.measured(
            [[1, 3, 4, 2, 5, 0], [1, 6]], [self.EVEN] * 8, [self.EVEN] * 8
        )
        # Neither what cuts a sentence nor a word no list has is offered: it is not asked.
        self.assertEqual(asked, ["eval", (1, 1), (1, 3), (4, 2), (1, 1)])
        self.assertEqual(figures["words"], 4)
        self.assertEqual(states, [None, 1, 2, 3, 4, None], "each sentence begins anew")
        if TORCH is TINY:
            quiet = [("set_num_threads", 1), ("no_grad", True), ("no_grad", False)]
            self.assertEqual(SETTINGS, quiet)

    def test_the_first_word_and_the_three_are_counted_apart(self):
        # The marks are the likeliest of all, and are never offered.
        marks = {"w0": 9, "w1": 9, "w2": 9}
        model = [self.after(**marks, w3=5, w4=4, w5=3, w6=2)] * 8
        counts = [[one / 10 for one in self.after(**marks, w6=8, w5=1, w7=0.01)]] * 8
        figures, _, _ = self.measured([[1, 3, 5, 6]], model, counts)
        # The model says 3, 4, 5 and the counts 6, 5, 7; both mixed say 6, 5, 3.
        self.assertEqual(figures["model"], {"first": 33.3, "three": 66.7})
        self.assertEqual(figures["counts"], {"first": 33.3, "three": 66.7})
        self.assertEqual(figures["mixed"], {"first": 33.3, "three": 100.0})

    def test_the_model_and_the_counts_weigh_the_same_when_mixed(self):
        # Shares of about 0.6 and 0.4 from the model, 0.45 and 0.55 from the counts.
        model = [self.after(w3=20.405465, w4=20)] * 8
        counts = [self.after(w3=0.45, w4=0.55)] * 8
        figures, _, _ = self.measured([[1, 3]], model, counts)
        self.assertEqual(figures["mixed"]["first"], 100.0)
        counts = [self.after(w3=0.35, w4=0.65)] * 8
        figures, _, _ = self.measured([[1, 3]], model, counts)
        self.assertEqual(figures["mixed"]["first"], 0.0)

    def test_the_time_of_a_step_is_told_in_milliseconds(self):
        lasts = [i / 10_000 + 0.00004567 for i in range(200, 0, -1)]
        times = [one for i, last in enumerate(lasts) for one in (float(i), i + last)]
        sentence = [[1, 3] * 100 + [1]]
        figures, _, _ = self.measured(sentence, [self.EVEN] * 8, [self.EVEN] * 8, times)
        self.assertEqual(figures["step_ms"], {"median": 10.15, "99": 19.95})
        self.assertEqual(figures["words"], 100)


class Written(unittest.TestCase):
    """The bytes an engine reads."""

    def test_a_row_is_its_scale_and_bytes(self):
        scales, values = TRAINER.quantised(TORCH.tensor([[1.0, -2.0], [0.0, 0.0]], dtype=float))
        self.assertEqual(numbers(scales * 127), [2.0, 0.0])
        self.assertGreater(float(scales[1]), 0, "an empty row divides by nothing")
        self.assertEqual(values.tolist(), [[64, -127], [0, 0]])

    def test_the_file_is_the_header_the_matrices_then_the_biases(self):
        def matrix(*rows):
            return TORCH.tensor([[float(one) for one in row] for row in rows], dtype=float)

        def floats(*values):
            return struct.pack(f"<{len(values)}f", *values)

        def row(*values):
            return TORCH.tensor([float(one) for one in values], dtype=float)

        named = types.SimpleNamespace
        model = named(
            embed=named(weight=matrix([127, 1], [254, -254], [0, 127])),
            rnn=named(
                weight_ih_l0=matrix([127, 2]),
                weight_hh_l0=matrix([127, 3]),
                bias_ih_l0=row(1),
                bias_hh_l0=row(2),
            ),
            project=named(weight=matrix([127, 4]), bias=row(3)),
            bias=row(4, 5, 6),
        )
        self.assertEqual(
            TRAINER.written(model, b"D" * 32),
            b"ENW1"
            + b"D" * 32
            + struct.pack("<4I", 3, 64, 192, 1)
            + floats(1, 2, 1)
            + struct.pack("<6b", 127, 1, 127, -127, 0, 127)
            + b"".join(floats(1) + struct.pack("<2b", 127, last) for last in (2, 3, 4))
            + floats(1, 2, 3, 4, 5, 6),
        )


class Read(unittest.TestCase):
    """The words and the sentences, beside what train_next_word_reading_mutation_test.py holds."""

    def test_a_word_may_hold_the_sign_that_parts_its_line(self):
        self.assertEqual(TRAINER.vocabulary(b"@words\n1:a:b c\n")[3:], ["a:b", "c"])

    def test_the_sentences_are_learned_in_the_order_the_seed_gives(self):
        places = {f"w{i}": i for i in range(30)}
        lines = [f"1\tw{i}" for i in range(30)]
        chance = random.Random(1)
        ids = [[i] for i in range(30) if chance.random() >= 0]
        chance.shuffle(ids)
        self.assertEqual(TRAINER.numbered(lines, places, True), ids)
        self.assertEqual(TRAINER.numbered(["w1", "w2"], places, False), [[1], [2]])

    def test_a_sentence_drawn_at_its_very_weight_is_left_out(self):
        first = random.Random(1).random()
        self.assertEqual(TRAINER.numbered([f"{first!r}\tle"], {"le": 3}, True), [])


class State:
    """What the recurrent layer remembers, and whether it was cut from what came before."""

    def __init__(self, step, cut=False):
        self.step, self.cut = step, cut

    def detach(self):
        return State(self.step, True)


class Windows(unittest.TestCase):
    """How the sentences are read: 64 rows, by windows of 32 words."""

    def trained(self, length, steps):
        """What a model saw and what its optimizer was asked, in order."""
        windows, done, given = [], [], {}

        class Model:
            def parameters(self):
                return "the weights"

            def __call__(self, x, state):
                windows.append((x, state and (state.step, state.cut)))
                out = tiny_torch.Tensor([[[0.5] * 5 for _ in row] for row in x.values])
                return out, State(len(windows))

        class Loss:
            def backward(self):
                done.append("backward")

            def item(self):
                return 1.23456

        class Adam:
            def __init__(self, weights, rate):
                given["adam"] = (weights, rate)

            def zero_grad(self):
                done.append("zero")

            def step(self):
                done.append("step")

        def cross_entropy(out, wanted):
            given.setdefault("wanted", []).append(wanted)
            given["sides"] = tiny_torch.shape(out.values), tiny_torch.shape(wanted.values)
            return Loss()

        def clip(weights, most):
            done.append(("clip", weights, most))

        torch = types.SimpleNamespace(optim=types.SimpleNamespace(Adam=Adam))
        nn = types.SimpleNamespace(
            functional=types.SimpleNamespace(cross_entropy=cross_entropy),
            utils=types.SimpleNamespace(clip_grad_norm_=clip),
        )
        clock = mock.patch.object(TRAINER.time, "time", side_effect=iter(range(100, 200, 7)))
        said = Spoken()
        with (
            mock.patch.multiple(TRAINER, torch=torch, nn=nn),
            clock,
            contextlib.redirect_stdout(said),
        ):
            TRAINER.train(Model(), tiny_torch.Tensor(list(range(length)), "long"), steps)
        return windows, done, given, said

    @staticmethod
    def begins(windows):
        """The first word each window gives the first two rows, and how long it is."""
        return [([row[0] for row in x.values[:2]], len(x.values[0])) for x, _ in windows]

    def test_each_row_goes_on_where_it_stopped_then_begins_again(self):
        windows, _, given, _ = self.trained(64 * 65 + 1, 3)
        self.assertEqual(self.begins(windows), [([0, 65], 32), ([32, 97], 32), ([0, 65], 32)])
        self.assertEqual(len(windows[0][0].values), 64)
        # The state goes on without what taught it, and is new with the rows.
        self.assertEqual([state for _, state in windows], [None, (1, True), None])
        self.assertEqual(given["wanted"][0].values[:2], [1, 2], "the word that follows")
        self.assertEqual(given["wanted"][0].values[32], 66, "of the second row")
        self.assertEqual(given["sides"], ([64 * 32, 5], [64 * 32]))

    def test_a_window_that_would_end_with_the_row_is_not_taken(self):
        for length in (64 * 64 + 1, 64 * 65):
            windows, _, _, _ = self.trained(length, 2)
            self.assertEqual([begin for (begin, _), _ in self.begins(windows)], [0, 0], length)

    def test_each_step_forgets_the_last_one_and_is_held_back(self):
        _, done, given, _ = self.trained(64 * 65 + 1, 2)
        once = ["zero", "backward", ("clip", "the weights", 1), "step"]
        self.assertEqual(done, once * 2)
        self.assertEqual(given["adam"], ("the weights", 0.003))

    def test_every_thousandth_step_says_its_loss_and_its_time(self):
        _, _, _, said = self.trained(64 * 65 + 1, 1001)
        lines = "  step 0: loss 1.235, 7 s\n  step 1000: loss 1.235, 14 s\n"
        self.assertEqual((said.getvalue(), said.let_out), (lines, 2))


@unittest.skipIf(TORCH is not TINY, "the layers are those of the stand-in")
class Layers(unittest.TestCase):
    """The shape of the model, which the header of the file says."""

    def test_the_layers_have_the_sizes_the_file_says(self):
        model = TRAINER.Model(7)
        self.assertTrue(model.ready)
        self.assertEqual(model.embed.made, ((7, 64), {}))
        self.assertEqual(model.rnn.made, ((64, 192), {"batch_first": True}))
        self.assertEqual(model.project.made, ((192, 64), {}))
        self.assertEqual(model.bias.tolist(), [0.0] * 7)

    def test_the_output_shares_the_words_of_the_input(self):
        model = TRAINER.Model(2)
        weight = tiny_torch.Tensor([[1.0, 2.0], [3.0, 4.0]])
        embed = mock.Mock(side_effect=lambda ids: ("embedded", ids), weight=weight)
        model.embed = embed
        model.rnn = lambda words, state: ((words, state), "next")
        model.project = lambda out: tiny_torch.Tensor([[1.0, 10.0]])
        model.bias = tiny_torch.Tensor([0.5, 0.25])
        out, state = model.forward("ids", "before")
        self.assertEqual((out.tolist(), state), ([[21.5, 43.25]], "next"))
        embed.assert_called_once_with("ids")


class Command(unittest.TestCase):
    """The whole command, its model and its figures given by the test."""

    CONTEXT = b"@words\n1:le la\n@pairs\n"

    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        (self.root / "french").mkdir()
        (self.root / "french" / "context.txt").write_bytes(self.CONTEXT)
        (self.root / "fr.txt").write_text("2\t^ le été\n", "utf8")
        aside = "\n".join(["^ la"] * 2001)
        (self.root / "fr.aside.txt").write_text(aside, "utf8")

    def run_main(self, *arguments):
        """Run the command; what each part was given, and what it said."""
        given = {}

        class Model:
            def __init__(self, size):
                given["size"] = size

            def parameters(self):
                return [tiny_torch.Tensor([0.0] * 5), tiny_torch.Tensor([0.0] * 2)]

        def train(model, stream, steps):
            given["stream"], given["steps"] = (stream.tolist(), stream.dtype), steps

        def measure(model, aside, likelihood):
            given["aside"], given["likelihood"] = aside, likelihood
            return {"words": 9}

        def written(model, digest):
            given["digest"] = digest
            return b"model"

        SETTINGS.clear()
        said = Spoken()
        parts = dict(
            LANGUAGES=self.root, Model=Model, train=train, measure=measure, written=written
        )
        argv = ["train-next-word.py", *map(str, arguments)]
        with (
            mock.patch.multiple(TRAINER, **parts),
            mock.patch.object(sys, "argv", argv),
            contextlib.redirect_stdout(said),
        ):
            given["status"] = TRAINER.main()
        return given, said

    def test_a_language_learns_from_its_sentences_and_leaves_its_two_files(self):
        given, said = self.run_main("--language", "fr", "--learned", self.root, "--steps", 7)
        self.assertEqual((given["status"], given["size"], given["steps"]), (0, 5, 7))
        self.assertEqual(given["stream"][0], [1, 3, 0] * 2, "the marks, le, then no known word")
        self.assertEqual(given["aside"], [[1, 4]] * 2000, "as many as the study kept aside")
        self.assertEqual(numbers(given["likelihood"](1, 3))[0], 0.90361, "from what was learned")
        self.assertEqual(given["digest"], hashlib.sha256(self.CONTEXT).digest())
        self.assertEqual((self.root / "french" / "next_word.bin").read_bytes(), b"model")
        text = (self.root / "french" / "next_word.json").read_text("utf8")
        record = {
            "language": "fr",
            "steps": 7,
            "weights": 7,
            "bytes": 5,
            "sha256": hashlib.sha256(b"model").hexdigest(),
            "context_sha256": hashlib.sha256(self.CONTEXT).hexdigest(),
            "figures": {"words": 9},
            "torch": TORCH.__version__,
        }
        self.assertEqual(text, json.dumps(record, indent="\t") + "\n")
        lines = f"fr: 5 words, 6 tokens to learn from\n{json.dumps(record)}\n"
        self.assertEqual((said.getvalue(), said.let_out), (lines, 2))

    @unittest.skipIf(TORCH is not TINY, "torch does not say what it was set to")
    def test_the_same_command_gives_the_same_file(self):
        self.run_main("--language", "fr", "--learned", self.root)
        fixed = [("manual_seed", 1), ("set_num_threads", 4)]
        self.assertEqual(SETTINGS, [*fixed, ("use_deterministic_algorithms", True)])
        chance = random.Random(1)
        drawn = sum(chance.random() < 0.25 for _ in range(400))
        ids = TRAINER.numbered(["1.25\tle"] * 400, {"le": 3}, True)
        self.assertEqual(len(ids), 400 + drawn, "the seed says which are drawn")

    def test_a_training_is_long_unless_the_steps_are_given(self):
        given, _ = self.run_main("--language", "fr", "--learned", self.root)
        self.assertEqual(given["steps"], 20000)

    def test_a_command_that_is_not_whole_learns_nothing(self):
        for arguments in (
            ["--language", "fr"],
            ["--learned", self.root],
            ["--language", "xx", "--learned", self.root],
        ):
            refused = io.StringIO()
            with contextlib.redirect_stderr(refused), self.assertRaises(SystemExit) as ended:
                self.run_main(*arguments)
            self.assertEqual(ended.exception.code, 2)
        self.assertFalse((self.root / "french" / "next_word.bin").exists())

    def test_the_file_started_by_itself_runs_the_command(self):
        with (
            mock.patch.dict(sys.modules, {"torch": TINY}),
            mock.patch.object(sys, "argv", [str(TOOL), "--help"]),
            contextlib.redirect_stdout(io.StringIO()) as said,
            self.assertRaises(SystemExit) as ended,
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(ended.exception.code, 0)
        self.assertIn("a small recurrent model of the next word", " ".join(said.getvalue().split()))


if __name__ == "__main__":
    unittest.main()
