// tools/test/svelte-site/support/video-prepare-repo.cjs

/**
 * ==============================================================================
 * MODULE: Video Data Preparation Repository
 * DESCRIPTION:
 * A small in-memory repository and prepare.mjs run over it. TOML fixtures are
 * written as JSON and read by a JSON stand-in for the TOML parser.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../../../lib/repo-paths.cjs');
const products = require('../../../lib/product/products.cjs');
const h = require('./video-harness.cjs');

const SHARED = '/repo/apps/e/shared';
const CATALOG = '/repo/apps/e/catalog';
const HS = `${SHARED}/hs`;
/** Folder of the app's pages among the site routes. */
const APP_ROUTE = products.name('app', 'route');
const EXT = `/repo/reg/${products.name('layout', 'slug')}`;
const VIDEO = '/repo/video';
const PUBLIC = `${VIDEO}/public`;

// =====================================
// =====================================
// ======= 1/ The repository ===========
// =====================================
// =====================================

const action = (id, platform, extra = {}) => ({ id, platform, ...extra });

/** The English catalogue and the top-level menu rows it titles. */
function catalogue() {
	const titles = [
		'tapholds',
		'shortcuts',
		'gestures',
		'layout',
		'hotstrings',
		'metrics',
		'llm',
		'agent',
		'about',
		'configuration',
		'debug'
	];
	const rows = [
		['tap_holds', 'tapholds', 'tap_holds_menu'],
		['shortcuts', 'shortcuts', 'shortcuts_menu'],
		['gestures', 'gestures', 'gestures_menu'],
		['keyboard_layout', 'layout', 'layout_menu'],
		['hotstrings', 'hotstrings', 'hotstrings_menu'],
		['metrics', 'metrics', 'metrics_menu'],
		['llm', 'llm', 'llm_menu'],
		['agent', 'agent', 'agent_menu'],
		['about', 'about', 'about_menu'],
		['configuration', 'configuration', 'configuration_menu'],
		['language', null, 'language_menu'],
		['suspend', null, null],
		['debug', 'debug', 'debug_menu']
	];
	const en = {
		'menu.global.language': 'Language',
		'menu.global.suspend': 'Suspend',
		'custom.title': 'Custom',
		'row.one': 'Row one',
		'desc.wrap': 'Wrap description',
		'kn.space': 'Space bar',
		'kn.shift': 'Shift key',
		'key_name.caps': 'CapsLock',
		'key_name.lalt': 'Left Alt',
		'key_name.ctrl': 'Ctrl',
		'key_name.shift': 'Shift',
		'tap_hold.hold.nav_layer': 'Navigation',
		'tap_hold.hold.none': 'Nothing',
		'shortcuts.label_wrap_text': 'Wrap',
		'wrap.brackets': 'Brackets',
		'layer_actions.only_layer': 'Layer only',
		'layer_actions.both': 'from layer'
	};
	for (const t of titles) en[`menu.${t}.title`] = `T:${t}`;
	for (const id of ['enter', 'escape', 'backspace', 'tab', 'copy', 'paste'])
		en[`sg_actions.${id}`] = `A:${id} [configurable]`;
	for (const id of ['one', 'two', 'gone', 'axis', 'both', 'mac_thing', 'pick', 'sel'])
		en[`sg_actions.${id}`] = `L:${id}`;
	return { rows, en };
}

/** The menu manifest titling those rows. */
function menuManifest(rows) {
	const manifest = {
		gesture_slots: { three: [1, 2], four: [3, 4, 5] },
		top_level: [
			...rows.map(([id]) => ({ id })),
			{ id: '---' },
			{ id: 'custom', i18n: 'custom.title', platforms: ['ahk', 'hs'] },
			{ id: 'mac_only', i18n: 'custom.title', platforms: ['hs'] }
		]
	};
	for (const [, , section] of rows) if (section) manifest[section] = [];
	manifest.shortcuts_menu = [
		{ type: '---' },
		{ type: 'include', section: 'extra' },
		{ type: 'toggle', i18n: 'row.one' },
		{ type: 'check', i18n: 'row.french' },
		{ type: 'feature', path: 'shortcuts.wrap' },
		{ type: 'feature', path: 'layout.deep.french_feature' },
		{ type: 'feature', path: 'layout.built' },
		{ type: 'list' },
		{ type: 'toggle', i18n: 'row.one', platforms: ['hs'] },
		{ type: 'toggle', i18n: 'row.one', platforms: ['ahk'] }
	];
	manifest.extra = [{ type: 'group', i18n: 'row.one' }];
	return manifest;
}

