// tools/test/test-lib-keymap-layers.cjs

/**
 * ==============================================================================
 * MODULE: Keymap Layers Bounds Test
 * DESCRIPTION:
 * Loads planted layer files on a planted registry and vocabulary: the bounds of the file
 * format, of each binding form, and what one system may do.
 *
 * ROOT CAUSE ENCODED:
 * The shared corpus holds the three loaders to one answer, on the shipped
 * vocabulary. A bound the corpus does not name could move here alone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const layers = require('../lib/layouts/keymap-layers.cjs');

const ctx = {
	platforms: ['windows', 'macos', 'linux'],
	registry: {
		keys: {
			KeyA: { kind: 'key' },
			KeyB: { kind: 'key' },
			Wheel: { kind: 'scroll' },
			Fn: { kind: 'special' }
		}
	},
	vocabulary: {
		_meta: { modifier_order: ['ctrl', 'alt', 'shift', 'cmd'], layers_schema_version: 1 },
		primary_modifier: { windows: 'ctrl', macos: 'cmd', linux: 'ctrl' },
		modifiers: { cmd: { platforms: ['macos'], reason_key: 'why.cmd' } },
		source_kinds: { scroll: { platforms: ['windows', 'linux'], reason_key: 'why.scroll' } },
		parameters: {
			repeat_count: { min: 2, max: 9, platforms: ['windows', 'linux'], reason_key: 'why.repeat' }
		},
		call_handlers: { windows: ['open'], macos: ['open', 'close'] },
		actions: {
			paste: { all: 'keystroke:primary+KeyA', repeatable: true },
			swap: { all: 'keystroke:shift+KeyA', macos: 'call:close', repeatable: 'yes' },
			open: { windows: 'call:open', repeatable: true, reason_key: 'why.open' },
			nothing: { all: 'none', repeatable: true },
			broken: { all: 'keystroke:cmd+KeyA' }
		}
	}
};
const HEAD = '[_meta]\nschema_version = 1\n';
const load = (text, os = 'linux') => layers.loadLayers(text, os, ctx);
const nav = (body, os) => load(`${HEAD}[layers.nav.all]\n${body}\n`, os);

// ================================
// ======= 1/ The format ==========
// ================================

const line = (text) => load(`${HEAD}${text}\n`);
const formatError = (text) => {
	const result = line(text);
	const [error] = result.errors;
	return error?.code === 'toml_invalid' && /^line 3: /.test(error.detail)
		? error.detail.slice('line 3: '.length)
		: null;
};
for (const text of [
	'# é\ttab',
	'  \t',
	' [ layers . nav-1.all ] # note',
	'x = "a\\b\\t\\n\\f\\r\\"\\\\" # note',
	'x = "\\u0001\\uD7FF\\uE000\\u00e9"',
	'x = "\\U0010FFFF"',
	"x = 'a\\q' # note",
	'"a\\u0041" = 1',
	"'a b' = 1",
	'x=true#n',
	'x = false',
	'x = +123456789012345',
	'x = 1_2_3_4_5_6_7_8_9_0_1_2_3_4_5',
	'x = -0',
	'x = 1.5',
	'x = -1e+9 # n',
	'x = 0.25E-3',
	'x = 1\r'
])
	assert.equal(formatError(text), null, JSON.stringify(text));
for (const [text, said] of [
	['x = "\u007f"', /^control characters/],
	['x = 1\u0000', /^control characters/],
	['x = 1\r\r', /^control characters/],
	['x = "\u000b"', /^control characters/],
	['[["a"]]', /^a table header/],
	['["a"]', /^a table header/],
	['[a.]', /^a table header/],
	['[a] b', /^a table header/],
	['a.b = 1', /^expected a table header/],
	['x', /^expected a table header/],
	['= 1', /^expected a table header/],
	['x = "\\q"', /^"\\q" is not a TOML escape/],
	['x = "\\u12g4"', /^"\\u" is not/],
	['x = "\\u123"', /^"\\u" is not/],
	['x = "\\U0001234"', /^"\\U" is not/],
	['x = "ok\\n\\x"', /^"\\x" is not/],
	['x = "\\u0041\\q"', /^"\\q" is not/],
	['x = "\\x1"', /^"\\x" is not/],
	['x = "\\x00000041"', /^"\\x" is not/],
	['x = "\\u0000"', /^"\\u0000" is not a character/],
	['x = "\\uD800"', /^"\\uD800" is not a character/],
	['x = "\\uDFFF"', /^"\\uDFFF" is not a character/],
	['x = "\\U00110000"', /^"\\U00110000" is not a character/],
	['"\\q" = 1', /^"\\q" is not/],
	['x = 1234567890123456', /^an integer has at most 15 digits/],
	['x = 01', /^a value is/],
	['x = 1__2', /^a value is/],
	['x = 1.', /^a value is/],
	['x = [1]', /^a value is/],
	['x = """a"""', /^a value is/],
	['x = "a" b', /^a value is/],
	['x = truex', /^a value is/],
	['x = 0x1', /^a value is/],
	['x = 1979-05-27', /^a value is/],
	['x = ', /^a value is/],
	["x = 'a'b", /^a value is/]
])
	assert.match(String(formatError(text)), said, JSON.stringify(text));

// ================================
// ======= 2/ The whole file ======
// ================================

const empty = { ok: true, errors: [], layers: {} };
for (const text of [
	null,
	'',
	'# only a note\n',
	'\ufeff',
	`\ufeff${HEAD}`,
	HEAD.replaceAll('\n', '\r\n')
])
	assert.deepEqual(load(text), empty, JSON.stringify(text));
const signatures = (result) => result.errors.map(layers.errorSignature);
const LAYER = '[layers.nav.all]\nKeyA = "paste"\n';
for (const [text, signature] of [
	['[x]\n[x]', 'toml_invalid||||'],
	[`\ufeff\ufeff${HEAD}`, 'toml_invalid||||'],
	[LAYER, 'schema_version_missing||||'],
	[`_meta = 1\n${LAYER}`, 'schema_version_missing||||'],
	[`[_meta]\n${LAYER}`, 'schema_version_missing||||'],
	[`[_meta]\nschema_version = 2\n${LAYER}`, 'schema_version_unsupported||||'],
	[`[_meta]\nschema_version = "1"\n${LAYER}`, 'schema_version_unsupported||||'],
	[`layers = 5\n${HEAD}`, 'invalid_value_type|||layers|']
]) {
	const result = load(text);
	assert.deepEqual([result.ok, result.layers, signatures(result)], [false, {}, [signature]], text);
}
const mixed = load(
	`zed = 1\nalso = 2\n[_meta]\nschema_version = 1\nz = 1\nb = 1\n[layers]\nflat = 1\n[layers.Bad.all]\nKeyA = "paste"\n` +
		'[layers.nav]\nlinux = 5\n[layers.nav.bsd]\nKeyA = "paste"\n[layers.nav.all]\nKeyA = "paste"\nKeyZ = "paste"\n[layers.a_1.all]\n'
);
assert.deepEqual(signatures(mixed), [
	'unknown_field||_meta|b|',
	'unknown_field||_meta|z|',
	'unknown_field|||also|',
	'unknown_field|||zed|',
	'invalid_layer_id|Bad|||',
	'invalid_value_type|flat|||',
	'unknown_key|nav|all|KeyZ|',
	'unknown_layer_section|nav|bsd||',
	'invalid_value_type|nav|linux||'
]);
assert.equal(mixed.ok, false);
assert.deepEqual(Object.keys(mixed.layers), ['a_1', 'nav']);
assert.deepEqual(Object.keys(mixed.layers.nav), ['KeyA'], 'a wrong entry drops itself only');

// ================================
// ======= 3/ Each binding ========
// ================================

const one = (value, os) => {
	const result = nav(`KeyB = ${value}`, os);
	return result.ok
		? layers.formatResolution(result.layers.nav.KeyB)
		: signatures(result).join(' ').replace('|nav|all|KeyB', '');
};
for (const [value, os, expected] of [
	['"paste"', 'linux', 'keystroke:ctrl+KeyA@repeat'],
	['"paste"', 'macos', 'keystroke:cmd+KeyA@repeat'],
	['"swap"', 'linux', 'keystroke:shift+KeyA'],
	['"swap"', 'macos', 'call:close'],
	['"open"', 'windows', 'call:open@repeat'],
	['"open"', 'linux', 'unavailable_on_os|why.open'],
	['"nothing"', 'linux', 'none'],
	['"absent"', 'linux', 'unknown_action|'],
	['"Paste"', 'linux', 'unknown_action|'],
	['"call:open"', 'windows', 'unknown_action|'],
	['5', 'linux', 'invalid_value_type|'],
	['"repeat_count:2"', 'linux', 'repeat_count:2'],
	['"repeat_count:09"', 'linux', 'repeat_count:9'],
	['"repeat_count:1"', 'linux', 'invalid_parameter|'],
	['"repeat_count:10"', 'linux', 'invalid_parameter|'],
	['"repeat_count:3x"', 'linux', 'invalid_parameter|'],
	['"repeat_count:x3"', 'linux', 'invalid_parameter|'],
	['"repeat_count:"', 'linux', 'invalid_parameter|'],
	['"repeat_count:3"', 'macos', 'unavailable_on_os|why.repeat'],
	['"keystroke:shift+alt+KeyA,KeyB"', 'linux', 'keystroke:alt+shift+KeyA,KeyB'],
	['"keystroke:primary+ctrl+KeyA"', 'linux', 'keystroke:ctrl+KeyA'],
	['"keystroke:primary+ctrl+KeyA"', 'macos', 'keystroke:ctrl+cmd+KeyA'],
	['"keystroke:KeyA,cmd+KeyA"', 'linux', 'unavailable_on_os|why.cmd'],
	['"keystroke:"', 'linux', 'invalid_keystroke|'],
	['"keystroke:KeyA,"', 'linux', 'invalid_keystroke|'],
	['"keystroke:ctrl+"', 'linux', 'invalid_keystroke|'],
	['"keystroke:Wheel"', 'linux', 'invalid_keystroke|'],
	['"keystroke:KeyZ"', 'linux', 'invalid_keystroke|'],
	['"keystroke:hyper+KeyA"', 'linux', 'invalid_keystroke|'],
	['"keystroke:ctrl+ctrl+KeyA"', 'linux', 'invalid_keystroke|']
])
	assert.equal(one(value, os), expected, `${value} on ${os}`);
assert.deepEqual(nav('KeyB = "keystroke:KeyA"').layers.nav.KeyB, {
	kind: 'keystroke',
	chords: [{ mods: [], key: 'KeyA' }],
	repeatable: false,
	action: null
});
assert.deepEqual(nav('KeyB = "nothing"').layers.nav.KeyB, {
	kind: 'none',
	repeatable: false,
	action: 'nothing'
});
assert.deepEqual(layers.parseChords('ctrl+KeyA,KeyB', ctx), {
	chords: [
		{ mods: ['ctrl'], key: 'KeyA' },
		{ mods: [], key: 'KeyB' }
	]
});
for (const [text, said] of [
	['', /empty chord in ""/],
	['Fn', /"Fn" is not a keyboard key/],
	['x+KeyA', /unknown modifier "x"/],
	['primary+primary+KeyA', /"primary" named twice/]
])
	assert.match(layers.parseChords(text, ctx).problem, said);

assert.equal(layers.formatResolution(nav('Wheel = "nothing"').layers.nav.Wheel), 'none');
assert.deepEqual(signatures(nav('Wheel = "nothing"\nKeyA = "nothing"', 'macos')), [
	'unavailable_on_os|nav|all|Wheel|why.scroll'
]);

// The system's entry stands alone for its key, valid or not.
const override = (value) =>
	load(
		`${HEAD}[layers.nav.all]\nKeyA = "paste"\nKeyB = "nothing"\n[layers.nav.linux]\nKeyA = ${value}\n[layers.nav.macos]\nKeyB = "open"\n`
	);
assert.deepEqual(
	Object.entries(override('"keystroke:KeyB"').layers.nav).map(([key, value]) => [
		key,
		layers.formatResolution(value)
	]),
	[
		['KeyA', 'keystroke:KeyB'],
		['KeyB', 'none']
	]
);
assert.deepEqual(Object.keys(override('"absent"').layers.nav), ['KeyB']);
assert.deepEqual(signatures(override('"absent"')), ['unknown_action|nav|linux|KeyA|']);

// Every refusal names what it refuses, for the person who wrote the file.
for (const [text, os, ...details] of [
	[LAYER, 'linux', '[_meta].schema_version is required'],
	['[_meta]\nschema_version = 2\n', 'linux', 'schema_version 2 is not 1'],
	[`${HEAD}z = 1\n`, 'linux', '[_meta].z is not a field'],
	[`zed = 1\n${HEAD}`, 'linux', 'top-level "zed" is not a field'],
	[`layers = 5\n${HEAD}`, 'linux', '"layers" must be a table'],
	[`${HEAD}[layers]\nflat = 1\n`, 'linux', 'a layer must be a table'],
	[`${HEAD}[layers.nav]\nlinux = 5\n`, 'linux', 'a layer section must be a table'],
	[`${HEAD}[layers.nav.bsd]\n`, 'linux', '"bsd" is not one of all, windows, macos, linux'],
	[`${HEAD}[layers.nav.all]\nKeyZ = "x"\n`, 'linux', '"KeyZ" is not in the physical-key registry'],
	...[
		['5', 'linux', 'a binding must be a string'],
		['"absent"', 'linux', '"absent" is not a layer action'],
		['":paste"', 'linux', '":" is not a binding form'],
		['"call:open"', 'linux', '"call:" is not a binding form'],
		['"repeat_count:1"', 'linux', 'repeat_count takes an integer from 2 to 9'],
		['"repeat_count:3"', 'macos', 'repeat_count does not exist on macos'],
		['"keystroke:cmd+KeyA"', 'linux', 'modifier "cmd" does not exist on linux'],
		['"open"', 'linux', 'action "open" has no resolution on linux']
	].map(([value, ...rest]) => [`${HEAD}[layers.nav.all]\nKeyB = ${value}\n`, ...rest]),
	[
		`${HEAD}[layers.nav.all]\nWheel = "nothing"\n`,
		'macos',
		'a scroll input cannot be a layer key on macos'
	]
])
	assert.deepEqual(
		load(text, os).errors.map(({ detail }) => detail),
		details,
		text
	);
assert.match(load(`${HEAD}[layers.Bad.all]\n`).errors[0].detail, /^layer id "Bad" must match/);

// ================================
// ======= 4/ The vocabulary ======
// ================================

assert.deepEqual(layers.parseResolution('none', 'linux', ctx), { kind: 'none' });
assert.deepEqual(layers.parseResolution('call:close', 'macos', ctx), {
	kind: 'call',
	handler: 'close'
});
for (const [text, os, said] of [
	['call:close', 'windows', /call:close is not declared for windows/],
	['call:open', 'linux', /call:open is not declared for linux/],
	['keystroke:KeyZ', 'linux', /"KeyZ" is not a keyboard key/],
	['KeyA', 'linux', /is not keystroke:, call: or none/]
])
	assert.throws(() => layers.parseResolution(text, os, ctx), said);
assert.throws(() => nav('KeyA = "broken"'), /"broken" uses an unavailable modifier on linux/);
assert.equal(nav('KeyA = "broken"', 'macos').ok, true);
const bare = {
	...ctx,
	vocabulary: { ...ctx.vocabulary, modifiers: undefined, source_kinds: undefined }
};
assert.equal(
	layers.loadLayers(`${HEAD}[layers.nav.all]\nWheel = "keystroke:cmd+KeyA"\n`, 'macos', bare).ok,
	true
);
assert.equal(
	layers.errorSignature({ code: 'c', section: undefined, key: 0, reason_key: null }),
	'c|||0|'
);
assert.match(fs.readFileSync(layers.RECOMMENDED_PATH, 'utf8'), /^\[layers\./m);
const real = layers.loadContext();
assert.deepEqual(real.platforms, real.vocabulary._meta.platforms);
assert.ok(real.platforms.length === 3 && real.registry.keys.KeyA);
console.log('[OK] keymap layers: the bounds of the format, of each binding and of each system.');
