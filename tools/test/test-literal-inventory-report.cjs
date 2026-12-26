// tools/test/test-literal-inventory-report.cjs

/**
 * ==============================================================================
 * MODULE: Shared Literal Inventory Report Test
 * DESCRIPTION:
 * Runs each command line of the Rule A inventory on a planted checkout: the
 * summary it prints, the appendices `--write` leaves and the gates it lists.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const Inventory = require('../audit/shared-literal-inventory.cjs');
const { BASE, fn, table, words, plant, output } = require('./lib/literal-inventory-fixture.cjs');
const { rel } = require('../lib/repo-paths.cjs');
const { HOMES, ROWS, DUPLICATES, GATES } = require('./lib/literal-inventory-expected.cjs');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');

const OUT_DIR = Inventory.OUT_DIR;

/** A checkout with one copy of each sort, two gates' worth of files and a package. */
function plantReport(repo) {
	const data = table('DATA', words('k', 8));
	plant(repo, {
		'macos/core/logic.lua': fn('same', words('s', 4)) + data,
		'linux/core/logic.lua': fn('same', words('s', 4)) + data,
		'macos/core/q.lua': 'ODD_FILE = "a|b.json"\nTABBED_FILE = "a\tb.json"\n',
		'linux/core/q.lua': 'ODD_FILE = "c.json"\n'
	});
	repo.write('package.json', '{}');
	repo.write(`${rel('tools.test')}/features/x/suite.json`, '{}');
	repo.write(`${rel('tools.test')}/test-a-parity.cjs`, '/** MODULE: Parity held\n */\n');
}

/** What each command line prints, and the appendices `--write` leaves. */
function report(repo) {
	plantReport(repo);
	const folder = `${OUT_DIR}/`;
	const summary = output(Inventory, repo, []);
	assert.deepEqual(summary, [
		'7 production driver files scanned, 29 item(s)',
		'  linux: duration 2, color 1, limit 1, path_name 1',
		'  macos: duration 4, limit 1, path_name 4, enum_name 1, timer_literal 3',
		'  windows: duration 3, limit 1, color 2, timer_literal 3',
		'  macos+linux: lua_function 1, lua_table 1',
		'  names declared on two or more drivers: 5 (4 with different values)'
	]);
	assert.equal(repo.has(`${folder}rule-a-inventory.tsv`), false, 'a summary writes nothing');
	assert.deepEqual(
		JSON.parse(output(Inventory, repo, ['--json']).join('')),
		Inventory.counts(Inventory.inventory(repo.root))
	);

	const written = output(Inventory, repo, ['--write']);
	assert.deepEqual(written.slice(summary.length), [
		`wrote ${folder}rule-a-inventory.tsv`,
		`wrote ${folder}rule-a-duplicates.md`,
		`wrote ${folder}rule-a-gates.md`,
		'1 gates; not in CI: test-a-parity.cjs'
	]);
	const rows = ROWS.map(([file, line, kind, name, value, proposed]) => {
		const [home, mechanism] = HOMES[kind];
		return [file, line, kind, name, value, home, proposed, mechanism].join('\t');
	});
	const header = 'file\tline\tkind\tname\tvalue\tproposed_home\tproposed_name\tmechanism';
	assert.equal(repo.read(`${folder}rule-a-inventory.tsv`), [header, ...rows, ''].join('\n'));
	// Both Markdown appendices come out as the repository formats them.
	assert.equal(repo.read(`${folder}rule-a-duplicates.md`), `${DUPLICATES.join('\n')}\n`);
	assert.equal(repo.read(`${folder}rule-a-gates.md`), `${GATES.join('\n')}\n`);
}

/** A table cell shows four values, and the report the 150 surest pairs. */
function limits(repo) {
	const pairs = (count) =>
		words('pair', count)
			.map((name) => fn(name, words(name, 4)))
			.join('');
	const many = Object.fromEntries(
		['windows/core/v.ahk', 'macos/core/v.lua', 'linux/core/v.lua'].map((file, i) => [
			file,
			`MANY_MS ${file.endsWith('ahk') ? ':=' : '='} ${i + 1}\nMANY_MS ${file.endsWith('ahk') ? ':=' : '='} ${i + 4}\n`
		])
	);
	plant(repo, { ...many, 'macos/core/p.lua': pairs(150), 'linux/core/p.lua': pairs(150) });
	repo.write('package.json', '{}');
	repo.write(`${rel('tools.test')}/features/x/suite.json`, '{}');
	const file = `${OUT_DIR}/rule-a-duplicates.md`;
	output(Inventory, repo, ['--write']);
	assert.match(repo.read(file), /\| `3`, `6`, `2`, `5` \*\*\(divergent\)\*\* +\|/);
	assert.equal(repo.read(file).match(/`pair\d+` `macos/g).length, 150);
	assert.doesNotMatch(repo.read(file), /more pairs/);
	repo.write(`${BASE}/macos/core/p.lua`, pairs(151));
	repo.write(`${BASE}/linux/core/p.lua`, pairs(151));
	output(Inventory, repo, ['--write']);
	assert.equal(repo.read(file).match(/`pair\d+` `macos/g).length, 150);
	assert.match(repo.read(file), /\|\n\n1 more pairs in rule-a-inventory\.tsv\.\n$/);
	// Within a file the rows follow its lines, whichever detector found them.
	repo.write(`${BASE}/windows/core/late.ahk`, 'Sleep(40)\nLATE_MS := 5\n');
	repo.git('add', '-A');
	output(Inventory, repo, ['--write']);
	const rows = repo.read(`${OUT_DIR}/rule-a-inventory.tsv`).split('\n');
	assert.deepEqual(
		rows.filter((row) => row.includes('late.ahk')).map((row) => row.split('\t')[1]),
		['1', '2']
	);
}

