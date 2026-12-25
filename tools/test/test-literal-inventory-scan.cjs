// tools/test/test-literal-inventory-scan.cjs

/**
 * ==============================================================================
 * MODULE: Shared Literal Inventory Scan Test
 * DESCRIPTION:
 * Runs the Rule A inventory on three planted drivers: which hand-typed values
 * it lists and under which kind, which Lua logic it pairs across macOS and
 * Linux, what it leaves out, and what each command line prints or writes.
 *
 * FEATURES & RATIONALE:
 * 1. Planted: the drivers, the gates and the appendices live in a scratch
 *    repository, so the real tree never decides a result.
 * 2. Boundaries: each threshold is met by one plant and missed by another.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const Inventory = require('../audit/shared-literal-inventory.cjs');
const { BASE } = require('../audit/structure/census.cjs');
const { rel } = require('../lib/repo-paths.cjs');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');

const OUT_DIR = Inventory.OUT_DIR;
const lines = (...list) => `${list.join('\n')}\n`;

/** A Lua function of as many body lines, each naming its own words. */
const fn = (name, words, indent = '') =>
	lines(
		`${indent}local function ${name}(a)`,
		...words.map((word) => `${indent}\t${word}()`),
		`${indent}end`
	);

/** A Lua table with one field per key. */
const table = (name, keys) =>
	lines(`local ${name} = {`, ...keys.map((key) => `\t${key} = { 1 },`), '}');

const words = (prefix, count) => Array.from({ length: count }, (_, i) => `${prefix}${i + 1}`);

const WINDOWS = lines(
	'global RETRY_DELAY_MS := 250',
	'static MAX_ENTRIES := 64,',
	'\tACCENT := "#1A2B3C"',
	'BAR_COLOR := 0x1A2B3C',
	'SHARED_WAIT := 10',
	'EVERY_POLL := 3',
	'LOG_TAG := "tag"',
	'DEFAULT_TREE := "linux"',
	'TOTAL_MS := Compute()',
	'GREETING := "Hello, world"',
	'PLAIN := 12',
	'SetTimer(Tick, -500)',
	'SetTimer(Tick, -1)',
	'SetTimer(Tick, 0)',
	'Sleep 20',
	'Sleep(30)',
	'; SetTimer(Tick, 900)'
);

const MACOS = lines(
	'local SHARED_WAIT = 10',
	'M.CACHE_SIZE = 5 * 2',
	"obj.STATE_FILE = 'state.data.json';",
	'PRODUCT_DIR = "ErgoptiPlus"',
	'REASON_BUSY = "busy"',
	'DIVERGENT_MS = 1',
	'ONLY_MS = 7',
	'ONLY_MS = 7',
	'hs.timer.doAfter(2.5, f)',
	'hs.timer.usleep(1000)',
	'poll:start(40)',
	'hs.timer.doEvery(1, f)',
	'-- hs.timer.new(9, f)'
);

const LINUX = lines(
	'local SHARED_WAIT = 10',
	'DIVERGENT_MS = 2',
	'ACCENT = "#1a2b3cff"',
	'CACHE_SIZE = 1e3'
);

/** Plants the three drivers, the scan's blind spots and the shared tree. */
function plant(repo, extra = {}) {
	const files = {
		'windows/core/a.ahk': WINDOWS,
		'macos/core/m.lua': MACOS,
		'linux/core/l.lua': LINUX,
		...extra
	};
	for (const [file, text] of Object.entries(files)) repo.write(`${BASE}/${file}`, text);
	for (const file of [
		'windows/tests/t.ahk',
		'windows/core/test/t.ahk',
		'macos/vendor/v.lua',
		'linux/_generated/g.lua',
		'linux/launcher/g.lua',
		'macos/apps/g.lua',
		'windows/core/w.lua',
		'macos/core/m.ahk',
		'_shared/core/s.lua'
	])
		repo.write(`${BASE}/${file}`, 'SKIPPED_MS = 99\nSKIPPED_MS := 99\n');
	repo.git('add', '-A');
	repo.write(`${BASE}/linux/core/untracked.lua`, 'SKIPPED_MS = 99\n');
}

const listed = (found) =>
	found.items.map((i) => `${i.tree} ${i.file}:${i.line} ${i.kind} ${i.name}=${i.value}`);

