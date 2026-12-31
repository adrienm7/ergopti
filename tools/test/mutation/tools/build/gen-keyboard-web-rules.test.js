// tools/test/mutation/tools/build/gen-keyboard-web-rules.test.js

/**
 * ==============================================================================
 * MODULE: Keyboard Web Rules Generator Tests
 * DESCRIPTION:
 * The generator on synthetic sources held in memory: both outputs byte for
 * byte, every refusal with its message, the standalone check of the reused
 * functions, and the command line's writes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { load } = require('./lib/load-source.cjs');
const { fakeFs, fakePaths, fakeRepoPaths } = require('./lib/fake-tree.cjs');

const NAME = 'site/gen-keyboard-web-rules.cjs';
const P = {
	terminators: '/repo/shared/core/text/data/domain/Terminators.spec.js',
	manifest: `${fakeRepoPaths.abs('ergoptia.catalog')}/settings/manifest.toml`,
	schema: '/repo/shared/settings/data/value_schema/value_schema.json',
	policy: '/repo/shared/keyboard/engine/caps_word_auto_off.lua',
	magic: '/repo/hotstrings.catalog/common/magic_key.json',
	typing: '/repo/analyzer/src/common/shortcut_typing/shortcut_typing.js'
};
const PACKAGE = '/repo/packages/features/keyboard-web/_generated/web';
const OUT_DATA = `${PACKAGE}/keyboard_data.js`;
const OUT_RULES = `${PACKAGE}/text_rules.js`;
const IDLE = 'shortcuts.caps_word.idle_timeout_seconds';

const SPACE = {
	key: 'space',
	chars: [' '],
	label_key: 'l.space',
	default_enabled: true,
	consume: false
};
const DOT = { key: 'dot', chars: ['.'], label_key: 'l.dot', default_enabled: false, consume: true };
const DEFS = [{ ...SPACE, extra: 1 }, { type: 'separator', key: 'ignored' }, DOT];

/** One manifest row. */
const row = (section, id, fields) =>
	`[[features.${section}]]\nid = "${id}"\n` +
	Object.entries(fields)
		.map(([k, v]) => `${k} = ${JSON.stringify(v)}\n`)
		.join('');

const ROWS = {
	pointerB: row('shortcuts.caps_word.pointer', 'wheel', { type: 'boolean', default: false }),
	pointerA: row('shortcuts.caps_word.pointer', 'click', { type: 'boolean', default: true }),
	keys: row('shortcuts.caps_word.keys', 'deletion', { type: 'boolean', default: true }),
	idle: row('shortcuts.caps_word', 'idle_timeout_seconds', { default: 5 }),
	terms: row('shortcuts.caps_word', 'terminators', { default: ['space'] }),
	trigger: row('hotstrings', 'trigger_char', { default: '★' }),
	repeat: row('hotstrings', 'repeat_key_enabled', { default: true, recommended: false })
};
const manifest = (over = {}) => Object.values({ ...ROWS, ...over }).join('');

const LUA = [
	'local M = {}',
	'M.DELETION_KEYS = { "backspace", "delete" }',
	"M.NAVIGATION_KEYS = { 'left' }",
	'M.WAITING_KEYS = { "shift" }',
	'return M'
].join('\n');

const SCHEMA = {
	settings: {
		[IDLE]: { type: 'number', min: 1, max: 60, special: [{ value: 0 }, { value: -1 }] }
	}
};
const MAGIC = { marker: '{M}', layout_families: [{ id: 'f' }] };

/** A function whose source text is exactly the one given. */
function spelled(source) {
	const fn = new Function(`return (${source});`)();
	fn.toString = () => source;
	return fn;
}

const WORD_SOURCE =
	'function isWordChar(c) {\n\t\tif (c !== "-") throw new Error("probe " + c);\n\t\treturn !QUOTE_WORD_BOUNDARIES.has(c);\n\t}';
const MAGIC_SOURCE =
	'function layoutMagicChar(read, data) {\n\t\tif (read() !== "" || data.families.length !== 0 || data.fallback !== "") throw new Error("probe");\n\t\treturn data.fallback;\n\t}';

const typingModule = () => ({
	isWordChar: spelled(WORD_SOURCE),
	layoutMagicChar: spelled(MAGIC_SOURCE),
	QUOTE_WORD_BOUNDARIES: new Set(['\u00a0', 'a', '\u202f'])
});

/**
 * Loads the generator over synthetic sources.
 * @param {object} [over] defs, manifest, schema, policy, magic, typing.
 * @param {object} [options] Loader options.
 */
function generator(over = {}, options = {}) {
	const fs = fakeFs({
		[P.terminators]:
			over.spec ??
			`module.exports = { TERMINATOR_DEFS: ${JSON.stringify(over.defs === undefined ? DEFS : over.defs)} };`,
		[P.manifest]: over.manifest ?? manifest(),
		[P.schema]: JSON.stringify(over.schema ?? SCHEMA),
		[P.policy]: over.policy ?? LUA,
		[P.magic]: JSON.stringify(over.magic ?? MAGIC)
	});
	const loaded = load(NAME, {
		...options,
		modules: {
			fs,
			'../../lib/repo-paths.cjs': fakeRepoPaths,
			'../../lib/paths.cjs': fakePaths,
			[P.typing]: over.typing ?? typingModule()
		}
	});
	return { ...loaded, fs, api: loaded.exports };
}

