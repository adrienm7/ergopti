// tools/build/site/gen-hotstrings-web-catalogue.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Catalogue Projection For The Browser
 * DESCRIPTION:
 * Writes {packages}/features/hotstrings/_generated/web/catalogue/: one compact
 * JSON file per hotstring family (the feature manifest's hotstrings.<group>,
 * which is the menu's family) holding its sections' rules, and index.json,
 * which names every family and section with its default and « Restore
 * recommended » state, its priority, its language and its file, plus the
 * matcher settings the drivers use (end characters, magic key, output key
 * vocabulary). The site loads the index, then only the families a visitor
 * switches on, and {packages}/features/hotstrings/src/web/ turns them into the
 * Hotstring list @ergopti/hotstrings-web's HotstringMatcher takes.
 *
 * FEATURES & RATIONALE:
 * 1. One assembly: the sections, their entries, flags and priorities come from
 *    buildCatalogue() of {tools.codegen}/hotstrings/codegen-hotstring-catalogue-js.cjs, the
 *    Studio's projection of the very files the drivers load (the shared
 *    catalogue, its language packs and the Ergopti extension's bound files),
 *    so the two browser projections cannot disagree on what ships.
 * 2. One flag encoding: an entry is [trigger, output, bits(, priority)] with
 *    the bits of shortcut_typing.js FLAGS, and index.json carries those bits,
 *    so the web adapter decodes with the producer's own table.
 * 3. Defaults from the feature manifest: a section's default and recommended
 *    state are its [[features.hotstrings.<group>]] row; a family's are the
 *    hotstrings.groups dynamic default of [scopes.hotstrings].
 * 4. Lazy: a family is one file, its size is in the index, nothing else is
 *    needed to run it, and the index is small enough to load first; the
 *    catalogue's multilingual section names are labels.json, for a page
 *    whose locale has no i18n key for a section (labelKey null).
 * 5. Fail fast: a section without a manifest row, a row without an enabled
 *    state or a missing dynamic default stops the build.
 *
 * USAGE:
 *     node {tools.build}/site/gen-hotstrings-web-catalogue.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { parse: parseToml } = require('smol-toml');
const repoPaths = require('../../lib/repo-paths.cjs');
const { shared, sharedRel } = require('../../lib/paths.cjs');
const { buildCatalogue } = require('../../codegen/hotstrings/codegen-hotstring-catalogue-js.cjs');

// ============================
// ======= 1/ Constants =======
// ============================

const { REPO_ROOT } = repoPaths;
const OUT_DIR = repoPaths.abs('hotstrings', '_generated', 'web', 'catalogue');
const INDEX_FILE = 'index.json';
// The catalogue's own multilingual section names, apart so the index stays small.
const LABELS_FILE = 'labels.json';
const MANIFEST_PATH = repoPaths.abs('ergoptia.catalog', 'settings/manifest.toml');
const SEND_KEYS_PATH = shared('shortcuts', 'data', 'actions', 'send_keys.json');
const SHORTCUT_TYPING_PATH = repoPaths.abs(
	'analyzer',
	'src',
	'common',
	'shortcut_typing',
	'shortcut_typing.js'
);
// The dynamic default that switches a whole family (hotstrings.groups.<group>).
const FAMILY_DEFAULT_PREFIX = 'hotstrings.groups';
// The format of the files written here; the web adapter refuses another one.
const FORMAT = 1;
const SCRIPT = `${repoPaths.rel('tools.build')}/site/${path.basename(__filename)}`;

// ============================
// ======= 2/ Sources =========
// ============================

/** Reads a TOML file, without a byte order mark. */
function readToml(file) {
	return parseToml(fs.readFileSync(file, 'utf8').replace(/^\uFEFF+/, ''));
}

/** The flag bits the Studio's projection packs (shortcut_typing.js FLAGS). */
function flagBits() {
	const sandbox = {};
	vm.createContext(sandbox);
	vm.runInContext(fs.readFileSync(SHORTCUT_TYPING_PATH, 'utf8'), sandbox, {
		filename: SHORTCUT_TYPING_PATH
	});
	const flags = vm.runInContext('LAYOUT_SHORTCUT_TYPING.FLAGS', sandbox);
	const out = {};
	for (const name of ['word', 'auto', 'caseSensitive', 'strict', 'final']) {
		if (!Number.isInteger(flags[name]))
			throw new Error(`hotstrings web catalogue: shortcut_typing FLAGS has no ${name}`);
		out[name] = flags[name];
	}
	return out;
}

/**
 * The manifest's section rows and the family dynamic default.
 * @returns {{rows: Map<string, object>, family: {default: boolean, recommended: boolean}}}
 */
function manifestDefaults() {
	const manifest = readToml(MANIFEST_PATH);
	const rows = new Map();
	// [[features.hotstrings.<group>]] tables land on whichever
	// [[features.hotstrings]] row precedes them, so every row is read.
	for (const row of manifest.features.hotstrings)
		for (const [group, list] of Object.entries(row)) {
			if (!Array.isArray(list)) continue;
			// Only real section ids are looked up, so a stray element matches nothing.
			for (const entry of list) rows.set(`${group}.${entry.id}`, entry);
		}
	const dynamic = (manifest.scopes.hotstrings.dynamic_defaults || []).find(
		(definition) => definition.prefix === FAMILY_DEFAULT_PREFIX
	);
	if (!dynamic || typeof dynamic.default !== 'boolean' || typeof dynamic.recommended !== 'boolean')
		throw new Error(`hotstrings web catalogue: no ${FAMILY_DEFAULT_PREFIX} dynamic default`);
	return { rows, family: { default: dynamic.default, recommended: dynamic.recommended } };
}

/**
 * The {name} keys a hotstring output may press, and their repeat bound.
 * @returns {{maxRepeat: number, keys: string[][]}} Each key as [id, ...aliases].
 */
function outputVocabulary() {
	const vocabulary = JSON.parse(fs.readFileSync(SEND_KEYS_PATH, 'utf8'));
	if (!Number.isInteger(vocabulary.output_key_max_repeat) || !Array.isArray(vocabulary.keys))
		throw new Error('hotstrings web catalogue: send_keys.json has no output key vocabulary');
	return {
		maxRepeat: vocabulary.output_key_max_repeat,
		keys: vocabulary.keys.map((key) => [key.id, ...(key.aliases || [])])
	};
}

// ============================
// ======= 3/ Build ===========
// ============================

/**
 * The enabled state a manifest row gives a section.
 * @param {object|undefined} row - The [[features.hotstrings.<group>]] row.
 * @param {string} id - The section identity, for the error.
 * @returns {{defaultEnabled: boolean, recommended: boolean}}
 */
function sectionState(row, id) {
	if (
		!row ||
		typeof row.default?.enabled !== 'boolean' ||
		typeof row.recommended?.enabled !== 'boolean'
	)
		throw new Error(`hotstrings web catalogue: ${id} has no default and recommended state`);
	return { defaultEnabled: row.default.enabled, recommended: row.recommended.enabled };
}

/** A generated JSON document, on one line: the browser downloads it. */
function render(document) {
	return JSON.stringify(document) + '\n';
}

/**
 * Every file of the projection.
 * @returns {Map<string, string>} File name in OUT_DIR → content.
 */
function build() {
	const catalogue = buildCatalogue();
	const { rows, family: familyDefault } = manifestDefaults();
	const generated =
		`AUTO-GENERATED by ${SCRIPT} — do not edit. Sources: ${repoPaths.rel('hotstrings.catalog')}, ` +
		`${repoPaths.rel('layouts.registry')}/ergopti/hotstrings, ` +
		`${repoPaths.rel('ergoptia.catalog', 'settings/manifest.toml')}.`;
	const families = new Map();
	for (const section of catalogue.sections) {
		if (!families.has(section.group))
			families.set(section.group, { id: section.group, language: null, sections: [] });
		const family = families.get(section.group);
		// A family mixes no languages: its sections all come from one pack or none.
		if (family.sections.length && family.language !== section.language)
			throw new Error(`hotstrings web catalogue: ${section.group} mixes languages`);
		family.language = section.language;
		family.sections.push(section);
	}
	const files = new Map();
	const index = {
		_generated: generated,
		format: FORMAT,
		flags: flagBits(),
		marker: catalogue.marker,
		terminators: catalogue.terminators,
		cascadeMaxArrows: catalogue.cascade_max_arrows,
		priorityTiers: catalogue.priority_tiers,
		magicKey: catalogue.magic_key,
		outputVocabulary: outputVocabulary(),
		families: []
	};
	for (const family of families.values()) {
		const file = `${family.id}.json`;
		const content = render({
			_generated: generated,
			format: FORMAT,
			family: family.id,
			sections: Object.fromEntries(family.sections.map((s) => [s.section, s.entries]))
		});
		files.set(file, content);
		index.families.push({
			id: family.id,
			language: family.language,
			file,
			bytes: Buffer.byteLength(content, 'utf8'),
			defaultEnabled: familyDefault.default,
			recommended: familyDefault.recommended,
			sections: family.sections.map((s) => {
				const entry = {
					id: s.section,
					...sectionState(rows.get(s.id), s.id),
					priority: s.priority,
					count: s.entries.length,
					labelKey: s.label_key
				};
				// A rule the drivers apply in code ships no entries (space_around_symbols).
				if (s.driver_rule) entry.driverRule = true;
				return entry;
			})
		});
	}
	files.set(INDEX_FILE, render(index));
	files.set(
		LABELS_FILE,
		render({
			_generated: generated,
			format: FORMAT,
			labels: Object.fromEntries(catalogue.sections.map((s) => [s.id, s.label]))
		})
	);
	return files;
}

/** Writes the projection, removing any stale family file. */
function main() {
	const files = build();
	fs.mkdirSync(OUT_DIR, { recursive: true });
	for (const name of fs.readdirSync(OUT_DIR))
		if (name.endsWith('.json') && !files.has(name)) fs.rmSync(path.join(OUT_DIR, name));
	let total = 0;
	for (const [name, content] of files) {
		fs.writeFileSync(path.join(OUT_DIR, name), content, 'utf8');
		total += Buffer.byteLength(content, 'utf8');
	}
	console.log(`[gen] ${files.size} file(s), ${total} bytes → ${path.relative(REPO_ROOT, OUT_DIR)}`);
}

module.exports = { build, OUT_DIR, FORMAT };

if (require.main === module) main();
