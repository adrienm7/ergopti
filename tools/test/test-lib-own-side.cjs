// tools/test/test-lib-own-side.cjs

/**
 * ==============================================================================
 * MODULE: Our Side Of The Comparisons Test
 * DESCRIPTION:
 * Our own answers in the comparisons of the site come from the list of what each
 * product does on each system: planted lists give each possible answer, and an
 * answer tied to nothing, or to a feature that is gone, stops the build.
 *
 * ROOT CAUSE ENCODED:
 * The answers were typed by hand, and the app was missing from its own table
 * (maintainer, 2026-12-29).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadCompetitors } = require('../lib/site/competitors/competitors.cjs');
const { siteOurs } = require('../lib/site/competitors/competitors-site.cjs');
const { ownSide } = require('../lib/site/competitors/own-side.cjs');
const products = require('../lib/product/products.cjs');

const SYSTEMS = [
	{ id: 'windows', published: true },
	{ id: 'macos', published: true },
	{ id: 'android', published: true },
	{ id: 'ios', published: false }
];
/** A feature, by its state on each system in the order above. */
const feature = (id, ...states) => ({
	id,
	states: Object.fromEntries(SYSTEMS.map((system, i) => [system.id, states[i]]))
});
const done = { state: 'done' };
const beta = { state: 'beta' };
const planned = { state: 'planned' };
const impossible = { state: 'impossible' };

const MODEL = {
	systems: SYSTEMS,
	facts: [{ id: 'free' }],
	features: [
		feature('everywhere', done, beta, done, planned),
		feature('computers', done, done, impossible, planned),
		feature('phone', planned, impossible, done, done),
		feature('announced', planned, planned, planned, done),
		feature('other-way', done, { state: 'impossible', see: 'everywhere' }, done, planned),
		feature('dead-end', done, { state: 'impossible', see: 'announced' }, done, planned)
	]
};
/** A source the repository holds, as each answer must name one. */
const SOURCE = 'AGENTS.md';
const MODULES = [{ dir: 'mod', platforms: { windows: true, macos: true, android: false } }];

/** What a module, or the app, answers when it is tied so. */
function sideOf(ties, dir = 'app') {
	const ergopti = Object.entries(ties).map(([key, tie]) => ({ key, source: SOURCE, ...tie }));
	return ownSide([{ dir, module: dir, file: { ergopti } }], MODEL, MODULES)[0];
}

const answers = sideOf({
	all: { user_features: ['everywhere'] },
	some: { user_features: ['computers'] },
	together: { user_features: ['computers', 'phone'] },
	soon: { user_features: ['announced'] },
	otherwise: { user_features: ['other-way'] },
	nowhere: { user_features: ['dead-end'] },
	early: { user_features: ['phone'] },
	limited: { user_features: ['everywhere'], limit: 'Not the letters' },
	fact: { project: ['free'] },
	ruled: { ruled_out_by: ['free'] },
	none: { absent: true }
});
assert.deepEqual(answers.systems, ['windows', 'macos', 'android'], 'the published systems alone');
assert.deepEqual(
	answers.features.map(({ key, support, missing, planned, limit }) => [
		key,
		support,
		missing,
		planned,
		limit
	]),
	[
		['all', 'yes', [], [], null],
		['some', 'partial', ['android'], [], null],
		['together', 'yes', [], [], null],
		// It works on a system that is not published: nobody can have it yet.
		['soon', 'no', [], [], null],
		['otherwise', 'yes', [], [], null],
		// The other feature is only announced there: it will come.
		['nowhere', 'partial', [], ['macos'], null],
		['early', 'partial', ['macos'], ['windows'], null],
		['limited', 'partial', [], [], 'Not the letters'],
		['fact', 'yes', [], [], null],
		['ruled', 'no', [], [], null],
		['none', 'no', [], [], null]
	]
);

// The page that shows how to use it is the one of the first feature, for what we have alone.
assert.deepEqual(
	answers.features.filter(({ guide }) => guide).map(({ key, guide }) => [key, guide]),
	[
		['all', 'everywhere'],
		['some', 'computers'],
		['together', 'computers'],
		['otherwise', 'other-way'],
		['nowhere', 'dead-end'],
		['early', 'phone'],
		['limited', 'everywhere']
	]
);

// Products of the phones are compared with what ours does on the phones.
const onPhones = ownSide(
	[
		{
			dir: 'app',
			module: 'app',
			file: {
				systems: ['android', 'ios'],
				ergopti: [{ key: 'a', source: SOURCE, user_features: ['phone'] }]
			}
		}
	],
	MODEL,
	MODULES
)[0];
assert.deepEqual(onPhones.systems, ['android'], 'the published ones of them');
assert.equal(onPhones.features[0].support, 'yes');

// A module that does not run on a system is not blamed for it.
const module_ = sideOf({ some: { user_features: ['computers'] } }, 'mod');
assert.deepEqual(module_.systems, ['windows', 'macos']);
assert.equal(module_.features[0].support, 'yes');

/** What stops the build, one tie at a time. */
for (const [tie, message] of [
	[{}, /needs exactly one of user_features, project, ruled_out_by, absent/],
	[{ user_features: ['everywhere'], absent: true }, /needs exactly one of/],
	[{ user_features: ['everywhere', 'gone'] }, /answered by « gone », which no longer exists/],
	[{ project: ['gone'] }, /answered by « gone », which no longer exists/],
	[{ ruled_out_by: ['everywhere'] }, /answered by « everywhere », which no longer exists/],
	[{ project: ['free'], limit: 'x' }, /has a limit, which only a feature can have/],
	[{ absent: true, source: 'no/such/file.md' }, /names the source « no\/such\/file\.md »/]
])
	assert.throws(() => sideOf({ column: tie }), message, JSON.stringify(tie));
assert.throws(() => sideOf({ a: {}, b: {} }), /« a »[^\n]*\n[^\n]*« b »/, 'every fault is listed');

// The real lists: the app is in its own comparison, and so is every product of ours.
const real = siteOurs(loadCompetitors());
for (const name of [products.name('app', 'folder'), 'ergotype', 'analyzer', 'optimizer', 'editor'])
	assert.ok(
		real.some(({ module }) => module === name),
		`${name} is in its own comparison`
	);
console.log('[OK] our side of the comparisons: computed from what each product does.');
