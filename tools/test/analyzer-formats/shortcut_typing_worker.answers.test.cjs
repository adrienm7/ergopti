// tools/test/analyzer-formats/shortcut_typing_worker.answers.test.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Typing Worker Tests
 * DESCRIPTION:
 * What shortcut_typing_worker.js promises: it loads what it types with, then
 * answers each {id, job} with the result or with the refusal's code and words.
 *
 * FEATURES & RATIONALE:
 * 1. The worker's scope is replaced; the transform is a stand-in that shows
 *    what it was given.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { load, scriptPath } = require('./load.cjs');

const WORKER = 'shortcut_typing/shortcut_typing_worker.js';

/** The worker started in a replaced scope. */
function worker(run) {
	const imported = [];
	const posted = [];
	const self = { postMessage: (message) => posted.push(message) };
	const ngramsFromText = () => ({});
	load(WORKER, null, {
		importScripts: (...files) => imported.push(...files),
		self,
		LAYOUT_ANALYSIS: { ngramsFromText },
		LAYOUT_SHORTCUT_TYPING: { run }
	});
	return { imported, posted, self, ngramsFromText };
}

module.exports = async () => {
	const given = [];
	const world = worker((job, count) => {
		given.push([job, count]);
		return { done: job };
	});
	assert.deepStrictEqual(world.imported, [
		'../_generated/analysis_data.js',
		'../analysis_engine.js',
		'forward_typing.js',
		'shortcut_typing.js'
	]);
	for (const file of world.imported)
		assert.ok(fs.existsSync(path.resolve(path.dirname(scriptPath(WORKER)), file)), file);

	const job = { text: 'a' };
	world.self.onmessage({ data: { id: 7, job } });
	assert.deepStrictEqual(world.posted, [{ id: 7, result: { done: job } }]);
	assert.deepStrictEqual(given, [[job, world.ngramsFromText]]);

	for (const [thrown, error] of [
		[Object.assign(new Error('line 2'), { code: 'word_list_line' }), 'word_list_line'],
		[new Error('broken'), '']
	]) {
		const failing = worker(() => {
			throw thrown;
		});
		failing.self.onmessage({ data: { id: 8, job } });
		assert.deepStrictEqual(failing.posted, [
			{ id: 8, error: { code: error, message: thrown.message } }
		]);
	}

	// A message without data is answered too, never left unanswered.
	const empty = worker((none) => {
		if (!none) throw new Error('no job');
	});
	empty.self.onmessage({});
	assert.deepStrictEqual(empty.posted, [{ id: undefined, error: { code: '', message: 'no job' } }]);
};
