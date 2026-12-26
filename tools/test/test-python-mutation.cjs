// tools/test/test-python-mutation.cjs

/**
 * ==============================================================================
 * MODULE: Python Mutation Lane Contract
 * DESCRIPTION:
 * Pins the mutants listed for a Python source, then runs the lane on a small
 * tree whose verdicts are known.
 *
 * FEATURES & RATIONALE:
 * 1. A mutant list that loses an operator would let a module reach 100 % by
 *    testing less, so every operator and everything left alone is pinned.
 * 2. The small tree holds each way a test reaches Python code: a unittest
 *    case, a plain script, an isolated interpreter running a copy, a Node
 *    check. Losing one would report a tested line as uncovered.
 * 3. A test that only reads the source must kill nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { applyMutant, listMutants } = require('../mutation/mutants.cjs');
const { openPythonLane } = require('../mutation/python-lane.cjs');
const { checkCommand } = require('./lib/mutation-command-cases.cjs');

/** The mutated sources of one text, as « original -> replacement ». */
const swaps = (source) =>
	listMutants(source, 'python').map(({ original, replacement }) => `${original} -> ${replacement}`);

/** Joins the lines of a source. */
const text = (...lines) => `${lines.join('\n')}\n`;

assert.deepEqual(
	swaps(
		text(
			'"""A docstring: a == b."""',
			'from typing import TYPE_CHECKING, Literal, cast',
			'if TYPE_CHECKING:',
			'\timport other',
			'Mode = Literal["a"]',
			'def f(a: "int", b=2) -> "str":',
			'\t"""Another."""',
			'\tlogger.info("wording %s", 5)',
			'\tif 0 < a <= b and not (b):  # 3 > 4',
			'\t\treturn f"é𝄞{a - 1}" "x"',
			'\tb += -1',
			'\twhile a is not None:',
			'\t\ta.run(b"", True)',
			'\treturn cast("int", [n for n in a if n not in b])'
		)
	),
	[
		'2 -> 3',
		'logger.info("wording %s", 5) -> pass',
		'5 -> 6',
		'0 < a <= b and not (b) -> True',
		'0 < a <= b and not (b) -> False',
		'0 -> 1',
		'< -> <=',
		'< -> >=',
		'<= -> <',
		'<= -> >',
		'and -> or',
		'not -> ',
		'f"é𝄞{a - 1}" "x" -> None',
		'f"é𝄞{a - 1}" "x" -> ""',
		'- -> +',
		'1 -> 2',
		'b += -1 -> pass',
		'+= -> -=',
		'- -> ',
		'1 -> 2',
		'a is not None -> False',
		'is not -> is',
		'a.run(b"", True) -> pass',
		'b"" -> b"mutated"',
		'True -> False',
		'cast("int", [n for n in a if n not in b]) -> None',
		'n not in b -> True',
		'n not in b -> False',
		'not in -> in'
	]
);

// An assignment is removed; the first one of a name stays, since it declares it.
const assignments = text(
	'A = 1',
	'def f(a):',
	'\tglobal A',
	'\tb = a',
	'\tb, a = a, b',
	'\tA = b',
	'\ta.c: int = b',
	'\td: int',
	'\ta[b] = b',
	'\tb = lambda: a'
);
assert.deepEqual(
	swaps(assignments).filter((swap) => swap.endsWith('pass')),
	['b, a = a, b -> pass', 'A = b -> pass', 'a.c: int = b -> pass', 'a[b] = b -> pass']
);

const wide = 'a = "𝄞" + b\n';
const [plus] = listMutants(wide, 'python').filter(({ operator }) => operator === 'arithmetic');
assert.equal(applyMutant(wide, plus), 'a = "𝄞" - b\n', 'offsets count UTF-16 units');

