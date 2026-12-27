// tools/test/test-user-features.cjs

/**
 * ==============================================================================
 * MODULE: User Features Gate
 * DESCRIPTION:
 * Nobody can add a feature and forget to describe it, and nothing can describe a
 * feature the app does not have. Runs the check over the repository, then plants
 * each mistake in a copy of what it reads and expects its line.
 *
 * ROOT CAUSE:
 * What the app does was written by hand on the site, in the README files and in
 * the texts of the stores. Each was right when written: the gallery still counted
 * 335 settings when there were 423, and a text of a store said « tu » where the
 * site addresses nobody.
 *
 * WHAT IS CHECKED:
 * 1. Every setting, action heading, hotstring family, phone setting and module is
 *    in a feature, and every feature names only what exists.
 * 2. A state never contradicts the settings of the systems.
 * 3. The generated pages, documents and store texts are those of the features, and
 *    each store text is within its limit.
 * 4. The pages, the pictures and the numbers the features name exist.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../lib/repo-paths.cjs');
const { featureProblems } = require('../lib/features/user-features-check.cjs');
const { loadUserFeatures, plainLabel, readAll } = require('../lib/features/user-features.cjs');
const { newIn, storeTexts } = require('../lib/features/store-texts.cjs');
const { LIMITS } = require('../lib/features/user-feature-outputs.cjs');
const { stale } = require('../codegen/site/codegen-user-features.cjs');
const { lists } = require('../codegen/site/codegen-user-feature-lists.cjs');

const all = readAll();

/** What the check says once something is changed in a copy. */
function planted(change) {
	const copy = {
		registry: structuredClone(all.registry),
		files: structuredClone(all.files),
		sources: {
			...all.sources,
			settings: new Map(all.sources.settings),
			phone: new Map(all.sources.phone),
			phoneWords: { ...all.sources.phoneWords },
			actions: new Map(all.sources.actions),
			families: [...all.sources.families],
			modules: [...all.sources.modules]
		}
	};
	const feature = (id) =>
		copy.files.flatMap(({ data }) => data.features).find((entry) => entry.id === id);
	change(copy, feature);
	return featureProblems(copy);
}

/** A planted mistake gives a line that says so, and only what it caused. */
function refuses(what, change, expected) {
	const problems = planted(change);
	assert.ok(
		problems.some((problem) => expected.test(problem)),
		`${what}: expected ${expected}, got ${problems.join(' | ') || 'nothing'}`
	);
}

// ===============================================
// ======= 1/ The repository as it is =======
// ===============================================

assert.deepEqual(featureProblems(all), [], 'every feature is described, and nothing else is');
assert.deepEqual(stale(), [], 'run npm run codegen:user-features');

// ===========================================
// ======= 2/ Something new, not told =======
// ===========================================

const setting = all.sources.settings.get('hotstrings.dictionary.autocorrect');
refuses(
	'a new setting',
	({ sources }) => sources.settings.set('new.one', { ...setting, path: 'new.one' }),
	/setting « new\.one » is in no feature/
);
refuses(
	'a new phone setting',
	({ sources }) => sources.phone.set('newRow', { type: 'switch', id: 'newRow', label: 'Neuf' }),
	/phone setting « newRow » is in no feature/
);
refuses(
	'a phone setting without English',
	({ sources }) => delete sources.phoneWords.caps,
	/« caps » has no English/
);
refuses(
	'a new kind of action',
	({ sources }) => sources.actions.set('lamps', new Set(['ahk'])),
	/action heading « lamps » is in no feature/
);
refuses(
	'a new hotstring family',
	({ sources }) => sources.families.push('german_magickey'),
	/hotstring family « german_magickey » is in no feature/
);
const lamps = {
	name: 'lamps',
	dir: path.posix.join(repoPaths.rel('packages'), 'lamps'),
	kind: 'package'
};
refuses(
	'a new module',
	({ sources }) => sources.modules.push(lamps),
	/the module lamps has no \S+\/lamps\/user-features\.json/
);
refuses(
	'a setting without a name',
	(copy, feature) => delete feature('ai-suggestions').names['llm.enabled'],
	/« llm\.enabled » has no en name/
);

// ==============================================
// ======= 3/ Something told, not there =======
// ==============================================

refuses(
	'a setting that is gone',
	({ sources }) => sources.settings.delete('hotstrings.reminder_mode'),
	/covers the setting « hotstrings\.reminder_mode », which does not exist/
);
refuses(
	'a phone setting that is gone',
	({ sources }) => sources.phone.delete('glideWords'),
	/covers the phone setting « glideWords », which does not exist/
);
refuses(
	'a setting told twice',
	(copy, feature) => feature('app-behavior').covers.settings.push('script.locale'),
	/setting « script\.locale » is in two features/
);
refuses(
	'a picture that is gone',
	(copy, feature) => (feature('swipe-typing').picture = 'gone'),
	/shows the picture « gone »/
);

// ============================================
// ======= 4/ States the code denies =======
// ============================================

