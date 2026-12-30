// tools/test/mutation/tools/modules/user-features-check.test.js

/**
 * ==============================================================================
 * MODULE: User Features Check, The Registry And The Words
 * DESCRIPTION:
 * Plants in a copy of the described features the mistakes test-user-features.cjs
 * does not: names, repeated kinds, reasons, categories, clips and typed signs.
 *
 * ROOT CAUSE ENCODED:
 * The site, the README files and the stores are written from these descriptions. A
 * reason nobody gives or a clip that is gone is published as it is.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import check from '../../../../lib/features/user-features-check.cjs';
import described from '../../../../lib/features/user-features.cjs';

const all = described.readAll();
const FEATURE = 'workflows';

/** The problems of a copy, once something of it is changed. */
function problemsAfter(change) {
	const copy = {
		registry: structuredClone(all.registry),
		files: structuredClone(all.files),
		sources: { ...all.sources, phoneWords: { ...all.sources.phoneWords } }
	};
	const features = copy.files.flatMap(({ data }) => data.features);
	change(copy, (id) => features.find((feature) => feature.id === id));
	return check.featureProblems(copy);
}

/** Each case: what is wrong, how it is planted, the line that must say it. */
function refuse(cases) {
	for (const [what, change, expected] of cases)
		test(what, () => {
			const problems = problemsAfter(change);
			assert.ok(
				problems.some((problem) => problem.includes(expected)),
				`expected « ${expected} », got ${problems.slice(0, 5).join(' | ') || 'nothing'}`
			);
		});
}

const told = (field, text) => (_, feature) => (feature(FEATURE).text.en[field] = text);
const covering = (pattern) => (_, feature) => (feature(FEATURE).covers = { repeats: [pattern] });
const having = (field, value) => (_, feature) => (feature(FEATURE)[field] = value);

test('the descriptions of the repository hold', () => {
	assert.deepEqual(
		problemsAfter(() => {}),
		[]
	);
});

refuse([
	["a typewriter's apostrophe", told('details', "It's a chain of steps."), "write ’, not '"],
	['a dash typed by hand', told('details', 'One step - then one.'), 'a dash or three dots typed'],
	['details without a period', told('details', 'One step after another'), 'en details: no period']
]);

refuse([
	['repeats of nothing', covering('gone.*'), 'repeats « gone.* », which no setting matches'],
	['repeats of several kinds', covering('llm.*'), 'whose settings are of several kinds'],
	[
		'a name for the setting of another feature',
		having('names', { 'script.locale': 'Language' }),
		'names « script.locale », which it does not cover'
	],
	[
		'a name with a value to fill',
		(_, feature) => (feature('ai-suggestions').names['llm.enabled'] = { en: 'AI %s', fr: 'IA' }),
		'the en name of « llm.enabled » still holds a value: AI %s'
	],
	[
		'English for a phone setting that is gone',
		({ sources }) => (sources.phoneWords.gone = { label: 'Gone' }),
		'translates « gone », which no phone has'
	]
]);

const [excused] = Object.keys(all.registry.without);
const describedModule = all.sources.modules.find(({ dir }) =>
	all.files.some((file) => file.dir === dir)
).name;
const [impossible] = Object.entries(all.registry.reasons).find(
	([, { state }]) => state === 'impossible'
);
refuse([
	[
		'an excuse for a module that has features',
		({ registry }) => (registry.without[describedModule] = 'none'),
		`says the module ${describedModule} has no feature, and it has some`
	],
	[
		'an excuse for a module that is gone',
		({ sources }) => (sources.modules = sources.modules.filter(({ name }) => name !== excused)),
		`excuses the module « ${excused} », which does not exist`
	],
	[
		'a refusal of iOS its settings call a delay',
		(_, feature) => (feature('learned-touches').systems.ios = { reason: impossible }),
		'says « impossible » of ios, whose settings.toml says « planned »'
	],
	[
		'a reason that does not exist',
		having('systems', { linux: { reason: 'gone' } }),
		'gives linux the reason « gone », which does not exist'
	],
	[
		'a reason nobody gives',
		({ registry }) => (registry.reasons.unused = registry.reasons[impossible]),
		'no feature gives the reason « unused »'
	],
	[
		'an empty category',
		({ registry }) => registry.categories.push({ ...registry.categories[0], id: 'empty' }),
		'the category « empty » is empty'
	],
	['a category that is gone', having('category', 'gone'), 'the category « gone », which does not'],
	['a clip that is gone', having('clip', 'gone'), 'shows the clip « gone », which does not exist'],
	['a feature of no version', having('since', {}), 'does not say since which version'],
	['an id already taken', having('id', 'app-behavior'), 'has the id of ']
]);

/** A computer's setting only Windows has, and the kind of its reason. */
const windowsOnly = (kind) => ({
	settings: new Map([['a', { path: 'a', platforms: ['ahk'], reason_key: 'why' }]]),
	kinds: { why: kind },
	locales: { en: { why: 'Because.' }, fr: {} }
});

test('a setting a computer lacks says why, and whether it can come', () => {
	const stateOn = (system, sources) =>
		described.derivedState({ covers: { settings: ['a'] } }, system, sources);
	const reason = { en: 'Because.', fr: null };
	for (const [kind, state] of [
		['not_yet', 'planned'],
		['os_api', 'impossible'],
		['os_concept', 'impossible'],
		['other', 'absent']
	]) {
		assert.deepEqual(stateOn('windows', windowsOnly(kind)), { state: 'done' });
		assert.deepEqual(stateOn('linux', windowsOnly(kind)), { state, reason }, kind);
	}
	const silent = windowsOnly('os_api');
	delete silent.settings.get('a').reason_key;
	assert.deepEqual(stateOn('macos', silent), { state: 'absent', reason: null });
});
