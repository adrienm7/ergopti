// tools/test/svelte-site/server/site-server-features.test.mjs

/**
 * ==============================================================================
 * MODULE: Feature Lists Test
 * DESCRIPTION:
 * What the feature pages say of each system: the features it has, those it lacks
 * and why, what each version brought, and the pictures of the phone keyboard.
 *
 * ROOT CAUSE ENCODED:
 * A feature shown on a system that does not have it, or a reason written twice,
 * misleads a reader who chooses the application for that system.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';
import { up } from '../support/site-specifiers.mjs';

const both = (word) => ({ en: `${word} en`, fr: `${word} fr` });
const at = (...values) =>
	Object.fromEntries(
		['windows', 'macos', 'linux', 'android', 'ios'].map((id, i) => [id, values[i]])
	);
const text = (id, more = {}) =>
	Object.fromEntries(
		['en', 'fr'].map((language) => [
			language,
			{
				name: `${id} ${language}`,
				summary: `${id} does ${language}`,
				keywords: [id, language],
				...Object.fromEntries(
					Object.entries(more).map(([key, word]) => [key, `${word} ${language}`])
				)
			}
		])
	);
const DONE = { state: 'done' };
const setting = (id, ...systems) => ({ id, name: both(`set ${id}`), systems });

const FULL = {
	id: 'full',
	category: 'write',
	text: text('full', { details: 'more', example: 'such as' }),
	states: at({ state: 'beta', note: both('young') }, DONE, DONE, DONE, DONE),
	on: at(true, true, true, false, true),
	since: { computers: '1.0', android: '0.2' },
	page: 'keys',
	picture: 'star',
	settings: [setting('a', 'windows', 'android'), setting('b', 'linux')],
	repeated: { windows: 3 }
};
const DESKTOP = {
	...FULL,
	id: 'desktop',
	category: 'look',
	text: text('desktop'),
	states: at(
		{ state: 'planned' },
		DONE,
		DONE,
		{ state: 'refused', see: 'full' },
		{ state: 'refused', reason: both('No screen') }
	),
	since: {},
	page: null,
	picture: null,
	settings: [],
	repeated: {}
};
const TWIN = {
	...DESKTOP,
	id: 'twin',
	text: text('twin'),
	states: { ...DESKTOP.states, android: { state: 'planned' } }
};
const MODEL = {
	facts: [
		{ id: 'free', ...both('Free') },
		{ id: 'store', ...both('In a store'), systems: ['android'] }
	],
	systems: [
		{ id: 'windows', name: 'Windows', stage: null, published: true },
		{ id: 'macos', name: 'macOS', stage: 'beta', published: true },
		{ id: 'linux', name: 'Linux', stage: 'beta', published: true },
		{ id: 'android', name: 'Android', stage: 'beta', published: true },
		{ id: 'ios', name: 'iOS', stage: null, published: false }
	],
	categories: [
		{ id: 'write', ...both('Write') },
		{ id: 'look', ...both('Look') }
	],
	states: {
		done: both('yes'),
		beta: both('trial'),
		planned: both('later'),
		refused: both('no')
	},
	features: [FULL, DESKTOP, TWIN],
	unpublished: { ios: both('Not out yet') },
	versions: [
		{
			family: 'computers',
			versions: [
				{ version: '2.0', features: ['twin'] },
				{ version: '1.0', features: ['full', 'desktop'] }
			]
		},
		{ family: 'android', versions: [{ version: '0.2', features: ['full'] }] },
		{ family: 'ios', versions: [] }
	]
};

const line = (word) => both(word);
/** « full » has its guide; the two systems that do the same thing are already together. */
const GUIDES = {
	guides: {
		full: {
			ways: [
				{
					systems: ['windows', 'macos'],
					steps: [line('Open'), line('Click')]
				},
				{ systems: ['android'], steps: [line('Tap')] }
			],
			limits: [{ systems: ['windows', 'macos'], words: line('Slow') }],
			tips: [{ systems: null, words: line('Quick') }],
			windows: [{ window: 'keys', title: line('Keys'), width: 720, height: 480 }],
			related: ['desktop', 'full']
		}
	}
};

