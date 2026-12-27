// tools/test/test-mutation-shared-data-profiles.cjs

/**
 * ==============================================================================
 * MODULE: LLM Profile Selector Behaviors
 * DESCRIPTION:
 * How user profiles merge over the built-in ones, which profile answers an id,
 * and which system prompt a profile gives for a set of variables.
 *
 * FEATURES & RATIONALE:
 * 1. The module's own vectors are replayed against the shipped profile
 *    catalogue, which a driver reads and passes in.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');

const { shared } = require('../lib/paths.cjs');
const { loadCjsModule } = require('../lib/host/load-cjs-module.cjs');

const selector = loadCjsModule(shared('core', 'text', 'data', 'domain', 'ProfileSelector.js'));
const { getAllProfiles, getActiveProfile, resolveSystemPrompt } = selector;

// ===============================
// ===== 1) Catalogue ============
// ===============================

assert.deepEqual(selector.loadBuiltInProfiles(), [], 'the driver reads the file, not this module');
assert.equal(selector.PROFILES_JSON_PATH, '../llm/profiles.json');
assert.deepEqual(getAllProfiles(), []);

const first = { id: 'basic', system_single: 'one' };
const second = { id: 'other', system_single: 'two' };
const replacement = { id: 'basic', system_single: 'three' };
assert.deepEqual(
	getAllProfiles([first, { system_single: 'no id' }, second, { id: '' }, replacement]),
	[replacement, second],
	'the last profile of an id wins, at the place of the first; no id, no profile'
);

assert.equal(getActiveProfile('other', [first, second]), second);
assert.equal(getActiveProfile('absent', [second, first]), first, 'falls back to basic');
assert.equal(getActiveProfile('absent', [second]), null);
assert.equal(getActiveProfile('basic'), null);

// ===============================
// ===== 2) System prompt ========
// ===============================

const none = { system: null, is_batch: false };
assert.deepEqual(resolveSystemPrompt(null), none);
assert.deepEqual(resolveSystemPrompt(undefined, { n: 3 }), none);

const template = '{context}|{tail}|{min_words}|{max_words}|{n}|{language}|{other}|{toString}';
assert.deepEqual(resolveSystemPrompt({ system_single: template }), {
	system: '||1|5|1|fr|{other}|{toString}',
	is_batch: false
});
assert.equal(
	resolveSystemPrompt(
		{ system_single: template },
		{ context: 'c', tail: 't', min_words: 0, max_words: 9, n: 2, language: 'en' }
	).system,
	'c|t|0|9|2|en|{other}|{toString}'
);
assert.equal(
	resolveSystemPrompt({ system_single: template }, { min_words: null, max_words: null }).system,
	'||1|5|1|fr|{other}|{toString}'
);
// What the user typed is never read as a placeholder or a replacement pattern.
assert.equal(
	resolveSystemPrompt({ system_single: '[{context}]' }, { context: '{n} $& $1' }).system,
	'[{n} $& $1]'
);

assert.deepEqual(resolveSystemPrompt({ raw_prompt: '{context}', batch: true }, { n: 4 }), {
	system: '{context}',
	is_batch: false
});
for (const raw of ['', 5, null]) {
	assert.equal(resolveSystemPrompt({ raw_prompt: raw, system_single: 'S' }).system, 'S');
}

const batch = { batch: true, system_single: 'BASE', system_multi_template: '{n} of {n}' };
assert.deepEqual(resolveSystemPrompt(batch, { n: 2 }), {
	system: 'BASE\n\n2 of 2',
	is_batch: true
});
for (const [profile, n] of [
	[batch, 1],
	[{ ...batch, batch: 1 }, 2],
	[{ ...batch, batch: false }, 2],
	[{ ...batch, system_multi_template: '' }, 2],
	[{ ...batch, system_multi_template: ['x'] }, 2],
	[{ ...batch, system_multi_template: undefined }, 2]
]) {
	assert.deepEqual(resolveSystemPrompt(profile, { n }), { system: 'BASE', is_batch: false });
}
for (const single of [undefined, '', 7]) {
	assert.deepEqual(resolveSystemPrompt({ system_single: single }), none);
	assert.deepEqual(resolveSystemPrompt({ ...batch, system_single: single }, { n: 2 }), {
		system: null,
		is_batch: true
	});
}

// ===============================
// ===== 3) Driver vectors =======
// ===============================

const shipped = JSON.parse(fs.readFileSync(shared('ai', 'data', 'profiles.json'), 'utf8'));
const vectors = selector.profileSelectorTestVectors();
assert.equal(new Set(vectors.map((vector) => vector.id)).size, vectors.length);

/** Calls what a vector names, the shipped catalogue standing for the built-ins. */
function replay({ call, args }) {
	if (call === 'getActiveProfile') return getActiveProfile(args[0], [...shipped, ...args[1]]);
	if (call === 'getAllProfiles') return getAllProfiles([...shipped, ...args[0]]);
	assert.equal(call, 'resolveSystemPrompt');
	return resolveSystemPrompt(...args);
}

for (const vector of vectors) {
	assert.ok(vector.id && vector.description, `${vector.id}: named and described`);
	const result = replay(vector);
	const check = vector.assert;
	const found = check.field ? result[check.field] : result;
	if ('value' in check) assert.strictEqual(found, check.value, vector.id);
	if (check.not_null) assert.ok(found !== null && found !== undefined, vector.id);
	if ('starts_with' in check) {
		assert.ok(check.starts_with && found.startsWith(check.starts_with), vector.id);
	}
	if ('contains' in check) {
		assert.ok(check.contains && found.includes(check.contains), vector.id);
	}
	if ('min_length' in check) assert.ok(found.length >= check.min_length, vector.id);
}

// Each vector still shows the case it is named after.
const byId = Object.fromEntries(vectors.map((vector) => [vector.id, vector]));
const argsOf = (id) => byId[id].args;
assert.equal(argsOf('resolve_known_profile')[0], 'basic');
assert.ok(
	!shipped.some((profile) => profile.id === argsOf('resolve_unknown_falls_back_to_basic')[0])
);
assert.equal(argsOf('user_profile_overrides_builtin')[0], 'basic');
assert.ok(argsOf('inject_basic_context')[0].system_single.includes('{context}'));
assert.ok(argsOf('inject_language_placeholder')[0].system_single.includes('{language}'));
assert.ok(argsOf('raw_prompt_short_circuit')[0].raw_prompt.includes('{context}'));
assert.ok(argsOf('raw_prompt_short_circuit')[1].context);
assert.ok(argsOf('typed_placeholder_not_expanded')[1].context.includes('{n}'));
assert.ok(argsOf('batch_footer_pattern')[1].n > 1);
assert.equal(byId.batch_mode_returns_is_batch_true.assert.value, true);

console.log('PASS LLM profile selector behaviors');
