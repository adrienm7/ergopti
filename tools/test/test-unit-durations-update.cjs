// tools/test/test-unit-durations-update.cjs

/**
 * ==============================================================================
 * MODULE: Unit Durations Updater Test
 * DESCRIPTION:
 * Holds the command that brings unit-durations.json up to date to the forms the
 * runs write, and to the names CI gives its timing artifacts.
 *
 * ROOT CAUSE ENCODED:
 * The table was replaced whole by whatever a run had measured, so a CI run, which
 * covers what a push touches, would have forgotten the other slow units. Nobody
 * refreshed it, and eight of the 25 slowest checks had no entry (2026-12-30).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { abs } = require('#paths');
const { ARTIFACTS, measuredDurations, updatedEntry } = require('./update-unit-durations.cjs');

const SCRIPT = require.resolve('./update-unit-durations.cjs');
const result = (id, ms, status = 'PASS') =>
	JSON.stringify({ type: 'result', check_id: id, duration_ms: ms, status });
const module_ = (driver, name, ms, status = 'pass') => ({
	driver,
	kind: 'module',
	name,
	status,
	elapsed_ms: ms
});

/** A journal, a report and a log, each in a folder of its own as gh leaves them. */
function readsEveryForm() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'unit-durations-'));
	const write = (name, text) => {
		fs.mkdirSync(path.dirname(path.join(folder, name)), { recursive: true });
		fs.writeFileSync(path.join(folder, name), text);
	};
	try {
		const journal = [
			JSON.stringify({ type: 'suite', suite: 'js' }),
			JSON.stringify({ type: 'start', check_id: 'slow' }),
			result('slow', 9000),
			result('red', 50, 'FAIL')
		];
		write('core-js-timings-menus/ergopti-js-suite-a/timings.ndjson', `${journal.join('\n')}\n`);
		const rows = [
			module_('linux', 'one', 4000),
			{ ...module_('linux', 'a case', 3500), kind: 'case' },
			module_('linux', 'red', 5000, 'fail')
		];
		write('lua-timings-linux-unit-core/linux-lua.json', JSON.stringify({ timings: rows }));
		const line = `# lua_timing ${JSON.stringify(module_('macos', 'two', 1500))}`;
		write('macos.log', `starts\n${line}\nends\n`);
		const { js, linux, macos } = measuredDurations([folder]);
		assert.deepEqual([...js], [['slow', 9]], 'a red check says nothing of its time');
		assert.deepEqual([...linux], [['one', 4]]);
		assert.deepEqual([...macos], [['two', 1.5]]);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

/** What a run measured replaces what was known, and only that. */
function keepsTheRest() {
	const known = { typical: 0.5, slow: { away: 40, faster: 30, gone: 20, slower: 10 } };
	const exists = (unit) => unit !== 'gone';
	const part = new Map([
		['slower', 50.4],
		['faster', 2.9],
		['fresh', 40]
	]);
	const entry = updatedEntry(known, part, exists);
	assert.deepEqual(Object.entries(entry.slow), [
		['slower', 50],
		['away', 40],
		['fresh', 40]
	]);
	assert.equal(entry.typical, 0.5, 'one quick unit does not speak for the suite');
	const quick = Array.from({ length: 8 }, (_, at) => [`quick-${at}`, at % 2]);
	assert.equal(updatedEntry(known, new Map([...part, ...quick]), exists).typical, 0.767);
}

/** CI keeps artifacts under each of the names the command downloads. */
function namesMatchTheWorkflows() {
	const folder = abs('github.workflows');
	const names = fs
		.readdirSync(folder)
		.flatMap((file) => fs.readFileSync(path.join(folder, file), 'utf8').split('\n'))
		.map((line) => /^\s+name: (\S+)/.exec(line)?.[1])
		.filter(Boolean);
	for (const pattern of ARTIFACTS) {
		const prefix = pattern.slice(0, -1);
		assert.ok(
			names.some((name) => name.startsWith(prefix)),
			`no workflow keeps ${pattern}`
		);
	}
}

/** A wrong run or an empty folder is refused, and the table is left alone. */
function refusesNothingMeasured() {
	const table = path.join(__dirname, 'unit-durations.json');
	const before = fs.readFileSync(table);
	const empty = fs.mkdtempSync(path.join(os.tmpdir(), 'unit-durations-'));
	try {
		for (const [argument, message] of [
			['--run=latest', /numeric id/],
			[empty, /No unit duration/]
		]) {
			const { status, stderr } = spawnSync(process.execPath, [SCRIPT, argument], {
				encoding: 'utf8'
			});
			assert.notEqual(status, 0);
			assert.match(stderr, message);
		}
	} finally {
		fs.rmSync(empty, { recursive: true, force: true });
	}
	assert.ok(before.equals(fs.readFileSync(table)));
}

readsEveryForm();
keepsTheRest();
namesMatchTheWorkflows();
refusesNothingMeasured();
console.log('[OK] measured durations update their own entries and leave the others.');