/** The lists over a model and its guides. */
const loadFeatures = (model, guides) =>
	loadServerModule('features.server.js', {
		[`${up(2)}content/data/_generated/user_features.json`]: { default: model },
		[`${up(2)}content/data/_generated/user_guides.json`]: { default: guides },
		[`${up(2)}content/learn/statuses.json`]: {
			default: { en: { beta: 'Beta' }, fr: { beta: 'Bêta' } }
		},
		'../i18n/index.js': {
			translator: (language) => ({
				t: (key, { name, systems, title }) => `${language}:${key}:${name ?? systems ?? title}`,
				locale: language
			})
		},
		'../i18n/languages.js': { DEFAULT_LANGUAGE: 'en' },
		'../navigation.js': {
			ROUTES: { features: '/all' },
			FEATURE_PAGES: Object.fromEntries(MODEL.systems.map(({ id }) => [id, `/of/${id}`]))
		}
	});
const features = await loadFeatures(MODEL, GUIDES);

test('each system has its stage in words and counts only what it has', () => {
	const systems = features.featureSystems('fr');
	assert.deepEqual(systems[0], {
		id: 'windows',
		name: 'Windows',
		stage: null,
		published: true,
		count: 1,
		route: '/of/windows'
	});
	assert.deepEqual(
		systems.map(({ id, stage, count, published }) => [id, stage, count, published]),
		[
			['windows', null, 1, true],
			['macos', 'Bêta', 3, true],
			['linux', 'Bêta', 3, true],
			['android', 'Bêta', 1, true],
			['ios', null, 1, false]
		]
	);
	assert.equal(features.featureSystems()[1].stage, 'Beta');
});

test('every feature is compared, and leads to its guide or to the first system that has it', () => {
	const { count, facts, parts } = features.comparedFeatures('fr');
	assert.equal(count, 3);
	// A fact of one system is not one of the application.
	assert.deepEqual(facts, [{ id: 'free', text: 'Free fr' }]);
	assert.deepEqual(
		parts.map(({ id, name, features: list }) => [id, name, list.map((one) => one.route)]),
		[
			['write', 'Write fr', ['/all/full']],
			['look', 'Look fr', ['/of/macos#desktop', '/of/macos#twin']]
		]
	);
	const [desktop] = parts[1].features;
	assert.deepEqual(desktop, {
		id: 'desktop',
		name: 'desktop fr',
		summary: 'desktop does fr',
		find: 'desktop fr',
		route: '/of/macos#desktop',
		states: [
			{ system: 'windows', has: false, word: 'later fr' },
			{ system: 'macos', has: true, word: 'yes fr' },
			{ system: 'linux', has: true, word: 'yes fr' },
			{ system: 'android', has: false, word: 'no fr' },
			{ system: 'ios', has: false, word: 'no fr' }
		]
	});
	assert.equal(features.comparedFeatures().parts[0].name, 'Write en');
});

test('a system shows its own settings, note and version, never the phone picture', () => {
	const windows = features.systemFeatures('windows', 'fr');
	assert.equal(windows.count, 1);
	assert.equal(windows.notice, null);
	assert.deepEqual(windows.facts, [{ id: 'free', text: 'Free fr' }]);
	assert.deepEqual(windows.parts, [
		{
			id: 'write',
			name: 'Write fr',
			features: [
				{
					id: 'full',
					name: 'full fr',
					summary: 'full does fr',
					details: 'more fr',
					example: 'such as fr',
					note: 'young fr',
					on: true,
					since: '1.0',
					page: 'keys',
					guide: '/all/full',
					picture: null,
					settings: [{ id: 'a', name: 'set a fr' }],
					repeated: 3
				}
			]
		}
	]);
	assert.deepEqual(windows.versions, [
		{ version: '1.0', features: [{ id: 'full', name: 'full fr' }] }
	]);
});

test('what a feature does not say is null, and only the phone keeps its picture', () => {
	const [, look] = features.systemFeatures('macos').parts;
	const [desktop] = look.features;
	assert.deepEqual(
		['details', 'example', 'note', 'since', 'picture', 'guide', 'repeated'].map(
			(key) => desktop[key]
		),
		[null, null, null, null, null, null, 0]
	);
	const android = features.systemFeatures('android');
	assert.equal(android.parts[0].features[0].picture, 'star');
	assert.deepEqual(
		android.facts.map(({ id }) => id),
		['free', 'store']
	);
});

test('a system that is not published has a notice and no details', () => {
	const ios = features.systemFeatures('ios');
	assert.equal(ios.notice, 'Not out yet en');
	assert.equal(ios.parts[0].features[0].details, null);
	assert.equal(ios.parts[0].features[0].example, 'such as en');
	assert.deepEqual(ios.versions, []);
});

