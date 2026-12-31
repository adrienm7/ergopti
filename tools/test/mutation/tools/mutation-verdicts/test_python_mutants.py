# tools/test/mutation/tools/mutation-verdicts/test_python_mutants.py

"""
==============================================================================
MODULE: Python Mutation Operators
DESCRIPTION:
Every operator of python_mutants.py, everything it leaves alone, and what each
mutant says of its place, its statement and the lines using its name.
==============================================================================
"""

from __future__ import annotations

import io
import json
import subprocess
import sys
import unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parents[4] / "mutation"
sys.path.insert(0, str(TOOL))

import python_mutants  # noqa: E402

# The cases of the recorder and of the server, which this file runs too.
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "mutation-lanes"))
from python_recorder_cases import Recorder  # noqa: E402, F401
from python_server_cases import Loading, Outcomes, Processes  # noqa: E402, F401
from python_session_cases import (  # noqa: E402, F401
    Conversation,
    LeftBehind,
    Measures,
    Serving,
    Verdicts,
)

list_mutants = python_mutants.list_mutants


def swaps(source: str, operator: str | None = None) -> list[str]:
    """The mutants of a source as « original -> replacement »."""
    return [
        f"{m['original']} -> {m['replacement']}"
        for m in list_mutants(source)
        if operator is None or m["operator"] == operator
    ]


class Operators(unittest.TestCase):
    def test_comparisons(self) -> None:
        pairs = [
            ("<", ["<=", ">="]),
            (">", [">=", "<="]),
            ("<=", ["<", ">"]),
            (">=", [">", "<"]),
            ("==", ["!="]),
            ("!=", ["=="]),
            ("is", ["is not"]),
            ("is not", ["is"]),
            ("in", ["not in"]),
            ("not in", ["in"]),
        ]
        for sign, others in pairs:
            with self.subTest(sign=sign):
                found = swaps(f"f(a {sign} b)\n", "comparison")
                self.assertEqual(found, [f"{sign} -> {other}" for other in others])

    def test_chained_comparisons_and_their_brackets(self) -> None:
        self.assertEqual(swaps("f(a == (b) != c)\n", "comparison"), ["== -> !=", "!= -> =="])

    def test_logic_between_each_pair(self) -> None:
        self.assertEqual(swaps("f(a and b and c)\n", "logic"), ["and -> or", "and -> or"])
        self.assertEqual(swaps("f(a or b)\n", "logic"), ["or -> and"])

    def test_arithmetic(self) -> None:
        for sign, other in [
            ("+", "-"),
            ("-", "+"),
            ("*", "/"),
            ("/", "*"),
            ("%", "*"),
            ("//", "*"),
        ]:
            with self.subTest(sign=sign):
                self.assertEqual(swaps(f"f(a {sign} b)\n", "arithmetic"), [f"{sign} -> {other}"])
        self.assertEqual(swaps("f(a ** b, a | b, a << b, a @ b)\n", "arithmetic"), [])

    def test_augmented_assignments(self) -> None:
        self.assertEqual(swaps("x += 1\n", "arithmetic"), ["+= -> -="])
        self.assertEqual(swaps("x //= 2\n", "arithmetic"), ["//= -> *="])
        self.assertEqual(swaps("x |= 2\n", "arithmetic"), [])
        self.assertEqual(swaps("x += 1\n", "assignment"), ["x += 1 -> pass"])

    def test_sign_and_negation(self) -> None:
        self.assertEqual(swaps("f(-a)\n", "sign"), ["- -> "])
        self.assertEqual(swaps("f(not a)\n", "negation"), ["not -> "])
        self.assertEqual(swaps("f(~a, +a)\n"), ["f(~a, +a) -> pass"])

    def test_booleans_and_numbers(self) -> None:
        self.assertEqual(swaps("f(True, False)\n", "boolean"), ["True -> False", "False -> True"])
        self.assertEqual(swaps("f(1, 2.5, 0)\n", "number"), ["1 -> 2", "2.5 -> 3.5", "0 -> 1"])
        self.assertEqual(swaps("f(1j)\n", "number"), [])

    def test_strings_and_bytes(self) -> None:
        self.assertEqual(
            swaps("f('a', '', b'x', b'', None, ...)\n", "string"),
            ["'a' -> \"\"", "'' -> \"mutated\"", "b'x' -> b\"\"", "b'' -> b\"mutated\""],
        )

    def test_f_strings_change_whole(self) -> None:
        self.assertEqual(swaps("f(f'a{b}c')\n", "string"), ["f'a{b}c' -> \"\""])
        self.assertEqual(
            swaps("f(F'a{b}', rf'c{d}')\n", "string"), ["F'a{b}' -> \"\"", "rf'c{d}' -> \"\""]
        )
        # The format specification is an f-string with no quote of its own.
        self.assertEqual(swaps("f(f'{a:>{w}}')\n", "string"), ["f'{a:>{w}}' -> \"\""])
        self.assertEqual(swaps("f(f'{a + 1}')\n", "arithmetic"), ["+ -> -"])

    def test_conditions_are_forced_and_a_loop_only_to_false(self) -> None:
        self.assertEqual(swaps("if a:\n    pass\n", "condition"), ["a -> True", "a -> False"])
        self.assertEqual(swaps("x = b if a else c\n", "condition"), ["a -> True", "a -> False"])
        self.assertEqual(swaps("while a:\n    pass\n", "condition"), ["a -> False"])
        self.assertEqual(
            swaps("[x for x in y if x if x > 1]\n", "condition"),
            ["x -> True", "x -> False", "x > 1 -> True", "x > 1 -> False"],
        )
        source = "match a:\n    case 1 if b:\n        pass\n    case _:\n        pass\n"
        self.assertEqual(swaps(source, "condition"), ["b -> True", "b -> False"])
        self.assertEqual(swaps("if True:\n    pass\n", "condition"), ["True -> False"])

    def test_returned_values(self) -> None:
        def back(value: str) -> list[str]:
            return swaps(f"def f():\n    return {value}\n", "return")

        self.assertEqual(back("a"), ["a -> None"])
        self.assertEqual(back("'x'"), ["'x' -> None"])
        self.assertEqual(back("0"), ["0 -> None"])
        for empty in ("None", "True", "False", "''"):
            self.assertEqual(back(empty), [], empty)
        self.assertEqual(swaps("def f():\n    return\n", "return"), [])

    def test_called_statements_are_removed(self) -> None:
        self.assertEqual(swaps("f(a)\n", "statement"), ["f(a) -> pass"])
        self.assertEqual(
            swaps("async def g():\n    await f()\n", "statement"), ["await f() -> pass"]
        )
        self.assertEqual(swaps("x = f()\na.b\nawait_ = 1\n", "statement"), [])


