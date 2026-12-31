// tools/test/svelte-site/server/site-server-family-tools.test.mjs

/**
 * ==============================================================================
 * MODULE: Family Tools Behavior
 * DESCRIPTION:
 * Runs familyTools() of lib/server/catalogue.server.js over tools written here:
 * ours first, the others by name, and what stops a build.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const MOVES = {
	alfred: 'how-to-move-from-alfred-snippets',
	autohotkey: 'how-to-move-from-autohotkey',
	espanso: 'how-to-move-from-espanso',
	kanata: 'how-to-move-from-kanata',
	'karabiner-elements': 'how-to-move-from-karabiner-elements',
	'macos-text-replacements': 'how-to-import-macos-text-replacements',
	raycast: 'how-to-move-from-raycast-snippets',
	'text-blaze': 'how-to-move-from-text-blaze',
	textexpander: 'how-to-move-from-textexpander'
};
const APP = 'app-folder';
const FAMILIES = ['analyzer', 'optimizer', 'editor', 'hotstrings', APP];

const judgement = (word) => ({
	description: `${word} described`,
	strengths: [`${word} strong`],
	weaknesses: [`${word} weak`],
	best_for: `${word} best`
});
const tool = (id, name, module, features = [['dead-keys', 'yes', 'https://f.test']]) => ({
	id,
	name,
	...judgement(name),
	url: `https://${id}.test`,
	platforms: ['linux'],
	price: 'Paid',
	checked: 'day',
	source: 'https://s.test',
	modules: [
		{ module: 'other', features: [{ key: 'dead-keys', support: 'no', source: 'x' }] },
		{
			module,
			features: features.map(([key, support, source]) => ({ key, support, source }))
		}
	]
});

const content = {
	comparisons: [],
	comparison_ours: FAMILIES.map((module) => ({
		module,
		...judgement('Our'),
		systems: ['windows', 'linux'],
		features: [
			{
				key: 'dead-keys',
				support: 'partial',
				missing: ['linux'],
				planned: ['macos', 'ios'],
				limit: 'Not all',
				guide: 'marks'
			},
			{ key: 'other-thing', support: 'no', missing: [], planned: [], limit: null, guide: null },
			{ key: 'ghost', support: 'no', missing: [], planned: [], limit: null }
		]
	})),
	comparison_translations: {
		fr: Object.fromEntries(
			['Our', 'Zed', 'alpha']
				.flatMap((word) => Object.values(judgement(word)).flat())
				.concat('free', 'Paid', 'Not all')
				.map((text) => [text, `fr ${text}`])
		)
	}
};

const catalogue = await loadServerModule('catalogue.server.js', {
	'#manifest/products.json': {
		default: {
			products: {
				app: { current: { folder: APP, display: 'The App' } },
				lab: { current: { display: 'The Lab' } },
				trainer: { current: { display: 'The Trainer' } }
			}
		}
	},
	'../i18n/index.js': {
		translator: (language) => ({
			t: (key, values) => `${language}:${key}${values ? ` ${values.systems}` : ''}`,
			locale: language
		})
	},
	'../i18n/languages.js': { DEFAULT_LANGUAGE: 'en' },
	'../navigation.js': { ROUTES: { app: '/app', lab: '/lab', trainer: '/trainer' } },
	'./data.server.js': { content },
	'./features.server.js': { guideRoute: (id) => `/features/${id}` },
	'./learn.server.js': { card: (...args) => args.join('/') }
});

const family = (comparisons, module = 'analyzer', lang, shown = ['dead_keys']) => {
	content.comparisons = comparisons;
	return catalogue.familyTools(lang, module, shown);
};

test('ours first, then the others by name, each with what it does', () => {
	const zed = { ...tool('zed', 'Zed', 'analyzer'), licence: 'MIT', activity: 'active' };
	zed.modules[1].features.push({ key: 'other-thing', support: 'no', source: 'https://f.test' });
	const alphaTool = tool('alpha', 'alpha', 'analyzer');
	const [ours, alpha, last] = family([zed, alphaTool], 'analyzer', undefined, [
		'dead_keys',
		'other_thing'
	]);
	assert.deepEqual(ours, {
		description: 'Our described',
		strengths: ['Our strong'],
		weaknesses: ['Our weak'],
		best: 'Our best',
		id: 'ours',
		name: 'The Lab',
		ours: true,
		route: '/lab',
		licence: 'open-source',
		price: 'free',
		systems: ['web', 'windows', 'linux'].map((os) => `en:compare.os.${os}`),
		features: { dead_keys: 'partial', other_thing: 'no' },
		details: {
			dead_keys: [
				'en:compare.table.not_on en:compare.os.linux',
				'en:compare.table.not_on_yet en:compare.os.macos or en:compare.os.ios',
				'Not all.'
			],
			other_thing: []
		},
		guides: { dead_keys: '/features/marks', other_thing: null }
	});
	assert.equal(alpha.id, 'alpha');
	assert.equal(alpha.licence, null);
	assert.equal(alpha.activity, null);
	assert.deepEqual(last, {
		description: 'Zed described',
		strengths: ['Zed strong'],
		weaknesses: ['Zed weak'],
		best: 'Zed best',
		id: 'zed',
		name: 'Zed',
		url: 'https://zed.test',
		systems: ['en:compare.os.linux'],
		features: { dead_keys: 'yes', other_thing: 'no' },
		licence: 'MIT',
		price: 'Paid',
		activity: 'active',
		move: null,
		read: 'day',
		sources: ['https://s.test', 'https://f.test']
	});
});

test('each family compares with the product of ours that runs there', () => {
	for (const module of FAMILIES) {
		const [ours] = family([tool('zed', 'Zed', module)], module);
		const inLab = ['analyzer', 'optimizer', 'editor'].includes(module);
		assert.equal(ours.name, inLab ? 'The Lab' : 'The App', module);
		assert.equal(ours.route, inLab ? '/lab' : '/app', module);
		assert.equal(ours.systems.length, inLab ? 3 : 2, module);
	}
});

test('the trainer runs on the site too, and the app does not', () => {
	content.comparison_ours.push({ ...content.comparison_ours[0], module: 'ergotype' });
	const trainer = catalogue.ourEntry('en', 'ergotype', ['dead_keys']);
	content.comparison_ours.pop();
	assert.equal(trainer.name, 'The Trainer');
	assert.equal(trainer.route, '/trainer');
	assert.equal(trainer.systems[0], 'en:compare.os.web');
	const app = catalogue.ourEntry('en', APP, ['dead_keys']);
	assert.ok(!app.systems.includes('en:compare.os.web'));
});

test('a column of ours tied to nothing, or a module without our side, stops the build', () => {
	assert.throws(
		() => catalogue.ourEntry('en', 'analyzer', ['dead_keys', 'untied']),
		new Error('comparisons: analyzer ties untied to nothing we do')
	);
	const sides = content.comparison_ours;
	content.comparison_ours = [];
	assert.throws(
		() => catalogue.ourEntry('en', 'analyzer', []),
		new Error('comparisons: analyzer says nothing of ours')
	);
	content.comparison_ours = sides;
});

test('each family says of ours what its own module says', () => {
	content.comparison_ours.at(-1).description = 'Of the app';
	content.comparison_translations.fr['Of the app'] = 'fr';
	const [ours] = family([tool('zed', 'Zed', APP)], APP);
	assert.equal(ours.description, 'Of the app');
});

test('a tool we have an article on coming from links it', () => {
	for (const [id, slug] of Object.entries(MOVES)) {
		const [, other] = family([tool(id, 'Zed', 'analyzer')]);
		assert.equal(other.move, `en/articles/${slug}`);
	}
});

test('a product of another family, or without a description, is not listed', () => {
	const elsewhere = tool('e', 'Elsewhere', 'editor');
	const detail = tool('d', 'Detail', 'analyzer', [['unrelated', 'yes', 'x']]);
	const silent = { ...tool('s', 'Silent', 'analyzer'), description: '' };
	const tools = family([elsewhere, detail, silent, tool('zed', 'Zed', 'analyzer')]);
	assert.deepEqual(
		tools.map(({ id }) => id),
		['ours', 'zed']
	);
});

test('another language translates our words and theirs', () => {
	const [ours, other] = family([tool('zed', 'Zed', 'analyzer')], 'analyzer', 'fr');
	assert.equal(ours.description, 'fr Our described');
	assert.equal(ours.price, 'fr free');
	assert.deepEqual(ours.details.dead_keys, [
		'fr:compare.table.not_on fr:compare.os.linux',
		'fr:compare.table.not_on_yet fr:compare.os.macos ou fr:compare.os.ios',
		'fr Not all.'
	]);
	assert.equal(other.best, 'fr Zed best');
	assert.equal(other.price, 'fr Paid');
	assert.equal(other.systems[0], 'fr:compare.os.linux');
});

test('a feature no tool of the family has stops the build', () => {
	content.comparisons = [tool('zed', 'Zed', 'analyzer')];
	assert.throws(
		() => catalogue.familyTools('en', 'analyzer', ['dead_keys', 'ghost']).length,
		new Error('comparisons: no analyzer says anything of ghost')
	);
});
