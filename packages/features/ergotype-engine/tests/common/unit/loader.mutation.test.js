// packages/features/ergotype-engine/tests/common/unit/loader.mutation.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Engine Loader Mutation Tests
 * DESCRIPTION:
 * The entry's own behaviour: the scripts it names, the part each name returns,
 * a context per load, and the refusal of a script that defines no global or
 * throws. A wrong script is served in place of the file by a stub of
 * readFileSync; every other file is read from disk.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const engine = require('../../../src/common/index.js');

const DIR = path.join(__dirname, '../../../src/common/engine');

/** Loads the engine while one script's file holds another source. */
function loadWith(t, name, source) {
	const read = fs.readFileSync;
	t.mock.method(fs, 'readFileSync', (file, ...rest) =>
		file === path.join(DIR, `${name}.js`) ? source : read(file, ...rest)
	);
	return engine.load();
}

test('the entry names its folder and the global of each script', () => {
	assert.equal(engine.ENGINE_DIR, DIR);
	assert.deepStrictEqual(Object.entries(engine.SCRIPTS), [
		['keys', 'TYPING_TRAINER_KEYS'],
		['drills', 'TYPING_TRAINER_DRILLS'],
		['session', 'TYPING_TRAINER_SESSION'],
		['stats', 'TYPING_TRAINER_STATS'],
		['board', 'TYPING_TRAINER_BOARD']
	]);
});

test('each name returns its own script', () => {
	const parts = engine.load();
	assert.deepStrictEqual(Object.keys(parts), ['keys', 'drills', 'session', 'stats', 'board']);
	for (const [name, member] of [
		['keys', 'strokeIndex'],
		['drills', 'passage'],
		['session', 'create'],
		['stats', 'measure'],
		['board', 'keyvizModel']
	])
		assert.equal(typeof parts[name][member], 'function', `${name}.${member}`);
	assert.equal(Object.isFrozen(parts), true);
});

test('two loads share nothing, and the globals stay out of Node', () => {
	assert.notEqual(engine.load().session, engine.load().session);
	assert.equal(typeof globalThis.TYPING_TRAINER_SESSION, 'undefined');
});

for (const [what, source] of [
	['nothing', ''],
	['null', 'var TYPING_TRAINER_DRILLS = null;'],
	['a function', 'var TYPING_TRAINER_DRILLS = function () {};']
])
	test(`a script that defines ${what} throws at load`, (t) => {
		assert.throws(() => loadWith(t, 'drills', source), {
			message: 'ergotype-engine: drills.js defines no TYPING_TRAINER_DRILLS'
		});
	});

test('an error inside a script names its file', (t) => {
	assert.throws(
		() => loadWith(t, 'board', 'throw new Error("broken board")'),
		(error) => error.message === 'broken board' && error.stack.includes(path.join(DIR, 'board.js'))
	);
});
