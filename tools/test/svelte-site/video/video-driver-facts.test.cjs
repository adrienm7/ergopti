// tools/test/svelte-site/video/video-driver-facts.test.cjs

/**
 * ==============================================================================
 * MODULE: Film Driver Facts Behavior
 * DESCRIPTION:
 * The figures the film shows of the driver: hotstrings per category, languages,
 * the actions as the pickers group them, the shared windows, and which actions a
 * system has. The files are a small stand-in repository; TOML is read as JSON.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const h = require('../support/video-harness.cjs');

const SHARED = '/repo/shared';
const HOT = '/repo/hot';
const EXT = '/repo/layouts/ergopti';
const UI = `${SHARED}/ui`;
const LOCALES = `${SHARED}/core/i18n/data/locales`;
const at = (file) => pathToFileURL(`/repo/lib/server/${file}`).href;

/** `count` entries of one section, plus what is no entry. */
const section = (count) => [
	{
		...Object.fromEntries(Array.from({ length: count }, (_, i) => [`t${i}`, { output: 'x' }])),
		note: 'text',
		empty: null,
		other: { label: 'y' }
	}
];

/** The stand-in repository: path to parsed content. */
function files() {
	return {
		[`${HOT}/_index.toml`]: {
			menu: { categories_order: ['magic', 'words'] },
			languages: { order: ['french', 'english'], french: { categories_order: ['words'] } }
		},
		[`${HOT}/defaults.toml`]: {
			colors: { global_default: '#abc' },
			delays: { default_sec: 2 }
		},
		[`${HOT}/magic.toml`]: {
			_meta: { description: { fr: 'Magie', en: 'Magic' }, color: '#f00', delay: 1 },
			one: section(3),
			scalar: 'x'
		},
		[`${HOT}/words.toml`]: { one: section(1), _meta: {} },
		[`${HOT}/french/words.toml`]: { one: section(4) },
		[`${EXT}/manifest.toml`]: {
			extension: {
				hotstring_bindings: {
					rolls: { category: 'rolls' },
					extra: { category: 'magic', sections: ['a'] }
				}
			}
		},
		[`${EXT}/hotstrings/rolls.toml`]: { one: section(5) },
		[`${EXT}/hotstrings/extra.toml`]: { a: section(7) },
		[`${SHARED}/shortcuts/data/actions/actions.toml`]: {
			sg_order: {
				items: ['#top', 'copy', '--', '##sub', 'paste', 'none', 'missing', 'head', '#next', 'cut']
			},
			sg_actions: {
				copy: { platform: 'ahk' },
				paste: {},
				head: { is_header: true },
				cut: { platform: 'hs' }
			},
			ax_actions: { zoom: { platform: 'linux' } }
		}
	};
}

const JSONS = {
	[`${SHARED}/core/i18n/data/locale_names.json`]: { locales: { en: { name: 'English' } } },
	[`${SHARED}/core/i18n/data/locale_order.json`]: { order: ['en', 'fr'] },
	[`${UI}/apps.manifest.json`]: { apps: { beta: { width: 10, height: 20 } } }
};

const FR = {
	'sg_actions.sg_order.header.top': '# Haut',
	'sg_actions.sg_order.header.sub': '## Sous',
	'sg_actions.copy': 'Copier',
	'ax_actions.zoom': 'Zoomer'
};
const EN = { 'sg_actions.sg_order.header.top': '#Top', 'sg_actions.copy': 'Copy' };

/** The facts read from a stand-in repository. */
async function facts(change = () => {}, marks = '\uFEFF\uFEFF') {
	const repo = files();
	const json = structuredClone(JSONS);
	const dirs = {
		[LOCALES]: ['en.json', 'fr.json', 'zz.json', 'readme.md'],
		[UI]: [
			{ name: 'gamma', isDirectory: () => true },
			{ name: 'file.js', isDirectory: () => false },
			{ name: 'beta', isDirectory: () => true }
		]
	};
	change({ repo, json, dirs });
	const module = await h.load('scripts/driver-facts.mjs', {
		script: true,
		stubs: {
			'node:fs': {
				readFileSync: (file, encoding) => {
					assert.equal(encoding, 'utf-8', file);
					if (!(file in repo)) throw new Error(`ENOENT ${file}`);
					// The catalogue of actions starts with a doubled byte order mark.
					const mark = file.endsWith('actions.toml') ? marks : '';
					return mark + JSON.stringify(repo[file]);
				},
				readdirSync: (folder, options) => {
					assert.equal(Boolean(options?.withFileTypes), folder === UI, folder);
					return dirs[folder];
				}
			},
			'smol-toml': { parse: (text) => JSON.parse(text) },
			'./repo-paths.mjs': {
				repoPaths: {
					abs: (id, ...rest) =>
						({
							'site.lib': path.join('/repo/lib', ...rest),
							'ergoptia.shared': SHARED,
							'layouts.registry': `/repo/layouts/${rest[0]}`
						})[id]
				}
			},
			[at('ai-catalogue.server.js')]: { aiModelCount: () => 42 },
			[at('driver-files.server.js')]: {
				readJson: (file) => json[file],
				readLocale: (code) => ({ fr: FR, en: EN })[code]
			},
			[at('hotstring-catalogue.server.js')]: { HOTSTRINGS_ROOT: HOT }
		}
	});
	return module.driverFacts();
}

