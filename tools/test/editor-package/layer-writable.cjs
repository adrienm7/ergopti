// tools/test/editor-package/layer-writable.cjs

/**
 * ==============================================================================
 * MODULE: Layer Editor Parsed Document Tests
 * DESCRIPTION:
 * The document a layer file parses into is edited in place by the page: its
 * layers and their sections can be replaced and removed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');

const { LayerModel } = loadEditorPackage();

const parsed = LayerModel.parseToml(
	'[_meta]\nschema_version = 1\n[layers.nav.all]\n"KeyK" = "arrow_left"\n'
);
assert.equal(parsed.problem, null);
const { root } = parsed;
root.layers.nav.all = { KeyL: 'arrow_right' };
assert.deepEqual({ ...root.layers.nav.all }, { KeyL: 'arrow_right' });
assert.equal(delete root.layers.nav.all, true);
root.layers.nav = {};
assert.equal(delete root.layers.nav, true);
assert.deepEqual(Object.keys(root.layers), []);

console.log('editor-package layer-writable: OK');
