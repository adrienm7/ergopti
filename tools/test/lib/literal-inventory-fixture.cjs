// tools/test/lib/literal-inventory-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Shared Literal Inventory Fixture
 * DESCRIPTION:
 * The three drivers planted for the Rule A inventory tests: a copy of each sort
 * of hand-typed value, the folders the scan must leave out, and Lua sources of
 * chosen sizes. The inventory is handed over by each test, which names the
 * script it judges.
 * ==============================================================================
 */

'use strict';

const { BASE } = require('../../audit/structure/census.cjs');
const { manifest } = require('../../lib/product/products.cjs');

const PRODUCT = manifest.products.app.current.display;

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
	`PRODUCT_DIR = "${PRODUCT}"`,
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

/** A line of the listing, as a developer reads it. */
const listed = (found) =>
	found.items.map((i) => `${i.tree} ${i.file}:${i.line} ${i.kind} ${i.name}=${i.value}`);

/** Runs a command line of the inventory on the planted checkout; what it printed. */
function output(Inventory, repo, argv) {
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
}

module.exports = { BASE, lines, fn, table, words, plant, listed, output, PRODUCT };