/** Which declarations are listed, their kind and place, and the shared names. */
function constants(repo) {
	plant(repo);
	const found = Inventory.inventory(repo.root);
	assert.equal(found.files, 3, 'only tracked production sources of the three drivers are read');
	assert.deepEqual(listed(found), [
		'linux linux/core/l.lua:1 duration SHARED_WAIT=10',
		'linux linux/core/l.lua:2 duration DIVERGENT_MS=2',
		'linux linux/core/l.lua:3 color ACCENT=#1a2b3cff',
		'linux linux/core/l.lua:4 limit CACHE_SIZE=1e3',
		'macos macos/core/m.lua:1 duration SHARED_WAIT=10',
		'macos macos/core/m.lua:2 limit CACHE_SIZE=5 * 2',
		'macos macos/core/m.lua:3 path_name STATE_FILE=state.data.json',
		'macos macos/core/m.lua:4 path_name PRODUCT_DIR=ErgoptiPlus',
		'macos macos/core/m.lua:5 enum_name REASON_BUSY=busy',
		'macos macos/core/m.lua:6 duration DIVERGENT_MS=1',
		'macos macos/core/m.lua:7 duration ONLY_MS=7',
		'macos macos/core/m.lua:8 duration ONLY_MS=7',
		'macos macos/core/m.lua:9 timer_literal hs.timer.doAfter=2.5',
		'macos macos/core/m.lua:10 timer_literal hs.timer.usleep=1000',
		'macos macos/core/m.lua:11 timer_literal :start=40',
		'windows windows/core/a.ahk:1 duration RETRY_DELAY_MS=250',
		'windows windows/core/a.ahk:2 limit MAX_ENTRIES=64',
		'windows windows/core/a.ahk:3 color ACCENT=#1A2B3C',
		'windows windows/core/a.ahk:4 color BAR_COLOR=0x1A2B3C',
		'windows windows/core/a.ahk:5 duration SHARED_WAIT=10',
		'windows windows/core/a.ahk:6 duration EVERY_POLL=3',
		'windows windows/core/a.ahk:12 timer_literal SetTimer=-500',
		// A call without parentheses is named with its delay.
		'windows windows/core/a.ahk:15 timer_literal Sleep 20=20',
		'windows windows/core/a.ahk:16 timer_literal Sleep=30'
	]);
	assert.deepEqual([...new Set(found.items.map((item) => item.domain))], ['core']);
	// Most drivers first, then most declarations, then by name.
	assert.deepEqual(
		found.duplicates.map((d) => [d.name, d.kind, d.trees.join('+'), d.values, d.divergent]),
		[
			['SHARED_WAIT', 'duration', 'linux+macos+windows', ['10'], false],
			['ACCENT', 'color', 'linux+windows', ['#1a2b3cff', '#1A2B3C'], true],
			['CACHE_SIZE', 'limit', 'linux+macos', ['1e3', '5 * 2'], true],
			['DIVERGENT_MS', 'duration', 'linux+macos', ['2', '1'], true]
		]
	);
	assert.deepEqual(found.duplicates[1].decls, [
		{ tree: 'linux', file: 'linux/core/l.lua', line: 3, value: '#1a2b3cff', kind: 'color' },
		{ tree: 'windows', file: 'windows/core/a.ahk', line: 3, value: '#1A2B3C', kind: 'color' }
	]);
	assert.deepEqual(Inventory.counts(found), {
		linux: { duration: 2, color: 1, limit: 1 },
		macos: { duration: 4, limit: 1, path_name: 2, enum_name: 1, timer_literal: 3 },
		windows: { duration: 3, limit: 1, color: 2, timer_literal: 3 },
		cross_driver_names: 4,
		cross_driver_divergent: 3
	});
}

/** A name on three drivers or declared more often comes first among equals. */
function order(repo) {
	plant(repo, {
		'windows/core/b.ahk': 'B_MS := 1\nA_MS := 1\nC_MS := 1\nC_MS := 1\n',
		'linux/core/b.lua': 'B_MS = 1\nA_MS = 1\nC_MS = 1\n'
	});
	const names = Inventory.inventory(repo.root).duplicates.map((d) => d.name);
	assert.deepEqual(names.slice(1, 4), ['C_MS', 'A_MS', 'ACCENT']);
	assert.ok(names.indexOf('A_MS') < names.indexOf('B_MS'));
}

