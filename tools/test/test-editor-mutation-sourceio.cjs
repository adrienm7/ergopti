// tools/test/test-editor-mutation-sourceio.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Documents and Navigation Layer
 * DESCRIPTION:
 * Checks the reading, writing and checking of source documents, the hashes
 * and the navigation layer file of packages/layout/editor
 * (src/common/layout_editor/source_io.js), loaded from the package itself.
 *
 * FEATURES & RATIONALE:
 * 1. Expected values come from outside the module: the format document, the
 *    published FNV-1a vectors, and Node's own SHA-256.
 * 2. Refusals are checked by their stable code and path, the pair the page
 *    translates.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const vm = require('node:vm');
const { loadEditorPackage, scriptPath } = require('./lib/layout-editor-package.cjs');

const { IO, LayerModel, DATA } = loadEditorPackage();
const SOURCE_IO = scriptPath('src/common/layout_editor/source_io.js');
const PLATFORMS = ['windows', 'macos', 'linux'];

let checks = 0;

/** Runs one named check. */
function test(name, run) {
	try {
		run();
	} catch (error) {
		console.error(`[FAIL] ${name}`);
		throw error;
	}
	checks++;
}

/** Asserts a refusal of the module: its class name, code, path and message. */
function refuses(run, code, path) {
	assert.throws(run, (error) => {
		assert.equal(error.name, 'SourceIOError');
		assert.ok(error instanceof IO.SourceIOError);
		assert.equal(error.code, code);
		assert.equal(error.path, path);
		assert.equal(error.message, `${code}: ${path}`);
		return true;
	});
}

/** Runs a step with some page globals replaced, then restores them. */
function withGlobals(replaced, run) {
	const before = {};
	for (const name of Object.keys(replaced)) before[name] = globalThis[name];
	try {
		Object.assign(globalThis, replaced);
		return run();
	} finally {
		Object.assign(globalThis, before);
	}
}

/** What a step throws, whatever its type. */
function thrownBy(run) {
	try {
		run();
	} catch (error) {
		return { thrown: error };
	}
	return assert.fail('the step must throw');
}

const clone = (value) => JSON.parse(JSON.stringify(value));

/** An editable source with some keys on its base layer. */
function structured(keys = { KeyA: { text: 'a' } }) {
	const doc = IO.create('demo', 'Demo');
	doc.layers[0].keys = keys;
	return doc;
}

/** A readable .keylayout with one key and no dead key. */
const PLAIN_XML = [
	'<?xml version="1.1" encoding="UTF-8"?>',
	'<keyboard group="126" id="-5" name="Plain">',
	'<layouts><layout first="0" last="0" mapSet="m" modifiers="mods"/></layouts>',
	'<modifierMap id="mods" defaultIndex="0">',
	'<keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect>',
	'</modifierMap>',
	'<keyMapSet id="m"><keyMap index="0"><key code="0" output="a"/></keyMap></keyMapSet>',
	'</keyboard>',
	''
].join('\n');

// ========================
// ======= 1/ Codec =======
// ========================

test('a TOML text reads as its document and writes back to the same data', () => {
	const doc = structured({ KeyA: { text: 'é🦆' }, KeyB: { action: 'arrow_left' } });
	const text = IO.serialize(doc);
	assert.match(text, /^format = "ergopti-layout"$/m);
	assert.deepEqual(clone(IO.parse(text)), { ok: true, doc: clone(doc) });
});

test('a written source ends with exactly one newline', () => {
	const doc = structured();
	assert.match(IO.serialize(doc), /[^\n]\n$/);
	const write = (stringify) =>
		withGlobals({ exports: { ...globalThis.exports, stringify } }, () => IO.serialize(doc));
	assert.equal(
		write(() => 'a = 1'),
		'a = 1\n',
		'one is added when the codec writes none'
	);
	assert.equal(
		write(() => 'a = 1\n'),
		'a = 1\n',
		'none is added after the codec’s own'
	);
	assert.throws(() => IO.serialize({ ...doc, format: 'other' }), { code: 'source_format' });
});