class Assignments(unittest.TestCase):
    def test_a_second_assignment_is_removed_and_the_first_stays(self) -> None:
        self.assertEqual(swaps("x = a\nx = b\n", "assignment"), ["x = b -> pass"])
        self.assertEqual(swaps("x: int = a\nx: int = b\n", "assignment"), ["x: int = b -> pass"])
        self.assertEqual(swaps("x: int\n", "assignment"), [])

    def test_a_target_that_names_nothing_new_is_removed(self) -> None:
        self.assertEqual(swaps("a.b = 1\n", "assignment"), ["a.b = 1 -> pass"])
        self.assertEqual(swaps("a[0] = 1\n", "assignment"), ["a[0] = 1 -> pass"])

    def test_one_new_name_among_several_keeps_the_statement(self) -> None:
        self.assertEqual(swaps("x = 1\nx, y = a\n", "assignment"), [])

    def test_a_lambda_stays(self) -> None:
        self.assertEqual(swaps("a.b = lambda: 1\n", "assignment"), [])

    def test_arguments_and_global_names_are_already_declared(self) -> None:
        source = "def f(p, *q, r=1, **s):\n    p = 2\n    q = 3\n    r = 4\n    s = 5\n"
        self.assertEqual(len(swaps(source, "assignment")), 4)
        for word in ("global", "nonlocal"):
            source = f"def f():\n    {word} g\n    g = 2\n"
            self.assertEqual(swaps(source, "assignment"), ["g = 2 -> pass"], word)

    def test_a_name_is_bound_per_scope(self) -> None:
        for opening in ("def f():", "async def f():", "class C:"):
            source = f"x = 1\n{opening}\n    x = 2\n    x = 3\n"
            self.assertEqual(swaps(source, "assignment"), ["x = 3 -> pass"], opening)
        # What a function binds is unknown after it.
        source = "def f():\n    y = 1\ny = 2\n"
        self.assertEqual(swaps(source, "assignment"), [])
        source = "y = 0\nf = lambda y: 1\ny = 2\n"
        self.assertEqual(swaps(source, "assignment"), ["y = 2 -> pass"])