/** Asserts build() throws exactly this message. */
function refuses(over, message) {
	assert.throws(() => generator(over).api.build(), { message });
}

const json = (value) => JSON.stringify(value, null, '\t');
const BAR = '// ==========================================';
const header = (out, sources) =>
	[
		`// ${out.slice('/repo/'.length)}`,
		'',
		BAR,
		'// AUTO-GENERATED — do not edit manually',
		...sources.map((s) => `// Source: ${s.slice('/repo/'.length)}`),
		`// Run: node tools.build/${NAME}`,
		BAR,
		'',
		''
	].join('\n');

const EXPECTED_DATA =
	header(OUT_DATA, [P.terminators, P.manifest, P.schema, P.policy, P.magic]) +
	'// The hotstring delimiter catalogue in menu order ({ separator: true } between\n' +
	'// groups), as Terminators.spec.js declares it.\n' +
	`export const TERMINATORS = ${json([SPACE, { separator: true }, DOT])};\n\n` +
	'// [shortcuts.caps_word]: defaults, pointer kinds in manifest order, the\n' +
	'// delay declaration of value_schema.json and the policy lists of keys.\n' +
	`export const CAPS_WORD = ${json({
		defaults: {
			idle_timeout_seconds: 5,
			terminators: ['space'],
			key_kinds: { deletion: true },
			pointer: { wheel: false, click: true }
		},
		pointer_kinds: ['wheel', 'click'],
		idle_declaration: { type: 'number', min: 1, max: 60, special: [0, -1] },
		deletion_keys: ['backspace', 'delete'],
		navigation_keys: ['left'],
		waiting_keys: ['shift']
	})};\n\n` +
	'// magic_key.json and the manifest defaults of hotstrings.trigger_char and\n' +
	'// hotstrings.repeat_key_enabled.\n' +
	`export const MAGIC_KEY = ${json({
		marker: '{M}',
		layout_families: [{ id: 'f' }],
		trigger_char_default: '★',
		repeat_key_enabled_default: true,
		repeat_key_enabled_recommended: false
	})};\n`;

const EXPECTED_RULES =
	header(OUT_RULES, [P.typing]) +
	'// The analyzer twin of the drivers rules, its source text verbatim.\n' +
	'// isHotstringWordChar: common/core/text/engine/utils_core.lua\n' +
	'// is_hotstring_word_char. layoutMagicChar: magic_key_rules.lua layout_default.\n\n' +
	"const QUOTE_WORD_BOUNDARIES = new Set(['\\u00A0', '\\u0061', '\\u202F']);\n\n" +
	'/** @type {(char: string|null|undefined) => boolean} */\n' +
	`export const isHotstringWordChar = ${WORD_SOURCE.replace(/\n\t/g, '\n')};\n\n` +
	'/** @type {(baseOf: (code: string) => (string|null), magicKey: {families: object[], fallback: string}) => string} */\n' +
	`export const layoutMagicChar = ${MAGIC_SOURCE.replace(/\n\t/g, '\n')};\n`;

test('build renders both outputs exactly', () => {
	const { api, fs } = generator();
	const out = api.build();
	assert.deepEqual(Object.keys(out), [OUT_DATA, OUT_RULES]);
	assert.equal(out[OUT_DATA], EXPECTED_DATA);
	assert.equal(out[OUT_RULES], EXPECTED_RULES);
	assert.equal(api.OUT_RULES, OUT_RULES);
	assert.deepEqual(fs.ops, []);
});

test('a delay without special values has an empty list', () => {
	const schema = { settings: { [IDLE]: { type: 'integer', min: 0, max: 0 } } };
	const text = generator({ schema }).api.build()[OUT_DATA];
	assert.ok(text.includes('"type": "integer",\n\t\t"min": 0,\n\t\t"max": 0,\n\t\t"special": []\n'));
});

test('the delimiter catalogue must exist and be complete', () => {
	refuses({ defs: [] }, 'no TERMINATOR_DEFS');
	refuses({ defs: { length: 1 } }, 'no TERMINATOR_DEFS');
	refuses({ spec: 'module.exports = {};' }, 'no TERMINATOR_DEFS');
	for (const bad of [{ key: 1 }, { chars: ' ' }, { chars: [] }]) {
		const def = { ...SPACE, ...bad };
		refuses({ defs: [def] }, `delimiter ${JSON.stringify(def)} lacks its key or characters`);
	}
	for (const bad of [{ label_key: 1 }, { default_enabled: 'yes' }, { consume: 0 }])
		refuses(
			{ defs: [{ ...SPACE, ...bad }] },
			'delimiter space lacks its label, default or consume flag'
		);
});