/** The feature manifest behind the menu rows. */
function featureManifest() {
	const features = {
		shortcuts: [
			{
				keyboard: [
					{ id: 'meta_s', recommended: 'pick', platforms: ['ahk'] },
					{ id: 'meta_t', recommended: 'sel', platforms: ['ahk', 'hs'] },
					{ id: 'meta_u', recommended: 'pick', platforms: ['hs'] },
					{ id: 'meta_v', recommended: 'none', platforms: ['ahk'] },
					{ id: 'meta_w', platforms: ['ahk'] },
					{ id: 'xmeta_x', recommended: 'pick', platforms: ['ahk'] },
					{ id: 'meta_yz', recommended: 'pick', platforms: ['ahk'] },
					{ id: 'meta_1', recommended: 'pick', platforms: ['ahk'] }
				],
				id: 'wrap',
				description_key: 'desc.wrap'
			},
			{ keys: [] },
			{ keyboard: [{ id: 'secondary_s', recommended: 'mac_thing' }] }
		],
		layout: {
			id: 'french_feature',
			deep: [
				null,
				'text',
				{ id: 'french_feature' },
				{ id: 'french_feature', description_key: 'desc.fr' }
			],
			built: { id: 'built', description_key: 'desc.built' }
		}
	};
	return features;
}

/** What the site's build-time loaders answer. */
function siteSources() {
	return {
		site: {
			hotstringTotal: 2994,
			hotstringCategories: [
				{ id: 'magic', count: 5, color: 'red', extra: 1 },
				{ id: 'words', count: 2, color: 'blue' }
			],
			aiTotalModels: 110,
			aiTotalProviders: 12,
			apiProviders: [1, 2, 3],
			localesCount: 21,
			llmDefaults: { debounceMs: 4 },
			webviews: [{ id: 'w' }],
			actionGroups: [
				{
					sections: [
						{ actions: [action('one', ['ahk', 'hs']), action('two', ['ahk'])] },
						{ actions: [action('_hidden', ['ahk', 'hs']), action('gone', ['hs'])] }
					]
				},
				{ sections: [{ actions: [action('axis', ['ahk'], { axis: true })] }] }
			]
		},
		families: [
			{
				category: 'magickey',
				sections: [{ entries: [['ab★'], ['zz★'], ['missing★']] }, { entries: [['😀★'], ['ab★']] }]
			},
			{ category: 'other', sections: [{ entries: [['fr★']] }] }
		]
	};
}

