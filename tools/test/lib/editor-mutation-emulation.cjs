// tools/test/lib/editor-mutation-emulation.cjs

/**
 * ==============================================================================
 * MODULE: Web Layout Emulation Test Harness
 * DESCRIPTION:
 * Loads source_emulation.js from {editor} and gives the emulation mutation
 * tests their case runner, small tables and expected decisions.
 *
 * FEATURES & RATIONALE:
 * 1. One harness and one magic-key table for every file of these tests.
 * 2. The package source, not a mount: the header of the package loader says why
 *    a mutation run needs it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { runScript, scriptPath } = require('./layout-editor-package.cjs');

runScript(scriptPath(['src', 'common', 'layout_composer', 'source_emulation.js']));
const Engine = globalThis.LayoutSourceEmulation;

let checks = 0;

/** Runs one named case; a failure stops the script with its name. */
function test(name, run) {
	try {
		run();
	} catch (error) {
		error.message = `${name}: ${error.message}`;
		throw error;
	}
	checks++;
}

const NONE = [];
const text = (value) => ({ type: 'text', text: value });
const key = (name, modifiers = []) => ({ type: 'key', key: name, modifiers });
const hold = (id, down) => ({ type: 'modifier', id, down });
const took = (...actions) => ({ consumed: true, actions });
const left = (...actions) => ({ consumed: false, actions });

/** An emulation table holding only the given records. */
const table = (records) => ({ format: 'ergopti-layout-emulation', version: 1, ...records });

/** One layer of a table: the base one unless modifiers are given. */
const layer = (id, required, keys, more) => ({
	id,
	selectors: [{ required, optional: [] }],
	keys,
	...more
});

const start = (records) => Engine.newSession(Engine.compile(table(records)));

/** Presses a key on a session at time 0, with nothing held unless given. */
const press = (session, code, held = NONE, at = 0, before) =>
	Engine.press(session, code, held, at, before);

/** What one key does on a fresh session of a table. */
const once = (records, code, held, before) => press(start(records), code, held, 0, before);

/** The table is refused with exactly this message. */
function refused(records, message) {
	assert.throws(
		() => Engine.compile(table(records)),
		(error) => error instanceof Error && error.message === message,
		`refused with « ${message} »`
	);
}

/** Prints how many cases of one topic passed. */
function report(topic) {
	console.log(`[OK] web layout emulation ${topic}: ${checks} checks`);
}

const MAGIC = {
	magic_types_max: 5,
	magic: {
		star: {
			rules: [
				{ after: 'n', types: 'short' },
				{ after: 'on', types: 'long' },
				{ after: 'u', types: 'u1' },
				{ after: 'qu', types: 'i' },
				{ after: 'e', types: '😀😀😀😀😀' }
			],
			fallback: '★'
		},
		silent: { rules: [], fallback: '' }
	}
};

module.exports = {
	Engine,
	test,
	report,
	NONE,
	text,
	key,
	hold,
	took,
	left,
	table,
	layer,
	start,
	press,
	once,
	refused,
	MAGIC
};
