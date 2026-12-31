// tools/test/tools-codegen/h-l/hotstring-catalogue.test.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Catalogue Codegen Behaviour
 * DESCRIPTION:
 * Runs a copy of codegen-hotstring-catalogue-js.cjs on a small fixture
 * catalogue (two shared categories, one language pack, two extension files)
 * and states what the Studio receives: which sections exist, their entries,
 * flags and collision priorities, and every reason the build stops.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { sandbox } = require('../helpers/script-tree-apps.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/hotstrings/codegen-hotstring-catalogue-js.cjs`;
const CATALOG = repoPath('{hotstrings.catalog}');
const EXT = `${repoPath('{layouts.registry}')}/ergopti`;
const SHARED = repoPath('{ergoptia.shared}');
const ANALYZER = repoPath('{analyzer}');
const OUT = `${ANALYZER}/_generated/hotstring_catalogue.js`;
const BOM = '﻿';

// ==========================================
// ==========================================
// ======= 1/ Fixtures ======================
// ==========================================
// ==========================================

// Group tables attach to whichever [[features.hotstrings]] row precedes them,
// so the autocorrection rows are split across two rows on purpose.
const MANIFEST = `
[[features.hotstrings]]
id = "cascade_max_arrows"
default = 4

[[features.hotstrings.autocorrection]]
id = "errors"
description_key = "k.errors"
default = { enabled = true }

[[features.hotstrings.autocorrection]]
id = "delay"
description_key = "k.delay"
default = 250

[[features.hotstrings.autocorrection]]
id = "options"
default = { delay = 1 }

[[features.hotstrings]]
id = "other_row"

[[features.hotstrings.autocorrection]]
id = "spacing"
description_key = "k.missing"
default = { enabled = false }

[[features.hotstrings.autocorrection]]
id = "no_file"
description_key = "k.not_a_string"
default = { enabled = false }

[[features.hotstrings.distances_reduction]]
id = "q"
default = { enabled = true }

[[features.hotstrings.french_magic_key]]
id = "star"
default = { enabled = true }

[[features.hotstrings.french_rolls]]
id = "a"
default = { enabled = true }

[[features.hotstrings.plain_rolls]]
id = "b"
default = { enabled = true }

[[features.hotstrings.plain_rolls]]
id = "c"
default = { enabled = true }

[[features.hotstrings.dynamic]]
id = "date"
default = { enabled = true }

[[features.hotstrings.personal]]
id = "mine"
default = { enabled = true }

[[features.hotstrings.choices]]
default = { enabled = true }
`;

const INDEX = `
[menu]
categories_order = ["autocorrection", "distancesreduction"]
[languages]
order = ["french"]
[languages.french]
locale = "fr"
categories_order = ["magickey"]
`;

const AUTOCORRECTION = `
[_meta]
sections_order = ["errors", "-", "spacing"]
[_meta.sections]
errors = "Errors label"
spacing = "Spacing label"

[[errors]]
"all" = { output = "o1", is_word = true, auto_expand = true, is_case_sensitive = true, is_case_sensitive_strict = true, final_result = true }
"word" = { output = "o2", is_word = true }
[[errors]]
"auto" = { output = "o3", auto_expand = true }
"case" = { output = "o4", is_case_sensitive = true }
"strict" = { output = "o5", is_case_sensitive_strict = true }
"final" = { output = "o6", final_result = true }
"own" = { output = "o7", priority = 7 }
"zero" = { output = "o8", priority = 0 }
`;

// The file's own priority beats the tier; a section's beats the file's.
const DISTANCES = `
[_meta]
priority = 33
sections_order = ["q"]
[[q]]
"qq" = { output = "q" }
`;

const MAGIC = `
[_meta]
priority = 44
sections_order = ["star"]
[_meta.section_priorities]
star = 55
[[star]]
"s*" = { output = "star" }
`;

// "a" is listed by the binding, "hidden" is not; "b" and "c" have no filter.
const ROLLS = `
[_meta]
sections_order = ["a", "hidden"]
[[a]]
"aa" = { output = "A" }
[[hidden]]
"hh" = { output = "H" }
`;

const PLAIN = `
[_meta]
sections_order = ["b", "c"]
[[b]]
"bb" = { output = "B" }
`;

const EXTENSION = `
[extension.hotstring_bindings.rolls]
feature_section = "hotstrings.french_rolls"
sections = ["a"]
source = "ext"
[extension.hotstring_bindings.plain]
feature_section = "hotstrings.plain_rolls"
source = "common"
`;

const TERMINATORS = `module.exports = { TERMINATOR_DEFS: [
	{ key: 'space', chars: [' '], default_enabled: true, consume: true },
	{ key: 'dot', chars: ['.'], default_enabled: true },
	{ key: 'sep', type: 'separator', default_enabled: true },
	{ key: 'off', chars: ['!'], default_enabled: false }
] };`;

const FIXTURES = {
	[`${repoPath('{ergoptia.catalog}')}/settings/manifest.toml`]: BOM + MANIFEST,
	[`${SHARED}/core/i18n/data/locales/en.json`]: JSON.stringify({
		'k.errors': 'Errors',
		'k.not_a_string': 3
	}),
	[`${SHARED}/core/text/data/domain/Terminators.spec.js`]: TERMINATORS,
	[`${CATALOG}/common/magic_key.json`]: JSON.stringify({
		marker: '★',
		layout_families: [{ id: 'fam' }]
	}),
	[`${CATALOG}/common/catalogue/_index.toml`]: INDEX,
	[`${CATALOG}/common/catalogue/priority.json`]: JSON.stringify({
		_comment: 'not a tier',
		common: 10,
		ext: 20
	}),
	[`${CATALOG}/common/catalogue/autocorrection.toml`]: BOM + AUTOCORRECTION,
	[`${CATALOG}/common/catalogue/distancesreduction.toml`]: DISTANCES,
	[`${CATALOG}/languages/french/magickey.toml`]: MAGIC,
	[`${EXT}/manifest.toml`]: EXTENSION,
	[`${EXT}/hotstrings/rolls.toml`]: ROLLS,
	[`${EXT}/hotstrings/plain.toml`]: PLAIN
};

const box = sandbox({
	copy: [
		SCRIPT,
		`${repoPath('{tools.lib}')}/paths.cjs`,
		`${repoPath('{tools.lib}')}/repo-paths.cjs`,
		`${repoPath('{tools.lib}')}/product/products.cjs`,
		`${repoPath('{tools.lib}')}/hotstrings/hotstring-catalogue.cjs`,
		`${repoPath('{tools.lib}')}/_generated/config_keys.cjs`,
		'manifest/paths.json',
		'manifest/products.json',
		`${ANALYZER}/src/common/shortcut_typing/shortcut_typing.js`
	],
	files: FIXTURES
});
test.after(() => box.remove());
const codegen = require(box.path(SCRIPT));

/**
 * Plants edits in one fixture, runs `body`, then restores it. A search that
 * matches nothing would make the case vacuous, so it throws.
 */
function planted(file, edits, body) {
	let text = FIXTURES[file];
	for (const [from, to] of edits) {
		assert.ok(text.includes(from), `fixture ${file} has no ${from}`);
		text = text.replace(from, () => to);
	}
	box.write(file, text);
	try {
		return body();
	} finally {
		box.write(file, FIXTURES[file]);
	}
}

const MANIFEST_FILE = `${repoPath('{ergoptia.catalog}')}/settings/manifest.toml`;
const AUTO_FILE = `${CATALOG}/common/catalogue/autocorrection.toml`;

const sectionsById = (data) => Object.fromEntries(data.sections.map((s) => [s.id, s]));

// ==========================================
// ==========================================
// ======= 2/ Contents ======================
// ==========================================
// ==========================================

test('the sections are the manifest rows with an enabled default, in manifest order', () => {
	assert.deepEqual(
		codegen.buildCatalogue().sections.map((s) => s.id),
		[
			'autocorrection.errors',
			'autocorrection.spacing',
			'autocorrection.no_file',
			'distances_reduction.q',
			'french_magic_key.star',
			'french_rolls.a',
			'plain_rolls.b',
			'plain_rolls.c'
		]
	);
});

test('an entry is [trigger, output, flag bits] and its own priority when it has one', () => {
	const errors = sectionsById(codegen.buildCatalogue())['autocorrection.errors'];
	assert.deepEqual(errors, {
		id: 'autocorrection.errors',
		group: 'autocorrection',
		section: 'errors',
		language: null,
		label: 'Errors label',
		priority: 10,
		entries: [
			['all', 'o1', 31],
			['word', 'o2', 1],
			['auto', 'o3', 2],
			['case', 'o4', 4],
			['strict', 'o5', 8],
			['final', 'o6', 16],
			['own', 'o7', 0, 7],
			['zero', 'o8', 0, 0]
		],
		label_key: 'k.errors'
	});
});

test('a section priority beats the file, the file beats the source tier', () => {
	const by = sectionsById(codegen.buildCatalogue());
	assert.equal(by['autocorrection.errors'].priority, 10);
	assert.equal(by['distances_reduction.q'].priority, 33);
	assert.equal(by['french_magic_key.star'].priority, 55);
	assert.equal(by['french_rolls.a'].priority, 20);
	assert.equal(by['plain_rolls.b'].priority, 10);
});

test('only a language pack group carries its locale', () => {
	const by = sectionsById(codegen.buildCatalogue());
	assert.equal(by['french_magic_key.star'].language, 'fr');
	assert.equal(by['french_rolls.a'].language, 'fr');
	assert.equal(by['plain_rolls.b'].language, null);
	assert.equal(by['distances_reduction.q'].language, null);
});

test('a section without a table is a driver rule with no entries', () => {
	const by = sectionsById(codegen.buildCatalogue());
	const rule = (group, section, label) => ({
		id: `${group}.${section}`,
		group,
		section,
		language: null,
		label,
		priority: 10,
		entries: [],
		driver_rule: true,
		label_key: null
	});
	// Listed by sections_order: the file's label. In no file at all: its id.
	assert.deepEqual(
		by['autocorrection.spacing'],
		rule('autocorrection', 'spacing', 'Spacing label')
	);
	assert.deepEqual(by['autocorrection.no_file'], rule('autocorrection', 'no_file', 'no_file'));
	assert.deepEqual(by['plain_rolls.c'], rule('plain_rolls', 'c', 'c'));
	assert.equal(by['autocorrection.errors'].driver_rule, undefined);
});

test('a section the catalogue only lists takes the entries the extension holds', () => {
	// The shared catalogue lists "b" without a table; the bound file holds it.
	box.write(`${CATALOG}/common/catalogue/plainrolls.toml`, '[_meta]\nsections_order = ["b"]\n');
	const by = planted(
		`${CATALOG}/common/catalogue/_index.toml`,
		[['"distancesreduction"]', '"distancesreduction", "plainrolls"]']],
		() => sectionsById(codegen.buildCatalogue())
	);
	assert.deepEqual(by['plain_rolls.b'].entries, [['bb', 'B', 0]]);
	assert.equal(by['plain_rolls.b'].driver_rule, undefined);
});

test('terminators, tiers, cascade bound and magic key come from their owners', () => {
	const data = codegen.buildCatalogue();
	assert.equal(data.marker, '★');
	assert.deepEqual(data.terminators, [
		{ key: 'space', chars: [' '], consume: true },
		{ key: 'dot', chars: ['.'], consume: false }
	]);
	assert.deepEqual(data.priority_tiers, { common: 10, ext: 20 });
	assert.equal(data.cascade_max_arrows, 4);
	assert.deepEqual(data.magic_key, { families: [{ id: 'fam' }], fallback: '★' });
});

test('a label key is kept only when English has that text', () => {
	const by = sectionsById(codegen.buildCatalogue());
	assert.equal(by['autocorrection.errors'].label_key, 'k.errors');
	assert.equal(by['autocorrection.no_file'].label_key, null);
	assert.equal(by['autocorrection.spacing'].label_key, null);
	assert.equal(by['distances_reduction.q'].label_key, null);
});

// ==========================================
// ==========================================
// ======= 3/ Refusals ======================
// ==========================================
// ==========================================

test('each inconsistency between the sources stops the build with its reason', () => {
	const index = `${CATALOG}/common/catalogue/_index.toml`;
	const cases = [
		[
			'no tier',
			`${EXT}/manifest.toml`,
			[['source = "ext"', 'source = "nope"']],
			/no priority tier nope/
		],
		[
			'non-integer cascade',
			MANIFEST_FILE,
			[['default = 4', 'default = 4.5']],
			/no default for cascade_max_arrows/
		],
		[
			'no cascade row',
			MANIFEST_FILE,
			[['id = "cascade_max_arrows"', 'id = "other"']],
			/no default for cascade_max_arrows/
		],
		[
			'entry without output',
			AUTO_FILE,
			[['"word" = { output = "o2", is_word = true }', '"word" = { is_word = true }']],
			/autocorrection\.errors word has no output/
		],
		[
			'two files',
			`${CATALOG}/common/catalogue/distancesreduction.toml`,
			[['sections_order = ["q"]', 'sections_order = ["q", "q"]']],
			/distances_reduction\.q is in two files/
		],
		[
			'unlisted manifest row',
			MANIFEST_FILE,
			[['id = "errors"', 'id = "renamed"']],
			/no manifest row for autocorrection\.errors$/
		],
		[
			'no group for a category',
			index,
			[['"autocorrection", ', '"unknown", ']],
			/: unknown answers 0 manifest groups/
		],
		[
			'two groups for a category',
			MANIFEST_FILE,
			[['autocorrection]]\nid = "delay"', 'auto_correction]]\nid = "delay"']],
			/: autocorrection answers 2 manifest groups/
		],
		[
			'no group for a pack category',
			index,
			[['["magickey"]', '["nothing"]']],
			/: french_nothing answers 0 manifest groups/
		],
		[
			'unknown binding',
			`${EXT}/manifest.toml`,
			[['hotstrings.plain_rolls', 'hotstrings.gone']],
			/plain binds unknown gone/
		],
		[
			'missing pack folder',
			index,
			[
				['order = ["french"]', 'order = ["german"]'],
				['[languages.french]', '[languages.german]']
			],
			/no language folder for the pack « german »/
		]
	];
	for (const [label, file, edits, reason] of cases)
		planted(file, edits, () => assert.throws(() => codegen.buildCatalogue(), reason, label));
});

// ==========================================
// ==========================================
// ======= 4/ Generated file ================
// ==========================================
// ==========================================

test('the generated script defines the catalogue global as the built data', () => {
	const data = codegen.buildCatalogue();
	const source = codegen.buildSource(data);
	const context = vm.createContext({});
	vm.runInContext(source, context);
	assert.deepEqual(
		JSON.parse(vm.runInContext('JSON.stringify(LAYOUT_HOTSTRING_CATALOGUE)', context)),
		data
	);
	assert.ok(source.startsWith(`// ${ANALYZER}/_generated/hotstring_catalogue.js\n\n`));
	assert.ok(source.includes(`// Source: ${CATALOG}, ${EXT}/hotstrings,\n`));
	assert.ok(source.includes(`// ${repoPath('{ergoptia.catalog}')}/settings/manifest.toml\n`));
	assert.ok(source.includes('// AUTO-GENERATED — do not edit manually\n'));
	assert.ok(source.endsWith('};\n'));
});

test('running the script writes the generated file at its owned path', () => {
	assert.equal(codegen.OUT_PATH, box.path(OUT));
	const result = box.run(SCRIPT);
	assert.equal(result.status, 0, result.stderr);
	assert.equal(box.read(OUT), codegen.buildSource(codegen.buildCatalogue()));
	assert.ok(result.stdout.includes(`wrote ${OUT}\n`), result.stdout);
	fs.rmSync(box.path(OUT));
});
