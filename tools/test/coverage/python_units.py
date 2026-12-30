# tools/test/coverage/python_units.py

"""
==============================================================================
MODULE: Units of the Python Sources
DESCRIPTION:
Lists, as JSON, what of each Python source named on the standard input a test can
execute: its lines, its functions and its branches.

FEATURES & RATIONALE:
1. A line counts when a statement begins on it and the interpreter reports it: a
   docstring, a declaration and a jump the compiler removed report nothing.
2. A branch is told by the first line of what it leads to: the body and the
   « else » of a condition, of a loop and of a « try », each « except » and each
   case. An « if » without « else » is not told apart: the recorder keeps lines.
==============================================================================
"""

from __future__ import annotations

import ast
import json
import sys
from pathlib import Path
from types import CodeType

FUNCTIONS = (ast.FunctionDef, ast.AsyncFunctionDef)
SILENT = (*FUNCTIONS, ast.ClassDef, ast.Global, ast.Nonlocal)


def reported_lines(code: CodeType) -> set[int]:
    """The lines the interpreter reports for a code object and those inside it."""
    lines = {line for _, _, line in code.co_lines() if line}
    for constant in code.co_consts:
        if isinstance(constant, CodeType):
            lines |= reported_lines(constant)
    return lines


def is_text(node: ast.stmt) -> bool:
    """Whether a statement is only a value, such as a docstring."""
    return isinstance(node, ast.Expr) and isinstance(node.value, ast.Constant)


def blocks_of(node: ast.AST) -> list[list[ast.stmt]]:
    """The blocks a node may or may not enter."""
    if isinstance(node, (ast.If, ast.For, ast.AsyncFor, ast.While)):
        return [node.body, node.orelse]
    if isinstance(node, ast.Try):
        return [*(handler.body for handler in node.handlers), node.orelse]
    if isinstance(node, ast.Match):
        return [case.body for case in node.cases]
    return []


def units(source: str) -> dict[str, list]:
    """The units of one source, each with its line first."""
    tree = ast.parse(source)
    reported = reported_lines(compile(source, "source", "exec", dont_inherit=True))
    lines: set[int] = set()
    functions = []
    branches = []
    for node in ast.walk(tree):
        if isinstance(node, ast.stmt) and not isinstance(node, SILENT) and not is_text(node):
            lines.add(node.lineno)
        if isinstance(node, FUNCTIONS):
            body = [statement for statement in node.body if not is_text(statement)]
            inside = sorted(
                {part.lineno for item in body for part in ast.walk(item) if hasattr(part, "lineno")}
                & reported
            )
            if inside:
                functions.append([node.lineno, inside, node.name])
        for block in filter(None, blocks_of(node)):
            first = min(
                (
                    part.lineno
                    for part in ast.walk(block[0])
                    if getattr(part, "lineno", 0) in reported
                ),
                default=0,
            )
            if first:
                branches.append([node.lineno, first])
    return {"lines": sorted(lines & reported), "functions": functions, "branches": branches}


if __name__ == "__main__":
    names = sys.stdin.read().split("\0")
    json.dump(
        {name: units(Path(name).read_text(encoding="utf-8")) for name in names if name}, sys.stdout
    )
