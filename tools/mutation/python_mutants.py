# tools/mutation/python_mutants.py

"""
==============================================================================
MODULE: Python Mutation Operators
DESCRIPTION:
Reads one Python source on standard input and prints, as JSON, every mutant of
it: one replaced range, its lines and the operator that made it.

FEATURES & RATIONALE:
1. The operators are those of the Lua and AutoHotkey lists (mutants.cjs),
   found on Python's own syntax tree, so a string, a comment or an f-string
   never misleads them.
2. What a program does not do is left alone: docstrings, type annotations and
   the words of a log line. The call writing the line is still removed.
3. Offsets count UTF-16 units, since the JavaScript side cuts the text.
4. A mutant carries the lines of the statement holding it: the interpreter
   reports a multi-line statement at some of its lines only. One that defines a
   name carries the lines reading that name too: its tests are found there.
==============================================================================
"""

from __future__ import annotations

import ast
import bisect
import io
import json
import re
import sys
import tokenize
from itertools import pairwise

COMPARISONS = {
    "<": ["<=", ">="],
    ">": [">=", "<="],
    "<=": ["<", ">"],
    ">=": [">", "<"],
    "==": ["!="],
    "!=": ["=="],
    "is": ["is not"],
    "is not": ["is"],
    "in": ["not in"],
    "not in": ["in"],
}
ARITHMETIC = {"+": "-", "-": "+", "*": "/", "/": "*", "%": "*", "//": "*"}
LOGIC = {"and": "or", "or": "and"}
LOGGER = re.compile(r"(?:logger|log|_?log(?:ger)?_?\w*)", re.IGNORECASE)
# Read by a type checker, never by the program.
TYPING_FIELDS = {"annotation", "returns", "type_params", "type_comment"}
TYPING_FLAG = "TYPE_CHECKING"
SCOPES = (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef, ast.Lambda)


class Source:
    """The text, with the conversions between its three ways to count columns."""

    def __init__(self, text: str) -> None:
        self.text = text
        self.lines = text.split("\n")
        self.starts = [0]
        for line in self.lines:
            self.starts.append(self.starts[-1] + len(line) + 1)
        self.tokens = [
            (self.starts[token.start[0] - 1] + token.start[1], token.string)
            for token in tokenize.generate_tokens(io.StringIO(text).readline)
            if token.type in (tokenize.OP, tokenize.NAME)
        ]
        self.wide = [index for index, character in enumerate(text) if ord(character) > 0xFFFF]

    def offset(self, line: int, column: int) -> int:
        """The character offset of a syntax tree position (UTF-8 columns)."""
        prefix = self.lines[line - 1].encode("utf-8")[:column]
        return self.starts[line - 1] + len(prefix.decode("utf-8"))

    def range_of(self, node: ast.AST) -> tuple[int, int]:
        """The character range of a node."""
        return (
            self.offset(node.lineno, node.col_offset),
            self.offset(node.end_lineno, node.end_col_offset),
        )

    def words(self, start: int, end: int) -> list[tuple[int, str]]:
        """The operators and names between two offsets, parentheses left out."""
        first = bisect.bisect_left(self.tokens, (start, ""))
        last = bisect.bisect_left(self.tokens, (end, ""))
        return [token for token in self.tokens[first:last] if token[1] not in "()"]

    def line_of(self, offset: int) -> int:
        """The line holding an offset."""
        return bisect.bisect_right(self.starts, offset)

    def utf16(self, offset: int) -> int:
        """The same offset in UTF-16 units."""
        return offset + bisect.bisect_left(self.wide, offset)


def header_lines(node: ast.AST) -> tuple[int, int]:
    """The lines a statement runs itself, without the statements it contains."""
    decorators = [item.lineno for item in getattr(node, "decorator_list", [])]
    first = min([node.lineno, *decorators])
    body = getattr(node, "body", None)
    if isinstance(node, ast.Match):
        return first, max(first, node.cases[0].pattern.lineno - 1)
    if isinstance(body, list):
        return first, max(node.lineno, header_lines(body[0])[0] - 1)
    return first, node.end_lineno


def lines_reading(tree: ast.AST) -> dict[str, set[int]]:
    """The lines that read each name, as a variable or as a member."""
    lines: dict[str, set[int]] = {}
    for node in ast.walk(tree):
        if isinstance(node, (ast.Name, ast.Attribute)) and isinstance(node.ctx, ast.Load):
            name = node.id if isinstance(node, ast.Name) else node.attr
            lines.setdefault(name, set()).add(node.lineno)
    return lines


