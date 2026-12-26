// tools/test/tools-codegen/h-l/llm-profiles-data.test.cjs

/**
 * ==============================================================================
 * MODULE: LLM Profiles Data AHK Codegen Behaviour Tests
 * DESCRIPTION:
 * The generator has no export and writes as soon as it loads, so a copy runs
 * over fixture JSON: the exact AHK file, its escaping and encoding, and every
 * refusal (which must leave no file behind).
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/ai/codegen-llm-profiles-data-ahk.cjs`;
const SHARED = repoPath('{ergoptia.shared}');
const OUTPUT = `${repoPath('{ergoptia.windows}')}/_generated/llm_profiles_data.ahk`;
const BOM = '﻿';

/** Runs the copied generator over the two JSON texts. */
function generate(t, legacy, profiles) {
	const tree = makeTree(t, [SCRIPT]);
	tree.write(`${SHARED}/ai/data/legacy_ids.json`, legacy);
	tree.write(`${SHARED}/ai/data/profiles.json`, profiles);
	return { tree, run: tree.run(SCRIPT) };
}

const profilesWith = (prompt) =>
	JSON.stringify([
		null,
		{ id: 'other', system_single: 'no' },
		{ id: 'basic', system_single: prompt }
	]);

const banner = (title) => {
	const inner = `; ======= ${title} =======`;
	const rule = `; ${'='.repeat(inner.length - 2)}`;
	return [rule, rule, inner, rule, rule];
};

/** The whole expected file, from its two variable parts. */
function expected(mapRows, promptLiteral) {
	return (
		BOM +
		[
			`; ${repoPath('{ergoptia.windows}')}/_generated/llm_profiles_data.ahk`,
			'',
			'; ==========================================',
			'; AUTO-GENERATED — do not edit manually',
			`; Sources: ${SHARED}/ai/data/legacy_ids.json, ${SHARED}/ai/data/profiles.json`,
			'; Run: npm run codegen:llm-profiles-data:ahk',
			'; ==========================================',
			'',
			'; ==============================================================================',
			'; MODULE: LLM Profiles Data (generated)',
			'; DESCRIPTION:',
			'; Two small domain facts extracted from the shared LLM profile registry so the',
			'; AHK driver never hand-maintains a copy that can drift from the JSON source:',
			';   LLM_LEGACY_IDS   — profile-ID migration table.',
			';   LLM_GetBasicPrompt() — the "basic" profile system prompt, used as the',
			';     resolver fallback when no profile-specific prompt is available.',
			'; ==============================================================================',
			'',
			'#Requires AutoHotkey v2.0',
			'',
			'',
			'',
			'',
			'',
			...banner('1/ Legacy Profile ID Migration'),
			'',
			'; Renamed profile ids from earlier releases -> their current id.',
			'global LLM_LEGACY_IDS := Map(',
			...mapRows,
			')',
			'',
			'',
			'',
			'',
			'',
			...banner('2/ Basic Prompt Fallback'),
			'',
			'; Returns the "basic" profile system prompt — the resolver fallback when a',
			'; profile is missing or malformed. Sourced from profiles.json so it can never',
			'; drift from the profile the user actually sees when nothing else applies.',
			'LLM_GetBasicPrompt() {',
			`\treturn ${promptLiteral}`,
			'}'
		].join('\n')
	);
}

test('writes the migration map in source order and the basic prompt, BOM and LF', (t) => {
	const { tree, run } = generate(
		t,
		'{"old_b":"new_b","old_a":"new_a","last":"z"}',
		profilesWith('Be brief.')
	);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(
		tree.read(OUTPUT),
		expected(['\t"old_b", "new_b",', '\t"old_a", "new_a",', '\t"last", "z"'], '"Be brief."')
	);
	assert.equal(
		run.stdout,
		'codegen:llm-profiles-data:ahk — generating LLM profiles data AHK adapter…\n' +
			`  Written: ${OUTPUT}\n` +
			'codegen:llm-profiles-data:ahk — done.\n'
	);
});

test('escapes backticks, quotes and line ends the AutoHotkey v2 way', (t) => {
	// Every character occurs twice, so a first-occurrence-only replace shows.
	const nasty = 'a`b`c "d" "e"\r\nf\ng\r \\n %x%';
	const { tree, run } = generate(t, JSON.stringify({ 'o`"\n\r': 'n`"\n\r' }), profilesWith(nasty));
	assert.equal(run.status, 0, run.stderr);
	assert.equal(
		tree.read(OUTPUT),
		expected(['\t"o```"`n", "n```"`n"'], '"a``b``c `"d`" `"e`"`nf`ng \\n %x%"')
	);
});

test('the output has exactly one byte order mark and no carriage return', (t) => {
	const { tree } = generate(t, '{}', profilesWith('é\r\n'));
	const bytes = fs.readFileSync(path.join(tree.root, OUTPUT));
	assert.deepEqual([...bytes.subarray(0, 4)], [0xef, 0xbb, 0xbf, ';'.charCodeAt(0)]);
	assert.ok(!bytes.includes(13));
	assert.equal(tree.read(OUTPUT), expected([], '"é`n"'));
});

const REFUSALS = [
	...['null', '[]', '"x"', '3'].map((legacy) => [
		`legacy ids ${legacy}`,
		legacy,
		profilesWith('p'),
		'ai/data/legacy_ids.json must decode to a flat JSON object'
	]),
	...['{}', 'null', '"basic"'].map((profiles) => [
		`profiles ${profiles}`,
		'{}',
		profiles,
		'ai/data/profiles.json must decode to a JSON array'
	]),
	...[
		'[]',
		'[null]',
		'[{"id":"Basic","system_single":"p"}]',
		'[{"id":"basic"}]',
		'[{"id":"basic","system_single":""}]',
		'[{"id":"basic","system_single":["p"]}]'
	].map((profiles) => [
		`profiles ${profiles}`,
		'{}',
		profiles,
		'ai/data/profiles.json has no "basic" profile with a non-empty system_single'
	])
];

for (const [title, legacy, profiles, message] of REFUSALS)
	test(`refuses ${title} without writing`, (t) => {
		const { tree, run } = generate(t, legacy, profiles);
		assert.equal(run.status, 1);
		assert.ok(run.stderr.includes(`${SHARED}/${message}`), run.stderr);
		assert.ok(!tree.exists(OUTPUT));
	});
