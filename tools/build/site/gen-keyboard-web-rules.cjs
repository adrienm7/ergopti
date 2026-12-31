// tools/build/site/gen-keyboard-web-rules.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Web Rules Generator
 * DESCRIPTION:
 * Writes the data and the shared text rules @ergopti/keyboard-web runs in the
 * browser, which reads no TOML, no Lua and no classic script:
 *   _generated/web/keyboard_data.js  the hotstring delimiter catalogue, the
 *       [shortcuts.caps_word] defaults and pointer kinds, the delay's value
 *       declaration, CapsWord's lists of keys, the magic key's layout
 *       families and the manifest defaults of the magic and repeat keys;
 *   _generated/web/text_rules.js  the hotstring word-character rule and the
 *       magic key's layout default, taken from the analyzer's JavaScript twin
 *       of the drivers' rules (shortcut_typing.js), never rewritten.
 *
 * FEATURES & RATIONALE:
 * 1. One source each: Terminators.spec.js, manifest.toml, value_schema.json,
 *    caps_word_auto_off.lua (its key lists), magic_key.json and
 *    shortcut_typing.js. Nothing is copied by hand.
 * 2. Reuse, not rewrite: the two functions are the analyzer's own source text,
 *    so the browser and the Studio cannot drift apart; a character set a
 *    function reads is declared and written with it, and a function that
 *    closes over anything else is refused at generation time.
 * 3. Fail fast: a missing feature, an empty pointer section, a malformed
 *    declaration or a function that does not stand alone stops the build.
 *
 * USAGE:
 *     node {tools.build}/site/gen-keyboard-web-rules.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const vm = require('vm');
const repoPaths = require('../../lib/repo-paths.cjs');
const { KEY } = require('../../lib/_generated/config_keys.cjs');
const { shared } = require('../../lib/paths.cjs');
const { parseManifest, readLuaTable } = require('../../lib/features/feature-requirements.cjs');

// ============================
// ======= 1/ Constants =======
// ============================

const PACKAGE_DIR = repoPaths.abs('packages', 'features', 'keyboard-web');
const OUT_DATA = path.join(PACKAGE_DIR, '_generated', 'web', 'keyboard_data.js');
const OUT_RULES = path.join(PACKAGE_DIR, '_generated', 'web', 'text_rules.js');
/** This generator, as the header of its output names it. */
const SCRIPT = repoPaths.rel('tools.build', 'site', path.basename(__filename));

const TERMINATORS_PATH = shared('core', 'text', 'data', 'domain', 'Terminators.spec.js');
const MANIFEST_PATH = repoPaths.abs('ergoptia.catalog', 'settings/manifest.toml');
const VALUE_SCHEMA_PATH = shared('settings', 'data', 'value_schema', 'value_schema.json');
const POLICY_PATH = shared('keyboard', 'engine', 'caps_word_auto_off.lua');
const MAGIC_KEY_PATH = repoPaths.abs('hotstrings.catalog', 'common', 'magic_key.json');
const TYPING_PATH = repoPaths.abs(
	'analyzer',
	'src',
	'common',
	'shortcut_typing',
	'shortcut_typing.js'
);

const CAPS_WORD_SECTION = KEY.SHORTCUTS_CAPS_WORD;
const POINTER_SECTION = 'shortcuts.caps_word.pointer';
const KEYS_SECTION = 'shortcuts.caps_word.keys';
// Lists of the shared policy -> their name in the projection.
const KEY_LISTS = {
	DELETION_KEYS: 'deletion_keys',
	NAVIGATION_KEYS: 'navigation_keys',
	WAITING_KEYS: 'waiting_keys'
};
const IDLE_KEY = `${CAPS_WORD_SECTION}.idle_timeout_seconds`;
const TRIGGER_CHAR_KEY = KEY.HOTSTRINGS_TRIGGER_CHAR;
const REPEAT_KEY = KEY.HOTSTRINGS_REPEAT_KEY_ENABLED;
// The analyzer's names of the two rules, the names this package exports, the
// analyzer character sets each one reads, arguments that run its whole body, and
// its type, which the declarations of the package give their users.
const REUSED_RULES = [
	{
		from: 'isWordChar',
		as: 'isHotstringWordChar',
		sets: ['QUOTE_WORD_BOUNDARIES'],
		probe: '["-"]',
		type: '(char: string|null|undefined) => boolean'
	},
	{
		from: 'layoutMagicChar',
		as: 'layoutMagicChar',
		sets: [],
		probe: '[() => "", { families: [], fallback: "" }]',
		type: '(baseOf: (code: string) => (string|null), magicKey: {families: object[], fallback: string}) => string'
	}
];