class LeftAlone(unittest.TestCase):
    def test_docstrings_and_lone_constants(self) -> None:
        self.assertEqual(swaps('"""Doc."""\ndef f():\n    """Doc."""\n    ...\n    1\n'), [])

    def test_annotations(self) -> None:
        source = "def f(a: 'T' = None) -> 'U':\n    b: 'V' = a\n"
        self.assertEqual(swaps(source, "string"), [])

    def test_what_only_a_type_checker_reads(self) -> None:
        source = "if TYPE_CHECKING:\n    x = 'a'\nelse:\n    x = 'b'\n"
        self.assertEqual(swaps(source), ["'b' -> \"\""])
        self.assertEqual(swaps("if typing.TYPE_CHECKING:\n    f('a')\n"), [])
        self.assertEqual(swaps("Mode = Literal['a']\nM = typing.Literal['b']\n"), [])
        self.assertEqual(swaps("x = t['b']\n", "string"), ["'b' -> \"\""])
        self.assertEqual(swaps("x = cast('int', v + 1)\n", "string"), [])
        self.assertEqual(swaps("x = cast('int', v + 1)\n", "arithmetic"), ["+ -> -"])
        self.assertEqual(swaps("x = b if TYPE_CHECKING else c\n", "condition"), [])
        self.assertEqual(swaps("[y for y in z if TYPE_CHECKING]\n", "condition"), [])

    def test_the_words_of_a_log_line(self) -> None:
        for call in (
            "log('a')",
            "logger.info('a', f'{b}')",
            "self._log.debug('a')",
            "log_error('a')",
            "Logger('x').warn('a')",
        ):
            with self.subTest(call=call):
                self.assertEqual(swaps(f"{call}\n", "string"), [])
                self.assertEqual(swaps(f"{call}\n", "statement"), [f"{call} -> pass"])

    def test_wording_stops_with_the_log_call(self) -> None:
        self.assertEqual(swaps("log('a')\nf('b')\n", "string"), ["'b' -> \"\""])
        self.assertEqual(swaps("say('a')\n", "string"), ["'a' -> \"\""])

    def test_nothing_is_replaced_by_itself(self) -> None:
        self.assertEqual(swaps('f("")\n', "string"), ['"" -> "mutated"'])


class Places(unittest.TestCase):
    def test_offsets_count_utf16_units_past_a_wide_character(self) -> None:
        source = "# é€\nx = '𝄞' + a  # 𝄞\ny = a - 1\n"
        utf16 = source.encode("utf-16-le")
        found = list_mutants(source)
        self.assertGreater(len(found), 3)
        for mutant in found:
            cut = utf16[mutant["start"] * 2 : mutant["end"] * 2].decode("utf-16-le")
            self.assertEqual(cut, mutant["original"])

    def test_lines_start_and_end(self) -> None:
        [outer] = [
            m
            for m in list_mutants("x = f(\n    a,\n)\nx = f(\n    b,\n)\n")
            if m["operator"] == "assignment"
        ]
        self.assertEqual((outer["line"], outer["endLine"]), (4, 6))

    def test_mutants_come_in_source_order_the_widest_first(self) -> None:
        found = swaps("def f():\n    return 1 + 2\n")
        self.assertEqual(found, ["1 + 2 -> None", "1 -> 2", "+ -> -", "2 -> 3"])

    def span_of(self, source: str, original: str) -> list[int]:
        [span] = [m["span"] for m in list_mutants(source) if m["original"] == original]
        return span

    def test_a_mutant_carries_the_lines_of_its_statement(self) -> None:
        self.assertEqual(self.span_of("f(\n    1,\n)\n", "1"), [1, 3])
        self.assertEqual(self.span_of("if a > 1:\n    b()\n", "1"), [1, 1])
        self.assertEqual(self.span_of("if (\n    a > 1\n):\n    b()\n", "1"), [1, 3])
        self.assertEqual(self.span_of("@d(1)\ndef f():\n    pass\n", "1"), [1, 2])
        self.assertEqual(self.span_of("def f(\n    a=1,\n):\n    pass\n", "1"), [1, 3])
        self.assertEqual(self.span_of("try:\n    f(1)\nexcept E:\n    pass\n", "1"), [2, 2])
        self.assertEqual(self.span_of("if a: f(1)\n", "1"), [1, 1])

    def test_a_match_and_its_cases_carry_their_heads(self) -> None:
        source = "match f(\n    1\n):\n    case 2:\n        g()\n"
        self.assertEqual(self.span_of(source, "1"), [1, 3])
        self.assertEqual(self.span_of(source, "2"), [4, 4])
        source = "match a:\n    case 2 if (\n        b == 3\n    ):\n        g()\n"
        self.assertEqual(self.span_of(source, "3"), [2, 4])
        self.assertEqual(self.span_of("match f(1):\n    case _: pass\n", "1"), [1, 1])
        self.assertEqual(self.span_of("match a:\n    case 2: pass\n", "2"), [2, 2])

    def test_a_definition_carries_the_lines_reading_its_name(self) -> None:
        source = (
            "def f(a=1):\n    return 7\nclass C(m=5):\n    y = 2\n"
            "X = 3\nZ: int = 4\nf()\nC.y\nX + Z\nf\n"
        )

        def uses(original: str) -> list[int]:
            [found] = [
                m["uses"]
                for m in list_mutants(source)
                if m["original"] == original and m["operator"] == "number"
            ]
            return found

        self.assertEqual(uses("1"), [7, 10])
        self.assertEqual(uses("5"), [8])
        self.assertEqual(uses("2"), [8])
        self.assertEqual(uses("3"), [9])
        self.assertEqual(uses("4"), [9])
        # A statement inside the function defines no name.
        self.assertEqual(uses("7"), [])