/** The pairs macOS and Linux both carry, and where each threshold falls. */
function logic(repo) {
	// The table name counts among its keys today.
	const macos = [
		fn('same', words('s', 4)),
		fn('twin_mac', words('t', 6)),
		fn('M.near', words('n', 6)),
		fn('far', words('f', 5)),
		fn('short', words('h', 3)),
		fn('longer', words('g', 5)),
		// Indented, and closed by its own `end`, not by the inner one.
		lines(
			'\tfunction M:nested(a)',
			'\t\tif a then',
			'\t\t\tone()',
			'\t\tend',
			'\t\ttwo()',
			'\tend'
		),
		lines('local function open(a)', '\tone()', '\ttwo()', '\tthree()', '\tfour()'),
		table('BOTH', words('k', 8)),
		table('LOW', words('l', 8)),
		table('TINY', words('m', 6))
	].join('');
	const linux = [
		fn('same', words('s', 4)),
		fn('other', words('t', 6)),
		fn('near', words('n', 8)),
		fn('far', words('f', 7)),
		fn('short', words('h', 3)),
		fn('longer', words('g', 5)),
		lines(
			'function M.renamed(a)',
			'    local if a then',
			'  self one()',
			'  end',
			'  two()',
			'end'
		),
		lines('local function open(a)', '\tone()', '\ttwo()', '\tthree()', '\tfour()'),
		// Eight fields against seven of them: seven shared keys of ten.
		table('BOTH', [...words('k', 6), 'x1']),
		table('LOW', [...words('l', 5), 'y1', 'y2']),
		table('TINY', words('m', 6))
	].join('');
	plant(repo, { 'macos/core/logic.lua': macos, 'linux/core/logic.lua': linux });
	const found = Inventory.inventory(repo.root);
	assert.deepEqual(
		found.logic.map((l) => [l.kind, l.macos.name, l.linux.name, l.similarity.toFixed(2)]),
		[
			// Surest first, then the longer body.
			['lua_function', 'twin_mac', 'other', '1.00'],
			['lua_function', 'longer', 'longer', '1.00'],
			['lua_function', 'same', 'same', '1.00'],
			['lua_function', 'nested', 'renamed', '1.00'],
			['lua_function', 'near', 'near', '0.75'],
			['lua_table', 'BOTH', 'BOTH', '0.70']
		]
	);
	const pairs = found.items.filter((item) => item.tree === 'macos+linux');
	assert.deepEqual(pairs[0], {
		tree: 'macos+linux',
		file: 'macos/core/logic.lua:7 = linux/core/logic.lua',
		line: 7,
		kind: 'lua_function',
		name: 'twin_mac',
		value: 'similarity 1.00',
		domain: '_shared/core/engine/'
	});
	assert.equal(pairs.length, found.logic.length);
}

/** A checkout with one copy of each sort, two gates' worth of files and a package. */
function plantReport(repo) {
	const data = table('DATA', words('k', 8));
	plant(repo, {
		'macos/core/logic.lua': fn('same', words('s', 4)) + data,
		'linux/core/logic.lua': fn('same', words('s', 4)) + data,
		'macos/core/q.lua': 'ODD_FILE = "a|b.json"\n',
		'linux/core/q.lua': 'ODD_FILE = "c.json"\n'
	});
	repo.write('package.json', '{}');
	repo.write(`${rel('tools.test')}/features/x/suite.json`, '{}');
}

const output = (repo, argv) => {
	const printed = [];
	const { log } = console;
	const { write } = process.stdout;
	console.log = (line) => printed.push(line);
	process.stdout.write = (text) => printed.push(text) > 0;
	try {
		Inventory.main(argv, { root: repo.root });
	} finally {
		console.log = log;
		process.stdout.write = write;
	}
	return printed;
};

