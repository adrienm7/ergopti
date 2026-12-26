// tools/test/svelte-site/server/site-server-actions.test.mjs

/**
 * ==============================================================================
 * MODULE: Action List Behaviour
 * DESCRIPTION:
 * Runs lib/server/actions.server.js over a small catalogue written here: the
 * names it prints, the systems of each line, the parts and the refusals.
 * ==============================================================================
 */

import repoPaths from '../../../lib/repo-paths.cjs';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const CATALOGUE = {
	sg_order: {
		items: [
			'orphan',
			'#grp_app',
			'##own_part_one',
			'win',
			'unknown',
			'title',
			'#grp_other',
			'##edit',
			'copy',
			'copy_mac',
			'sticky_a',
			'sticky_b',
			'ask'
		]
	},
	sg_actions: {
		orphan: {},
		win: { platform: 'hs, ahk' },
		title: { is_header: true },
		copy: { platform: 'linux' },
		copy_mac: { platform: 'hs' },
		sticky_a: {},
		sticky_b: { platform: 'all' },
		ask: { platform: 'all', parameter: 'url' }
	},
	ax_actions: { slide: { platform: 'ahk' } }
};
const WORDS = {
	'sg_actions.sg_order.header.own_part_one': "## L'app",
	'sg_actions.sg_order.header.edit': "Édition d'un texte en C#",
	'sg_actions.win': "🪟 Window of d'un",
	'sg_actions.copy': '📋 aa Copy  in   C#',
	'sg_actions.copy_mac': 'Aa AA Copy in C#',
	'sg_actions.sticky_a': 'Sticky {1}',
	'sg_actions.sticky_b': 'Sticky {1} too',
	'sg_actions.ask': '🌐 Open a page [address]',
	'ax_actions.slide': 'Slide'
};

const reads = [];
const load = (catalogue = CATALOGUE, words = WORDS) =>
	loadServerModule('actions.server.js', {
		'node:fs': {
			readFileSync: (path, encoding) => {
				reads.push([path, encoding]);
				return '\uFEFF\uFEFFsource';
			}
		},
		'smol-toml': { parse: (text) => (text === 'source' ? catalogue : {}) },
		'../i18n/index.js': {
			translator: (lang) => ({
				t: (key, vars) => `${lang}:${key}${vars ? `(${vars.part})` : ''}`
			})
		},
		'./driver-files.server.js': {
			readLocale: (lang) => (lang === 'en' || lang === 'fr' ? words : {}),
			repoPaths: { abs: (key) => `/repo/${key}` }
		}
	});

test('a name loses the pictures and drawings before its first word', async () => {
	const { plainName } = await load();
	assert.equal(plainName('📋 ⌘ a Aa Copy all'), 'Copy all');
	assert.equal(plainName("x Aaa of l'eau"), 'Aaa of l’eau');
	assert.equal(plainName('Open [address] [url]'), 'Open [address]');
	assert.equal(plainName('Ask  [a b]'), 'Ask');
	assert.equal(plainName('Keep [1] going'), 'Keep [1] going');
	assert.equal(plainName('aab Ba'), 'aab Ba');
	assert.equal(plainName('aA baa'), 'baa');
	assert.throws(() => plainName('📋 a'), new Error('actions: no word in « 📋 a »'));
});

test('only a byte order mark at the start of the catalogue is dropped', async () => {
	const { actionList } = await loadServerModule('actions.server.js', {
		'node:fs': { readFileSync: () => 'sou\uFEFFrce' },
		'smol-toml': {
			parse: (text) =>
				text === 'sou\uFEFFrce' ? { sg_order: { items: [] }, ax_actions: {} } : null
		},
		'../i18n/index.js': { translator: () => ({ t: (key) => key }) },
		'./driver-files.server.js': { readLocale: () => ({}), repoPaths: { abs: (key) => key } }
	});
	assert.equal(actionList('fr').count, 0);
});

test('the list follows the pickers, part by part', async () => {
	const { actionList } = await load();
	assert.match(
		reads.at(-1)[0],
		new RegExp(`^/repo/${repoPaths.APP_ID}\\.shared/shortcuts/data/actions/actions\\.toml$`)
	);
	assert.equal(reads.at(-1)[1], 'utf8');
	const all = ['windows', 'macos', 'linux'];
	assert.deepEqual(actionList('fr'), {
		count: 5,
		parts: [
			{
				id: 'own-part-one',
				name: 'fr:actions.own_part( L’app)',
				actions: [{ name: 'Window of d’un', toSet: false, systems: ['windows', 'macos'] }]
			},
			{
				id: 'edit',
				name: 'Édition d’un texte en C#',
				actions: [
					{ name: 'Copy in C#', toSet: false, systems: ['macos', 'linux'] },
					{ name: 'fr:actions.sticky', toSet: false, systems: all },
					{ name: 'Open a page', toSet: true, systems: all }
				]
			},
			{
				id: 'sliding',
				name: 'fr:actions.sliding',
				actions: [{ name: 'Slide', toSet: false, systems: ['windows'] }]
			}
		]
	});
	assert.equal(actionList(undefined).parts[0].name, 'undefined:actions.own_part( L’app)');
});

test('an action without a name or with an unknown driver stops the build', async () => {
	const { actionList } = await load(CATALOGUE, { ...WORDS, 'sg_actions.copy': '' });
	assert.throws(() => actionList('fr'), new Error('actions: no name for sg_actions.copy'));
	const bad = await load({
		...CATALOGUE,
		sg_actions: { ...CATALOGUE.sg_actions, copy: { platform: 'linux,amiga' } }
	});
	assert.throws(() => bad.actionList('fr'), new Error('actions: unknown driver « amiga »'));
});
