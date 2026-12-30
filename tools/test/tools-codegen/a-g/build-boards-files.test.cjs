// tools/test/tools-codegen/a-g/build-boards-files.test.cjs

/**
 * ==============================================================================
 * MODULE: Files Of The Boards Tests
 * DESCRIPTION:
 * A whole run of build-boards.cjs, with the answers of its processes taken from
 * the committed boards: it writes every file again, in folders it makes itself.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { setTimeout: wait } = require('node:timers/promises');
const { load } = require('../helpers/memory-sandbox.cjs');
const { freshOutputFs } = require('../helpers/fresh-output-fs.cjs');
const { CATALOG, TOOLS, board, committed } = require('../helpers/touch-boards.cjs');

const SCRIPT = 'touch-keyboard/build-boards.cjs';
const PROCESSES = 3;
const LONGEST_WAIT_MS = 15000;

/** Runs the whole generator in memory. */
async function run() {
	const { modules, writes } = freshOutputFs();
	const { boards } = committed('boards', 'figures.json');
	const calls = [];
	let running = 0;
	let most = 0;
	const execFile = async (command, args, done) => {
		calls.push([command, ...args]);
		most = Math.max(most, ++running);
		await wait(1);
		running--;
		const id = args.at(-1);
		done(null, { stdout: JSON.stringify({ file: board(id), figures: boards[id] }) });
	};
	const { logs } = load(SCRIPT, {
		main: true,
		modules: {
			...modules,
			'node:child_process': { execFile },
			'node:os': { availableParallelism: () => PROCESSES }
		}
	});
	for (const end = Date.now() + LONGEST_WAIT_MS; logs.length === 0; await wait(5))
		assert.ok(Date.now() < end, 'the run never ends');
	return { calls, most, logs, writes, ids: Object.keys(boards) };
}

test('a whole run writes each committed file, a tab before each level and a newline at the end', async () => {
	const { calls, most, logs, writes, ids } = await run();
	const names = [
		...[...ids, 'figures'].map((id) => path.join('boards', `${id}.json`)),
		'chords.json',
		'loops.json'
	];
	assert.deepEqual([...writes.keys()].sort(), names.map((name) => path.join(CATALOG, name)).sort());
	for (const name of names)
		assert.equal(
			writes.get(path.join(CATALOG, name)),
			`${JSON.stringify(committed(name), null, '\t')}\n`,
			name
		);

	// One process for each board, no more at once than the computer has.
	const script = path.join(TOOLS, path.basename(SCRIPT));
	assert.deepEqual(
		calls,
		ids.map((id) => [process.execPath, script, '--one', id])
	);
	assert.equal(most, PROCESSES);

	assert.deepEqual(JSON.parse(logs.join('')), committed('boards', 'figures.json'));
	assert.match(logs[0], /^\{\n "/);
});

test('one board alone is printed for the process that asked for it', () => {
	const { logs } = load(SCRIPT, {
		main: true,
		argv: ['--one', 'board-pen'],
		modules: {
			// In memory only: a board that started the whole run again would never stop.
			'node:child_process': { execFile: () => assert.fail('one board starts no process') }
		}
	});
	assert.deepEqual(logs, [JSON.stringify({ file: board('board-pen'), figures: {} })]);
});