def names_defined(node: ast.stmt) -> list[str]:
    """The names a statement defines."""
    if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
        return [node.name]
    targets = node.targets if isinstance(node, ast.Assign) else [getattr(node, "target", node)]
    return [item.id for item in targets if isinstance(item, ast.Name)]


def names_called(node: ast.AST) -> list[str]:
    """Every name of a call chain such as ``a.b(...).c``."""
    names = []
    while not isinstance(node, ast.Name):
        if isinstance(node, ast.Attribute):
            names.append(node.attr)
            node = node.value
        elif isinstance(node, ast.Call):
            node = node.func
        else:
            return names
    return [*names, node.id]


def is_plain(node: ast.AST) -> bool:
    """Whether a returned value is already nothing, or a boolean mutated as such."""
    return isinstance(node, ast.Constant) and (
        isinstance(node.value, bool) or node.value in (None, "")
    )


class Finder:
    """Walks the syntax tree and records the mutants."""

    def __init__(self, text: str) -> None:
        self.source = Source(text)
        self.tree = ast.parse(text)
        self.reading = lines_reading(self.tree)
        self.uses: list[int] = []
        self.found: dict[tuple[int, int, str], dict] = {}
        self.span = (1, 1)
        self.logging = False
        self.bound: set[str] = set()

    def add(self, start: int, end: int, replacement: str, operator: str) -> None:
        """Records one replaced range."""
        original = self.source.text[start:end]
        if original == replacement:
            return
        self.found.setdefault(
            (start, end, replacement),
            {
                "start": self.source.utf16(start),
                "end": self.source.utf16(end),
                "line": self.source.line_of(start),
                "endLine": self.source.line_of(end),
                "span": list(self.span),
                "uses": self.uses,
                "original": original,
                "replacement": replacement,
                "operator": operator,
            },
        )

    def add_node(self, node: ast.AST, replacement: str, operator: str) -> None:
        """Records a whole node replaced."""
        self.add(*self.source.range_of(node), replacement, operator)

    def between(self, left: ast.AST, right: ast.AST) -> tuple[int, int, str]:
        """The operator written between two operands."""
        words = self.source.words(self.source.range_of(left)[1], self.source.range_of(right)[0])
        start = words[0][0]
        end = words[-1][0] + len(words[-1][1])
        return start, end, " ".join(word for _, word in words)

    def visit(self, node: ast.AST) -> None:
        """Records the mutants of a node, then those of what it contains."""
        if isinstance(node, ast.Expr) and isinstance(node.value, ast.Constant):
            return
        outer = (self.span, self.logging, self.uses, self.bound)
        if isinstance(node, ast.stmt):
            self.span = header_lines(node)
            read = [self.reading.get(name, set()) for name in names_defined(node)]
            self.uses = sorted(set().union(*read))
        elif isinstance(node, ast.match_case):
            first = node.pattern.lineno
            self.span = (first, max(first, node.body[0].lineno - 1))
        operator = getattr(self, f"on_{type(node).__name__.lower()}", None)
        if operator:
            operator(node)
        if isinstance(node, SCOPES):
            self.bound = set()
        for child in self.children(node):
            self.visit(child)
        self.span, self.logging, self.uses, self.bound = outer

    def children(self, node: ast.AST) -> list[ast.AST]:
        """What a node contains, without what only a type checker reads."""
        if isinstance(node, ast.If) and TYPING_FLAG in names_called(node.test):
            return node.orelse
        if isinstance(node, ast.Subscript) and "Literal" in names_called(node.value):
            return []
        if isinstance(node, ast.Call) and names_called(node.func)[:1] == ["cast"]:
            return node.args[1:]
        found = []
        for name, value in ast.iter_fields(node):
            if name in TYPING_FIELDS:
                continue
            items = value if isinstance(value, list) else [value]
            found += [item for item in items if isinstance(item, ast.AST)]
        if isinstance(node, ast.JoinedStr):
            # The words of an f-string change with the whole string.
            return [item for item in found if not isinstance(item, ast.Constant)]
        return found

    def on_compare(self, node: ast.Compare) -> None:
        operands = [node.left, *node.comparators]
        for left, right in pairwise(operands):
            start, end, text = self.between(left, right)
            for swap in COMPARISONS[text]:
                self.add(start, end, swap, "comparison")

    def on_boolop(self, node: ast.BoolOp) -> None:
        for left, right in pairwise(node.values):
            start, end, text = self.between(left, right)
            self.add(start, end, LOGIC[text], "logic")

    def on_binop(self, node: ast.BinOp) -> None:
        start, end, text = self.between(node.left, node.right)
        if text in ARITHMETIC:
            self.add(start, end, ARITHMETIC[text], "arithmetic")

    def on_name(self, node: ast.Name) -> None:
        if isinstance(node.ctx, ast.Store):
            self.bound.add(node.id)

    def on_arg(self, node: ast.arg) -> None:
        self.bound.add(node.arg)

    def on_global(self, node: ast.Global | ast.Nonlocal) -> None:
        self.bound.update(node.names)

    on_nonlocal = on_global

    def assigned(self, node: ast.stmt, targets: list[ast.expr]) -> None:
        """Removes an assignment; the first one of a name stays, since it declares it."""
        names = {
            item.id
            for target in targets
            for item in ast.walk(target)
            if isinstance(item, ast.Name) and isinstance(item.ctx, ast.Store)
        }
        # Without its function, every call of the name would fail.
        if names <= self.bound and not isinstance(node.value, ast.Lambda):
            self.add_node(node, "pass", "assignment")

    def on_assign(self, node: ast.Assign) -> None:
        self.assigned(node, node.targets)

    def on_annassign(self, node: ast.AnnAssign) -> None:
        if node.value:
            self.assigned(node, [node.target])

    def on_augassign(self, node: ast.AugAssign) -> None:
        self.add_node(node, "pass", "assignment")
        start, end, text = self.between(node.target, node.value)
        if text[:-1] in ARITHMETIC:
            self.add(start, end, ARITHMETIC[text[:-1]] + "=", "arithmetic")

    def on_unaryop(self, node: ast.UnaryOp) -> None:
        start = self.source.range_of(node)[0]
        if isinstance(node.op, ast.USub):
            self.add(start, start + len("-"), "", "sign")
        elif isinstance(node.op, ast.Not):
            self.add(start, start + len("not"), "", "negation")

    def on_constant(self, node: ast.Constant) -> None:
        value = node.value
        if isinstance(value, bool):
            self.add_node(node, str(not value), "boolean")
        elif isinstance(value, (int, float)):
            self.add_node(node, repr(value + 1), "number")
        elif isinstance(value, (str, bytes)) and not self.logging:
            prefix = "b" if isinstance(value, bytes) else ""
            self.add_node(node, prefix + ('""' if value else '"mutated"'), "string")

    def on_joinedstr(self, node: ast.JoinedStr) -> None:
        # A format specification is an f-string of its own, without quotes.
        if not self.logging and self.source.text[self.source.range_of(node)[0]] in "fFrR":
            self.add_node(node, '""', "string")

    def on_call(self, node: ast.Call) -> None:
        if any(LOGGER.fullmatch(name) for name in names_called(node.func)):
            self.logging = True

    def force(self, test: ast.AST, forced: tuple[str, ...] = ("True", "False")) -> None:
        """Forces a whole condition."""
        if TYPING_FLAG in names_called(test):
            return
        for value in forced:
            self.add_node(test, value, "condition")

    def on_if(self, node: ast.If) -> None:
        self.force(node.test)

    def on_ifexp(self, node: ast.IfExp) -> None:
        self.force(node.test)

    def on_while(self, node: ast.While) -> None:
        # Forced to true, a loop never ends.
        self.force(node.test, ("False",))

    def on_comprehension(self, node: ast.comprehension) -> None:
        for test in node.ifs:
            self.force(test)

    def on_match_case(self, node: ast.match_case) -> None:
        if node.guard:
            self.force(node.guard)

    def on_return(self, node: ast.Return) -> None:
        if node.value and not is_plain(node.value):
            self.add_node(node.value, "None", "return")

    def on_expr(self, node: ast.Expr) -> None:
        called = node.value.value if isinstance(node.value, ast.Await) else node.value
        if isinstance(called, ast.Call):
            self.add_node(node, "pass", "statement")


def list_mutants(text: str) -> list[dict]:
    """Every mutant of a source, in its order."""
    finder = Finder(text)
    finder.visit(finder.tree)
    return sorted(finder.found.values(), key=lambda mutant: (mutant["start"], -mutant["end"]))


if __name__ == "__main__":
    json.dump(list_mutants(sys.stdin.buffer.read().decode("utf-8")), sys.stdout)