async function countsHotstrings() {
	const found = await facts();
	assert.deepEqual(found.hotstringCategories, [
		{ id: 'magic', label: 'Magie', labelEn: 'Magic', count: 10, color: '#f00', delaySec: 1 },
		{ id: 'words', label: 'words', labelEn: 'words', count: 5, color: '#abc', delaySec: 2 },
		{ id: 'rolls', label: 'rolls', labelEn: 'rolls', count: 5, color: '#abc', delaySec: 2 }
	]);
	assert.equal(found.hotstringTotal, 20);
	assert.equal(found.aiTotalModels, 42);

	const bare = await facts(({ repo }) => {
		repo[`${HOT}/_index.toml`] = {};
		repo[`${HOT}/defaults.toml`] = {};
		repo[`${EXT}/manifest.toml`] = {};
	});
	assert.deepEqual([bare.hotstringCategories, bare.hotstringTotal], [[], 0]);
	const plain = await facts(({ repo }) => {
		repo[`${HOT}/defaults.toml`] = {};
		repo[`${HOT}/_index.toml`] = { menu: { categories_order: ['words'] } };
		repo[`${EXT}/manifest.toml`] = { extension: {} };
	});
	assert.deepEqual(
		plain.hotstringCategories.map(({ count, color, delaySec }) => [count, color, delaySec]),
		[[1, '#1e88e5', 0.75]]
	);
}

async function listsLocalesAndWindows() {
	const found = await facts();
	// Every locale file counts, what is none does not.
	assert.equal(found.localesCount, 3);
	// One the application has no name for, or whose name is no language at all, counts too.
	const more = await facts(({ dirs }) => dirs[LOCALES].push('yy.json', 'not a language.json'));
	assert.equal(more.localesCount, 5);
	assert.deepEqual(found.webviews, [
		{ id: 'beta', width: 10, height: 20 },
		{ id: 'gamma', width: 800, height: 600 }
	]);
	const none = await facts(({ json }) => (json[`${UI}/apps.manifest.json`] = {}));
	assert.deepEqual(none.webviews[0], { id: 'beta', width: 800, height: 600 });
}

async function groupsActions() {
	const { actionGroups } = await facts();
	const action = (id, label, labelEn, platform, axis = false) => ({
		id,
		label,
		labelEn,
		platform,
		axis
	});
	assert.deepEqual(actionGroups, [
		{
			title: 'Haut',
			titleEn: 'Top',
			sections: [
				{ title: '', titleEn: '', actions: [action('copy', 'Copier', 'Copy', 'ahk')] },
				{ title: 'Sous', titleEn: 'sub', actions: [action('paste', 'paste', 'paste', 'all')] }
			]
		},
		{
			title: 'next',
			titleEn: 'next',
			sections: [{ title: '', titleEn: '', actions: [action('cut', 'cut', 'cut', 'hs')] }]
		},
		{
			title: 'Axes continus',
			titleEn: 'Continuous axes',
			sections: [
				{ title: '', titleEn: '', actions: [action('zoom', 'Zoomer', 'zoom', 'linux', true)] }
			]
		}
	]);
	const actions = `${SHARED}/shortcuts/data/actions/actions.toml`;
	const none = await facts(({ repo }) => (repo[actions] = {}));
	assert.deepEqual(none.actionGroups, []);
	// Rows before the first group belong to none of them.
	const early = await facts(({ repo }) => {
		repo[actions] = { sg_order: { items: ['##sub', 'a', 'b'] }, sg_actions: { a: {}, b: {} } };
	});
	assert.deepEqual(early.actionGroups, []);
}

async function skipsWhatIsNoEntry() {
	const actions = `${SHARED}/shortcuts/data/actions/actions.toml`;
	// The metadata of a file and the rows that draw a line are never counted or listed.
	const meta = await facts(({ repo }) => (repo[`${HOT}/words.toml`]._meta = section(9)));
	assert.equal(meta.hotstringCategories[1].count, 5);
	const lines = await facts(({ repo }) => {
		repo[actions].sg_actions['--'] = {};
		repo[actions].sg_actions.none = {};
	});
	assert.deepEqual(lines.actionGroups, (await facts()).actionGroups);
	const undeclared = await facts(({ repo }) => (repo[actions] = { sg_order: { items: ['a'] } }));
	assert.deepEqual(undeclared.actionGroups, []);
	const early = await facts(({ repo }) => {
		repo[actions] = { sg_order: { items: ['a'] }, sg_actions: { a: {} } };
	});
	assert.deepEqual(early.actionGroups, []);
	// Only a leading mark and a leading « # » are formatting.
	const inner = await facts(
		({ repo }) => (repo[actions].sg_actions.copy.platform = 'a\uFEFFb'),
		''
	);
	assert.equal(inner.actionGroups[0].sections[0].actions[0].platform, 'a\uFEFFb');
	const sharp = await facts(({ repo }) => (repo[actions].sg_order.items[0] = '#C# keys'));
	assert.equal(sharp.actionGroups[0].title, 'C# keys');
}

async function filtersBySystem() {
	const { isActionOnPlatform } = h.load('scripts/action-platforms.mjs');
	assert.equal(isActionOnPlatform('all', null), true);
	assert.equal(isActionOnPlatform('all', 'hs'), true);
	assert.equal(isActionOnPlatform('hs', null), false);
	assert.equal(isActionOnPlatform('hs, ahk', 'ahk'), true);
	assert.equal(isActionOnPlatform('hs,ahk', 'hs'), true);
	assert.equal(isActionOnPlatform('hs,ahk', 'linux'), false);
	assert.equal(isActionOnPlatform('ahk', 'hk'), false);
}

let done = false;
process.on('exit', () => {
	if (!done) process.exitCode = 1;
});
(async () => {
	await countsHotstrings();
	await listsLocalesAndWindows();
	await groupsActions();
	await skipsWhatIsNoEntry();
	await filtersBySystem();
})().then(
	() => {
		done = true;
		console.log('film driver facts: OK');
	},
	(error) => {
		console.error(error);
		process.exit(1);
	}
);
