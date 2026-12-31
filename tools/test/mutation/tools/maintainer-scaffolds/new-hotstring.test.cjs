// tools/test/mutation/tools/maintainer-scaffolds/new-hotstring.test.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Scaffold Mutation Suite
 * DESCRIPTION:
 * On a small pack held in memory: where the rule and its regression sentence
 * land, what is refused and what the command writes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');

const hotstring = require('../../../../maintainer/new-hotstring.cjs');
const { ROOT, scaffold } = require('./scaffold-harness.cjs');

const PACK = hotstring.packPath('french/magic_key');
const VECTORS = hotstring.VECTORS_REL;
const PACK_TEXT = [
	'title = "[x]"',
	'[[first_one]]',
	'"aa" = { output = "b" }',
	'',
	'  ',
	'[[last_one]]',
	'"cc" = { output = "d" }',
	''
].join('\n');
const VECTORS_TEXT = '{\n\t"vectors": [\n\t\t{ "id": "older" },\n\t\t{ "id": "old" }\n\t]\n}\n';

const tree = (pack = PACK_TEXT, vectors = VECTORS_TEXT) => ({ [PACK]: pack, [VECTORS]: vectors });
const rule = (over = {}) => ({
	pack: 'french/magic_key',
	section: 'first_one',
	trigger: 'ab',
	output: 'é"f',
	flags: {},
	...over
});
const line = (flags) =>
	`"ab" = { output = "é\\"f", is_word = ${flags[0]}, auto_expand = ${flags[1]}, ` +
	`is_case_sensitive = ${flags[2]}, final_result = ${flags[3]} }`;

test('a pack is named by language and file', () => {
	assert.match(PACK, /features\/hotstrings\/catalog\/languages\/french\/magic_key\.toml$/);
	assert.match(VECTORS, /hotstrings\/tests\/common\/unit\/catalogue_regression_vectors\.json$/);
	for (const bad of ['french', 'French/a', 'fr/a/b', '../x', 'x french/a', 'french/a.toml', ''])
		assert.throws(() => hotstring.packPath(bad), {
			message: `pack « ${bad} »: write <language>/<file>, such as french/magickey`
		});
});

test('the rule ends its section, before the blank lines', () => {
	const files = hotstring.plan(tree(), rule());
	assert.equal(
		files[PACK],
		PACK_TEXT.replace('"b" }\n', `"b" }\n${line([false, false, false, false])}\n`)
	);
});

test('the rule ends the last section, and an empty section takes it under its header', () => {
	const last = hotstring.plan(tree(), rule({ section: 'last_one' }))[PACK];
	assert.equal(last, `${PACK_TEXT.trimEnd()}\n${line([false, false, false, false])}\n`);
	const empty = '[[first_one]]\n[[last_one]]\n';
	assert.throws(() => hotstring.plan(tree(empty), rule({ section: 'none' })), /no section/);
	const blank = '[[first_one]]\n\n[[last_one]]\n"c" = "d"\n';
	assert.equal(
		hotstring.plan(tree(blank), rule())[PACK],
		blank.replace('[[first_one]]\n', `[[first_one]]\n${line([false, false, false, false])}\n`)
	);
});

test('a section followed at once by another takes the rule under its header', () => {
	const pack = '[[first_one]]\n[[last_one]]\n"c" = "d"\n';
	assert.equal(
		hotstring.plan(tree(pack), rule())[PACK],
		pack.replace('[[first_one]]\n', `[[first_one]]\n${line([false, false, false, false])}\n`)
	);
});

test('each flag sets its own field', () => {
	const names = ['word', 'auto-expand', 'case-sensitive', 'final-result'];
	names.forEach((name, index) => {
		const flags = names.map((_, i) => i === index);
		const made = hotstring.plan(tree(), rule({ flags: { [name]: true } }))[PACK];
		assert.ok(made.includes(`\n${line(flags)}\n`), name);
	});
});

test('the regression sentence is appended to the list, the others untouched', () => {
	const made = hotstring.plan(tree(), rule({ trigger: '--a_b--', output: 'x' }))[VECTORS];
	const vector = {
		id: 'first-one-a-b',
		typed: '--a_b-- ',
		expected: 'x ',
		sections: ['french_magic_key.first_one']
	};
	assert.equal(made, VECTORS_TEXT.replace('}\n\t]', `},\n\t\t${JSON.stringify(vector)}\n\t]`));
});