// ===========================
// ======= 2/ Readers ========
// ===========================

/** Repository-relative POSIX path of an absolute one, for the headers. */
function rel(file) {
	return path.relative(repoPaths.REPO_ROOT, file).split(path.sep).join('/');
}

/**
 * The built-in delimiter catalogue, separators kept, as Terminators.spec.js
 * declares it (a CommonJS file inside an ES package, read as codegen does).
 * @returns {object[]}
 */
function readTerminators() {
	const mod = { exports: {} };
	// eslint-disable-next-line no-new-func
	new Function('require', 'module', 'exports', fs.readFileSync(TERMINATORS_PATH, 'utf8'))(
		require,
		mod,
		mod.exports
	);
	const defs = mod.exports.TERMINATOR_DEFS;
	if (!Array.isArray(defs) || defs.length === 0) throw new Error('no TERMINATOR_DEFS');
	return defs.map((def) => {
		if (def.type === 'separator') return { separator: true };
		const { key, chars, label_key: labelKey, default_enabled: on, consume } = def;
		if (typeof key !== 'string' || !Array.isArray(chars) || chars.length === 0)
			throw new Error(`delimiter ${JSON.stringify(def)} lacks its key or characters`);
		if (typeof labelKey !== 'string' || typeof on !== 'boolean' || typeof consume !== 'boolean')
			throw new Error(`delimiter ${key} lacks its label, default or consume flag`);
		return { key, chars, label_key: labelKey, default_enabled: on, consume };
	});
}

/**
 * The manifest features by their dotted path.
 * @returns {Map<string, object>}
 */
function readFeatures() {
	const parsed = parseManifest(fs.readFileSync(MANIFEST_PATH, 'utf8'));
	const byPath = new Map();
	for (const entry of parsed.entries || []) byPath.set(`${entry.path_prefix}.${entry.id}`, entry);
	return byPath;
}

/** One manifest feature, or a thrown error naming it. */
function feature(features, key) {
	const entry = features.get(key);
	if (!entry || entry.default === undefined) throw new Error(`manifest has no default for ${key}`);
	return entry;
}

/**
 * The switches of one manifest section: kind -> default, in manifest order.
 * @returns {Record<string, boolean>}
 */
function readSwitches(features, section) {
	const switches = {};
	for (const [key, entry] of features) {
		if (entry.path_prefix !== section) continue;
		if (entry.type !== 'boolean' || typeof entry.default !== 'boolean')
			throw new Error(`${key} must be a boolean feature with a default`);
		switches[entry.id] = entry.default;
	}
	if (Object.keys(switches).length === 0) throw new Error(`the manifest declares no ${section}`);
	return switches;
}

/**
 * The shared policy's lists of keys, by their name in the projection.
 * @returns {Record<string, string[]>}
 */
function readKeyLists() {
	const source = fs.readFileSync(POLICY_PATH, 'utf8');
	const lists = {};
	for (const [table, name] of Object.entries(KEY_LISTS)) {
		const keys = readLuaTable(source, table);
		if (!Array.isArray(keys) || keys.length === 0)
			throw new Error(`caps_word_auto_off.lua has no ${table} list`);
		lists[name] = keys;
	}
	return lists;
}

/**
 * The CapsWord settings: defaults, the pointer kinds in manifest order, the
 * delay's value declaration and the lists of keys.
 * @returns {object}
 */
function readCapsWord(features) {
	const pointer = readSwitches(features, POINTER_SECTION);
	const schema = JSON.parse(fs.readFileSync(VALUE_SCHEMA_PATH, 'utf8'));
	const declaration = schema.settings && schema.settings[IDLE_KEY];
	if (!declaration || typeof declaration.min !== 'number' || typeof declaration.max !== 'number')
		throw new Error(`value_schema.json declares no bounded ${IDLE_KEY}`);
	return {
		defaults: {
			idle_timeout_seconds: feature(features, IDLE_KEY).default,
			terminators: feature(features, `${CAPS_WORD_SECTION}.terminators`).default,
			key_kinds: readSwitches(features, KEYS_SECTION),
			pointer
		},
		pointer_kinds: Object.keys(pointer),
		idle_declaration: {
			type: declaration.type,
			min: declaration.min,
			max: declaration.max,
			special: (declaration.special || []).map((item) => item.value)
		},
		...readKeyLists()
	};
}

