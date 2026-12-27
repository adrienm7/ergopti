// tools/test/test-mutation-shared-data-s-profile-vectors.cjs

/**
 * ==============================================================================
 * MODULE: LLM Profile Selector Shipped Vectors
 * DESCRIPTION:
 * What each shared vector supplies and the full answer it gives, so that a
 * vector cannot drift into a weaker case that its own assertion still passes.
 *
 * FEATURES & RATIONALE:
 * 1. Every variable a vector supplies is read through a probe prompt, as the
 *    macOS and Linux contract does for its own vectors.
 * 2. Expected prompts are written by hand.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const { shared } = require('../lib/paths.cjs');
const { loadCjsModule } = require('../lib/host/load-cjs-module.cjs');

const selector = loadCjsModule(shared('core', 'text', 'data', 'domain', 'ProfileSelector.js'));
const byId = Object.fromEntries(
	selector.profileSelectorTestVectors().map((vector) => [vector.id, vector])
);

// Shows every variable a prompt can carry.
const PROBE = '{context}|{tail}|{min_words}|{max_words}|{n}|{language}';

// Per prompt vector: profile id, whether it batches, the probed variables, the prompt.
const PROMPTS = [
	['inject_basic_context', 'basic', false, 'bonjour||2|5|1|fr', 'Context: bonjour — 2–5 words.'],
	['inject_language_placeholder', 'basic', false, '||1|5|1|en', 'Default language: en.'],
	['batch_footer_pattern', 'batch_test', true, 'ctx||1|5|5|fr', 'BASE\n\nFOOTER n=5'],
	[
		'batch_mode_returns_is_batch_true',
		'batch_test',
		true,
		'test||1|5|3|fr',
		'Single: test\n\nBatch n=3: test'
	],
	['typed_placeholder_not_expanded', 'basic', false, '{n} 100%||1|5|3|fr', 'ctx={n} 100% n=3'],
	['raw_prompt_short_circuit', 'raw', false, 'hello||1|5|1|fr', 'JUST {context} VERBATIM']
];

for (const [id, profileId, batch, variables, system] of PROMPTS) {
	const [profile, vars] = byId[id].args;
	assert.equal(profile.id, profileId, `${id}: profile`);
	assert.equal(profile.batch, batch, `${id}: batch`);
	assert.equal(selector.resolveSystemPrompt({ system_single: PROBE }, vars).system, variables, id);
	assert.deepEqual(
		selector.resolveSystemPrompt(profile, vars),
		{ system, is_batch: batch },
		`${id}: answer`
	);
}

const [unknownId] = byId.resolve_unknown_falls_back_to_basic.args;
assert.ok(unknownId.length > 0, 'an unknown id is still an id');
assert.notEqual(unknownId, 'basic');

const [, userProfiles] = byId.user_profile_overrides_builtin.args;
assert.equal(userProfiles[0].batch, false, 'the override does not batch');

assert.deepEqual(byId.get_all_profiles_includes_builtins.assert, { min_length: 3 });
assert.equal(byId.resolve_known_profile.assert.not_null, true);
assert.equal(byId.inject_basic_context.assert.not_null, true);

console.log('PASS LLM profile selector shipped vectors');