/** What each command line prints, and the appendices `--write` leaves. */
function report(repo) {
	plantReport(repo);
	const folder = `${OUT_DIR}/`;
	const summary = output(repo, []);
	assert.deepEqual(summary, [
		'7 production driver files scanned, 28 item(s)',
		'  linux: duration 2, color 1, limit 1, path_name 1',
		'  macos: duration 4, limit 1, path_name 3, enum_name 1, timer_literal 3',
		'  windows: duration 3, limit 1, color 2, timer_literal 3',
		'  macos+linux: lua_function 1, lua_table 1',
		'  names declared on two or more drivers: 5 (4 with different values)'
	]);
	assert.equal(repo.has(`${folder}rule-a-inventory.tsv`), false, 'a summary writes nothing');
	assert.deepEqual(
		JSON.parse(output(repo, ['--json']).join('')),
		Inventory.counts(Inventory.inventory(repo.root))
	);

	const written = output(repo, ['--write']);
	assert.deepEqual(written.slice(summary.length), [
		`wrote ${folder}rule-a-inventory.tsv`,
		`wrote ${folder}rule-a-duplicates.md`,
		`wrote ${folder}rule-a-gates.md`,
		'0 gates; not in CI: none'
	]);
	const rows = repo.read(`${folder}rule-a-inventory.tsv`).split('\n');
	assert.equal(rows[0], 'file\tline\tkind\tname\tvalue\tproposed_home\tproposed_name\tmechanism');
	assert.equal(rows.length, 28 + 2, 'a header, a row per item and a final newline');
	// Sorted by file then line; a driver's file is spelled from the checkout.
	assert.equal(
		rows[1],
		`${BASE}/linux/core/l.lua\t1\tduration\tSHARED_WAIT\t10\t_shared/core/timing/data/constants.toml\t[core] shared_wait\t` +
			'shared data file every driver reads at boot (Timings.ms/sec, TimingsGet)'
	);
	assert.equal(
		rows.find((row) => row.includes('\tlua_table\t')),
		'macos/core/logic.lua:7 = linux/core/logic.lua\t7\tlua_table\tDATA\tsimilarity 1.00\t' +
			'_shared/core/engine/\t[core] data\tshared data file (AHK can read it) or one Lua module'
	);
	const markdown = repo.read(`${folder}rule-a-duplicates.md`);
	assert.match(markdown, /^<!-- [^\n]+rule-a-duplicates\.md -->\n\n# Cross-driver duplicates/);
	assert.match(markdown, /\| `SHARED_WAIT` +\| duration +\| linux \+ macos \+ windows \| `10` +\|/);
	// A pipe in a value stays inside its cell.
	assert.match(markdown, /`c\.json`, `a\\\|b\.json` \*\*\(divergent\)\*\*/);
	assert.match(
		markdown,
		/\| +1\.00 \| `same` `macos\/core\/logic\.lua:1` +\| `linux\/core\/logic\.lua:1` \|/
	);
	assert.match(markdown, /\| +1\.00 \| table `DATA` `macos\/core\/logic\.lua:7` \|/);
	assert.doesNotMatch(markdown, /more pairs/);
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
	output(repo, ['--write']);
	assert.match(repo.read(file), /\| `3`, `6`, `2`, `5` \*\*\(divergent\)\*\* +\|/);
	assert.equal(repo.read(file).match(/`pair\d+` `macos/g).length, 150);
	assert.doesNotMatch(repo.read(file), /more pairs/);
	repo.write(`${BASE}/macos/core/p.lua`, pairs(151));
	repo.write(`${BASE}/linux/core/p.lua`, pairs(151));
	output(repo, ['--write']);
	assert.equal(repo.read(file).match(/`pair\d+` `macos/g).length, 150);
	assert.match(repo.read(file), /\n1 more pairs in rule-a-inventory\.tsv\.\n$/);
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
			['test-e-vectors.cjs', '', 'strict', true, false]
		]
	);
	const written = output(repo, ['--write']);
	assert.equal(
		written.at(-1),
		'5 gates; not in CI: test-b-shared.cjs, test-c-tree.cjs, test-d-locale.cjs'
	);
	const text = repo.read(`${OUT_DIR}/rule-a-gates.md`);
	for (const row of [
		/\| `test-a-parity\.cjs` +\| Parity \/ held \| baseline \(7 entries\) +\| yes +\|/,
		/\| `test-b-shared\.cjs` +\| +\| numeric ratchet +\| \*\*npm script only\*\* \|/,
		/\| `test-c-tree\.cjs` +\| +\| baseline \(0 entries\) +\| \*\*no\*\* +\|/
	])
		assert.match(text, row);
}

if (require.main === module) {
	for (const scenario of [constants, order, logic, report, limits, gates])
		withScratchRepository(scenario);
	console.log('literal inventory scan: ok');
}