/** The magic key's data and the manifest defaults of the magic and repeat keys. */
function readMagicKey(features) {
	const data = JSON.parse(fs.readFileSync(MAGIC_KEY_PATH, 'utf8'));
	if (typeof data.marker !== 'string' || !Array.isArray(data.layout_families))
		throw new Error('magic_key.json lacks its marker or layout families');
	const repeat = feature(features, REPEAT_KEY);
	return {
		marker: data.marker,
		layout_families: data.layout_families,
		trigger_char_default: feature(features, TRIGGER_CHAR_KEY).default,
		repeat_key_enabled_default: repeat.default,
		repeat_key_enabled_recommended: repeat.recommended
	};
}

/**
 * One analyzer character set as a declaration, its characters escaped because
 * the no-break spaces are invisible in a source file.
 * @returns {string}
 */
function readSet(typing, name) {
	const set = typing[name];
	if (!(set instanceof Set) || set.size === 0)
		throw new Error(`shortcut_typing.js exports no character set ${name}`);
	const chars = [...set].map(
		(c) => `'\\u${c.charCodeAt(0).toString(16).toUpperCase().padStart(4, '0')}'`
	);
	return `const ${name} = new Set([${chars.join(', ')}]);`;
}

/**
 * The source text of the reused analyzer rules with the sets they read, checked
 * to stand alone: each is called in an empty context, since a missing name only
 * fails when the body runs.
 * @returns {string[]} One declaration per set, then per rule.
 */
function readRules() {
	const typing = require(TYPING_PATH);
	return REUSED_RULES.flatMap(({ from, as, sets, probe, type }) => {
		const fn = typing[from];
		if (typeof fn !== 'function') throw new Error(`shortcut_typing.js exports no ${from}`);
		const source = fn.toString();
		const declarations = sets.map((name) => readSet(typing, name));
		try {
			vm.runInNewContext(
				`${declarations.join('\n')}\n(${source})(...${probe})`,
				Object.create(null)
			);
		} catch (error) {
			throw new Error(`${from} does not run on its own: ${error.message}`);
		}
		// The analyzer indents it one level inside its closure.
		const body = source.replace(/\n\t/g, '\n');
		return [...declarations, `/** @type {${type}} */\nexport const ${as} = ${body};`];
	});
}

// ===========================
// ======= 3/ Rendering ======
// ===========================

/** The standard generated-file header. */
function header(out, sources) {
	return (
		`// ${rel(out)}\n\n` +
		'// ==========================================\n' +
		'// AUTO-GENERATED — do not edit manually\n' +
		sources.map((source) => `// Source: ${rel(source)}\n`).join('') +
		`// Run: node ${SCRIPT}\n` +
		'// ==========================================\n\n'
	);
}

/**
 * Builds both outputs in memory.
 * @returns {Record<string, string>} Absolute output path -> file text.
 */
function build() {
	const features = readFeatures();
	const data =
		header(OUT_DATA, [
			TERMINATORS_PATH,
			MANIFEST_PATH,
			VALUE_SCHEMA_PATH,
			POLICY_PATH,
			MAGIC_KEY_PATH
		]) +
		'// The hotstring delimiter catalogue in menu order ({ separator: true } between\n' +
		'// groups), as Terminators.spec.js declares it.\n' +
		`export const TERMINATORS = ${JSON.stringify(readTerminators(), null, '\t')};\n\n` +
		'// [shortcuts.caps_word]: defaults, pointer kinds in manifest order, the\n' +
		'// delay declaration of value_schema.json and the policy lists of keys.\n' +
		`export const CAPS_WORD = ${JSON.stringify(readCapsWord(features), null, '\t')};\n\n` +
		'// magic_key.json and the manifest defaults of hotstrings.trigger_char and\n' +
		'// hotstrings.repeat_key_enabled.\n' +
		`export const MAGIC_KEY = ${JSON.stringify(readMagicKey(features), null, '\t')};\n`;
	const rules =
		header(OUT_RULES, [TYPING_PATH]) +
		'// The analyzer twin of the drivers rules, its source text verbatim.\n' +
		'// isHotstringWordChar: common/core/text/engine/utils_core.lua\n' +
		'// is_hotstring_word_char. layoutMagicChar: magic_key_rules.lua layout_default.\n\n' +
		readRules().join('\n\n') +
		'\n';
	return { [OUT_DATA]: data, [OUT_RULES]: rules };
}

module.exports = { build, OUT_RULES };

if (require.main === module) {
	for (const [out, text] of Object.entries(build())) {
		fs.mkdirSync(path.dirname(out), { recursive: true });
		fs.writeFileSync(out, text, 'utf8');
		console.log(`[gen] ${rel(out)}`);
	}
}
