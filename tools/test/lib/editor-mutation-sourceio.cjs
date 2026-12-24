// tools/test/lib/editor-mutation-sourceio.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Test Harness
 * DESCRIPTION:
 * The check runner, the refusal assertion and the fixtures the
 * test-editor-mutation-sourceio-*.cjs files share.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('./layout-editor-package.cjs');

const { IO } = loadEditorPackage();

// =========================
// ======= 1/ Checks =======
// =========================

const queue = [];

/** Registers one named check, which may answer a promise. */
function test(name, run) {
	queue.push({ name, run });
}

/**
 * Runs the registered checks in order. The exit code stays failing until the
 * last one has answered, so a check that never settles is not a success.
 * @param {string} label What the success line names.
 */
async function runChecks(label) {
	process.exitCode = 1;
	for (const { name, run } of queue) {
		try {
			await run();
		} catch (error) {
			console.error(`[FAIL] ${name}`);
			console.error(error);
			process.exit(1);
		}
	}
	process.exitCode = 0;
	console.log(`[OK] layout editor source I/O, ${label}: ${queue.length} checks`);
}

/** What a refusal of the module must be: its class, code, path and message. */
const refusal = (code, path) => (error) => {
	assert.ok(error instanceof IO.SourceIOError, String(error && error.stack));
	assert.equal(error.name, 'SourceIOError');
	assert.equal(error.code, code);
	assert.equal(error.path, path);
	assert.equal(error.message, `${code}: ${path}`);
	return true;
};
const refuses = (run, code, path) => assert.throws(run, refusal(code, path));

/** What a step throws, whatever its type. */
function thrownBy(run) {
	try {
		run();
	} catch (error) {
		return error;
	}
	return assert.fail('the step must throw');
}

/** What the promise of a step rejects with, whatever its type. */
async function rejectionOf(run) {
	try {
		await run();
	} catch (error) {
		return error;
	}
	return assert.fail('the step must reject');
}

/**
 * Runs a step with some fields of an object replaced, then restores them,
 * after the step's promise when it answers one.
 */
function withFields(owner, replaced, run) {
	const before = {};
	for (const name of Object.keys(replaced)) before[name] = owner[name];
	const restore = () => Object.assign(owner, before);
	let result;
	try {
		Object.assign(owner, replaced);
		result = run();
	} catch (error) {
		restore();
		throw error;
	}
	if (result && typeof result.then === 'function') return result.finally(restore);
	restore();
	return result;
}

// ===========================
// ======= 2/ Fixtures =======
// ===========================

const clone = (value) => JSON.parse(JSON.stringify(value));

/** An editable source with some keys on its base layer. */
function structured(keys = { KeyA: { text: 'a' } }) {
	const doc = IO.create('demo', 'Demo');
	doc.layers[0].keys = keys;
	return doc;
}

/** A readable .keylayout with one key and no dead key. */
const PLAIN_XML = [
	'<?xml version="1.1" encoding="UTF-8"?>',
	'<keyboard group="126" id="-5" name="Plain">',
	'<layouts><layout first="0" last="0" mapSet="m" modifiers="mods"/></layouts>',
	'<modifierMap id="mods" defaultIndex="0">',
	'<keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect>',
	'</modifierMap>',
	'<keyMapSet id="m"><keyMap index="0"><key code="0" output="a"/></keyMap></keyMapSet>',
	'</keyboard>',
	''
].join('\n');

module.exports = {
	test,
	runChecks,
	refusal,
	refuses,
	thrownBy,
	rejectionOf,
	withFields,
	clone,
	structured,
	PLAIN_XML
};