test('a refused text answers a code and a one-line place, never throws', () => {
	const syntax = IO.parse('format = "ergopti-layout"\nversion = = 1\n');
	assert.equal(syntax.ok, false);
	assert.equal(syntax.error.code, 'toml_syntax');
	assert.deepEqual(Object.keys(syntax.error), ['code', 'path']);
	assert.match(syntax.error.path, /^Invalid TOML document: [^\n]+$/);
	assert.deepEqual(clone(IO.parse('format = "other"\nversion = 1\n[layout]\n[physical]\n')), {
		ok: false,
		error: { code: 'source_format', path: 'format' }
	});
});

test('an error that is no refusal of the format is not turned into one', () => {
	const failing = (error) => () =>
		withGlobals(
			{
				exports: {
					...globalThis.exports,
					parse: () => {
						throw error;
					}
				}
			},
			() => IO.parse('')
		);
	for (const error of [
		null,
		undefined,
		new TypeError('internal'),
		Object.assign(new Error('no place'), { code: 'only_a_code' }),
		Object.assign(new Error('no code'), { path: 'only.a.path' })
	])
		assert.equal(thrownBy(failing(error)).thrown, error);
});

test('a page without a complete TOML codec refuses by name', () => {
	const { parse, stringify, TomlError } = globalThis.exports;
	const missing = {
		ok: false,
		error: { code: 'toml_codec_missing', path: 'vendor/smol-toml.js' }
	};
	const notAnObject = Object.assign(() => {}, { parse, stringify, TomlError });
	for (const exported of [
		null,
		undefined,
		notAnObject,
		{ stringify, TomlError },
		{ parse, TomlError },
		{ parse: 'parse', stringify, TomlError },
		{ parse, stringify: 'stringify', TomlError }
	])
		assert.deepEqual(
			withGlobals({ exports: exported }, () => clone(IO.parse(''))),
			missing
		);
	// A page that never loaded the prelude has no `exports` at all. The context
	// takes `process` because a mutation run selects its mutant there.
	const bare = vm.createContext({ process, LayoutSource: globalThis.LayoutSource });
	vm.runInContext(fs.readFileSync(SOURCE_IO, 'utf8'), bare, { filename: SOURCE_IO });
	assert.deepEqual(clone(vm.runInContext('LayoutSourceIO.parse("")', bare)), missing);
});

test('a document is checked without being changed', () => {
	const doc = structured();
	const before = clone(doc);
	assert.deepEqual(clone(IO.check(doc)), { ok: true });
	assert.deepEqual(clone(doc), before);
	doc.layers[0].keys.KeyA = { dead_key: 'gone' };
	assert.deepEqual(clone(IO.check(doc)), {
		ok: false,
		error: { code: 'source_reference', path: 'layers[0].keys.KeyA.dead_key' }
	});
});

// ============================
// ======= 2/ Documents =======
// ============================

test('a new source is the smallest document the format accepts', () => {
	assert.deepEqual(clone(IO.create('my_layout', 'My layout')), {
		format: 'ergopti-layout',
		version: 1,
		layout: { id: 'my_layout', name: 'My layout' },
		physical: { base: 'iso' },
		layers: [{ id: 'base', required: [], optional: [], keys: {} }]
	});
	assert.throws(() => IO.create('Not an id', 'x'), { code: 'source_invalid', path: 'layout.id' });
});

test('only a source that keeps its .keylayout is a preserved import', () => {
	assert.equal(IO.isPreserved(structured()), false);
	assert.equal(IO.isPreserved(IO.importKeylayout(PLAIN_XML, 'plain', 'iso')), true);
});

test('the editor always shows the four character levels', () => {
	assert.deepEqual(clone(IO.LEVEL_LAYERS), [
		{ id: 'base', required: [] },
		{ id: 'shift', required: ['shift'] },
		{ id: 'altgr', required: ['alt'] },
		{ id: 'shift_altgr', required: ['shift', 'alt'] }
	]);
});

