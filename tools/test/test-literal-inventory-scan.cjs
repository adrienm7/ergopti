// tools/test/test-literal-inventory-scan.cjs

/**
 * ==============================================================================
 * MODULE: Shared Literal Inventory Scan Test
 * DESCRIPTION:
 * Runs the Rule A inventory on three planted drivers: which hand-typed values
 * it lists and under which kind and domain, which Lua logic it pairs across
 * macOS and Linux, and where each threshold falls.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Inventory = require('../audit/shared-literal-inventory.cjs');
const {
	BASE,
	lines,
	fn,
	table,
	words,
	plant,
	listed,
	PRODUCT
} = require('./lib/literal-inventory-fixture.cjs');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');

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
		`macos macos/core/m.lua:4 path_name PRODUCT_DIR=${PRODUCT}`,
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
		'windows/core/b.ahk': 'B_MS := 1\nA_MS := 1\nC_MS := 1\nC_MS := 1\nWORD_MS := "abc"\n',
		'linux/core/b.lua': 'B_MS = 1\nA_MS = 1\nC_MS = 1\nWORD_MS = 2\n'
	});
	const names = Inventory.inventory(repo.root).duplicates.map((d) => d.name);
	assert.deepEqual(names.slice(1, 4), ['C_MS', 'A_MS', 'ACCENT']);
	assert.ok(names.indexOf('A_MS') < names.indexOf('B_MS'));
	// A name declared as two kinds is filed under the first one read.
	const word = Inventory.inventory(repo.root).duplicates.find((d) => d.name === 'WORD_MS');
	assert.equal(word.kind, 'duration');
}

/** The pairs macOS and Linux both carry, and where each threshold falls. */
function logic(repo) {
	// The table name counts among its keys today.
	const macos = [
		fn('same', words('s', 4)),
		fn('twin_mac', words('t', 6)),
		fn('M.near', words('n', 6)),
		fn('bare', []).replace('end', `${words('b', 6).join('\n')}\nend`),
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
		fn('bare', []).replace('end', `${words('b', 8).join('\n')}\nend`),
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
			// Words that only a line break sets apart stay words.
			['lua_function', 'bare', 'bare', '0.75'],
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

/** The domain each file lands in under the structure plan. */
function domains(repo) {
	const at = [
		['core/lifecycle/engine', 'core/lifecycle'],
		['platform/desktop/engine', 'platform/system'],
		['tray/menu/engine', 'tray/menu'],
		['ai/engine/ollama', 'ai/engine'],
		['keyboard/layout/engine', 'keyboard/layout'],
		['shortcuts/engine/actions', 'shortcuts/engine'],
		['tap_hold/engine/timers', 'tap_hold/engine'],
		['hotstrings/engine', 'hotstrings'],
		['core/zzz', 'core/zzz']
	];
	plant(
		repo,
		Object.fromEntries(at.map(([folder], i) => [`linux/${folder}/d.lua`, `D${i}_MS = ${i + 2}\n`]))
	);
	const found = Inventory.inventory(repo.root).items.filter((item) => /^D\d/.test(item.name));
	assert.deepEqual(
		Object.fromEntries(found.map((item) => [item.name, item.domain])),
		Object.fromEntries(at.map(([, domain], i) => [`D${i}_MS`, domain]))
	);
}

/** Where a reader of each source could slip by one. */
function edges(repo) {
	const same = words('e', 4).map((word) => `${word}()`);
	plant(repo, {
		// An empty first line still counts.
		'linux/core/first.lua': '\nFIRST_MS = 4\n',
		// A color by its shape, though no word of its name stands alone.
		'linux/core/tint.lua': 'HILITECOLOR = 0x00FF00\nWIDE_BG_MS = 0xFFFFFF\n',
		// A body may start on the signature's line.
		'macos/core/edge.lua': [
			`local function inline(a)${same[0]}`,
			...same.slice(1),
			'end',
			// Six fields, with the name seven: the lines after the brace are no keys.
			// Two functions of one name: each is compared, not only the last.
			fn('twice', words('p', 5)),
			table('FIRST', words('r', 8)).trimEnd(),
			table('SECOND', words('s', 8)).trimEnd(),
			table('SIX', words('q', 6)).trimEnd(),
			...words('after', 3).map((name) => `${name} = 1`),
			''
		].join('\n'),
		'linux/core/edge.lua': [
			fn('plain', words('e', 4)),
			fn('twice', words('p', 4)),
			fn('twice', words('z', 4)),
			table('FIRST', words('r', 8)),
			table('SECOND', words('s', 8)),
			table('SIX', words('q', 6)),
			...words('after', 3).map((name) => `${name} = 1\n`)
		].join(''),
		// An AutoHotkey file is never read as Lua.
		'windows/core/lua-like.ahk': `data = {\n${words('t', 8).join(' = 1,\n')} = 1,\n}\n`
	});
	const found = Inventory.inventory(repo.root);
	const where = (name) => found.items.find((item) => item.name === name);
	assert.equal(where('FIRST_MS').line, 2);
	assert.equal(where('HILITECOLOR').kind, 'color');
	assert.equal(where('WIDE_BG_MS').kind, 'color');
	assert.deepEqual(
		found.logic.map((l) => [l.macos.name, l.linux.name]),
		[
			['inline', 'plain'],
			// Equally alike tables keep the order they were read in.
			['FIRST', 'FIRST'],
			['SECOND', 'SECOND'],
			['twice', 'twice']
		]
	);
	assert.deepEqual(Inventory.valueOf(' 250, '), { type: 'number', literal: '250' });
}

withScratchRepository(constants);
withScratchRepository(domains);
withScratchRepository(edges);
withScratchRepository(order);
withScratchRepository(logic);
console.log('literal inventory scan: ok');