refuses(
	'not there, and it is',
	(copy, feature) => (feature('swipe-typing').systems.android = 'planned'),
	/swipe-typing says « planned » of android, whose settings or actions have it/
);
refuses(
	'there, and iOS has no such setting',
	(copy, feature) => (feature('learned-touches').systems.ios = 'done'),
	/learned-touches says « done » of ios, whose data say « planned »/
);
refuses(
	'a system without a word',
	(copy, feature) => delete feature('workflows').systems.linux,
	/workflows says nothing of linux/
);
refuses(
	'impossible without a reason',
	(copy, feature) => delete feature('real-keyboard').systems.ios,
	/real-keyboard does not say why ios cannot have it/
);
refuses(
	'another feature that is not there either',
	(copy, feature) => (feature('caps-word').systems.ios = { see: 'swipe-typing' }),
	/sends to « swipe-typing » on ios/
);

// =========================================
// ======= 5/ Words that do not hold =======
// =========================================

const words = (language, field, text) => (copy, feature) =>
	(feature('workflows').text[language][field] = text);
refuses(
	'someone addressed',
	words('fr', 'summary', 'Tu enchaînes les étapes.'),
	/speaks to someone/
);
refuses('two sentences', words('en', 'summary', 'Several steps. One key.'), /one sentence/);
refuses('a name too long', words('en', 'name', 'x'.repeat(61)), /61 characters, at most 60/);
refuses(
	'a device for its system',
	words('en', 'summary', 'It works on the iPhone.'),
	/call the system iOS/
);
refuses(
	'a device for its system in the registry',
	({ registry }) => (registry.unpublished.ios.fr = 'Rien pour iPad.'),
	/user-features\.json: call the system iOS/
);
assert.deepEqual(
	planted(words('en', 'details', 'An iPad has a wider screen.')),
	[],
	'a sentence about the device keeps its name'
);
refuses('a name already taken', words('en', 'name', 'Text expansion'), /has the en name of/);
refuses(
	'a field no schema knows',
	(copy, feature) => (feature('workflows').price = 'free'),
	/price/
);
assert.throws(
	() => planted(words('en', 'summary', 'It speaks {n:unknown} languages.')),
	/no list « unknown »/
);

// ===================================
// ======= 6/ Texts of the stores =======
// ===================================

const model = loadUserFeatures(all);
const texts = storeTexts(model, all.registry);
assert.equal(
	Object.keys(texts).length,
	Object.values(LIMITS).flatMap(Object.keys).length * all.registry.languages.length,
	'every field of every store, in every language'
);
/** The texts of the stores once the short sentence of Google Play is this long. */
const withShort = (length) => {
	const registry = structuredClone(all.registry);
	registry.stores.texts.en.short = 'x'.repeat(length);
	return () => storeTexts(model, registry);
};
assert.doesNotThrow(withShort(LIMITS['google-play']['short_description.txt']));
assert.throws(
	withShort(LIMITS['google-play']['short_description.txt'] + 1),
	/81 characters, at most 80/
);

const PLAY = texts['google-play/en-US/full_description.txt'];
const APPLE = texts['app-store/en-US/description.txt'];
for (const { id, importance, states, text } of model.features) {
	const named = `• ${text.en.name}: `;
	const [android, ios] = [states.android.state, states.ios.state].map((state) => state === 'done');
	if (importance === 1 && android) assert.ok(PLAY.includes(named), `Google Play names ${id}`);
	if (!android) assert.ok(!PLAY.includes(named), `Google Play promises ${id}`);
	if (!ios) assert.ok(!APPLE.includes(named), `the App Store promises ${id}`);
}

// A version brings what exists since it, its corrections included.
const since = (android) => ({ since: { android } });
const versions = [
	since('0.45.0'),
	since('0.45.1'),
	since('0.44.0'),
	{ since: { computers: '0.45.0' } }
];
assert.deepEqual(newIn(versions, 'android', '0.45.1'), versions.slice(0, 2));

// ==========================================
// ======= 7/ Numbers, labels, pages =======
// ==========================================

assert.equal(plainLabel('  ↳ Info: 12 %s'), 'Info: 12');
assert.equal(plainLabel("✍️ Délai d'attente : %s"), 'Délai d’attente');
assert.equal(plainLabel('Mode: {1}'), 'Mode');

// The features say after how many touches the areas of the keys move.
const aims = fs.readFileSync(
	repoPaths.abs('ergoptia.android', 'src', 'keyboard', 'Aims.java'),
	'utf8'
);
const [, least] = /\bLEAST = (\d+);/.exec(aims);
const learned = model.features.find(({ id }) => id === 'learned-touches');
for (const language of all.registry.languages)
	assert.ok(learned.text[language].summary.includes(` ${least} `), `${language}: ${least} touches`);

/** The parts that only a module or the formatter, loaded later, can answer. */
async function later() {
	const navigation = pathToFileURL(repoPaths.abs('site.lib', 'navigation.js'));
	const { FEATURE_PAGES, ROUTES } = await import(navigation);
	for (const { id, page } of model.features)
		if (page) assert.ok(ROUTES[page], `${id} leads to « ${page} », which is no page of the site`);
	assert.deepEqual(
		Object.keys(FEATURE_PAGES),
		model.systems.map(({ id }) => id),
		'every system has its page'
	);
	for (const { file, now, text } of await lists())
		assert.equal(now, text, `${file} is stale; run npm run codegen:user-features`);
}

later()
	.then(() =>
		console.log(
			`User features: ${model.features.length} features, ${Object.keys(texts).length} store texts OK`
		)
	)
	.catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
