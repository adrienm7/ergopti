// tools/test/svelte-site/video/video-prepare.test.cjs

/**
 * ==============================================================================
 * MODULE: Video Data Preparation Test
 * DESCRIPTION:
 * prepare.mjs over a small in-memory repository: the public/ hard links, every
 * table of driver-data.json, its warnings and its refusals. TOML fixtures are
 * written as JSON and read by a JSON stand-in for the TOML parser. The
 * repository and the runner sit in support/.
 * ==============================================================================
 */

'use strict';
const assert = require('node:assert/strict');
const { PUBLISHED_FOLDER } = require('../support/video-fixtures.cjs');
const { VIDEO, PUBLIC, HS, fixture, prepare } = require('../support/video-prepare-repo.cjs');

// ================================
// ================================
// ======= 1/ Assertions ==========
// ================================
// ================================

function checkMirrors(full) {
	// Public mirrors: a tree of hard links per source folder.
	const links = full.log.filter(([what]) => what === 'link').map(([, from, to]) => [from, to]);
	for (const link of [
		['/repo/demo/a.json', `${PUBLIC}/demo/a.json`],
		['/repo/demo/sub/b.json', `${PUBLIC}/demo/sub/b.json`],
		['/repo/img/logo.svg', `${PUBLIC}/img/logo.svg`],
		['/repo/tools/social-preview/picture/p.png', `${PUBLIC}/picture/p.png`],
		[`${VIDEO}/catalog/common/real/clips.json`, `${PUBLIC}/real/clips.json`],
		[`${HS}/magic.toml`, `${PUBLIC}/${PUBLISHED_FOLDER}/_shared/hs/magic.toml`]
	])
		assert.ok(
			links.some(([from, to]) => from === link[0] && to === link[1]),
			link.join(' → ')
		);
	assert.ok(full.log.some(([w, p, r]) => w === 'mkdir' && p === `${PUBLIC}/demo/sub` && r));
	assert.ok(!full.log.some(([w]) => w === 'rm' || w === 'unlink'));
}

function checkFacts(data) {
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
}

function checkTables(full) {
	const { data } = full;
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
}

function checkContent(full) {
	const { data } = full;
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
}

/** Other runs: no mirror, an occupied public/, a repository with little in it. */
async function checkRuns(data) {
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
}

/** Sources no usual run holds: each one is read exactly as written. */
async function checkOddSources() {
	const f = fixture();
	f.magic.main[0]['ab★'].output = 'alpha\uFEFFbeta';
	f.en['sg_actions.escape'] = 'A:escape [x] first';
	f.en['sg_actions.tab'] = 'A:tab  [configurable]';
	f.families[0].sections[0].entries.push(['gone★']);
	const sections = Object.keys(f.manifest).filter((key) => key.endsWith('_menu'));
	for (const key of sections) f.manifest[key] = [{ type: key, i18n: 'row.one' }];
	const { data, warnings } = await prepare(f);
	// Only a leading BOM is dropped, and only a trailing picker note.
	assert.equal(data.hotstrings['ab★'].output, 'alpha\uFEFFbeta');
	assert.deepEqual(data.tapHoldOptions.taps.slice(1, 4), [
		'A:escape [x] first',
		'A:backspace',
		'A:tab'
	]);
	assert.ok(
		warnings.includes('prepare: best-of triggers absent from the driver: missing★, gone★'),
		warnings.join('\n')
	);
	assert.deepEqual(
		data.menu.filter((row) => row.children?.length).map((row) => [row.id, row.children[0].type]),
		[
			['tap_holds', 'tap_holds_menu'],
			['shortcuts', 'shortcuts_menu'],
			['gestures', 'gestures_menu'],
			['keyboard_layout', 'layout_menu'],
			['hotstrings', 'hotstrings_menu'],
			['metrics', 'metrics_menu'],
			['llm', 'llm_menu'],
			['agent', 'agent_menu'],
			['about', 'about_menu'],
			['configuration', 'configuration_menu'],
			['language', 'language_menu'],
			['debug', 'debug_menu']
		]
	);
}

async function checkRefusals() {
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
	// Neither the metadata of a hotstring file, nor an extension file that is not
	// TOML, holds a trigger.
	const absent = (trigger) =>
		`Demo triggers absent from the driver hotstrings: ${trigger}. ` +
		'Update catalog/common/demo-script.json.';
	for (const trigger of ['meta★', 'skipped★'])
		await refuses((f) => (f.demoScript.hotstrings = [trigger]), absent(trigger));
	await refuses((f) => {
		f.extensionFiles['e.toml2'] = { main: [{ 'backup★': { output: 'no' } }] };
		f.demoScript.hotstrings = ['backup★'];
	}, absent('backup★'));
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

async function main() {
	const full = await prepare();
	const { data } = full;
	assert.equal(full.path, `${VIDEO}/_generated/driver-data.json`);
	assert.equal(full.raw, `${JSON.stringify(data, null, '\t')}\n`);
	assert.deepEqual(full.log.at(-2), ['mkdir', `${VIDEO}/_generated`, true]);
	assert.deepEqual(full.cwd, Array(3).fill('/repo'), 'the loaders run at the repository root');
	assert.equal(full.directory(), '/somewhere');
	checkMirrors(full);
	checkFacts(data);
	checkTables(full);
	checkContent(full);
	await checkRuns(data);
	await checkOddSources();
	await checkRefusals();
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
