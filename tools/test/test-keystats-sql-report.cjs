// tools/test/test-keystats-sql-report.cjs

/**
 * ==============================================================================
 * MODULE: Keystats SQL Report Test
 * DESCRIPTION:
 * Plants the source trees of the three drivers and the shared one in a
 * temporary folder, then states which statements the census lists for them,
 * the report it renders and what each command line prints.
 *
 * FEATURES & RATIONALE:
 * 1. Planted: the folders read, the ones left out and the catalogue names are
 *    all chosen here, so the real tree decides nothing.
 * 2. A source folder that moved is refused rather than counted as empty.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const Census = require('../audit/keystats-sql-census.cjs');

const NAMES = ['day.total', 'manifest.apps'];
const FOLDERS = [
	'windows/metrics/engine',
	'macos/metrics',
	'linux/metrics/engine',
	'common/metrics/engine',
	'common/widgets/engine',
	'common/core/fs/engine/sqlite'
];

/** Runs a body on a fresh source root holding every folder the census reads. */
function planted(files, body) {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'keystats-census-'));
	try {
		for (const folder of FOLDERS) fs.mkdirSync(path.join(base, folder), { recursive: true });
		for (const [file, text] of Object.entries(files)) {
			fs.mkdirSync(path.dirname(path.join(base, file)), { recursive: true });
			fs.writeFileSync(path.join(base, file), text);
		}
		body(base);
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
}

const DRIVERS = {
	'windows/metrics/engine/b.ahk': 'sql := "SELECT app FROM agg WHERE day = 1"\n',
	'windows/metrics/engine/deep/a.ahk':
		'sql := "SELECT   app\tFROM agg WHERE day = 2; DELETE FROM old"\nRender("day.total")\n',
	'macos/metrics/a.lua':
		'local sql = "SELECT app FROM agg WHERE day = 1"\nrender(\'manifest.apps\')\n',
	'linux/metrics/engine/a.lua':
		'-- "day.total" is named in a comment\nlocal sql = "SELECT app FROM agg WHERE day = " .. d\n' +
		'local other = "SELECT n FROM own"\n',
	'common/metrics/engine/a.lua': 'local sql = "SELECT n FROM own GROUP BY n"\n',
	'common/core/fs/engine/sqlite/a.lua': 'local sql = "PRAGMA user_version"\n',
	// Left out: tests, another language, a name that is not the catalogue's and
	// the compiled catalogue itself.
	'linux/metrics/engine/tests/t.lua': 'q = "SELECT skipped"\n',
	'linux/metrics/engine/a.txt': 'q = "SELECT skipped"\n',
	'linux/metrics/engine/b.ahk': 'q := "SELECT skipped"\n',
	'common/metrics/engine/queries.lua': 'q = "SELECT skipped" r = "day.total"\n',
	// Each driver reads its own language only.
	'windows/metrics/engine/z.lua': 'q = "SELECT skipped"\n',
	'macos/metrics/z.ahk': 'q := "SELECT skipped"\n',
	'common/metrics/engine/z.ahk': 'q := "SELECT skipped"\n'
};

const where = (rows) => rows.map((r) => `${r.driver} ${r.file}:${r.line} ${r.sql}`);

const LISTED = [
	'windows windows/metrics/engine/b.ahk:1 SELECT app FROM agg WHERE day = 1',
	'windows windows/metrics/engine/deep/a.ahk:1 SELECT app FROM agg WHERE day = 2',
	'windows windows/metrics/engine/deep/a.ahk:1 DELETE FROM old',
	'windows windows/metrics/engine/deep/a.ahk:2 catalogue:day.total',
	'macos macos/metrics/a.lua:1 SELECT app FROM agg WHERE day = 1',
	'macos macos/metrics/a.lua:2 catalogue:manifest.apps',
	'linux linux/metrics/engine/a.lua:2 SELECT app FROM agg WHERE day = ?',
	'linux linux/metrics/engine/a.lua:3 SELECT n FROM own',
	// A name in a comment is still a site: the call sites are read from the text.
	'linux linux/metrics/engine/a.lua:1 catalogue:day.total',
	'shared common/core/fs/engine/sqlite/a.lua:1 PRAGMA user_version'
];
LISTED.splice(9, 0, 'shared common/metrics/engine/a.lua:1 SELECT n FROM own GROUP BY n');

