// tools/test/lib/editor-mutation-layer.cjs

/**
 * ==============================================================================
 * MODULE: Layer Editor Test Harness
 * DESCRIPTION:
 * The package globals of the layer model tests, the views they render with and
 * the reader checks.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('./layout-editor-package.cjs');

const { LayerModel: Model, DATA } = loadEditorPackage();

const OSES = ['windows', 'macos', 'linux'];

/** A translator that shows the key and every argument it was given. */
const t = (key, ...args) => (args.length ? `${key}(${JSON.stringify(args)})` : key);

const view = (os, legends, translate = t, data = DATA) => ({ os, data, t: translate, legends });

const read = (text) => Model.parseToml(text);
const rootOf = (text) => {
	const parsed = read(text);
	assert.equal(parsed.problem, null, `${JSON.stringify(text)} is inside the format`);
	return parsed.root;
};
const refused = (text, problem) => {
	const parsed = read(text);
	assert.equal(parsed.root, null, `${JSON.stringify(text)} has no root`);
	assert.match(String(parsed.problem), problem, `problem of ${JSON.stringify(text)}`);
};

module.exports = { Model, DATA, OSES, t, view, read, rootOf, refused };