test('free text becomes an identifier the format accepts', () => {
	const cases = [
		['Bépo Été', 'l', 'bepo_ete'],
		['Ergo-L  (v2)', 'l', 'ergo_l_v2'],
		['  Neo 2!! ', 'l', 'neo_2'],
		['__a__', 'l', 'a'],
		['2 mains', 'l', 'l_2_mains'],
		['1 2', 'l', 'l_1_2'],
		['x9', 'l', 'x9'],
		['日本', 'l', 'l'],
		['', 'layout_', 'layout'],
		[42, 'n', 'n_42']
	];
	for (const [text, fallback, id] of cases) {
		assert.equal(IO.identifierFrom(text, fallback), id, JSON.stringify(text));
		assert.deepEqual(clone(IO.check(IO.create(id, 'x'))), { ok: true });
	}
});

// =========================
// ======= 3/ Hashes =======
// =========================

test('SHA-256 is the standard one at every padding boundary', () => {
	const digest = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
	assert.equal(
		IO.sha256Hex(new TextEncoder().encode('abc')),
		'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
		'FIPS 180-4 example'
	);
	for (let size = 0; size <= 130; size++) {
		const bytes = new Uint8Array(size).map((_, i) => (i * 31 + size * 7) & 0xff);
		assert.equal(IO.sha256Hex(bytes), digest(bytes), `${size} bytes`);
	}
});

test('FNV-1a hashes the UTF-8 bytes as eight hex digits', () => {
	// The 32-bit test vectors of the FNV reference (Fowler, Noll, Vo).
	for (const [text, hash] of [
		['', '811c9dc5'],
		['a', 'e40c292c'],
		['b', 'e70c2de5'],
		['foobar', 'bf9cf968']
	])
		assert.equal(IO.fnv1a32(text), hash, JSON.stringify(text));
	// Computed with integers of unbounded size, so without the module's 32-bit steps.
	const reference = (text) => {
		let hash = 0x811c9dc5n;
		for (const byte of Buffer.from(text, 'utf8'))
			hash = ((hash ^ BigInt(byte)) * 0x01000193n) % 2n ** 32n;
		return hash.toString(16).padStart(8, '0');
	};
	for (let index = 0; index < 64; index++)
		assert.equal(IO.fnv1a32(`é${index}`), reference(`é${index}`));
	assert.match(IO.fnv1a32('x2'), /^0[0-9a-f]{7}$/, 'a leading zero is kept');
	assert.equal(IO.fnv1a32('x2'), reference('x2'));
});

// ===============================================
// ======= 4/ Navigation layer from a file =======
// ===============================================

/** A layers.toml holding some sections of the nav layer. */
function layersToml(sections) {
	const lines = ['[_meta]', 'schema_version = 1'];
	for (const [section, bindings] of Object.entries(sections)) {
		lines.push(`[layers.nav.${section}]`);
		for (const [code, value] of Object.entries(bindings))
			lines.push(`${code} = ${JSON.stringify(value)}`);
	}
	return lines.join('\n') + '\n';
}

/** The nav layer a set of sections gives, as plain data. */
function navLayer(sections) {
	const doc = IO.withNavLayer(structured(), layersToml(sections), ['CapsLock'], DATA);
	return clone(doc.layers.find((layer) => layer.id === IO.NAV_LAYER));
}

test('a layer file becomes the nav layer, held by its keys', () => {
	const doc = structured();
	const before = clone(doc);
	const holdKeys = ['CapsLock', 'F13'];
	const next = IO.withNavLayer(
		doc,
		layersToml({
			all: {
				KeyA: 'arrow_up',
				KeyB: 'keystroke:F5',
				KeyC: 'keystroke:shift+ctrl+alt+meta+Tab',
				KeyD: 'repeat_count:12'
			}
		}),
		holdKeys,
		DATA
	);
	assert.deepEqual(clone(next), {
		...before,
		modifiers: [{ id: 'nav', mode: 'held', keys: ['CapsLock', 'F13'] }],
		layers: [
			...before.layers,
			{
				id: 'nav',
				required: ['nav'],
				optional: [],
				keys: {
					KeyA: { action: 'arrow_up' },
					KeyB: { key: 'F5' },
					KeyC: { key: 'Tab', modifiers: ['shift', 'control', 'alt', 'meta'] },
					KeyD: { action: 'repeat_count_12' }
				}
			}
		]
	});
	assert.deepEqual(clone(doc), before, 'the given document is not changed');
	next.modifiers[0].keys.push('F14');
	assert.deepEqual(holdKeys, ['CapsLock', 'F13'], 'nor are the given keys');
});