/** Every source the script reads, as values. */
function fixture() {
	const { rows, en } = catalogue();
	const manifest = menuManifest(rows);
	const features = featureManifest();
	return {
		paths: {
			roots: { app: 'apps/e' },
			anchors: {
				'ergoptia.shared': '{app}/shared',
				'ergoptia.catalog': '{app}/catalog',
				'ergoptia.hotstrings_catalogue': '{ergoptia.shared}/hs',
				site_demo: 'demo',
				site_img: 'img',
				'site.routes': 'routes',
				'site.lib': 'lib'
			}
		},
		demoScript: { hotstrings: ['ab★', 'fr★', 'ext★'] },
		en,
		fr: { 'row.french': 'Ligne', 'desc.fr': 'Décrit', 'row.one': 'Ligne une' },
		manifest,
		features,
		index: {
			menu: { categories_order: ['magic'] },
			languages: { order: ['fr', 'xx'], fr: { categories_order: ['words'] } }
		},
		magic: {
			_meta: [{ 'meta★': { output: 'never' } }],
			info: { 'info★': { output: 'never' } },
			main: [
				{ 'ab★': { output: 'alpha beta' }, plain: 'text', empty: null, other: { x: 1 } },
				{ 'zz★': { output: 'zzzzzzzz' } },
				{ '😀★': { output: '😀😀😀😀😀😀' } }
			]
		},
		words: { main: [{ 'fr★': { output: 'français' }, 'ab★': { output: 'second' } }] },
		bindings: {
			extension: { hotstring_bindings: { e1: { category: 'magic' }, e2: { category: 'magic' } } }
		},
		extensionFiles: {
			'e1.toml': { main: [{ 'ext★': { output: 'extended' } }] },
			e2: { main: [{ 'skipped★': { output: 'no' } }] },
			'unbound.toml': { main: [{ 'unbound★': { output: 'no' } }] }
		},
		tapHold: {
			tap_hold: {
				keys: {
					caps: { tap_action: 'enter', hold_layer: 'nav' },
					lalt: { tap_action: 'tab', hold_modifier: 'ctrl + shift' }
				},
				catalog: {
					keys: [
						{ id: 'space', ahk: 'a', hs: 'b', linux: 'c' },
						{ id: 'shift', ahk: 'a', hs: 'b', linux: 'c' },
						{ id: 'no_ahk', hs: 'b', linux: 'c' },
						{ id: 'no_hs', ahk: 'a', linux: 'c' },
						{ id: 'no_linux', ahk: 'a', hs: 'b' }
					]
				}
			}
		},
		keyNames: { keys: { space: { i18n: 'kn.space' }, shift: { i18n: 'kn.shift' } } },
		wrap: { groups: [{ i18n: 'wrap.brackets', pairs: [{ left: '(', right: ')' }] }] },
		layers: {
			layers: {
				nav: { all: { KeyA: 'keystroke:Ctrl+X', KeyB: 'both', KeyC: 'only_layer' } }
			}
		},
		tooltip: { layout: { pad_x: 1 } },
		...siteSources()
	};
}

/** The files of a fixture, as path → content. */
function filesOf(f) {
	const json = JSON.stringify;
	const files = {
		'/repo/manifest/paths.json': json(f.paths),
		[`${VIDEO}/catalog/common/demo-script.json`]: json(f.demoScript),
		[`${SHARED}/core/i18n/data/locales/en.json`]: json(f.en),
		[`${SHARED}/core/i18n/data/locales/fr.json`]: json(f.fr),
		[`${SHARED}/menu/_generated/menu_manifest.json`]: json(f.manifest),
		// Some shared files carry a BOM.
		[`${CATALOG}/settings/manifest.toml`]: `\uFEFF\uFEFF${json({ features: f.features })}`,
		[`${SHARED}/tap_hold/data/defaults.toml`]: json(f.tapHold),
		[`${SHARED}/layouts/data/keycodes/key_names.json`]: json(f.keyNames),
		[`${SHARED}/keyboard/data/wrap_symbols/wrap_symbols.json`]: json(f.wrap),
		[`${SHARED}/layouts/data/layers.recommended.toml`]: json(f.layers),
		[`${SHARED}/core/ui/data/tooltip/constants.toml`]: json(f.tooltip),
		[`${HS}/_index.toml`]: json(f.index),
		[`${HS}/magic.toml`]: json(f.magic),
		[`${HS}/fr/words.toml`]: json(f.words),
		[`${EXT}/manifest.toml`]: json(f.bindings),
		'/repo/demo/a.json': 'demo',
		'/repo/demo/sub/b.json': 'demo',
		'/repo/img/logo.svg': 'img',
		'/repo/tools/social-preview/picture/p.png': 'picture',
		[`${VIDEO}/catalog/common/real/clips.json`]: 'clips'
	};
	for (const [name, content] of Object.entries(f.extensionFiles))
		files[`${EXT}/hotstrings/${name}`] = json(content);
	return files;
}

// =====================================
// =====================================
// ======= 2/ Running the script =======
// =====================================
// =====================================

