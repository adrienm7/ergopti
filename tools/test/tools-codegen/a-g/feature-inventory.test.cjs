// tools/test/tools-codegen/a-g/feature-inventory.test.cjs

/**
 * ==============================================================================
 * MODULE: Feature Inventory Projection Behaviour
 * DESCRIPTION:
 * Drives codegen-feature-inventory.cjs with fixture catalogues in a sandbox: the
 * inventory it publishes, the declarations it refuses and its freshness check.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const {
	shared,
	SCRIPT,
	OUT,
	DOCS,
	HIDDEN,
	ALL,
	behaviors,
	input,
	inventorySandbox,
	renderOf,
	rendered,
	json,
	REFUSALS
} = require('../helpers/feature-inventory-fixture.cjs');
const mod = require(shared.abs(SCRIPT));

// ======================================
// ======================================
// ======= 1/ Published documents =======
// ======================================
// ======================================

test('render publishes exactly the seven owned outputs', () => {
	assert.deepEqual(
		Object.keys(rendered()).sort(),
		[
			`${DOCS}/behavior-inventory.md`,
			`${DOCS}/feature-inventory.md`,
			`${OUT}/action-inventory.json`,
			`${OUT}/behavior-inventory.json`,
			`${OUT}/feature-inventory.json`,
			`${OUT}/input-inventory.json`,
			`${OUT}/menu-gaps.json`
		].sort()
	);
	assert.deepEqual(json('behavior-inventory.json'), behaviors());
});

test('feature rows map driver keys to systems and fall back to the path as label', () => {
	const rows = json('feature-inventory.json');
	assert.equal(rows.length, 300);
	assert.deepEqual(rows[0], {
		path: 's.f0',
		family: 'toggle',
		labels: { fr: 'Première', en: 'First feature' },
		platforms: { windows: true, macos: true, linux: true },
		reason_key: null,
		reason: null
	});
	assert.deepEqual(rows[1], {
		path: 's.f1',
		family: 'toggle',
		labels: { fr: 's.f1', en: 's.f1' },
		platforms: { windows: true, macos: false, linux: false },
		reason_key: 'why.win',
		reason: { fr: 'Raison Windows', en: 'Windows only reason' }
	});
	assert.match(rendered()[`${OUT}/feature-inventory.json`], /^\[\n\t\{\n\t\t"path"[\s\S]*\]\n$/);
});

test('action rows carry reasons and equivalents only for the missing systems', () => {
	const rows = json('action-inventory.json');
	const by = (path) => rows.find((row) => row.path === path);
	assert.deepEqual(by('sg_actions.a0'), {
		path: 'sg_actions.a0',
		labels: { fr: 'Action zéro', en: 'Action zero' },
		platforms: { windows: true, macos: true, linux: true },
		reasons: {}
	});
	assert.deepEqual(by('sg_actions.a1').platforms, { windows: true, macos: true, linux: false });
	assert.deepEqual(by('sg_actions.a1').reasons, {
		linux: { en: 'Windows only reason', fr: 'Raison Windows', equivalents: ['a2', 'a3'] }
	});
	assert.equal(by('ax_actions.z').labels.en, 'z');
});

test('layer entries are listed with their systems, labelled like the gesture action', () => {
	const rows = json('action-inventory.json');
	const by = (path) => rows.find((row) => row.path === path);
	assert.deepEqual(by('layers.actions.a0'), {
		path: 'layers.actions.a0',
		labels: { fr: 'Action zéro', en: 'Action zero' },
		platforms: { windows: true, macos: true, linux: true },
		reasons: {}
	});
	const why = { en: 'Windows only reason', fr: 'Raison Windows', equivalents: [] };
	assert.deepEqual(by('layers.actions.win').platforms, {
		windows: true,
		macos: false,
		linux: false
	});
	assert.deepEqual(by('layers.actions.win').reasons, { macos: why, linux: why });
	assert.deepEqual(by('layers.modifiers.m').reasons, { windows: why });
});

test('menu rows keep only platform restricted interactive entries', () => {
	const rows = json('menu-gaps.json');
	assert.deepEqual(rows, [
		{
			path: 'top.one',
			visibility: 'grey',
			labels: { fr: 'Menu un', en: 'Menu one' },
			platforms: { windows: true, macos: false, linux: false },
			reasons: {
				macos: { en: 'Windows only reason', fr: 'Raison Windows' },
				linux: { en: 'Windows only reason', fr: 'Raison Windows' }
			}
		},
		{
			path: 'top.p.two',
			visibility: 'hide',
			labels: { fr: 'p.two', en: 'p.two' },
			platforms: { windows: false, macos: true, linux: true },
			reasons: { windows: { en: 'Hidden reason', fr: 'Raison cachée' } }
		}
	]);
});

test('tap-hold keys publish their native identities', () => {
	assert.deepEqual(json('input-inventory.json'), [
		{
			path: 'tap_hold.tab',
			labels: { fr: 'Touche Tab', en: 'Tab key' },
			platforms: { windows: true, macos: false, linux: true },
			native_ids: { windows: 'SC00F', macos: null, linux: 'KEY_TAB' },
			reasons: {}
		},
		{
			path: 'tap_hold.caps',
			labels: { fr: 'caps', en: 'caps' },
			platforms: { windows: false, macos: false, linux: false },
			native_ids: { windows: null, macos: null, linux: null },
			reasons: {}
		}
	]);
});

test('the review queue lists each gap under its system with its reason', () => {
	const markdown = rendered()[`${DOCS}/feature-inventory.md`];
	const sectionOf = (title) => markdown.split(`## ${title}`)[1].split('\n## ')[0];
	assert.ok(markdown.startsWith(`<!-- Generated by ${repoPath('{tools}')}/codegen/`));
	assert.match(markdown, /## windows — 0 paths not declared/);
	assert.match(
		sectionOf('macos — 1 paths not declared'),
		/- \[ \] `s\.f1` \(toggle; declared: windows; reason: `why\.win`\)/
	);
	assert.match(sectionOf('linux — 2 actions not declared'), /`layers\.actions\.win`/);
	assert.match(
		markdown,
		/- \[ \] `sg_actions\.a1`: Windows only reason Equivalent actions: `a2`, `a3`\./
	);
	// No equivalent, no empty « Equivalent actions » sentence.
	assert.match(markdown, /- \[ \] `layers\.actions\.win`: Windows only reason\n/);
	assert.match(
		sectionOf('windows — restricted menu entries'),
		/- \[ \] `top\.p\.two` \(hide\): Hidden reason/
	);
	assert.doesNotMatch(sectionOf('windows — restricted menu entries'), /top\.one/);
	assert.match(sectionOf('linux — restricted menu entries'), /`top\.one` \(grey\)/);
	assert.match(markdown, /\| tap_hold\.tab +\| SC00F +\| — +\| KEY_TAB +\|/);
});

test('an entry without reason key asks for a review instead of naming one', () => {
	const i = input();
	i.features[2] = { ...i.features[2], platforms: ALL };
	const markdown = rendered()[`${DOCS}/feature-inventory.md`];
	assert.doesNotMatch(markdown, /review section/);
	i.features[1] = { ...i.features[1], platforms: ALL };
	i.features[2] = { ...i.features[2], platforms: ['ahk', 'hs'], reason_key: 'why.win' };
	const other = renderOf(i)[`${DOCS}/feature-inventory.md`];
	assert.match(other, /`s\.f2` \(toggle; declared: windows, macos; reason: `why\.win`\)/);
});

test('behavior declarations state each system and link their evidence', () => {
	const markdown = rendered()[`${DOCS}/behavior-inventory.md`];
	assert.match(
		markdown,
		/\| Undo thing +\| Declared: note w +\| Not declared: note m +\| Declared: note l +\|/
	);
	assert.match(markdown, /## undo\.thing/);
	assert.match(
		markdown,
		/- windows: \[[^\]]*a\.ahk\]\(\.\.\/src\/windows\/a\.ahk\) — `Undo`, SHA-256 `aa`\./
	);
	assert.match(markdown, /- macos: .*`b1`, SHA-256 `bb`; .*c\.lua.*`c1`, SHA-256 `cc`\./);
});

for (const [name, damage, message] of REFUSALS)
	test(`render refuses ${name}`, () => {
		const i = input();
		damage(i);
		assert.throws(() => renderOf(i), message);
	});

test('a hidden-row reason may cover a whole section', () => {
	const i = input();
	i.hidden = { top: 'why.hidden' };
	const rows = JSON.parse(renderOf(i)[`${OUT}/menu-gaps.json`]);
	assert.deepEqual(rows.find((row) => row.path === 'top.p.two').reasons.windows, {
		en: 'Hidden reason',
		fr: 'Raison cachée'
	});
});

test('every interactive menu type is inventoried, other types only when greyed', () => {
	const types = 'command action group list toggle check choice feature letter_picker'.split(' ');
	const i = input();
	i.menu = {
		top: [
			...types.map((type) => ({ id: type, type, platforms: ['ahk'], reason_key: 'why.win' })),
			{ id: 'note', type: 'header', platforms: ['ahk'], reason_key: 'why.win' },
			{
				id: 'greyed',
				type: 'header',
				unavailable: 'grey',
				platforms: ['ahk'],
				reason_key: 'why.win'
			}
		]
	};
	i.hidden = {};
	const rows = JSON.parse(renderOf(i)[`${OUT}/menu-gaps.json`]);
	assert.deepEqual(
		rows.map((row) => row.path),
		[...types, 'greyed'].map((id) => `top.${id}`)
	);
});

// ===========================================
// ===========================================
// ======= 2/ Section reasons and links ======
// ===========================================
// ===========================================

test('a section reason is inherited only when both describe the same systems', () => {
	const sections = {
		a: {
			reason_key: 'outer',
			platforms: ['ahk'],
			b: { reason_key: 'inner', platforms: ['hs', 'linux'] },
			plain: {}
		}
	};
	const run = (feature) => mod.withSectionReasons([feature], sections)[0].reason_key;
	assert.equal(run({ section: 'a', platforms: ['ahk'] }), 'outer');
	assert.equal(run({ section: 'a.plain', platforms: ['ahk'] }), 'outer');
	assert.equal(run({ section: 'a.b', platforms: ['linux', 'hs'] }), 'inner');
	// The nearest reason decides: an outer one never overrides a differing inner one.
	assert.equal(run({ section: 'a.b', platforms: ['ahk'] }), undefined);
	assert.equal(run({ section: 'a', platforms: ['ahk', 'hs'] }), undefined);
	assert.equal(run({ section: 'a', platforms: ['hs'] }), undefined);
	assert.equal(run({ section: 'none.here', platforms: ['ahk'] }), undefined);
	assert.equal(run({ section: 'a', platforms: ['ahk'], reason_key: 'own' }), 'own');
});

test('linkFrom links from the folder of the Markdown file', () => {
	assert.equal(mod.linkFrom('a/docs/x.md', 'a/src/y.lua'), '../src/y.lua');
	assert.equal(mod.linkFrom('a/x.md', 'a/y.lua'), 'y.lua');
});

// ==================================
// ==================================
// ======= 3/ Command line ==========
// ==================================
// ==================================

test('a run writes the outputs from the catalogues and --check detects drift', (t) => {
	const box = inventorySandbox((cleanup) => t.after(cleanup));
	const i = input();
	const shared_ = repoPath('{ergoptia.shared}');
	const toml = (value) =>
		value === null || typeof value !== 'object'
			? JSON.stringify(value)
			: Array.isArray(value)
				? `[${value.map(toml).join(', ')}]`
				: `{ ${Object.entries(value)
						.map(([key, item]) => `${JSON.stringify(key)} = ${toml(item)}`)
						.join(', ')} }`;
	const document = (value) =>
		Object.entries(value)
			.map(([key, item]) => `${key} = ${toml(item)}`)
			.join('\n');
	// The section reason reaches a restricted feature that declares none itself.
	delete i.features[1].reason_key;
	box.write(
		'model.json',
		JSON.stringify({
			features: i.features,
			manifest: { sections: { s: { reason_key: 'why.win', platforms: ['ahk'] } } }
		})
	);
	box.write('behaviors.json', JSON.stringify(i.behaviors));
	for (const lang of ['en', 'fr'])
		box.write(`${shared_}/core/i18n/data/locales/${lang}.json`, JSON.stringify(i.locales[lang]));
	box.write(`${shared_}/shortcuts/data/actions/actions.toml`, document(i.actions));
	box.write(`${shared_}/menu/data/menu_manifest.json`, JSON.stringify(i.menu));
	box.write(HIDDEN, JSON.stringify(i.hidden));
	box.write(`${shared_}/layouts/data/layer_actions.toml`, document(i.layers));
	box.write(`${shared_}/tap_hold/data/defaults.toml`, document(i.tapHolds));
	for (const dir of [OUT, DOCS]) fs.mkdirSync(box.abs(dir), { recursive: true });

	const missing = box.run(SCRIPT, ['--check']);
	assert.equal(missing.status, 1);
	assert.match(missing.stderr, /is stale; run node tools\/codegen\/codegen-feature-inventory/);
	assert.equal(box.exists(`${OUT}/feature-inventory.json`), false, '--check must not write');

	const written = box.run(SCRIPT);
	assert.equal(written.status, 0, written.stderr);
	const rows = JSON.parse(box.read(`${OUT}/feature-inventory.json`));
	assert.equal(rows[1].reason_key, 'why.win');
	assert.equal(box.run(SCRIPT, ['--check']).status, 0);

	box.write(`${DOCS}/feature-inventory.md`, 'edited by hand\n');
	const stale = box.run(SCRIPT, ['--check']);
	assert.equal(stale.status, 1);
	assert.match(stale.stderr, /feature-inventory\.md is stale/);
});