test('the spec file is run with require, module and exports', () => {
	const spec = `const path = require('path'); exports.TERMINATOR_DEFS = [{ type: 'separator', s: path.posix.sep }]; module.exports.TERMINATOR_DEFS = exports.TERMINATOR_DEFS;`;
	const text = generator({ spec }).api.build()[OUT_DATA];
	assert.ok(text.includes(`export const TERMINATORS = ${json([{ separator: true }])};`));
});

test('every feature read needs a default', () => {
	const cases = {
		idle: [row('shortcuts.caps_word', 'idle_timeout_seconds', {}), IDLE],
		terms: [row('shortcuts.caps_word', 'terminators', {}), 'shortcuts.caps_word.terminators'],
		trigger: [row('hotstrings', 'trigger_char', {}), 'hotstrings.trigger_char'],
		repeat: [row('hotstrings', 'repeat_key_enabled', {}), 'hotstrings.repeat_key_enabled']
	};
	for (const [name, [bare, key]] of Object.entries(cases)) {
		refuses({ manifest: manifest({ [name]: bare }) }, `manifest has no default for ${key}`);
		refuses({ manifest: manifest({ [name]: '' }) }, `manifest has no default for ${key}`);
	}
});

test('a section of switches holds only boolean features and at least one', () => {
	const section = 'shortcuts.caps_word.keys';
	for (const fields of [
		{ type: 'string', default: true },
		{ type: 'boolean', default: 1 }
	])
		refuses(
			{ manifest: manifest({ keys: row(section, 'x', fields) }) },
			`${section}.x must be a boolean feature with a default`
		);
	refuses({ manifest: manifest({ keys: '' }) }, `the manifest declares no ${section}`);
	refuses(
		{ manifest: manifest({ pointerA: '', pointerB: '' }) },
		'the manifest declares no shortcuts.caps_word.pointer'
	);
	refuses({ manifest: 'x = 1\n' }, 'the manifest declares no shortcuts.caps_word.pointer');
});

test('the delay needs a bounded declaration', () => {
	const message = `value_schema.json declares no bounded ${IDLE}`;
	for (const schema of [
		{},
		{ settings: {} },
		{ settings: { [IDLE]: { max: 1 } } },
		{ settings: { [IDLE]: { min: 1 } } },
		{ settings: { [IDLE]: { min: '1', max: 2 } } },
		{ settings: { [IDLE]: { min: 1, max: '2' } } }
	])
		refuses({ schema }, message);
});

test('each list of keys must be there and not empty', () => {
	for (const table of ['DELETION_KEYS', 'NAVIGATION_KEYS', 'WAITING_KEYS']) {
		const empty = LUA.replace(new RegExp(`M\\.${table} = \\{.*\\}`), `M.${table} = {}`);
		refuses({ policy: empty }, `caps_word_auto_off.lua has no ${table} list`);
		const map = LUA.replace(new RegExp(`M\\.${table} = \\{.*\\}`), `M.${table} = { a = "b" }`);
		refuses({ policy: map }, `caps_word_auto_off.lua has no ${table} list`);
	}
});

test('magic_key.json needs its marker and layout families', () => {
	for (const magic of [{ layout_families: [] }, { marker: 'x', layout_families: {} }])
		refuses({ magic }, 'magic_key.json lacks its marker or layout families');
});

test('a reused character set must be a non-empty Set', () => {
	for (const bad of [undefined, ['a'], new Set()])
		refuses(
			{ typing: { ...typingModule(), QUOTE_WORD_BOUNDARIES: bad } },
			'shortcut_typing.js exports no character set QUOTE_WORD_BOUNDARIES'
		);
});

test('a reused rule must be an exported function that stands alone', () => {
	for (const name of ['isWordChar', 'layoutMagicChar'])
		refuses(
			{ typing: { ...typingModule(), [name]: 'text' } },
			`shortcut_typing.js exports no ${name}`
		);
	const closing = spelled('function isWordChar(c) { return c === OUTSIDE; }');
	refuses(
		{ typing: { ...typingModule(), isWordChar: closing } },
		'isWordChar does not run on its own: OUTSIDE is not defined'
	);
	// The context is empty: not even the host's globals are there.
	const host = spelled('function layoutMagicChar() { return process.pid; }');
	refuses(
		{ typing: { ...typingModule(), layoutMagicChar: host } },
		'layoutMagicChar does not run on its own: process is not defined'
	);
});

test('loading writes nothing and the command line writes both files', () => {
	assert.deepEqual(generator().fs.ops, []);
	const { fs, console } = generator({}, { main: true });
	assert.deepEqual(fs.ops, [
		['mkdir', PACKAGE, { recursive: true }],
		['write', OUT_DATA, 'utf8'],
		['mkdir', PACKAGE, { recursive: true }],
		['write', OUT_RULES, 'utf8']
	]);
	assert.equal(fs.files.get(OUT_DATA), EXPECTED_DATA);
	assert.equal(fs.files.get(OUT_RULES), EXPECTED_RULES);
	assert.deepEqual(console.logs, [`[gen] ${OUT_DATA.slice(6)}`, `[gen] ${OUT_RULES.slice(6)}`]);
});
