// tools/test/tools-codegen/h-l/hotstring-families.test.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Family Generator Tests
 * DESCRIPTION:
 * Runs a copy of codegen-hotstring-families.cjs on a fixture catalogue: which
 * family each group spelling reaches in Lua, AutoHotkey and the dashboard, and
 * every shipped category or table the generator refuses.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const vm = require('node:vm');
const { makeTree, loadLua, REPO } = require('../helpers/script-tree-site.cjs');

const repoPaths = require(path.join(REPO, `${repoPath('{tools.lib}')}/repo-paths.cjs`));
const SCRIPT = `${repoPath('{tools.codegen}')}/hotstrings/codegen-hotstring-families.cjs`;
const TABLE = repoPaths.rel('metrics', 'catalog', 'common', 'hotstring_families.json');
const CATALOGUE = repoPaths.rel('hotstrings.catalog', 'common', 'catalogue');
const EXTENSION = repoPaths.rel('layouts.registry', 'ergopti', 'manifest.toml');
const LUA = repoPaths.rel('metrics', '_generated', 'privacy', 'hotstring_family_data.lua');
const JS = repoPaths.rel('metrics', '_generated', 'web', 'metrics_hotstring_families.js');
const AHK = repoPaths.rel('ergoptia.windows', '_generated', 'hotstring_families.ahk');

// ==========================
// ==========================
// ======= 1/ Fixture =======
// ==========================
// ==========================

function fixture() {
	return {
		table: {
			families: [
				{ id: 'Magic_Key', label: 'Magic "key"', groups: ['star', 'Old_Star'] },
				{ id: 'autocorrection', label: 'Fixes' },
				{ id: 'personal', label: 'Mine' },
				{ id: 'extensions', label: 'Extensions' }
			],
			unclassified: 'other',
			unclassified_groups: ['Misc_Group'],
			personal: 'personal',
			extensions: 'extensions',
			extension_prefixes: ['ext_', 'x:']
		},
		common: { magickey: '', autocorrection: '', defaults: 'not a category' },
		index: `[languages]
order = ["french", "english"]

[languages.french]
locale = "fr"
categories_order = ["magickey"]

[languages.english]
locale = "en"
categories_order = ["auto_correction"]
`,
		extension: `[extension.hotstring_bindings.one]
category = "star"
`
	};
}

const COPIES = [
	SCRIPT,
	`${repoPath('{tools.lib}')}/repo-paths.cjs`,
	`${repoPath('{tools.lib}')}/host/generated-outputs.cjs`,
	`${repoPath('{tools.lib}')}/hotstrings/hotstring-catalogue.cjs`
];

function tree(t, edit = () => {}) {
	const f = fixture();
	edit(f);
	const files = {
		[TABLE]: f.table,
		[`${CATALOGUE}/_index.toml`]: f.index,
		[EXTENSION]: f.extension
	};
	for (const [stem, text] of Object.entries(f.common)) files[`${CATALOGUE}/${stem}.toml`] = text;
	// A file that is not TOML is no category.
	files[`${CATALOGUE}/NOTES.md`] = 'x';
	return makeTree(t, COPIES, files);
}

function generate(t, edit) {
	const repo = tree(t, edit);
	repo.ok(SCRIPT);
	return repo;
}

const GROUPS = {
	magickey: 'Magic_Key',
	star: 'Magic_Key',
	oldstar: 'Magic_Key',
	autocorrection: 'autocorrection',
	personal: 'personal',
	extensions: 'extensions',
	frenchmagickey: 'french_Magic_Key',
	englishautocorrection: 'english_autocorrection',
	other: 'other',
	miscgroup: 'other'
};

// ==============================
// ==============================
// ======= 2/ Projections =======
// ==============================
// ==============================

test('every group spelling, case and underscores apart, reaches its family', (t) => {
	assert.deepEqual(loadLua(generate(t).at(LUA)), {
		unclassified: 'other',
		personal: 'personal',
		extensions: 'extensions',
		extension_prefixes: ['ext_', 'x:'],
		groups: GROUPS
	});
});

