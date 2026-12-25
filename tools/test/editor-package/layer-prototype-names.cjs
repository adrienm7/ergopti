// tools/test/editor-package/layer-prototype-names.cjs

/**
 * ==============================================================================
 * MODULE: Layer Editor Prototype Name Tests
 * DESCRIPTION:
 * Checks that a layer file's keys and tables named as a JavaScript prototype
 * member are data like the others: read, kept and written back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Model, DATA, read, rootOf } = require('../lib/editor-mutation-layer.cjs');
const { createSuite } = require('../lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layer editor prototype name tests');

const NAMES = ['__proto__', 'constructor', 'toString'];
const META = '[_meta]\nschema_version = 1\n';
const nested = (...path) =>
	path.reduceRight((inner, name) => Object.fromEntries([[name, inner]]), 1);

test('a key or a table takes any name (layer-reader-proto)', () => {
	for (const name of NAMES) {
		assert.deepEqual(rootOf(`${name} = 1`), nested(name), name);
		assert.deepEqual(rootOf(`"${name}" = 1`), nested(name), name);
		assert.deepEqual(rootOf(`[${name}]\na = 1`), nested(name, 'a'), name);
		assert.deepEqual(rootOf(`[a.${name}.b]\nc = 1`), nested('a', name, 'b', 'c'), name);
		assert.match(read(`${name} = 1\n${name} = 2`).problem, /^line 2: .* is defined twice$/);
	}
	assert.equal(Object.getPrototypeOf(rootOf('[__proto__]')), Object.prototype);
});

test('the editor keeps such a name and writes it back', () => {
	for (const name of NAMES) {
		const tables = [
			`[layers.nav.all]\n"${name}" = "arrow_up"\n`,
			`[layers.nav.${name}]\n"KeyA" = "arrow_up"\n`,
			`[layers.${name}.all]\n"KeyA" = "arrow_up"\n`
		];
		for (const table of tables) {
			const { doc, problem } = Model.readLayerFile(META + table, DATA);
			assert.equal(problem, null, table);
			assert.ok(Model.serialize(doc, DATA).endsWith(`\n${table}`), table);
		}
		const { doc } = Model.readLayerFile(META + tables[0], DATA);
		assert.deepEqual(Object.entries(Model.effective(doc, 'nav', 'linux')), [
			[name, { value: 'arrow_up', section: 'all' }]
		]);
	}
});

run();
