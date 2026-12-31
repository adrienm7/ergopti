// tools/test/test-hotstring-language-packs.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Language Packs Are Complete Data
 * DESCRIPTION:
 * Hotstrings written for one natural language live in
 * common/hotstrings/data/catalogue/<language>/<stem>.toml and are declared in
 * _index.toml [languages]. Each one loads as the group "<language>_<stem>",
 * which config.toml, the feature manifest and the three tray menus key on.
 *
 * Adding a language is meant to be DATA ONLY, so every piece of data a driver
 * needs must be present, or a driver renders a dead row, fails at boot, or
 * silently loads nothing:
 *   - the declared locale names a shipped locale (the submenu is labelled with
 *     its native name from locale_names.json);
 *   - every declared category file exists, and is named after a neutral root
 *     category (its menu title is that category's);
 *   - every section of that file has a [[features.hotstrings.<group>]] row, and
 *     the manifest has a hotstring_category_keys gate for the group;
 *   - each full category/section identity has one source; language and neutral
 *     categories may use the same leaf name for different rule families.
 *
 * It also pins the opt-in contract: every bundled hotstring section ships
 * disabled. The one hotstrings.* row that stays on is the magic key's layout
 * remap, which is a key assignment, not a hotstring.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/product/products.cjs');

const fs = require('fs');
const path = require('path');
const assert = require('assert');
const { parse } = require('smol-toml');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const SHARED = path.join(ROOT, 'apps', 'ergoptia', 'src', 'common');
const HS = path.join(SHARED, 'hotstrings', 'data', 'catalogue');
const MANIFEST = repoPaths.abs('ergoptia.catalog', 'settings/manifest.toml');
const LOCALE_NAMES = path.join(SHARED, 'core', 'i18n', 'data', 'locale_names.json');

// Rows under hotstrings.* that are not hotstring sections: the J→★ key remap.
const NOT_A_HOTSTRING = new Set(['hotstrings.magic_key.replace']);
// Groups under hotstrings.* that hold no hotstring section: the offline
// dictionary layer's switches and lists ({ergoptia.docs}/design/dictionary-autocorrect.md),
// whose switches start off as plain booleans.
const NOT_A_HOTSTRING_GROUP = new Set(['dictionary']);

const errors = [];
const tomlOwnData = require('./fixtures/toml-own-data.cjs');
const readToml = (p) => tomlOwnData(parse(fs.readFileSync(p, 'utf8')));

const index = readToml(path.join(HS, '_index.toml'));
const manifest = readToml(MANIFEST);
const locales = fillCatalogue(JSON.parse(fs.readFileSync(LOCALE_NAMES, 'utf8'))).locales;
const neutralFiles = new Map(
	(index.menu?.categories_order ?? []).map((stem) => [stem, path.join(HS, `${stem}.toml`)])
);
// A layout-specific neutral category retains its title and language siblings
// when its whole-file binding moves its source into a registry extension.
const registry = path.join(ROOT, 'packages/layout/layouts/catalog/common');
for (const folder of fs
	.readdirSync(registry, { withFileTypes: true })
	.filter((entry) => entry.isDirectory())) {
	const manifestPath = path.join(registry, folder.name, 'manifest.toml');
	if (!fs.existsSync(manifestPath)) continue;
	const bindings = readToml(manifestPath).extension?.hotstring_bindings ?? {};
	for (const [stem, binding] of Object.entries(bindings)) {
		if (binding.sections) continue;
		if (neutralFiles.has(binding.category))
			errors.push(`${binding.category}: duplicate neutral category source`);
		neutralFiles.set(
			binding.category,
			path.join(registry, folder.name, 'hotstrings', `${stem}.toml`)
		);
	}
}
const neutralStems = new Set(neutralFiles.keys());
// [[features.hotstrings]] is itself an array of tables, so TOML files every
// [[features.hotstrings.<category>]] under its LAST element. Merge them all.
const featureRows = {};
for (const element of [].concat(manifest.features?.hotstrings ?? [])) {
	for (const [key, value] of Object.entries(element)) {
		if (Array.isArray(value)) featureRows[key] = (featureRows[key] ?? []).concat(value);
	}
}
// The menu rows live in the tray-menu source, beside the generated manifest.
const gateKeys =
	require('../lib/menu/menu-source.cjs').readMenuTables((source) => tomlOwnData(parse(source)))
		.hotstring_category_keys ?? {};

/** Sections a hotstring file declares, in its [_meta] order, without separators. */
const sectionsOf = (doc) => (doc._meta?.sections_order ?? []).filter((s) => s !== '-');

/** A runtime identity has one source, even when two files share leaf labels. */
function claimRuntimeOwner(owners, identity, source) {
	if (owners.has(identity)) return false;
	owners.set(identity, source);
	return true;
}

// Independent controls preserve true duplicate ownership refusal while allowing
// the new common names family beside the existing French names family.
{
	const owners = new Map();
	assert.strictEqual(claimRuntimeOwner(owners, 'autocorrection.names', 'neutral'), true);
	assert.strictEqual(claimRuntimeOwner(owners, 'french_autocorrection.names', 'French'), true);
	assert.strictEqual(claimRuntimeOwner(owners, 'autocorrection.names', 'French'), false);
	assert.strictEqual(claimRuntimeOwner(owners, 'french_autocorrection.names', 'neutral'), false);
	assert.deepStrictEqual(
		[...owners],
		[
			['autocorrection.names', 'neutral'],
			['french_autocorrection.names', 'French']
		]
	);
}
const categoryOwners = new Map(neutralFiles);
const sectionOwners = new Map();
for (const [category, file] of neutralFiles) {
	for (const section of sectionsOf(readToml(file))) {
		const identity = `${category}.${section}`;
		if (!claimRuntimeOwner(sectionOwners, identity, file))
			errors.push(`${identity}: duplicate neutral section source`);
	}
}

// This capture predates the proposed section split. It must stay independent of
// its source and classification: an edited rule cannot bless its own expectation.
try {
	const reference = JSON.parse(
		fs.readFileSync(
			path.join(SHARED, 'tests/corpus/hotstrings/common_autocorrection_entries.json'),
			'utf8'
		)
	);
	const classification = JSON.parse(
		fs.readFileSync(
			path.join(SHARED, 'hotstrings/data/autocorrection/common_autocorrection_sections.json'),
			'utf8'
		)
	);
	assert.strictEqual(reference.schema_version, 1);
	assert.strictEqual(reference.category, 'autocorrection');
	assert.strictEqual(reference.legacy_section, 'caps');
	assert.strictEqual(reference.source, 'common');
	assert.strictEqual(reference.source_priority, 10);
	assert.match(reference.captured_commit, /^[a-f0-9]{40}$/);
	assert.match(reference.source_sha256, /^[a-f0-9]{64}$/);
	assert.deepStrictEqual(reference.section_counts, { caps: 140 });
	assert.strictEqual(reference.entries.length, 140);
	const document = readToml(
		path.join(SHARED, 'tests/corpus/hotstrings/common_autocorrection_legacy/autocorrection.toml')
	);
	assert.strictEqual(
		require('crypto')
			.createHash('sha256')
			.update(
				fs.readFileSync(
					path.join(
						SHARED,
						'tests/corpus/hotstrings/common_autocorrection_legacy/autocorrection.toml'
					)
				)
			)
			.digest('hex'),
		reference.source_sha256,
		'the legacy reader input retains its independently captured bytes'
	);
	assert.deepStrictEqual(document._meta, reference.meta, 'all historical metadata remains exact');
	const actualEntries = Object.entries(document)
		.filter(([section]) => section !== '_meta')
		.flatMap(([section, blocks]) =>
			blocks.flatMap((block) =>
				Object.entries(block).map(([trigger, fields]) => ({ section, trigger, ...fields }))
			)
		)
		.map((row, index) => ({ ordinal: index + 1, ...row }));
	assert.deepStrictEqual(
		actualEntries,
		reference.entries,
		'the complete historical corpus, flags and source order remain exact'
	);
	const tiers = JSON.parse(fs.readFileSync(path.join(HS, 'priority.json'), 'utf8'));
	assert.strictEqual(tiers.common, reference.source_priority);
	assert.strictEqual(new Set(reference.entries.map((row) => row.trigger)).size, 140);
	// The reviewed assignment of the 2026-12-04 taxonomy: every captured rule
	// lands in one shipped section, neutral or French, with its captured output
	// and flags. The shipped files may hold rules added since the capture.
	assert.strictEqual(classification.schema_version, 2);
	assert.strictEqual(classification.status, 'shipped');
	assert.strictEqual(classification.category, reference.category);
	assert.strictEqual(classification.legacy_section, reference.legacy_section);
	const current = readToml(path.join(HS, 'autocorrection.toml'));
	assert.deepStrictEqual(
		classification.sections.map((section) => section.id),
		sectionsOf(current),
		'the reviewed sections are the shipped neutral sections, in their menu order'
	);
	const classified = [
		...classification.sections.flatMap((section) => section.triggers),
		...classification.moved.flatMap((move) => move.triggers)
	];
	assert.strictEqual(new Set(classified).size, 140, 'each captured rule has exactly one home');
	assert.deepStrictEqual(
		[...classified].sort(),
		reference.entries.map((row) => row.trigger).sort()
	);
	for (const group of [...classification.sections, ...classification.moved]) {
		assert.strictEqual(typeof group.description, 'string');
		assert.ok(group.description.length > 0, 'the reviewed classification explains its meaning');
	}
	assert.deepStrictEqual(
		sectionsOf(document),
		['caps'],
		'the frozen capture keeps its legacy section'
	);
	assert.deepStrictEqual(
		featureRows.autocorrection.map((row) => row.id),
		sectionsOf(current)
	);
	for (const row of featureRows.autocorrection) {
		assert.strictEqual(row.default.enabled, false);
		assert.strictEqual(row.default.time_activation_seconds, 0.5);
	}
	const byTrigger = new Map(reference.entries.map((row) => [row.trigger, row]));
	const shipped = (doc, sectionId, trigger) =>
		(doc[sectionId] ?? []).map((block) => block[trigger]).find((entry) => entry !== undefined);
	// The language tag came after the capture and has its own gate.
	const withoutTag = (rule) =>
		rule && Object.fromEntries(Object.entries(rule).filter(([key]) => key !== 'conflicts'));
	const expectRule = (doc, sectionId, trigger, where) => {
		const captured = Object.fromEntries(
			Object.entries(byTrigger.get(trigger)).filter(
				([key]) => !['ordinal', 'section', 'trigger'].includes(key)
			)
		);
		assert.deepStrictEqual(
			withoutTag(shipped(doc, sectionId, trigger)),
			captured,
			`${trigger}: the captured rule ships unchanged in ${where}`
		);
	};
	for (const entry of classification.sections)
		for (const trigger of entry.triggers) expectRule(current, entry.id, trigger, entry.id);
	const french = readToml(path.join(HS, 'french', 'autocorrection.toml'));
	for (const move of classification.moved) {
		const [group, sectionId] = move.to.split('.');
		assert.strictEqual(group, 'french_autocorrection');
		for (const trigger of move.triggers) expectRule(french, sectionId, trigger, move.to);
	}
	// The delay left the split's preserved metadata on 3 November 2026: the file
	// now names the 0.5 s its sections declare, which the check below pins.
	for (const key of ['color', 'show_tooltip', 'description']) {
		assert.deepStrictEqual(current._meta[key], reference.meta[key]);
	}
	assert.strictEqual(reference.meta.delay, 1, 'the capture keeps the historical 1.0 s');
	assert.strictEqual(current._meta.delay, 0.5, "the file names its sections' declared delay");
	for (const entry of classification.sections) {
		assert.deepStrictEqual(
			Object.keys(current._meta.sections[entry.id]).sort(),
			Object.keys(reference.meta.sections.caps).sort()
		);
	}
} catch (error) {
	errors.push(`common autocorrection independent reference: ${error.message}`);
}

const languages = index.languages?.order ?? [];
if (languages.length === 0)
	errors.push('_index.toml declares no [languages] — the French pack is not wired');

for (const lang of languages) {
	const pack = index.languages[lang];
	if (!pack || typeof pack.locale !== 'string' || !locales[pack.locale]) {
		errors.push(`language '${lang}': locale '${pack?.locale}' is not in locale_names.json`);
		continue;
	}
	// The Lua drivers put this flag before the language's name in the menu.
	if (typeof locales[pack.locale].flag !== 'string' || locales[pack.locale].flag === '') {
		errors.push(`language '${lang}': locale '${pack.locale}' has no flag in locale_names.json`);
	}
	for (const stem of pack.categories_order ?? []) {
		const group = `${lang}_${stem}`;
		const file = path.join(HS, lang, `${stem}.toml`);
		if (!claimRuntimeOwner(categoryOwners, group, file))
			errors.push(`${group}: duplicate language/common category source`);
		if (!neutralStems.has(stem))
			errors.push(`${group}: '${stem}' is not a neutral category, so it has no title`);
		if (!fs.existsSync(file)) {
			errors.push(`${group}: ${path.relative(ROOT, file)} does not exist`);
			continue;
		}
		const doc = readToml(file);
		const rows = new Set((featureRows[group] ?? []).map((r) => r.id));
		if (!gateKeys[group]) errors.push(`${group}: no [menu.hotstring_category_keys] gate`);
		if (!(manifest.sections?.hotstrings?.subsections ?? []).includes(group)) {
			errors.push(`${group}: missing from [sections.hotstrings] subsections`);
		}
		for (const section of sectionsOf(doc)) {
			if (!rows.has(section))
				errors.push(`${group}.${section}: no [[features.hotstrings.${group}]] row`);
			if (!claimRuntimeOwner(sectionOwners, `${group}.${section}`, file))
				errors.push(`${group}.${section}: duplicate language/common section source`);
			if (!Array.isArray(doc[section]) && section !== 'replace') {
				errors.push(
					`${group}.${section}: listed in sections_order but has no [[${section}]] entries`
				);
			}
		}
	}
}

// A built-in section waits the delay its manifest row declares (the maintainer's
// decision of 3 November 2026); its file's [_meta] delay is what the category row
// of the delay menus shows. The two agree, or that row names a delay none of the
// category's declared sections waits (autocorrection showed 1.0 s over sections
// waiting 0.5 s).
{
	const flat = (id) => id.replace(/_/g, '');
	const rowsByCategory = new Map(
		Object.entries(featureRows).map(([category, rows]) => [flat(category), rows])
	);
	let compared = 0;
	for (const [category, file] of categoryOwners) {
		if (!fs.existsSync(file)) continue;
		const declared = readToml(file)._meta?.delay;
		if (typeof declared !== 'number') continue;
		for (const row of rowsByCategory.get(flat(category)) ?? []) {
			const seconds = row.default?.time_activation_seconds;
			if (seconds === undefined) continue;
			compared += 1;
			if (seconds !== declared)
				errors.push(
					`${category}.${row.id}: declares ${seconds} s in the manifest, its file's [_meta] delay is ${declared} s`
				);
		}
	}
	if (compared < 20)
		errors.push(`only ${compared} declared section delays were compared with their file`);
}

// An autocorrection section row's locale label says what its catalogue label
// says, in every locale. The trays and the wizard show the catalogue label,
// while the locale key a manifest row resolves to names the row elsewhere; the
// French punctuation row resolved to « Points multiples → ellipse » over rules
// that keep « !! » free of a no-break space. The distance, SFB and magic-key
// rows still keep shorter locale labels, so they are not compared yet.
{
	const {
		readManifestLabelRows,
		resolvedLabelKey
	} = require('../lib/menu/manifest-label-keys.cjs');
	const localeDir = path.join(SHARED, 'core', 'i18n', 'data', 'locales');
	const catalogues = Object.fromEntries(
		Object.keys(locales).map((code) => [
			code,
			JSON.parse(fs.readFileSync(path.join(localeDir, `${code}.json`), 'utf8'))
		])
	);
	const flat = (id) => id.replace(/_/g, '');
	const sectionLabels = new Map();
	for (const [category, file] of categoryOwners) {
		if (!fs.existsSync(file)) continue;
		const labels = readToml(file)._meta?.sections ?? {};
		for (const [section, label] of Object.entries(labels))
			sectionLabels.set(`${flat(category)}.${section}`, label);
	}
	let compared = 0;
	for (const row of readManifestLabelRows(ROOT)) {
		const parts = row.path.split('.');
		if (parts.length !== 3 || parts[0] !== 'hotstrings') continue;
		if (!parts[1].endsWith('autocorrection')) continue;
		const label = sectionLabels.get(`${flat(parts[1])}.${parts[2]}`);
		if (typeof label !== 'object') continue;
		for (const [code, catalogue] of Object.entries(catalogues)) {
			const key = resolvedLabelKey(row, catalogue);
			if (key === null || label[code] === undefined) continue;
			compared += 1;
			if (catalogue[key] !== label[code])
				errors.push(
					`${row.path} [${code}]: locale ${key} says « ${catalogue[key]} », the catalogue « ${label[code]} »`
				);
		}
	}
	if (compared < 21 * 25)
		errors.push(`only ${compared} section labels were compared with their catalogue`);
}

// Opt-in: every bundled or dynamic hotstring section ships disabled.
for (const [category, rows] of Object.entries(featureRows)) {
	if (!Array.isArray(rows) || category === 'personal' || NOT_A_HOTSTRING_GROUP.has(category))
		continue;
	for (const row of rows) {
		const p = `hotstrings.${category}.${row.id}`;
		if (NOT_A_HOTSTRING.has(p)) continue;
		if (row.default && typeof row.default === 'object' && row.default.enabled !== false) {
			errors.push(`${p}: ships enabled — every hotstring section must default to disabled`);
		}
	}
}

if (errors.length) {
	console.error('\x1b[31m[FAIL] hotstring language packs are incomplete:\x1b[0m');
	for (const e of errors) console.error('    - ' + e);
	process.exit(1);
}
console.log(
	`\x1b[32m[OK] ${languages.length} hotstring language pack(s) are complete data and every section ships disabled.\x1b[0m`
);

// Prototype-neutral equality still refuses every changed own field.
{
	const source =
		'[_meta]\ncolor = "blue"\ndelay = 0.5\nshow_tooltip = false\nitems = ["first", "second"]\n[_meta.sections.caps]\nname = "Original"\n';
	const expected = {
		_meta: {
			color: 'blue',
			delay: 0.5,
			show_tooltip: false,
			items: ['first', 'second'],
			sections: { caps: { name: 'Original' } }
		}
	};
	assert.deepStrictEqual(tomlOwnData(parse(source)), expected);
	for (const changed of [
		source.replace('color = "blue"', 'colour = "blue"'),
		source.replace('"blue"', '"red"'),
		source.replace('show_tooltip = false\n', ''),
		source.replace('delay = 0.5', 'delay = 0.5\nextra = true')
	])
		assert.throws(
			() => assert.deepStrictEqual(tomlOwnData(parse(changed)), expected),
			assert.AssertionError
		);
	const prototypeFree = Object.assign(Object.create(null), {
		['__proto__']: 'literal',
		constructor: 'literal'
	});
	assert.deepStrictEqual(tomlOwnData(prototypeFree), {
		['__proto__']: 'literal',
		constructor: 'literal'
	});
	for (const invalid of [
		undefined,
		NaN,
		Infinity,
		new Date(0),
		[, 'hole'],
		Object.assign([], { extra: true }),
		{
			get secret() {
				throw Error('accessor must not run');
			}
		},
		Object.defineProperty({}, 'hidden', { value: 1 }),
		{ [Symbol('hidden')]: true }
	])
		assert.throws(() => tomlOwnData(invalid), assert.AssertionError);
	console.log(
		'[OK] exact own TOML reference data controls: equality, four data mutations and nine invalid shapes.'
	);
}