test('a magic-key trigger is typed without a space, a symbol one is named rule', () => {
	const vector = (trigger) =>
		JSON.parse(hotstring.plan(tree(), rule({ trigger }))[VECTORS]).vectors.at(-1);
	assert.deepEqual(
		[vector('a★').typed, vector('a★').expected, vector('a★').id],
		['a★', 'é"f', 'first-one-a']
	);
	assert.equal(vector('★a').typed, '★a ');
	assert.equal(vector('★').id, 'first-one-rule');
});

test('an unknown pack or section, or a missing text, is refused', () => {
	assert.throws(() => hotstring.plan(tree(), rule({ pack: 'french/other' })), {
		message: `no hotstring pack ${hotstring.packPath('french/other')}`
	});
	for (const trigger of ['', undefined, 5])
		assert.throws(() => hotstring.plan(tree(), rule({ trigger })), {
			message: 'give the trigger'
		});
	for (const output of ['', undefined, 5])
		assert.throws(() => hotstring.plan(tree(), rule({ output })), { message: 'give the output' });
	const pack = 'title = "t"\n[["Bad"]]\n[[Upper]]\n[[ok]]\n';
	for (const section of ['title', 'none', 'Upper', 'Bad'])
		assert.throws(() => hotstring.plan(tree(pack), rule({ section })), {
			message: `${PACK} has no section [[${section}]]; add the section and its label first`
		});
});

test('a trigger any section already has, or a taken vector id, is refused', () => {
	assert.throws(() => hotstring.plan(tree(), rule({ trigger: 'cc' })), {
		message: `${PACK} already has the trigger « cc » in [[last_one]]`
	});
	const withMeta = `${PACK_TEXT}[meta]\nzz = 1\n`;
	assert.ok(hotstring.plan(tree(withMeta), rule({ trigger: 'zz' })));
	const taken = '{\n\t"vectors": [\n\t\t{ "id": "first-one-ab" }\n\t]\n}\n';
	assert.throws(() => hotstring.plan(tree(PACK_TEXT, taken), rule()), {
		message: 'vector id first-one-ab already exists'
	});
});

test('a vectors file whose list cannot be found or extended is refused', () => {
	const at = (vectors, message) =>
		assert.throws(() => hotstring.plan(tree(PACK_TEXT, vectors), rule()), {
			message: `${VECTORS}: ${message}`
		});
	at('{"vectors":[{"id":"a"}]}', 'the end of the vectors list was not found');
	// Without the marker, a text ending in « } » must still not be cut.
	at('{"vectors":[{"id":"a"}],"x":{}}', 'the end of the vectors list was not found');
	at('{"vectors":[{"id":"a"}]}\n', 'the end of the vectors list was not found');
	at('{\n\t"vectors": [\n\t]\n}\n', 'the end of the vectors list was not found');
	const other = '{\n\t"vectors": [],\n\t"other": [\n\t\t{}\n\t]\n}\n';
	at(other, 'the vector was not appended to the vectors list');
});

const command = ['french/magic_key', 'first_one', 'ab', 'é"f', '--word'];

test('the command writes the rule and its sentence and names the files', async () => {
	const run = scaffold('new-hotstring.cjs', { argv: command, texts: tree() });
	assert.deepEqual(
		run.runs.map((r) => r.label),
		['new:hotstring']
	);
	await run.runs[0].main();
	const planned = hotstring.plan(tree(), rule({ flags: { word: true } }));
	assert.deepEqual(run.reads, [[ROOT, [PACK, VECTORS]]]);
	assert.deepEqual(run.written, [[ROOT, planned]]);
	assert.deepEqual(run.logs, [
		[`  ${PACK}`],
		[`  ${VECTORS}`],
		[
			'Check the regression sentence, then run npm run gen and npm run test:hotstring-catalogue-regressions.'
		]
	]);
});

test('every flag is read from the command line without taking a word', async () => {
	const flags = ['--word', '--auto-expand', '--case-sensitive', '--final-result'];
	const run = scaffold('new-hotstring.cjs', {
		argv: [...flags, ...command.slice(0, 4)],
		texts: tree()
	});
	await run.runs[0].main();
	assert.ok(run.written[0][1][PACK].includes(line([true, true, true, true])));
});

test('a command without four words says how to call it', async () => {
	for (const argv of [command.slice(0, 3), [...command, 'more']]) {
		const run = scaffold('new-hotstring.cjs', { argv, texts: tree() });
		await assert.rejects(run.runs[0].main(), {
			message:
				'usage: npm run new:hotstring -- <language>/<file> <section> <trigger> <output> [--word] [--auto-expand] [--case-sensitive] [--final-result]'
		});
		assert.deepEqual([run.reads, run.written], [[], []]);
	}
	assert.deepEqual(scaffold('new-hotstring.cjs', { isMain: false }).runs, []);
});