test('a reason is written once, the one that explains the most first', () => {
	const entry = (id) => ({ id, name: `${id} en` });
	assert.deepEqual(features.systemFeatures('windows').lacks, [
		{ why: 'later en.', features: [entry('desktop'), entry('twin')] }
	]);
	assert.deepEqual(features.systemFeatures('ios').lacks, [
		{ why: 'No screen en', features: [entry('desktop'), entry('twin')] }
	]);
	assert.deepEqual(features.systemFeatures('android').lacks, [
		{ why: 'en:features.system.see:full en', features: [entry('desktop')] },
		{ why: 'later en.', features: [entry('twin')] }
	]);
	assert.deepEqual(features.systemFeatures('macos').lacks, []);
});

test('what is done otherwise says by which feature', async () => {
	const other = structuredClone(GUIDES);
	other.guides.desktop = other.guides.full;
	const own = await loadFeatures(MODEL, other);
	assert.equal(own.featureGuide('desktop').states[3].why, 'en:features.system.see:full en');
	assert.equal(own.featureGuide('desktop').states[4].why, 'No screen en');
});

test('a guide says each way once, where the feature exists and what is beside it', () => {
	assert.deepEqual(features.guidedFeatures(), ['full']);
	const guide = features.featureGuide('full', 'fr');
	assert.deepEqual(
		[guide.id, guide.name, guide.summary, guide.details, guide.example, guide.picture],
		['full', 'full fr', 'full does fr', 'more fr', 'such as fr', 'star']
	);
	assert.deepEqual(guide.ways, [
		{
			systems: ['windows', 'macos'],
			title: 'fr:features.guide.on:Windows et macOS',
			steps: ['Open fr', 'Click fr']
		},
		{
			systems: ['android'],
			title: 'fr:features.guide.on:Android',
			steps: ['Tap fr']
		}
	]);
	assert.deepEqual(guide.windows, [
		{
			light: 'img/windows/keys-fr-light.webp',
			dark: 'img/windows/keys-fr-dark.webp',
			alt: 'fr:features.guide.window.alt:Keys fr',
			caption: 'fr:features.guide.window.caption:Keys fr',
			width: 720,
			height: 480
		}
	]);
	assert.deepEqual(guide.limits, [{ systems: 'Windows et macOS', text: 'Slow fr' }]);
	assert.deepEqual(guide.tips, [{ systems: null, text: 'Quick fr' }]);
	assert.deepEqual(guide.states.slice(0, 2), [
		{ id: 'windows', name: 'Windows', word: 'trial fr', since: '1.0', why: 'young fr' },
		{ id: 'macos', name: 'macOS', word: 'yes fr', since: '1.0', why: null }
	]);
	assert.equal(guide.states.at(-1).since, null);
	// One that has no guide yet is still reached, on the page of a system.
	assert.deepEqual(guide.related, [
		{ id: 'desktop', name: 'desktop fr', route: '/of/macos#desktop' },
		{ id: 'full', name: 'full fr', route: '/all/full' }
	]);
	assert.equal(features.featureGuide('full').name, 'full en');
});

/** The reader of the pictures, over PNG headers of the given sizes. */
async function pictures(sizes) {
	const read = [];
	const { phonePictures } = await loadServerModule('phone-pictures.server.js', {
		'node:fs': {
			readFileSync: (file) => {
				const name = file.split(/[\\/]/).at(-1);
				read.push(name);
				const [width, height] = sizes[name];
				const header = Buffer.alloc(24);
				header.writeUInt32BE(width, 16);
				header.writeUInt32BE(height, 20);
				return header;
			}
		},
		'./driver-files.server.js': { repoPaths: { abs: (...parts) => `/${parts.join('/')}` } }
	});
	return { phonePictures, read };
}

test('a picture has the size its file says, and its two looks the same one', async () => {
	const sizes = {
		'star-light.png': [1080, 700],
		'star-dark.png': [1080, 700],
		'wide-light.png': [90, 40],
		'wide-dark.png': [91, 40],
		'tall-light.png': [90, 40],
		'tall-dark.png': [90, 41]
	};
	const { phonePictures, read } = await pictures(sizes);
	assert.deepEqual(phonePictures(['star']), { star: { scene: 'star', width: 1080, height: 700 } });
	assert.deepEqual(read, ['star-light.png', 'star-dark.png']);
	assert.deepEqual(phonePictures([]), {});
	for (const scene of ['wide', 'tall'])
		assert.throws(() => phonePictures([scene]), {
			message: `phone pictures: ${scene} has two sizes`
		});
});
