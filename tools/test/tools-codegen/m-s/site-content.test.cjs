// tools/test/tools-codegen/m-s/site-content.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Content Model Generator Tests
 * DESCRIPTION:
 * Runs a copy of codegen-site-content.cjs in a temporary tree whose readers are
 * fixtures, and states what the model must hold: the joins between sources,
 * availability and reasons per OS, the explicit gaps, the counts and every
 * refusal.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { name: productName } = require('../../../lib/products.cjs');
const test = require('node:test');
const assert = require('node:assert/strict');
const {
	SCRIPT,
	OUTPUT,
	INVENTORY,
	all,
	tree,
	load,
	model,
	refused
} = require('../helpers/site-content-fixture.cjs');

// =====================================
// =====================================
// ======= 1/ Output And Command =======
// =====================================
// =====================================

test('the model is written as tab-indented JSON and --check guards it', (t) => {
	const repo = tree(t);
	assert.equal(repo.exists(OUTPUT), false);
	const missing = repo.run(SCRIPT, ['--check']);
	assert.equal(missing.status, 1);
	assert.match(missing.stderr, /site_content\.json is stale; run node tools\/codegen/);
	repo.ok(SCRIPT);
	const text = repo.read(OUTPUT);
	assert.match(
		text,
		/^\{\n\t"schema_version": 1,\n\t"generator": "tools\/codegen\/codegen-site-content\.cjs",/
	);
	assert.equal(text.endsWith('}\n'), true);
	assert.equal(text, load(repo).render());
	repo.ok(SCRIPT, ['--check']);
});

test('requiring the generator writes nothing and names its output', (t) => {
	const repo = tree(t);
	const api = load(repo);
	assert.equal(api.OUTPUT, OUTPUT);
	assert.equal(api.SCHEMA_VERSION, 1);
	assert.equal(repo.exists(OUTPUT), false);
});

test('the head of the model names its schema, locale and product names', (t) => {
	const m = model(t);
	assert.equal(m.schema_version, 1);
	assert.equal(m.locale, 'en');
	assert.deepEqual(m.products, {
		app: { display: 'Appy', slug: 'appy', route: productName('app', 'route') },
		lab: { display: 'Lab', slug: 'lab' }
	});
	assert.deepEqual(m.comparisons, [`theirs:${repoPath('{packages}')}/zed`]);
	assert.deepEqual(m.comparison_ours, { ours: 1 });
	assert.deepEqual(m.comparison_translations, { fr: 'textes', de: 'Texte' });
	assert.deepEqual(m.layouts, [{ id: 'l1' }, { id: 'l2' }]);
	assert.equal(m.hotstrings.total, 42);
});

// ===========================
// ===========================
// ======= 2/ Packages =======
// ===========================
// ===========================

test('packages and apps are split and sorted by folder', (t) => {
	const m = model(t);
	assert.deepEqual(
		m.packages.map((p) => p.dir),
		[
			`${repoPath('{packages}')}/alpha`,
			`${repoPath('{packages}')}/data`,
			`${repoPath('{packages}')}/zed`
		]
	);
	assert.deepEqual(
		m.apps.map((p) => p.dir),
		['apps/tool']
	);
});

test('a published package carries its install command, platforms and API', (t) => {
	const zed = model(t).packages[2];
	assert.equal(zed.package_name, '@e/zed');
	assert.equal(zed.version, '1.2.3');
	assert.equal(zed.published, true);
	assert.deepEqual(zed.install, { npm: 'npm install @e/zed', reason: null });
	assert.deepEqual(zed.platforms, {
		windows: { available: true, reason: null },
		linux: { available: false, reason: 'no uinput' }
	});
	assert.equal(zed.entry, `${repoPath('{packages}')}/zed/src/index.cjs`);
	assert.deepEqual(zed.api, {
		style: 'js',
		items: [`${repoPath('{packages}')}/zed/src/index.cjs`, 'js source']
	});
	assert.deepEqual(zed.changelog, [`${repoPath('{packages}')}/zed/CHANGELOG.md:log`]);
	assert.deepEqual(zed.readme, {
		of: `${repoPath('{packages}')}/zed/README.md`,
		text: 'zed readme'
	});
	assert.deepEqual(
		[zed.name, zed.kind, zed.group, zed.parent, zed.description, zed.test, zed.where],
		['zed', 'package', 'g', null, 'Zed things', 'npm test', [{ task: 'x' }]]
	);
});

test('a private package has no install command and says why', (t) => {
	const alpha = model(t).packages[0];
	assert.equal(alpha.published, false);
	assert.equal(alpha.install.npm, null);
	assert.match(alpha.install.reason, /^Private: not published/);
	assert.deepEqual(alpha.changelog, []);
	assert.deepEqual(alpha.api, {
		style: 'lua',
		items: ['lua source', `${repoPath('{packages}')}/alpha/init.lua`]
	});
});

test('the API is read by the language of the entry', async (t) => {
	const cases = {
		'a.js': 'js',
		'a.cjs': 'js',
		'a.mjs': 'js',
		'a.ts': 'js',
		'a.lua': 'lua',
		'a.json': 'data',
		'a.html': 'data',
		'a.tsx': 'data',
		'a.js.map': 'data',
		ajs: 'data',
		'a.lua.txt': 'data'
	};
	for (const [entry, style] of Object.entries(cases))
		await t.test(entry, (st) => {
			const m = model(st, (f) => {
				f.modules[2].entry = entry;
				f.files[`${repoPath('{packages}')}/data/${entry}`] = 'x';
			});
			assert.equal(m.packages[1].api.style, style);
			if (style === 'data') assert.deepEqual(m.packages[1].api.items, []);
		});
});

test('an app is run, not imported, and carries no translation', (t) => {
	const app = model(t).apps[0];
	assert.deepEqual(app.api, { style: 'app', items: [] });
	assert.equal(Object.hasOwn(app, 'translations'), false);
});

test('each language README is joined, with the compared section where there is one', (t) => {
	const m = model(t);
	const zed = m.packages[2];
	assert.deepEqual(Object.keys(zed.translations), ['fr', 'de']);
	assert.deepEqual(zed.translations.fr, {
		description: `${repoPath('{packages}')}/zed/README.fr.md|zed fr|${repoPath('{packages}')}/zed/README.md`,
		sections: [
			`own:${repoPath('{packages}')}/zed/README.fr.md`,
			`compared:${repoPath('{packages}')}/zed:${repoPath('{packages}')}/zed:fr:textes`
		]
	});
	assert.deepEqual(
		zed.translations.de.sections[1],
		`compared:${repoPath('{packages}')}/zed:${repoPath('{packages}')}/zed:de:Texte`
	);
	assert.deepEqual(m.packages[0].translations.fr.sections, [
		`own:${repoPath('{packages}')}/alpha/README.fr.md`
	]);
});

test('a missing package source stops the build and names it', async (t) => {
	const cases = [
		[`${repoPath('{packages}')}/zed/README.md`, /packages\/zed\/README\.md: missing$/],
		[`${repoPath('{packages}')}/zed/package.json`, /packages\/zed\/package\.json: missing$/],
		[
			`${repoPath('{packages}')}/zed/README.de.md`,
			/README\.de\.md: missing; the site shows every package/
		]
	];
	for (const [rel, pattern] of cases)
		await t.test(rel, (st) => refused(st, (f) => (f.files[rel] = null), pattern));
});

test('a folder where a README should be counts as missing', (t) => {
	refused(
		t,
		(f) => {
			f.files[`${repoPath('{packages}')}/zed/README.md`] = null;
			f.files[`${repoPath('{packages}')}/zed/README.md/inner`] = 'x';
		},
		/packages\/zed\/README\.md: missing$/
	);
});

// ===================================
// ===================================
// ======= 3/ Settings Modules =======
// ===================================
// ===================================

test('a settings module lists its own features with availability per OS', (t) => {
	const [a, b] = model(t).modules;
	assert.deepEqual(
		[a.path, a.label, a.label_key, a.subsections],
		['a', 'Section A', 'sec.a', ['s1']]
	);
	assert.deepEqual(a.platforms, {
		windows: { available: true, reason: null },
		macos: { available: true, reason: null },
		linux: { available: true, reason: null }
	});
	assert.deepEqual(b.platforms, {
		windows: { available: false, reason: 'B is mac only' },
		macos: { available: true, reason: null },
		linux: { available: false, reason: 'B is mac only' }
	});
	assert.deepEqual(
		a.settings.map((s) => s.path),
		['a.one']
	);
	assert.deepEqual(
		b.settings.map((s) => s.path),
		['b.two']
	);
});

test('a setting keeps its defaults and fills the product name of its reason', (t) => {
	const [a, b] = model(t).modules;
	assert.deepEqual(a.settings[0], {
		path: 'a.one',
		id: 'one',
		family: 'f',
		type: 'bool',
		default: false,
		default_per_platform: { linux: true },
		recommended: true,
		enum_values: ['x', 'y'],
		active_by_default: true,
		label: 'Feature one',
		label_key: 'feat.one',
		platforms: {
			windows: { available: true, reason: null },
			macos: { available: false, reason: 'One needs a Windows or Linux thing of Appy' },
			linux: { available: true, reason: null }
		},
		requires: ['z']
	});
	const two = b.settings[0];
	assert.equal(two.type, null);
	assert.equal(two.active_by_default, false);
	assert.equal(two.label, null);
	assert.equal(Object.hasOwn(two, 'default_per_platform'), false);
	assert.equal(Object.hasOwn(two, 'enum_values'), false);
	// The section reason reaches a feature that states none of its own.
	assert.equal(two.platforms.windows.reason, 'Section reason');
});

test('a missing English label or reason is a gap, never a made-up text', (t) => {
	const m = model(t, (f) => {
		delete f.english['sec.a'];
		delete f.english['why.one'];
		f.featureModel.features[1].description_key = 'sec.a';
		f.featureModel.sections[1].reason_key = undefined;
		f.featureModel.manifest.sections = {};
	});
	assert.equal(m.modules[0].label, null);
	assert.equal(m.modules[0].settings[0].platforms.macos.reason, null);
	assert.deepEqual(m.gaps.missing_english_labels, ['sec.a']);
	assert.deepEqual(m.gaps.missing_platform_reasons, [
		'a.one (macos)',
		'b (linux)',
		'b (windows)',
		'b.two (linux)',
		'b.two (macos)',
		'b.two (windows)'
	]);
});

test('a reason key without English text is a gap', (t) => {
	const m = model(t, (f) => delete f.english['why.b']);
	assert.equal(m.modules[1].platforms.windows.reason, null);
	assert.deepEqual(m.gaps.missing_platform_reasons, ['b (linux)', 'b (windows)']);
});

test('gaps are sorted and listed once', (t) => {
	const m = model(t, (f) => {
		f.featureModel.features[0].description_key = 'z.key';
		f.featureModel.features[1].description_key = 'z.key';
		f.featureModel.sections[1].description_key = 'c.key';
	});
	assert.deepEqual(m.gaps.missing_english_labels, ['c.key', 'z.key']);
	assert.deepEqual(m.gaps.missing_platform_reasons, []);
});

test('an unknown driver on a section or a feature stops the build', async (t) => {
	await t.test('section', (st) =>
		refused(st, (f) => f.featureModel.sections[0].platforms.push('bsd'), /a: unknown driver bsd/)
	);
	await t.test('feature', (st) =>
		refused(
			st,
			(f) => (f.featureModel.features[0].platforms = ['windows']),
			/a\.one: unknown driver windows/
		)
	);
});

// ==========================
// ==========================
// ======= 4/ Actions =======
// ==========================
// ==========================

test('each action is typed by its path and keeps the reason of an absent OS', (t) => {
	const actions = model(t).actions;
	assert.deepEqual(
		actions.map((a) => [a.path, a.kind, a.label]),
		[
			['sg_actions.copy', 'single', 'label sg_actions.copy'],
			['ax_actions.scroll', 'axis', 'label ax_actions.scroll'],
			['layers.nav.up', 'layer_nav', 'label layers.nav.up']
		]
	);
	assert.deepEqual(actions[0].platforms, { windows: all, macos: all, linux: all });
	assert.deepEqual(actions[1].platforms.windows, {
		available: false,
		reason: 'No axis',
		equivalents: ['wheel']
	});
});

test('an action absent from an OS without a reason stops the build', (t) => {
	refused(t, (f) => delete f.inventory[2].reasons.linux, /layers\.nav\.up: no reason on linux/);
});

test('a missing action inventory stops the build', (t) => {
	const repo = tree(t);
	require('node:fs').rmSync(repo.at(INVENTORY));
	assert.throws(() => load(repo).buildModel(), /action-inventory\.json: missing/);
});

// ==================================
// ==================================
// ======= 5/ Platform Status =======
// ==================================
// ==================================

test('each OS shows its declared status and only its real parity gaps', (t) => {
	const p = model(t).platforms;
	assert.deepEqual(Object.keys(p), ['windows', 'macos', 'linux']);
	assert.equal(p.windows.status, null);
	assert.equal(p.linux.status, 'beta');
	assert.deepEqual(p.windows.gaps, [
		{
			kind: 'setting',
			path: 'p.notyet',
			label: 'Section A',
			status: 'absent',
			reason: 'Later',
			finding: null
		}
	]);
	assert.deepEqual(p.macos.gaps, []);
	assert.deepEqual(p.linux.gaps, [
		{
			kind: 'action',
			path: 'p.unowned',
			label: null,
			status: 'supported',
			reason: null,
			finding: 'F-1'
		}
	]);
});

test('a parity table without statuses or unowned rows is valid', (t) => {
	const p = model(t, (f) => {
		delete f.parity.parity.platform_status;
		delete f.parity.parity.unowned;
	}).platforms;
	assert.equal(p.linux.status, null);
	assert.deepEqual(p.linux.gaps, []);
});

test('an unowned row without finding still counts as a gap', (t) => {
	const p = model(t, (f) => (f.parity.parity.unowned.linux['p.unowned'] = {})).platforms;
	assert.equal(p.linux.gaps[0].finding, null);
});

test('a malformed parity declaration stops the build', async (t) => {
	const cases = [
		[
			'unknown OS',
			(f) => (f.parity.parity.platform_status.bsd = { status: 'x' }),
			/platform_status\.bsd is no OS/
		],
		[
			'empty status',
			(f) => (f.parity.parity.platform_status.linux.status = ''),
			/platform_status\.linux\.status must be a text/
		],
		[
			'numeric status',
			(f) => (f.parity.parity.platform_status.linux.status = 3),
			/platform_status\.linux\.status must be a text/
		],
		[
			'gap without English reason',
			(f) => delete f.english['why.later'],
			/p\.notyet: no English text for why\.later/
		]
	];
	for (const [name, edit, pattern] of cases) await t.test(name, (st) => refused(st, edit, pattern));
});
