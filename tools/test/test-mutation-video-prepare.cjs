// tools/test/test-mutation-video-prepare.cjs

/**
 * ==============================================================================
 * MODULE: Video Data Preparation Test
 * DESCRIPTION:
 * prepare.mjs over a small in-memory repository: the public/ hard links, every
 * table of driver-data.json, its warnings and its refusals. TOML fixtures are
 * written as JSON and read by a JSON stand-in for the TOML parser.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const h = require('./support/video-harness.cjs');

const SHARED = '/repo/apps/e/shared';
const HS = `${SHARED}/hs`;
const EXT = '/repo/reg/ergopti';
const VIDEO = '/repo/video';
const PUBLIC = `${VIDEO}/public`;

// =====================================
// =====================================
// ======= 1/ The repository ===========
// =====================================
// =====================================

const action = (id, platform, extra = {}) => ({ id, platform, ...extra });

/** Every source the script reads, as values. */
function fixture() {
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

	return {
		paths: {
			roots: { app: 'apps/e' },
			anchors: {
				'ergoptia.shared': '{app}/shared',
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

/** The files of a fixture, as path → content. */
function filesOf(f) {
	const json = JSON.stringify;
	const files = {
		'/repo/manifest/paths.json': json(f.paths),
		[`${VIDEO}/catalog/common/demo-script.json`]: json(f.demoScript),
		[`${SHARED}/core/i18n/data/locales/en.json`]: json(f.en),
		[`${SHARED}/core/i18n/data/locales/fr.json`]: json(f.fr),
		[`${SHARED}/menu/data/menu_manifest.json`]: json(f.manifest),
		// Some shared files carry a BOM.
		[`${SHARED}/settings/data/features/manifest.toml`]: `\uFEFF\uFEFF${json({ features: f.features })}`,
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
			if (!o) return [...names];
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
	const at = (file) => pathToFileURL(file).href;
	const loaded = (value) => () => {
		cwd.push(directory);
		return value;
	};
	const site = f.site;
	const stubs = {
		'node:fs': fs,
		'smol-toml': { parse: (text) => JSON.parse(text) },
		'./repo-paths.mjs': {
			repoPaths: {
				REPO_ROOT: '/repo',
				abs: (id, ...rest) =>
					({
						video: VIDEO,
						'layouts.registry': `/repo/reg/${rest[0]}`,
						tools: `/repo/tools/${rest.join('/')}`
					})[id]
			},
			products: { name: (id, form) => `${id}:${form}` }
		},
		[at('/repo/routes/ergoptia/site-data.server.js')]: {
			overviewData: loaded({
				actionGroups: site.actionGroups,
				webviews: site.webviews,
				localesCount: site.localesCount
			}),
			hotstringsData: loaded({
				hotstringTotal: site.hotstringTotal,
				hotstringCategories: site.hotstringCategories
			}),
			featuresData: loaded({ llmDefaults: site.llmDefaults, apiProviders: site.apiProviders })
		},
		[at('/repo/lib/server/ai-catalogue.server.js')]: {
			aiData: loaded({ aiTotalModels: site.aiTotalModels, aiTotalProviders: site.aiTotalProviders })
		},
		[at('/repo/lib/server/hotstring-catalogue.server.js')]: {
			hotstringFamilies: loaded(f.families)
		},
		[at('/repo/apps/site/src/web/routes/ergoptia/action-platforms.js')]: {
			isActionOnPlatform: (platform, tag) => platform.includes(tag)
		}
	};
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

// ================================
// ================================
// ======= 3/ Assertions ==========
// ================================
// ================================

async function main() {
	const full = await prepare();
	const { data } = full;
	assert.equal(full.path, `${VIDEO}/_generated/driver-data.json`);
	assert.equal(full.raw, `${JSON.stringify(data, null, '\t')}\n`);
	assert.deepEqual(full.log.at(-2), ['mkdir', `${VIDEO}/_generated`, true]);
	assert.deepEqual(full.cwd, Array(5).fill('/repo'), 'the loaders run at the repository root');
	assert.equal(full.directory(), '/somewhere');

	// Public mirrors: a tree of hard links per source folder.
	const links = full.log.filter(([what]) => what === 'link').map(([, from, to]) => [from, to]);
	for (const link of [
		['/repo/demo/a.json', `${PUBLIC}/demo/a.json`],
		['/repo/demo/sub/b.json', `${PUBLIC}/demo/sub/b.json`],
		['/repo/img/logo.svg', `${PUBLIC}/img/logo.svg`],
		['/repo/tools/social-preview/picture/p.png', `${PUBLIC}/picture/p.png`],
		[`${VIDEO}/catalog/common/real/clips.json`, `${PUBLIC}/real/clips.json`],
		[`${HS}/magic.toml`, `${PUBLIC}/ergopti_plus/_shared/hs/magic.toml`]
	])
		assert.ok(
			links.some(([from, to]) => from === link[0] && to === link[1]),
			link.join(' → ')
		);
	assert.ok(full.log.some(([w, p, r]) => w === 'mkdir' && p === `${PUBLIC}/demo/sub` && r));
	assert.ok(!full.log.some(([w]) => w === 'rm' || w === 'unlink'));

	assert.deepEqual(data.product, { name: 'app:display', route: 'app:route' });
	assert.deepEqual(data.facts, {
		hotstringTotal: 2994,
		hotstringCategories: [
			{ id: 'magic', count: 5, color: 'red' },
			{ id: 'words', count: 2, color: 'blue' }
		],
		aiModels: 110,
		aiModelProviders: 12,
		apiProviders: 3,
		locales: 21,
		actions: { windows: 3, macos: 2 },
		gestureSlots: 5,
		llm: { debounceMs: 4 }
	});
	assert.deepEqual(data.webviews, [{ id: 'w' }]);
	assert.deepEqual(data.tapHolds, [
		{ id: 'caps', key: 'CapsLock', tap: 'A:enter [configurable]', hold: 'Navigation' },
		{ id: 'lalt', key: 'Left Alt', tap: 'A:tab [configurable]', hold: 'Ctrl + Shift' }
	]);
	assert.deepEqual(data.windowsActions, [
		{ id: 'one', label: 'L:one' },
		{ id: 'two', label: 'L:two' }
	]);
	assert.deepEqual(data.tapHoldCatalog, [
		{ id: 'space', name: 'Space bar' },
		{ id: 'shift', name: 'Shift key' }
	]);
	assert.deepEqual(data.tapHoldOptions, {
		taps: ['A:enter', 'A:escape', 'A:backspace', 'A:tab', 'A:copy', 'A:paste'],
		holds: ['Shift key', 'Navigation', 'Nothing']
	});

	const top = (id, label, children = []) => ({ id, label, children });
	const sections = [
		['tap_holds', 'T:tapholds'],
		['shortcuts', 'T:shortcuts'],
		['gestures', 'T:gestures'],
		['keyboard_layout', 'T:layout'],
		['hotstrings', 'T:hotstrings'],
		['metrics', 'T:metrics'],
		['llm', 'T:llm'],
		['agent', 'T:agent'],
		['about', 'T:about'],
		['configuration', 'T:configuration'],
		['language', 'Language'],
		['suspend', 'Suspend'],
		['debug', 'T:debug']
	];
	const row = (type, label) => ({ type, label });
	const shortcutsRows = [
		row('---', null),
		row('group', 'Row one'),
		row('toggle', 'Row one'),
		row('check', 'Ligne'),
		row('feature', 'Wrap description'),
		row('feature', 'Décrit'),
		row('runtime', null),
		row('runtime', null),
		row('toggle', 'Row one')
	];
	assert.deepEqual(data.menu, [
		...sections.map(([id, label]) => top(id, label, id === 'shortcuts' ? shortcutsRows : [])),
		{ id: '---' },
		top('custom', 'Custom')
	]);
	assert.deepEqual(full.warnings, [
		'prepare: menu rows labelled by driver code: 1',
		'prepare: menu keys missing from en.json (shown in French): row.french, desc.fr',
		'prepare: best-of triggers absent from the driver: missing★'
	]);

	assert.deepEqual(data.wrapSymbols, {
		label: 'Wrap',
		groups: [{ label: 'Brackets', pairs: [{ left: '(', right: ')' }] }]
	});
	assert.deepEqual(
		data.bestOf,
		[
			{ trigger: 'zz★', output: 'zzzzzzzz', color: 'red', ratio: 8 / 3 },
			{ trigger: 'ab★', output: 'alpha beta', color: 'red', ratio: 10 / 3 },
			{ trigger: '😀★', output: '😀😀😀😀😀😀', color: 'red', ratio: 3 }
		].sort((a, b) => b.ratio - a.ratio)
	);
	assert.deepEqual(
		data.bestOf.map((b) => b.trigger),
		['ab★', '😀★', 'zz★']
	);
	assert.deepEqual(data.navLayer, [
		{ code: 'KeyA', action: 'keystroke:Ctrl+X', label: 'Ctrl+X' },
		{ code: 'KeyB', action: 'both', label: 'L:both' },
		{ code: 'KeyC', action: 'only_layer', label: 'Layer only' }
	]);
	assert.deepEqual(data.shortcuts, [
		{
			action: 'pick',
			label: 'L:pick',
			windows: 'Win + S',
			macos: { keys: 'Ctrl + S', label: 'L:mac_thing' }
		},
		{ action: 'sel', label: 'L:sel', windows: 'Win + T', macos: null }
	]);
	assert.deepEqual(data.tooltip, { layout: { pad_x: 1 } });
	assert.deepEqual(data.hotstrings, {
		'ab★': { output: 'alpha beta', category: 'magic', color: 'red' },
		'fr★': { output: 'français', category: 'words', color: 'blue' },
		'ext★': { output: 'extended', category: 'magic', color: 'red' }
	});
	assert.deepEqual(full.out, [
		'prepare: 3 triggers resolved, 2994 hotstrings, 110 models, 3/2 actions (Windows/macOS), 21 locales'
	]);

	// --data-only touches nothing under public/.
	const only = await prepare(fixture(), { argv: ['--data-only'] });
	assert.deepEqual(
		only.log.map(([what]) => what),
		['mkdir', 'write']
	);
	assert.deepEqual(only.data, data);

	// What public/ already holds: a link is unlinked, a real folder removed.
	const old = await prepare(fixture(), {
		links: [`${PUBLIC}/demo`, `${PUBLIC}/img`],
		folders: [`${PUBLIC}/img`, `${PUBLIC}/real`],
		others: ['/repo/demo/socket']
	});
	assert.deepEqual(
		old.log.filter(([what]) => what === 'unlink' || what === 'rm'),
		[
			['unlink', `${PUBLIC}/demo`],
			['unlink', `${PUBLIC}/img`],
			['rm', `${PUBLIC}/real`, true]
		]
	);
	assert.ok(!old.log.some(([what, from]) => what === 'link' && from.endsWith('socket')));

	// A repository with no category, language or binding, and nothing to report.
	const empty = fixture();
	empty.demoScript.hotstrings = [];
	empty.families = [];
	empty.manifest.shortcuts_menu = [];
	empty.index = {};
	empty.bindings = {};
	const bare = await prepare(empty);
	assert.deepEqual([bare.data.hotstrings, bare.data.bestOf, bare.warnings], [{}, [], []]);
	const noOrder = fixture();
	noOrder.index = { menu: {}, languages: { order: ['xx'] } };
	noOrder.bindings = { extension: {} };
	noOrder.demoScript.hotstrings = [];
	assert.deepEqual((await prepare(noOrder)).data.hotstrings, {});

	/** The script refuses a repository changed in one way. */
	const refuses = async (change, message) => {
		const f = fixture();
		change(f);
		await assert.rejects(prepare(f), { message });
	};
	await refuses((f) => delete f.paths.anchors.site_demo, 'manifest/paths.json has no id site_demo');
	await refuses((f) => delete f.paths.roots.app, 'manifest/paths.json has no id app');
	await refuses(
		(f) => (f.paths.anchors.site_img = 'nowhere'),
		'Missing source folder /repo/nowhere'
	);
	await refuses(
		(f) => (f.demoScript.hotstrings = ['ab★', 'no★', 'nor★']),
		'Demo triggers absent from the driver hotstrings: no★, nor★. Update catalog/common/demo-script.json.'
	);
	await refuses((f) => f.site.hotstringCategories.pop(), 'No tooltip colour for category words');
	await refuses(
		(f) => delete f.en['sg_actions.one'],
		'Locale key sg_actions.one missing from en.json'
	);
	await refuses((f) => delete f.keyNames.keys.space, 'key_names.json names no key space');
	await refuses((f) => delete f.manifest.extra, 'The menu manifest has no section extra');
	await refuses(
		(f) => (f.manifest.shortcuts_menu = [{ type: 'feature', path: 'layout.absent' }]),
		'No feature description for menu path layout.absent'
	);
	await refuses(
		(f) => delete f.fr['row.french'],
		'Menu label row.french is in neither en.json nor fr.json'
	);
	await refuses(
		(f) => f.manifest.top_level.push({ id: 'mystery' }),
		'No title for top-level menu row mystery'
	);
	await refuses(
		(f) => (f.layers.layers.nav.all.KeyD = 'unnamed'),
		'No English label for navigation action unnamed'
	);
	await refuses(
		(f) => (f.features.shortcuts = [{ id: 'wrap', description_key: 'desc.wrap' }]),
		'No recommended Win + letter shortcut in the manifest'
	);
}

let done = false;
process.on('exit', () => {
	if (!done) process.exitCode = 1;
});
main().then(
	() => {
		done = true;
		console.log('video data preparation: OK');
	},
	(error) => {
		console.error(error);
		process.exit(1);
	}
);
