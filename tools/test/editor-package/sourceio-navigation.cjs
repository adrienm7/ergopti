// tools/test/editor-package/sourceio-navigation.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Navigation Layer File
 * DESCRIPTION:
 * Checks how {editor}/src/common/layout_editor/source_io.js turns a layer file
 * into the navigation layer of a source and writes that layer back, and each
 * refusal of one, by its stable code and path.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');
const { manifest } = require('../../lib/product/products.cjs');
const {
	test,
	runChecks,
	refuses,
	clone,
	structured,
	PLAIN_XML
} = require('../lib/editor-mutation-sourceio.cjs');

const { IO, LayerModel, DATA } = loadEditorPackage();
const PLATFORMS = ['windows', 'macos', 'linux'];
// The generated file still signs with the former name of the lab.
const STUDIO = manifest.products.lab.former[0].display;

// ===============================================
// ======= 1/ Navigation layer from a file =======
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
// ======= 2/ Navigation layer to a file =======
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
	assert.equal(lines[0], `# Compiled by ${STUDIO} from the navigation layer of « demo ».`);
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

runChecks('navigation layer file');