test('per-OS sections become the layer’s platform keys', () => {
	assert.deepEqual(
		navLayer({ all: { KeyA: 'arrow_up' }, linux: { KeyA: 'arrow_down', KeyB: 'arrow_left' } }),
		{
			id: 'nav',
			required: ['nav'],
			optional: [],
			keys: { KeyA: { action: 'arrow_up' } },
			platform_keys: {
				linux: { KeyA: { action: 'arrow_down' }, KeyB: { action: 'arrow_left' } }
			}
		}
	);
});

test('the primary modifier is Command on macOS and Control elsewhere', () => {
	const control = { key: 'KeyC', modifiers: ['control'] };
	const command = { key: 'KeyC', modifiers: ['meta'] };
	assert.deepEqual(navLayer({ all: { KeyA: 'keystroke:primary+KeyC' } }), {
		id: 'nav',
		required: ['nav'],
		optional: [],
		keys: {},
		platform_keys: {
			windows: { KeyA: control },
			macos: { KeyA: command },
			linux: { KeyA: control }
		}
	});
	assert.deepEqual(
		navLayer({ macos: { KeyA: 'keystroke:primary+KeyC' } }).platform_keys,
		{ macos: { KeyA: command } },
		'one OS’s own section stays its own'
	);
	const own = { action: 'arrow_up' };
	for (const order of [
		['all', 'linux'],
		['linux', 'all']
	]) {
		const sections = {
			all: { KeyA: 'keystroke:primary+KeyC', KeyB: 'keystroke:primary+KeyC' },
			linux: { KeyA: 'arrow_up', KeyD: 'arrow_up' }
		};
		assert.deepEqual(
			navLayer(Object.fromEntries(order.map((name) => [name, sections[name]]))).platform_keys,
			{
				windows: { KeyA: control, KeyB: control },
				macos: { KeyA: command, KeyB: command },
				linux: { KeyA: own, KeyB: control, KeyD: own }
			},
			`an OS’s own binding wins, ${order.join(' then ')}`
		);
	}
});

test('a binding every OS replaces with its own leaves only theirs', () => {
	const sections = { all: { KeyA: 'keystroke:primary+KeyC,KeyV' } };
	for (const os of PLATFORMS) sections[os] = { KeyA: 'arrow_up' };
	const layer = navLayer(sections);
	assert.deepEqual(layer.keys, {});
	for (const os of PLATFORMS)
		assert.deepEqual(layer.platform_keys[os], { KeyA: { action: 'arrow_up' } });
});

test('Fn is declared once, only when a binding holds it', () => {
	const fn = { id: 'fn', mode: 'held', keys: ['Fn'] };
	const nav = { id: 'nav', mode: 'held', keys: ['CapsLock'] };
	const text = layersToml({ macos: { KeyA: 'keystroke:fn+F5' } });
	const next = IO.withNavLayer(structured(), text, ['CapsLock'], DATA);
	assert.deepEqual(clone(next.modifiers), [nav, fn]);
	assert.deepEqual(clone(next.layers[1].platform_keys), {
		macos: { KeyA: { key: 'F5', modifiers: ['fn'] } }
	});
	assert.deepEqual(clone(IO.withNavLayer(next, text, ['CapsLock'], DATA).modifiers), [fn, nav]);
	const mine = structured();
	mine.modifiers = [{ id: 'fn', mode: 'locked', keys: ['F13'] }];
	assert.deepEqual(
		clone(IO.withNavLayer(mine, text, ['CapsLock'], DATA).modifiers),
		[mine.modifiers[0], nav],
		'the source’s own fn stays'
	);
	next.modifiers[1].keys.push('F20');
	assert.deepEqual(
		clone(IO.withNavLayer(structured(), text, ['CapsLock'], DATA).modifiers[1]),
		fn,
		'an edited document does not change the next one'
	);
});