class Boundaries(unittest.TestCase):
    def test_an_operator_against_its_operand_or_under_a_comment(self) -> None:
        self.assertEqual(swaps("f(a==b)\n", "comparison"), ["== -> !="])
        self.assertEqual(swaps("f(a  # == c\n    == b)\n", "comparison"), ["== -> !="])

    def test_the_first_character_beyond_the_basic_plane_counts_twice(self) -> None:
        for character, units in (("\uffff", 1), ("\U00010000", 2)):
            with self.subTest(units=units):
                [mutant] = list_mutants(f"x = a  # {character}\ny = 1\n")
                self.assertEqual(mutant["start"], len("x = a  # \ny = ") + units)

    def test_a_header_ends_before_its_body_however_long(self) -> None:
        [mutant] = [
            m for m in list_mutants("if a > 1:\n    f(b,\n      c)\n") if m["original"] == "1"
        ]
        self.assertEqual(mutant["span"], [1, 1])

    def test_generic_bounds_are_read_by_a_type_checker_only(self) -> None:
        self.assertEqual(swaps("def f[T: 'str'](a):\n    pass\n"), [])

    def test_a_qualified_cast_keeps_its_type_name(self) -> None:
        self.assertEqual(swaps("x = typing.cast('int', v)\n", "string"), [])

    def test_reading_or_annotating_a_name_is_not_assigning_it(self) -> None:
        self.assertEqual(swaps("f(x)\nx = 2\n", "assignment"), [])
        self.assertEqual(swaps("x = 1\nx: int\n", "assignment"), [])

    def test_a_power_assignment_has_no_arithmetic_counterpart(self) -> None:
        self.assertEqual(swaps("x **= 2\n", "arithmetic"), [])

    def test_importing_the_module_reads_and_writes_nothing(self) -> None:
        done = subprocess.run(
            [sys.executable, "-c", "import python_mutants"],
            cwd=TOOL,
            input=b"x = 1\n",
            capture_output=True,
            check=True,
        )
        self.assertEqual(done.stdout, b"")


class Command(unittest.TestCase):
    def test_it_reads_utf8_on_standard_input_and_writes_json(self) -> None:
        done = subprocess.run(
            [sys.executable, "-I", str(TOOL / "python_mutants.py")],
            input="x = 'é' + a\n".encode(),
            capture_output=True,
            check=True,
        )
        found = json.load(io.BytesIO(done.stdout))
        self.assertEqual([m["original"] for m in found], ["'é'", "+"])

    def test_a_source_that_does_not_parse_fails(self) -> None:
        with self.assertRaises(SyntaxError):
            list_mutants("x =\n")


if __name__ == "__main__":
    unittest.main()
