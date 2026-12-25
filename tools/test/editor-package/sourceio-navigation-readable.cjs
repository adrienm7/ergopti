// tools/test/editor-package/sourceio-navigation-readable.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Readable Navigation Bindings
 * DESCRIPTION:
 * Checks that {editor}/src/common/layout_editor/source_io.js never writes a
 * layers.toml binding its own reader refuses (nav-binding-readable).
 *
 * FEATURES & RATIONALE:
 * 1. Every binding a written file holds goes back through the reader, so the
 *    two sides cannot disagree on a bound or a key name.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');
const { test, runChecks, refuses, structured } = require('../lib/editor-mutation-sourceio.cjs');

const { IO, LayerModel, DATA } = loadEditorPackage();

/** A source whose nav layer binds one key, for every OS or for one. */
function navSource(mapping, os) {
	const doc = structured();
	doc.modifiers = [{ id: 'nav', mode: 'held', keys: ['CapsLock'] }];
	const layer = { id: 'nav', required: ['nav'], optional: [], keys: {} };
	if (os) layer.platform_keys = { [os]: { KeyA: mapping } };
	else layer.keys.KeyA = mapping;
	doc.layers.push(layer);
	return doc;
}

test('a repeat count or a key the reader refuses is never written', () => {
	const { min, max } = DATA.repeat_count;
	for (const [mapping, binding] of [
		[{ action: `repeat_count_${min - 1}` }, `repeat_count:${min - 1}`],
		[{ action: `repeat_count_${max + 1}` }, `repeat_count:${max + 1}`],
		[{ key: 'Nope' }, 'keystroke:Nope'],
		[{ key: 'Nope', modifiers: ['shift'] }, 'keystroke:shift+Nope'],
		[{ key: 'WheelUp' }, 'keystroke:WheelUp']
	])
		for (const os of [undefined, 'linux']) {
			const doc = navSource(mapping, os);
			assert.deepEqual(IO.check(doc), { ok: true }, 'the source itself is valid');
			refuses(() => IO.navLayerFile(doc, DATA), 'nav_binding_invalid', binding);
		}
});

test('the bounds themselves are written and read back', () => {
	const { min, max } = DATA.repeat_count;
	for (const count of [min, max]) {
		const mapping = { action: `repeat_count_${count}` };
		const text = IO.navLayerFile(navSource(mapping), DATA);
		const { doc, problem } = LayerModel.readLayerFile(text, DATA);
		assert.equal(problem, null);
		assert.equal(doc.layers.nav.all.KeyA, `repeat_count:${count}`);
		const again = IO.withNavLayer(structured(), text, ['CapsLock'], DATA);
		assert.deepEqual(again.layers.find((layer) => layer.id === 'nav').keys.KeyA, mapping);
	}
});

runChecks('readable navigation bindings');
