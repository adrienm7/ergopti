// tools/test/test-editor-mutation-layer-writer.cjs

/**
 * ==============================================================================
 * MODULE: Layer Editor Writer and Edit Tests
 * DESCRIPTION:
 * Runs the package's layer_model.js in this realm on chosen inputs and checks
 * the layer-file writer and the per-OS edits.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { shared } = require('../lib/paths.cjs');
const { Model, DATA, OSES } = require('./lib/editor-mutation-layer.cjs');
const { createSuite } = require('./lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layer editor writer and edit tests');

// ==============================
// ==============================
// ======= 1/ File writer =======
// ==============================
// ==============================

// The shared fixture the three drivers read is the reference for the header.
const HEADER = fs
	.readFileSync(shared('tests', 'corpus', 'layer_editor', 'edited_layers.toml'), 'utf8')
	.split('\n[_meta]')[0];

const EMPTY_FILE = `${HEADER}\n[_meta]\nschema_version = 1\n`;

test('an empty document is the header and the schema version', () => {
	assert.ok(HEADER.startsWith('# layers.toml'), 'the fixture starts with its header');
	assert.equal(Model.serialize({ layers: {} }, DATA), EMPTY_FILE);
	assert.equal(Model.serialize({ layers: { nav: { all: {} } } }, DATA), EMPTY_FILE);
});

test('the written file: the edited layer first, sections and keys in order', () => {
	const doc = {
		layers: {
			beta: { all: { KeyA: 'none' } },
			zed: { all: { KeyA: 'none' } },
			nav: {
				zos: { KeyA: 'none' },
				linux: { KeyA: 'none' },
				beos: { KeyA: 'none' },
				macos: {},
				windows: { KeyA: 'none' },
				all: { Zzz: true, KeyB: 2, KeyQ: 'x', Aaa: false }
			},
			alpha: { all: { KeyA: 'none' } }
		}
	};
	const section = (name) => [`[layers.${name}]`, '"KeyA" = "none"', ''];
	assert.equal(
		Model.serialize(doc, DATA),
		`${EMPTY_FILE}\n` +
			[
				'[layers.nav.all]',
				// The registry's order (KeyQ before KeyB), then unknown codes sorted.
				'"KeyQ" = "x"',
				'"KeyB" = 2',
				'"Aaa" = false',
				'"Zzz" = true',
				'',
				...section('nav.windows'),
				...section('nav.linux'),
				...section('nav.beos'),
				...section('nav.zos'),
				...section('alpha.all'),
				...section('beta.all'),
				...section('zed.all')
			].join('\n')
	);
});

test('the written strings escape quotes, backslashes and control characters', () => {
	const value = 'a"b\\c\td\ne\u007f\u001f é';
	const text = Model.serialize({ layers: { nav: { all: { KeyA: value } } } }, DATA);
	assert.ok(text.endsWith('"KeyA" = "a\\"b\\\\c\\u0009d\\u000Ae\\u007F\\u001F é"\n'), text);
	assert.equal(Model.parseToml(text).root.layers.nav.all.KeyA, value);
});

test('a value the file cannot hold is refused', () => {
	for (const [value, shown] of [
		[null, 'null'],
		[Infinity, 'null'],
		[NaN, 'null'],
		[{ a: 1 }, '{"a":1}']
	])
		assert.throws(() => Model.serialize({ layers: { nav: { all: { KeyA: value } } } }, DATA), {
			message: `a layer file cannot hold ${shown}`
		});
});

// ========================
// ========================
// ======= 2/ Edits =======
// ========================
// ========================

test('what a key does on an OS is its OS entry, else the shared one', () => {
	const doc = {
		layers: {
			nav: { all: { KeyA: '1', KeyB: '2' }, linux: { KeyB: '3', KeyC: '4' }, macos: { KeyA: '5' } }
		}
	};
	assert.deepEqual(Model.effective(doc, 'nav', 'linux'), {
		KeyA: { value: '1', section: 'all' },
		KeyB: { value: '3', section: 'linux' },
		KeyC: { value: '4', section: 'linux' }
	});
	assert.deepEqual(Model.effective(doc, 'other', 'linux'), {});
	// A section that is no table binds nothing.
	assert.deepEqual(
		Model.effective({ layers: { nav: { all: 'ab', linux: ['c'] } } }, 'nav', 'linux'),
		{}
	);
});

test('binding a key writes the OS section and keeps every other binding', () => {
	const doc = { layers: {} };
	Model.setBinding(doc, 'nav', 'linux', 'KeyA', 'arrow_up');
	assert.deepEqual(doc.layers, { nav: { linux: { KeyA: 'arrow_up' } } });
	Model.setBinding(doc, 'nav', 'linux', 'KeyB', 'arrow_down');
	Model.setBinding(doc, 'nav', 'macos', 'KeyA', 'arrow_left');
	assert.deepEqual(doc.layers, {
		nav: { linux: { KeyA: 'arrow_up', KeyB: 'arrow_down' }, macos: { KeyA: 'arrow_left' } }
	});
});

test('binding the shared value again drops the OS override', () => {
	const doc = { layers: { nav: { all: { KeyA: 'x' }, linux: { KeyA: 'y', KeyB: 'z' } } } };
	Model.setBinding(doc, 'nav', 'linux', 'KeyA', 'x');
	assert.deepEqual(doc.layers, { nav: { all: { KeyA: 'x' }, linux: { KeyB: 'z' } } });
	// No section for this OS: nothing to drop, and none is created.
	Model.setBinding(doc, 'nav', 'macos', 'KeyA', 'x');
	assert.deepEqual(doc.layers, { nav: { all: { KeyA: 'x' }, linux: { KeyB: 'z' } } });
	// Another value than the shared one is an override.
	Model.setBinding(doc, 'nav', 'macos', 'KeyA', 'w');
	assert.deepEqual(doc.layers.nav.macos, { KeyA: 'w' });
	Model.setBinding(doc, 'nav', 'macos', 'KeyA', 'x');
	assert.deepEqual(doc.layers, { nav: { all: { KeyA: 'x' }, linux: { KeyB: 'z' } } });
});

test('making a key native moves a shared entry to the other OSes', () => {
	const doc = {
		layers: {
			nav: {
				all: { KeyA: 'shared', KeyK: 'keep' },
				windows: { KeyB: 'w' },
				linux: { KeyA: 'own' },
				macos: { KeyA: 'mac' }
			}
		}
	};
	Model.makeNative(doc, 'nav', 'linux', 'KeyA', OSES);
	assert.deepEqual(doc.layers, {
		nav: {
			all: { KeyK: 'keep' },
			windows: { KeyB: 'w', KeyA: 'shared' },
			macos: { KeyA: 'mac' }
		}
	});
});

test('making a key native creates the other sections and prunes empty ones', () => {
	const doc = { layers: { nav: { all: { KeyA: 'shared' } } } };
	Model.makeNative(doc, 'nav', 'linux', 'KeyA', OSES);
	assert.deepEqual(doc.layers, {
		nav: { windows: { KeyA: 'shared' }, macos: { KeyA: 'shared' } }
	});
	Model.makeNative(doc, 'nav', 'windows', 'KeyA', OSES);
	assert.deepEqual(doc.layers, { nav: { macos: { KeyA: 'shared' } } });
	Model.makeNative(doc, 'nav', 'macos', 'KeyA', OSES);
	assert.deepEqual(doc.layers, {});
	// An absent layer stays absent.
	Model.makeNative(doc, 'nav', 'macos', 'KeyA', OSES);
	assert.deepEqual(doc.layers, {});
	// A key with no shared entry only leaves its own OS section.
	const own = { layers: { nav: { all: { KeyB: 'b' }, linux: { KeyA: 'a' } } } };
	Model.makeNative(own, 'nav', 'linux', 'KeyA', OSES);
	assert.deepEqual(own.layers, { nav: { all: { KeyB: 'b' } } });
});

test('restoring copies the recommended layer, clearing removes the layer', () => {
	const recommended = { all: { KeyA: 'x' }, linux: {} };
	const doc = { layers: { nav: { macos: { KeyZ: 'z' } }, other: { all: { KeyB: 'b' } } } };
	Model.restoreRecommended(doc, 'nav', recommended);
	assert.deepEqual(doc.layers, { nav: { all: { KeyA: 'x' } }, other: { all: { KeyB: 'b' } } });
	Model.setBinding(doc, 'nav', 'linux', 'KeyA', 'y');
	doc.layers.nav.all.KeyA = 'changed';
	assert.deepEqual(recommended, { all: { KeyA: 'x' }, linux: {} });
	Model.restoreRecommended(doc, 'nav', {});
	assert.deepEqual(Object.keys(doc.layers), ['other']);
	// No recommended layer at all leaves every key native.
	Model.restoreRecommended(doc, 'nav', null);
	assert.deepEqual(Model.effective(doc, 'nav', 'linux'), {});
	Model.clearLayer(doc, 'other');
	assert.equal(Object.hasOwn(doc.layers, 'other'), false);
});

run();
