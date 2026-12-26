// tools/test/tools-codegen/a-g/function-words.test.cjs

/**
 * ==============================================================================
 * MODULE: Function Words Generator Behaviour
 * DESCRIPTION:
 * codegen-function-words.cjs validates the small words that name a sentence's
 * language and writes them for the two runtime languages. Each refusal and the
 * exact output of a fixture are stated here.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const path = require('node:path');
const { load } = require('../helpers/memory-sandbox.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');

const SCRIPT = 'hotstrings/codegen-function-words.cjs';
const { render, select } = load(SCRIPT).exports;

const source = (more = {}) => ({
	description: 'not read by the drivers',
	context_words: 8,
	evidence_words: 2,
	languages: { fr: 'le la été à', en: 'the of' },
	...more
});

test('only the three values the drivers read are kept', () => {
	assert.deepEqual(select(source()), {
		context_words: 8,
		evidence_words: 2,
		languages: { fr: 'le la été à', en: 'the of' }
	});
	// The smallest accepted sizes.
	assert.equal(select(source({ context_words: 1, evidence_words: 1 })).context_words, 1);
});

test('the evidence and context sizes are whole numbers, the context no smaller', () => {
	for (const evidence_words of [0, -1, 1.5, '2', undefined])
		assert.throws(
			() => select(source({ evidence_words })),
			{ name: 'TypeError', message: 'evidence_words must be a positive whole number.' },
			String(evidence_words)
		);
	for (const context_words of [1, 2.5, '8', undefined])
		assert.throws(
			() => select(source({ context_words })),
			/context_words must be a whole number, evidence_words at least\./,
			String(context_words)
		);
});

test('a word that is not lower case, a lone ASCII letter or a repeat is named', () => {
	const cases = [
		['le La', 'La'],
		['le a1', 'a1'],
		["le l'", "l'"],
		['le a', 'a'],
		['le la le', 'le'],
		['le  la', ''],
		['le X y', 'X, y']
	];
	for (const [text, wrong] of cases)
		assert.throws(
			() => select(source({ languages: { en: 'the', fr: text } })),
			{ name: 'TypeError', message: `fr: not a lowercase word, or named twice: ${wrong}.` },
			text
		);
});

test('the AutoHotkey function returns a Map of the sizes and each language', () => {
	const { ahk } = render(source());
	assert.ok(ahk.startsWith('; _generated/function_words_data.ahk\n'));
	assert.ok(
		ahk.endsWith(
			'FunctionWordsData() {\n' +
				'\treturn Map(\n' +
				'\t\t"context_words", 8,\n' +
				'\t\t"evidence_words", 2,\n' +
				'\t\t"languages", Map(\n' +
				'\t\t\t"fr", "le la été à",\n' +
				'\t\t\t"en", "the of"\n' +
				'\t\t)\n' +
				'\t)\n' +
				'}\n'
		),
		ahk
	);
});

test('the Lua module loads as the same data', () => {
	const { lua } = render(source());
	const script =
		'local d = load(io.read("a"))(); io.write(d.context_words, "|", d.evidence_words, "|", ' +
		'd.languages.fr, "|", d.languages.en)';
	const run = spawnSync('lua', ['-e', script], { input: lua, encoding: 'utf8' });
	if (run.error && run.error.code === 'ENOENT')
		assert.ok(lua.includes('\t\tfr = "le la été à",\n\t\ten = "the of",\n'), lua);
	else assert.equal(run.stdout, '8|2|le la été à|the of');
});

test('an invalid source renders nothing', () => {
	assert.throws(() => render(source({ evidence_words: 0 })), TypeError);
});

test('running the generator writes both files, the AutoHotkey one with a BOM', () => {
	const input = path.join(
		repoPaths.REPO_ROOT,
		repoPaths.rel('hotstrings.catalog', 'common', 'function_words.json')
	);
	const run = load(SCRIPT, { main: true, files: { [input]: JSON.stringify(source()) } });
	const out = (file) => path.join(repoPaths.REPO_ROOT, file);
	const lua = out(run.exports.LUA_OUTPUT);
	const ahk = out(run.exports.AHK_OUTPUT);
	assert.deepEqual([...run.writes.keys()], [lua, ahk]);
	assert.equal(run.writes.get(lua), render(source()).lua);
	assert.equal(run.writes.get(ahk), `\uFEFF${render(source()).ahk}`);
	assert.ok(lua.endsWith(path.join('_generated', 'engine', 'matcher', 'function_words_data.lua')));
	assert.ok(ahk.endsWith(path.join('windows', '_generated', 'function_words_data.ahk')));
});

test('requiring the generator writes nothing', () => {
	assert.equal(load(SCRIPT).writes.size, 0);
});