/** node:fs over the files of a fixture, recording every write. */
function memoryFs(files, log, { links, folders, others }) {
	const isDirectory = (p) => Object.keys(files).some((file) => file.startsWith(`${p}/`));
	const fs = {
		existsSync: (p) => p in files || isDirectory(p) || folders.includes(p),
		lstatSync: (p) => {
			if (links.includes(p)) return { isSymbolicLink: () => true };
			if (folders.includes(p)) return { isSymbolicLink: () => false };
			throw new Error('ENOENT');
		},
		unlinkSync: (p) => log.push(['unlink', p]),
		rmSync: (p, o) => log.push(['rm', p, o.recursive]),
		mkdirSync: (p, o) => log.push(['mkdir', p, o.recursive]),
		linkSync: (from, to) => log.push(['link', from, to]),
		writeFileSync: (p, content) => log.push(['write', p, content]),
		readFileSync: (p, encoding) => {
			assert.equal(encoding, 'utf-8', p);
			if (!(p in files)) throw new Error(`ENOENT ${p}`);
			return files[p];
		},
		readdirSync: (p, o) => {
			const names = new Set(
				Object.keys(files)
					.filter((file) => file.startsWith(`${p}/`))
					.map((file) => file.slice(p.length + 1).split('/')[0])
			);
			if (!o?.withFileTypes) return [...names];
			const extra = others
				.filter((file) => path.dirname(file) === p)
				.map((file) => path.basename(file));
			return [...names, ...extra].map((name) => ({
				name,
				isDirectory: () => isDirectory(`${p}/${name}`),
				isFile: () => `${p}/${name}` in files
			}));
		}
	};
	return fs;
}

/** Every import of the script; `onLoad` is told of each site loader call. */
function stubsOf(site, families, fs, onLoad) {
	const at = (file) => pathToFileURL(file).href;
	const loaded = (value) => () => {
		onLoad();
		return value;
	};
	return {
		'node:fs': fs,
		'./action-platforms.mjs': {
			isActionOnPlatform: (platform, tag) => platform.includes(tag)
		},
		'./driver-facts.mjs': {
			driverFacts: loaded({
				actionGroups: site.actionGroups,
				webviews: site.webviews,
				localesCount: site.localesCount,
				hotstringTotal: site.hotstringTotal,
				hotstringCategories: site.hotstringCategories,
				aiTotalModels: site.aiTotalModels
			})
		},
		'smol-toml': { parse: (text) => JSON.parse(text) },
		'./repo-paths.mjs': {
			repoPaths: {
				REPO_ROOT: '/repo',
				abs: (id, ...rest) =>
					({
						video: VIDEO,
						'ergoptia.catalog': `${CATALOG}/${rest[0]}`,
						'layouts.registry': `/repo/reg/${rest[0]}`,
						tools: `/repo/tools/${rest.join('/')}`
					})[id]
			},
			products: { name: (id, form) => `${id}:${form}` }
		},
		[at('/repo/lib/server/ai-catalogue.server.js')]: {
			aiData: loaded({
				aiTotalModels: site.aiTotalModels,
				aiTotalProviders: site.aiTotalProviders,
				apiProviders: site.apiProviders,
				llmDefaults: site.llmDefaults
			})
		},
		[at('/repo/lib/server/hotstring-catalogue.server.js')]: {
			hotstringFamilies: loaded(families)
		}
	};
}

/**
 * Runs prepare.mjs over a fixture.
 * @param {object} [f] The repository.
 * @param {object} [options] argv, extra files, and what public/ already holds.
 */
async function prepare(f = fixture(), { argv = [], links = [], folders = [], others = [] } = {}) {
	const files = { ...filesOf(f) };
	const log = [];
	const out = [];
	const warnings = [];
	const cwd = [];
	let directory = '/somewhere';
	const fs = memoryFs(files, log, { links, folders, others });
	const stubs = stubsOf(f.site, f.families, fs, () => cwd.push(directory));
	const run = h.load('scripts/prepare.mjs', {
		script: true,
		stubs,
		globals: {
			process: {
				argv: ['node', 'prepare', ...argv],
				cwd: () => directory,
				chdir: (to) => (directory = to)
			},
			console: { log: (m) => out.push(m), warn: (m) => warnings.push(m) }
		}
	});
	const result = { log, out, warnings, cwd, directory: () => directory };
	try {
		await run;
	} catch (error) {
		error.result = result;
		throw error;
	}
	const written = log.filter(([what]) => what === 'write');
	assert.equal(written.length, 1);
	result.path = written[0][1];
	result.raw = written[0][2];
	result.data = JSON.parse(result.raw);
	return result;
}

module.exports = { VIDEO, PUBLIC, HS, fixture, prepare };