test('AutoHotkey holds the same table as class statics, BOM first', (t) => {
	const ahk = generate(t).read(AHK);
	assert.equal(ahk.charCodeAt(0), 0xfeff);
	const body = ahk.slice(ahk.indexOf('class KLHotstringFamilies {'));
	const rows = Object.entries(GROUPS).map(([g, id]) => `\t\t"${g}", "${id}"`);
	assert.equal(
		body,
		'class KLHotstringFamilies {\n' +
			'\tstatic UNCLASSIFIED := "other"\n' +
			'\tstatic PERSONAL := "personal"\n' +
			'\tstatic EXTENSIONS := "extensions"\n' +
			'\tstatic EXTENSION_PREFIXES := ["ext_", "x:"]\n' +
			`\tstatic GROUPS := Map(\n${rows.join(',\n')}\n\t)\n}\n`
	);
});

test('the dashboard names each family, with the language of a pack', (t) => {
	const source = generate(t).read(JS);
	const context = vm.createContext({});
	vm.runInContext(source, context);
	assert.deepEqual(JSON.parse(JSON.stringify(context.METRICS_HOTSTRING_FAMILIES)), {
		Magic_Key: { label: 'Magic "key"' },
		autocorrection: { label: 'Fixes' },
		personal: { label: 'Mine' },
		extensions: { label: 'Extensions' },
		french_Magic_Key: { label: 'Magic "key"', language: 'fr' },
		english_autocorrection: { label: 'Fixes', language: 'en' }
	});
	assert.equal(vm.runInContext('Object.isFrozen(METRICS_HOTSTRING_FAMILIES)', context), true);
	// A page gets the table on window.
	const window = {};
	vm.runInNewContext(source, { window });
	assert.equal(window.METRICS_HOTSTRING_FAMILIES.personal.label, 'Mine');
});

test('--check fails on missing or edited outputs, names them and writes nothing', (t) => {
	const repo = tree(t);
	const missing = repo.refuses(SCRIPT, /Stale hotstring families: /, ['--check']);
	assert.equal(missing.status, 1);
	assert.equal(repo.exists(LUA), false);
	repo.ok(SCRIPT);
	assert.match(repo.ok(SCRIPT, ['--check']).stdout, /The hotstring families are current\./);
	repo.write(AHK, 'edited');
	repo.refuses(SCRIPT, new RegExp(`Stale hotstring families: ${AHK}\\.`), ['--check']);
	assert.equal(repo.read(AHK), 'edited');
});

// ===========================
// ===========================
// ======= 3/ Refusals =======
// ===========================
// ===========================

test('a shipped category without a family or a doubled group stops the build', async (t) => {
	const cases = [
		[
			'common category',
			(f) => (f.common.brandnew = ''),
			/the shipped category brandnew has no family\./
		],
		[
			'settings file renamed',
			(f) => (f.common.settings = ''),
			/the shipped category settings has no family\./
		],
		[
			'bound category',
			(f) => (f.extension += '[extension.hotstring_bindings.two]\ncategory = "bound"\n'),
			/the shipped category bound has no family\./
		],
		[
			'pack category',
			(f) => (f.index = f.index.replace('["magickey"]', '["magickey", "nothing"]')),
			/french_nothing specialises no family\./
		],
		[
			'alias spelled twice',
			(f) => (f.table.families[1].groups = ['S_tar']),
			/S_tar is listed twice\./
		],
		['unclassified taken', (f) => (f.table.unclassified = 'Star'), /Star is listed twice\./],
		[
			'unclassified group taken',
			(f) => f.table.unclassified_groups.push('magic_key'),
			/magic_key is listed twice\./
		],
		['group with a digit', (f) => (f.table.families[1].groups = ['a1']), /a1 is no group name\./],
		['group with a dash', (f) => (f.table.families[1].groups = ['a-b']), /a-b is no group name\./],
		['empty group', (f) => (f.table.families[1].groups = ['_']), /_ is no group name\./],
		['personal unknown', (f) => (f.table.personal = 'nobody'), /nobody is no family\./],
		['extensions unknown', (f) => (f.table.extensions = 'nothing'), /nothing is no family\./],
		['personal is only an alias', (f) => (f.table.personal = 'star'), /star is no family\./]
	];
	for (const [name, edit, pattern] of cases)
		await t.test(name, (st) => {
			const repo = tree(st, edit);
			repo.refuses(SCRIPT, pattern);
			for (const file of [LUA, AHK, JS]) assert.equal(repo.exists(file), false);
		});
});