test('applying a layer file again replaces the nav layer and keeps the others', () => {
	const doc = structured();
	doc.modifiers = [{ id: 'roya', mode: 'held', keys: ['AltRight'] }];
	doc.layers.push({ id: 'roya', required: ['roya'], optional: [], keys: { KeyA: { text: 'α' } } });
	const first = IO.withNavLayer(doc, layersToml({ all: { KeyA: 'arrow_up' } }), ['F13'], DATA);
	const second = IO.withNavLayer(first, layersToml({ all: { KeyB: 'arrow_down' } }), ['F14'], DATA);
	assert.deepEqual(clone(second.modifiers), [
		...clone(doc.modifiers),
		{ id: 'nav', mode: 'held', keys: ['F14'] }
	]);
	assert.deepEqual(clone(second.layers), [
		...clone(doc.layers),
		{ id: 'nav', required: ['nav'], optional: [], keys: { KeyB: { action: 'arrow_down' } } }
	]);
});

test('no layer file, or one without a nav layer, gives an empty nav layer', () => {
	const empty = { id: 'nav', required: ['nav'], optional: [], keys: {} };
	for (const text of [null, '', '[_meta]\nschema_version = 1\n'])
		assert.deepEqual(
			clone(IO.withNavLayer(structured(), text, ['F13'], DATA).layers[1]),
			empty,
			JSON.stringify(text)
		);
});

test('a layer file the source cannot hold is refused, naming what', () => {
	const read = (text, keys = ['F13'], doc = structured()) => {
		return () => IO.withNavLayer(doc, text, keys, DATA);
	};
	const good = layersToml({ all: { KeyA: 'arrow_up' } });
	refuses(
		read(good, ['F13'], IO.importKeylayout(PLAIN_XML, 'plain', 'iso')),
		'source_preserved',
		'imported_keylayout'
	);
	for (const keys of [[], undefined, 'CapsLock'])
		refuses(
			() => IO.withNavLayer(structured(), good, keys, DATA),
			'nav_hold_key_missing',
			'modifiers.nav.keys'
		);
	refuses(
		read('[_meta]\nschema_version = 2\n'),
		'nav_file_invalid',
		'[_meta].schema_version must be 1'
	);
	refuses(
		read(layersToml({ all: { KeyA: 'arrow_up' }, amiga: { KeyA: 'arrow_up' } })),
		'nav_section_unknown',
		'layers.nav.amiga'
	);
	refuses(
		read(layersToml({ all: { KeyA: 'keystroke:KeyC,KeyV' } })),
		'nav_binding_sequence',
		'keystroke:KeyC,KeyV'
	);
	refuses(
		read(layersToml({ all: { KeyA: 'no_such_action' } })),
		'nav_binding_invalid',
		'no_such_action'
	);
	refuses(read(layersToml({ linux: { KeyA: true } })), 'nav_binding_invalid', 'true');
	// The format's own refusal passes through: a hold key must be a physical key name.
	const bare = structured();
	delete bare.layers;
	assert.throws(read(good, ['F13'], bare), { code: 'source_base_layer', path: 'layers.base' });
	assert.throws(read(good, ['caps lock']), {
		code: 'source_invalid',
		path: 'modifiers[0].keys[0]'
	});
});

// =============================================
// ======= 5/ Navigation layer to a file =======
// =============================================

/** A source whose nav layer holds some keys. */
function withNav(keys, platformKeys) {
	const doc = structured();
	doc.modifiers = [
		{ id: 'nav', mode: 'held', keys: ['CapsLock'] },
		{ id: 'fn', mode: 'held', keys: ['Fn'] },
		{ id: 'roya', mode: 'held', keys: ['F13'] }
	];
	const layer = { id: 'nav', required: ['nav'], optional: [], keys };
	if (platformKeys) layer.platform_keys = platformKeys;
	doc.layers.push(layer);
	return doc;
}