/** Which test files are listed as gates, how strict each is and what runs it. */
function gates(repo) {
	plant(repo);
	const test = rel('tools.test');
	const gate = (name, text) => repo.write(`${test}/${name}`, text);
	gate(
		'test-a-parity.cjs',
		"/** MODULE: Parity | held\n */\nread('a-baseline.json'); read(\"b-ledger.json\"); read('a-baseline.json');\n"
	);
	repo.write(`${test}/a-baseline.json`, '[1, 2]');
	repo.write(
		`${rel('tools.lint')}/b-ledger.json`,
		'{"_comment": "x", "one": {"entries": [1, 2, 3]}, "two": 7, "three": {}}'
	);
	gate('test-b-shared.cjs', 'const BASELINE_ROWS = 4;\n');
	gate('test-c-tree.cjs', "read('gone-baseline.json');\n");
	gate('test-d-locale.cjs', "read('e-baseline.json');\n");
	repo.write(`${test}/e-baseline.json`, '[1]');
	gate('test-e-vectors.cjs', '');
	// An array baseline counts its elements, whatever they hold.
	gate('test-f-tree.cjs', "read('f-baseline.json');\n");
	repo.write(`${test}/f-baseline.json`, '[{"entries": [1, 2, 3]}, 4]');
	gate('test-unrelated.cjs', '');
	gate('helper-shared.cjs', '');
	gate('test-shared.txt', '');
	repo.write(
		'package.json',
		JSON.stringify({
			scripts: { a: `node ${test}/test-b-shared.cjs`, b: `node ${test}/test-a-parity.cjs` }
		})
	);
	repo.write(`${test}/features/x/suite.json`, `"${test}/test-a-parity.cjs"`);
	repo.write(`${test}/features/y/suite.json`, `"${test}/test-e-vectors.cjs"`);
	repo.write(`${test}/features/z/notes.json`, `"${test}/test-c-tree.cjs"`);
	const rows = Inventory.gateInventory(repo.root);
	assert.deepEqual(
		rows.map((r) => [r.name, r.desc, r.strictness, r.in_ci, r.in_package]),
		[
			['test-a-parity.cjs', 'Parity | held', 'baseline (7 entries)', true, true],
			['test-b-shared.cjs', '', 'numeric ratchet', false, true],
			['test-c-tree.cjs', '', 'baseline (0 entries)', false, false],
			['test-d-locale.cjs', '', 'baseline (1 entry)', false, false],
			['test-e-vectors.cjs', '', 'strict', true, false],
			['test-f-tree.cjs', '', 'baseline (2 entries)', false, false]
		]
	);
	const written = output(Inventory, repo, ['--write']);
	assert.equal(
		written.at(-1),
		'6 gates; not in CI: test-b-shared.cjs, test-c-tree.cjs, test-d-locale.cjs, test-f-tree.cjs'
	);
	const text = repo.read(`${OUT_DIR}/rule-a-gates.md`);
	for (const row of [
		/\| `test-a-parity\.cjs` +\| Parity \/ held \| baseline \(7 entries\) +\| yes +\|/,
		/\| `test-b-shared\.cjs` +\| +\| numeric ratchet +\| \*\*npm script only\*\* \|/,
		/\| `test-c-tree\.cjs` +\| +\| baseline \(0 entries\) +\| \*\*no\*\* +\|/
	])
		assert.match(text, row);
}

/** The command itself reads this repository and prints its counts. */
function command() {
	const script = require.resolve('../audit/shared-literal-inventory.cjs');
	const run = (args) => execFileSync(process.execPath, args, { encoding: 'utf8' });
	// Loaded as a module it scans and prints nothing.
	assert.equal(run(['-e', `require(${JSON.stringify(script)})`]), '');
	const printed = run([script, '--json']);
	const counted = JSON.parse(printed);
	for (const tree of ['windows', 'macos', 'linux'])
		assert.ok(counted[tree].duration > 0, `${tree} was not read`);
}

withScratchRepository(report);
withScratchRepository(limits);
withScratchRepository(gates);
command();
console.log('literal inventory report: ok');
