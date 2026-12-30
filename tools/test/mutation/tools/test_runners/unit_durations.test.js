// tools/test/mutation/tools/test_runners/unit_durations.test.js

/**
 * ==============================================================================
 * MODULE: The Table Of Test Durations
 * DESCRIPTION:
 * How the journals and logs of a run become the table that orders the queues, and
 * what the table answers for a unit it does not list.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';
import { temporary } from './lib/wine_suite.js';

const UPDATE = tool('test', 'update-unit-durations.cjs');
const OLD = {
	js: { typical: 9, slow: { old: 9 } },
	macos: { typical: 8, slow: {} },
	linux: { typical: 7, slow: {} }
};
const timing = (driver, name, ms, kind = 'module') =>
	`# lua_timing ${JSON.stringify({ driver, kind, name, elapsed_ms: ms })}`;
const result = (id, ms, type = 'result') => JSON.stringify({ type, check_id: id, duration_ms: ms });

/** Updates a table from files, given by their content. */
function update(t, files, targets = ['.']) {
	const folder = temporary(t);
	const table = path.join(folder, 'table.json');
	fs.writeFileSync(table, JSON.stringify(OLD));
	const input = path.join(folder, 'in');
	for (const [name, text] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(input, name)), { recursive: true });
		fs.writeFileSync(path.join(input, name), text);
	}
	const console_ = fakeConsole();
	load(UPDATE, {
		process: fakeProcess({
			argv: ['node', UPDATE, ...targets.map((name) => path.join(input, name))],
			pid: 5
		}),
		console: console_,
		fakes: { fs, './lib/unit-durations.cjs': { DURATIONS_FILE: table } }
	});
	assert.deepEqual(
		fs.readdirSync(folder).sort(),
		['in', 'table.json'],
		'no half-written table is left'
	);
	return { text: fs.readFileSync(table, 'utf8'), out: console_.out };
}

test('each suite measured is replaced, the others kept', (t) => {
	const { text, out } = update(t, {
		'run/lua.log': [
			'noise',
			timing('macos', 'tests.slow', 12400),
			timing('macos', 'tests.quick', 1000),
			timing('macos', 'tests.other', 500),
			timing('macos', 'one case', 90000, 'case'),
			timing('linux', 'tests.edge', 3000)
		].join('\n'),
		'run/deep/journal.ndjson': `${result('b', 5600)}\n\n${result('a', 6400)}\n${result('c', 6400)}\n${result('x', 9e6, 'start')}\n${result('q', 2999)}\n`,
		'run/notes.txt': result('ignored', 50000)
	});
	assert.equal(
		text,
		`${JSON.stringify(
			{
				js: { typical: 2.999, slow: { a: 6, c: 6, b: 6 } },
				macos: { typical: 0.75, slow: { 'tests.slow': 12 } },
				linux: { typical: 0, slow: { 'tests.edge': 3 } }
			},
			null,
			'\t'
		)}\n`
	);
	assert.deepEqual(out, [
		'js: 4 units measured, 3 slow',
		'macos: 3 units measured, 1 slow',
		'linux: 1 units measured, 1 slow'
	]);
});

test('a suite no file measured keeps its table', (t) => {
	const { text, out } = update(
		t,
		{ 'one.log': timing('linux', 'tests.a', 1234.5678), 'two.log': timing('macos', 'tests.a', 1) },
		['one.log']
	);
	assert.deepEqual(JSON.parse(text), { ...OLD, linux: { typical: 1.235, slow: {} } });
	assert.deepEqual(out, ['linux: 1 units measured, 0 slow']);
});

test('the last measure of a unit counts, and the slowest are first', (t) => {
	const lines = [
		['a', 4000],
		['b', 9000],
		['a', 5000],
		['c', 9000]
	].map(([id, ms]) => result(id, ms));
	const { text } = update(t, { 'j.ndjson': lines.join('\n') });
	assert.deepEqual(Object.entries(JSON.parse(text).js.slow), [
		['b', 9],
		['c', 9],
		['a', 5]
	]);
});

test('units as slow as each other are in the order of their names', (t) => {
	for (const order of ['zambk', 'kbmaz', 'mzakb', 'abkmz']) {
		const { text } = update(t, { 'j.ndjson': [...order].map((id) => result(id, 5000)).join('\n') });
		assert.deepEqual(Object.keys(JSON.parse(text).js.slow).join(''), 'abkmz');
	}
});

test('no file at all is a mistake', (t) => {
	assert.throws(
		() => update(t, {}, []),
		/^Error: Usage: node update-unit-durations\.cjs <file or folder>\.\.\.$/
	);
});

test('a unit has its own duration, or the typical one of its suite', () => {
	const read = [];
	const { expectedSeconds, DURATIONS_FILE } = load(tool('test', 'lib', 'unit-durations.cjs'), {
		fakes: {
			fs: {
				readFileSync(file) {
					read.push(file);
					return JSON.stringify({ js: { typical: 2, slow: { a: 0, b: 8 } } });
				}
			}
		}
	}).exports;
	assert.deepEqual(
		['a', 'b', 'c', 'toString'].map((unit) => expectedSeconds('js', unit)),
		[0, 8, 2, 2]
	);
	assert.throws(() => expectedSeconds('rust', 'a'), { message: 'No durations of the rust suite.' });
	assert.deepEqual(read, [DURATIONS_FILE], 'the table is read once');
	assert.ok(fs.existsSync(DURATIONS_FILE));
});