const REPORT = [
	'| Driver | Statements | Distinct exact | Distinct shapes |',
	'| --- | --- | --- | --- |',
	'| windows | 4 | 4 | 3 |',
	'| macos | 2 | 2 | 2 |',
	'| linux | 3 | 3 | 3 |',
	'| shared | 2 | 2 | 2 |',
	'',
	'Shapes present in more than one driver: 2.',
	'',
	'| Family | Drivers | Exact texts | Sites |',
	'| --- | --- | --- | --- |',
	'| `catalogue day.total` | windows, linux | 1 | windows/metrics/engine/deep/a.ahk:2<br>linux/metrics/engine/a.lua:1 |',
	'| `select agg` | windows, macos, linux | 3 | windows/metrics/engine/b.ahk:1<br>windows/metrics/engine/deep/a.ahk:1<br>macos/metrics/a.lua:1<br>linux/metrics/engine/a.lua:2 |',
	'',
	'Families whose shape differs between drivers (one line per shape):',
	'',
	'| Family | Shape drivers |',
	'| --- | --- |',
	'| `select own` | linux / shared |',
	''
].join('\n');

/** What the command prints for a planted root. */
function printed(argv, input) {
	const chunks = [];
	const { write } = process.stdout;
	process.stdout.write = (text) => chunks.push(text) > 0;
	try {
		Census.main(argv, input);
	} finally {
		process.stdout.write = write;
	}
	return chunks.join('');
}

planted(DRIVERS, (base) => {
	const rows = Census.census({ base, names: NAMES });
	assert.deepEqual(where(rows), LISTED);
	assert.deepEqual(rows[1], {
		driver: 'windows',
		file: 'windows/metrics/engine/deep/a.ahk',
		line: 1,
		sql: 'SELECT app FROM agg WHERE day = 2',
		family: 'select agg',
		exact: 'select app from agg where day=2',
		shape: 'select app from agg where ?'
	});
	assert.deepEqual(rows[3], {
		driver: 'windows',
		file: 'windows/metrics/engine/deep/a.ahk',
		line: 2,
		sql: 'catalogue:day.total',
		family: 'catalogue day.total',
		exact: 'catalogue:day.total',
		shape: 'catalogue:day.total'
	});
	assert.equal(Census.report(rows), REPORT);
	assert.equal(printed([], { base, names: NAMES }), REPORT);
	assert.deepEqual(JSON.parse(printed(['--json'], { base, names: NAMES })), rows);
	// No catalogue name, no call site: not one for every empty string.
	assert.equal(Census.census({ base, names: [] }).length, rows.length - 3);
	// An empty string is no name, and a site may stand on the first line.
	fs.writeFileSync(path.join(base, 'macos/metrics/z.lua'), '\nx = ""\nrender("day.total")\n');
	const alone = (names) =>
		where(Census.census({ base, names })).filter((row) => row.includes('z.lua'));
	assert.deepEqual(alone([]), []);
	assert.deepEqual(alone(['day.total']), ['macos macos/metrics/z.lua:3 catalogue:day.total']);
	// Families that differ come in name order, their drivers grouped by shape.
	const row = (driver, family, shape) => ({
		driver,
		family,
		shape,
		exact: shape,
		file: 'f',
		line: 1
	});
	const table = Census.report([
		row('linux', 'select z', 'one'),
		row('shared', 'select z', 'one'),
		row('macos', 'select z', 'two'),
		row('linux', 'select b', 'three'),
		row('macos', 'select b', 'four'),
		row('windows', 'select a', 'five'),
		row('macos', 'select a', 'five')
	]);
	assert.deepEqual(table.split('\n').slice(-5), [
		'| Family | Shape drivers |',
		'| --- | --- |',
		'| `select b` | linux / macos |',
		'| `select z` | linux+shared / macos |',
		''
	]);
	// Two statements of one shape may read other tables: the first one names and sorts the line.
	const pairs = [
		[row('linux', 'select z', 'one'), row('macos', 'select a', 'one')],
		[row('linux', 'select m', 'two'), row('macos', 'select m', 'two')]
	];
	for (const order of [pairs, [...pairs].reverse()]) {
		const named = Census.report(order.flat()).matchAll(/^\| `(select \w)` \| linux, macos \|/gm);
		assert.deepEqual(
			[...named].map(([, family]) => family),
			['select m', 'select z']
		);
	}
	// A folder that moved is not an empty driver.
	fs.rmSync(path.join(base, 'macos'), { recursive: true });
	assert.throws(() => Census.census({ base, names: NAMES }), /ENOENT/);
});

// The command itself reads this repository; loaded as a module it prints nothing.
const script = require.resolve('../audit/keystats-sql-census.cjs');
const run = (args) =>
	execFileSync(process.execPath, args, { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
assert.equal(run(['-e', `require(${JSON.stringify(script)})`]), '');
assert.match(run([script]), /^\| Driver \| Statements \|/);
assert.ok(JSON.parse(run([script, '--json'])).some((row) => row.sql.startsWith('catalogue:')));

console.log('keystats SQL report: ok');