/** The nav bindings the drivers' reader finds in a written file. */
function written(doc) {
	const read = LayerModel.readLayerFile(IO.navLayerFile(doc, DATA), DATA);
	assert.equal(read.problem, null);
	return clone(read.doc.layers);
}

test('the nav layer is written as the drivers’ layer file', () => {
	const doc = withNav(
		{
			KeyA: { action: 'arrow_up' },
			KeyB: { action: 'repeat_count_12' },
			KeyC: { key: 'F5' },
			KeyD: { key: 'Tab', modifiers: ['fn', 'meta', 'shift', 'alt', 'control'] },
			KeyE: { key: 'Tab', modifiers: ['shift', 'control'] }
		},
		{ macos: { KeyA: { key: 'KeyC', modifiers: ['meta'] } }, linux: {} }
	);
	assert.deepEqual(written(doc), {
		nav: {
			all: {
				KeyA: 'arrow_up',
				KeyB: 'repeat_count:12',
				KeyC: 'keystroke:F5',
				KeyD: 'keystroke:ctrl+alt+shift+meta+fn+Tab',
				KeyE: 'keystroke:ctrl+shift+Tab'
			},
			macos: { KeyA: 'keystroke:meta+KeyC' }
		}
	});
});

test('a layer file read into a source is written back the same', () => {
	const sections = {
		all: { KeyA: 'arrow_up', KeyB: 'keystroke:ctrl+shift+Tab', KeyC: 'repeat_count:3' },
		windows: { KeyA: 'arrow_down' },
		linux: { KeyD: 'keystroke:F5' }
	};
	assert.deepEqual(written(IO.withNavLayer(structured(), layersToml(sections), ['F13'], DATA)), {
		nav: sections
	});
});

test('a source with no navigation key writes a file with no layer', () => {
	assert.deepEqual(written(withNav({})), {});
	assert.deepEqual(written(structured()), {});
	assert.deepEqual(written(IO.importKeylayout(PLAIN_XML, 'plain', 'iso')), {});
});

test('the file says which source it comes from and the hash of its body', () => {
	const text = IO.navLayerFile(withNav({ KeyA: { action: 'arrow_up' } }), DATA);
	const lines = text.split('\n');
	assert.equal(lines[0], '# Compiled by Ergopti Studio from the navigation layer of « demo ».');
	assert.deepEqual(lines.slice(1, 3), [
		'# Edit that layer in the Studio and apply it again: a change made here is',
		'# replaced the next time it is applied.'
	]);
	assert.equal(IO.NAV_FILE_SOURCE, '# source: ');
	assert.equal(IO.NAV_FILE_HASH, '# body-fnv1a32: ');
	assert.equal(lines[3], '# source: demo');
	const body = lines.slice(5).join('\n');
	assert.match(body, /^# layers\.toml/);
	assert.equal(lines[4], `# body-fnv1a32: ${IO.fnv1a32(body)}`);
});

test('a nav key no layer file can hold is refused, naming it', () => {
	const write = (mapping) => () => IO.navLayerFile(withNav({ KeyA: mapping }), DATA);
	refuses(write({ action: 'no_such_action' }), 'nav_action_unknown', 'no_such_action');
	refuses(write({ action: 'my_repeat_count_3' }), 'nav_action_unknown', 'my_repeat_count_3');
	refuses(write({ action: 'repeat_count_3_times' }), 'nav_action_unknown', 'repeat_count_3_times');
	refuses(
		write({ key: 'KeyC', modifiers: ['control', 'roya'] }),
		'nav_modifier_unsupported',
		'roya'
	);
	refuses(write({ text: 'a' }), 'nav_mapping_unsupported', '{"text":"a"}');
	refuses(write({ disabled: true }), 'nav_mapping_unsupported', '{"disabled":true}');
	refuses(
		() => IO.navLayerFile(withNav({}, { linux: { KeyA: { action: 'no_such_action' } } }), DATA),
		'nav_action_unknown',
		'no_such_action'
	);
});

console.log(`[OK] layout editor source I/O, documents and navigation: ${checks} checks`);