const SOURCE = text(
	'import sys',
	'LIMIT = 10',
	'def by_case(a):',
	'\treturn a + 1',
	'def by_script(a):',
	'\treturn a + 2',
	'def by_command(a):',
	'\treturn a + 3',
	'def by_check(a):',
	'\treturn a + 4',
	'def weak(a):',
	'\treturn a + 5',
	'def unused(a):',
	'\treturn a + 6',
	'def endless(a):',
	'\twhile a < LIMIT:',
	'\t\ta += 7',
	'\treturn a',
	'if __name__ == "__main__":',
	'\tprint({"command": by_command, "check": by_check}[sys.argv[1]](1))'
);
const TREE = {
	'shop.py': SOURCE,
	'test_case.py': text(
		'import pathlib, shutil, subprocess, sys, tempfile, unittest',
		'import shop',
		'class Case(unittest.TestCase):',
		'\tdef test_case(self):',
		'\t\tself.assertEqual(shop.by_case(1), 2)',
		'\tdef test_weak(self):',
		'\t\tshop.weak(1)',
		'\tdef test_endless(self):',
		'\t\tself.assertGreater(shop.endless(0), 9)',
		'\tdef test_command(self):',
		'\t\twith tempfile.TemporaryDirectory() as folder:',
		'\t\t\tcopy = shutil.copy(shop.__file__, pathlib.Path(folder) / "copy.py")',
		'\t\t\tcommand = [sys.executable, "-I", str(copy), "command"]',
		'\t\t\tself.assertEqual(subprocess.check_output(command, env={}), b"4\\n")',
		'\tdef test_text(self):',
		'\t\tshop.weak(1)',
		`\t\tself.assertEqual(len(pathlib.Path(shop.__file__).read_text()), ${SOURCE.length})`,
		'\tdef test_red(self):',
		'\t\tshop.unused(1)',
		'\t\tself.fail("red without any mutant")'
	),
	'test_script.py': text(
		'import shop',
		'if __name__ == "__main__":',
		'\traise SystemExit(shop.by_script(1) != 3)'
	),
	'check_test.cjs': text(
		"const { execFileSync } = require('node:child_process');",
		"const output = execFileSync('python3', ['shop.py', 'check'], { encoding: 'utf8' });",
		"process.exit(output.trim() === '5' ? 0 : 1);"
	)
};

/** Judges the mutant that replaces a text of the source once, in the lane's own sandbox. */
async function verdict(lane, root, original, replacement) {
	const start = SOURCE.indexOf(original);
	const found = listMutants(SOURCE, 'python').find(
		(entry) => entry.start >= start && entry.replacement === replacement
	);
	const mutant = { ...found, paths: ['shop.py'], source: SOURCE };
	const tests = lane.select(mutant.paths, mutant);
	if (tests.length === 0) return 'uncovered';
	const file = path.join(root, 'shop.py');
	fs.writeFileSync(file, applyMutant(SOURCE, mutant));
	try {
		const { state, tests: judged } = await lane.judge(0, tests, undefined, mutant);
		return state === 'survived' ? state : `${state} by ${judged}`;
	} finally {
		fs.writeFileSync(file, SOURCE);
	}
}

/** Runs the lane on the small tree. */
async function main() {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-python-mutation-'));
	const root = path.join(base, 'w0');
	fs.mkdirSync(root);
	for (const [name, content] of Object.entries(TREE))
		fs.writeFileSync(path.join(root, name), content);
	const entries = new Map();
	const options = {
		tests: () => true,
		files: Object.keys(TREE),
		roots: [root],
		tree: root,
		cache: { get: (key) => entries.get(key), set: (key, value) => entries.set(key, value) },
		each: async (items, job) => {
			for (const item of items) await job(item, 0);
		}
	};
	let lane;
	try {
		lane = await openPythonLane(options);
		const expected = [
			['a + 1', '-', 'killed by test_case.py'],
			['a + 2', '-', 'killed by test_script.py'],
			['a + 3', '-', 'killed by test_case.py'],
			['a + 4', '-', 'killed by check_test.cjs'],
			['a + 5', '-', 'survived'],
			['a + 6', '-', 'uncovered'],
			['a += 7', '-=', 'timeout by test_case.py'],
			['a < LIMIT', 'False', 'killed by test_case.py'],
			['10', '11', 'survived']
		];
		for (const [original, replacement, state] of expected)
			assert.equal(
				await verdict(lane, root, original, replacement),
				state,
				`${original} -> ${replacement}`
			);
	} finally {
		lane?.dispose();
		fs.rmSync(base, { recursive: true, force: true });
	}
	checkCommand();
	console.log('[OK] Python mutation: operators pinned, verdicts of every kind of test exact.');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
