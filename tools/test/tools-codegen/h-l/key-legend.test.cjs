// tools/test/tools-codegen/h-l/key-legend.test.cjs

/**
 * ==============================================================================
 * MODULE: Key Legend Codegen Behaviour
 * DESCRIPTION:
 * codegen-key-legend-js.cjs turns an ES module into a classic script. The
 * result is run as a page runs it, and every module form the wrapper cannot
 * keep is refused.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const vm = require('node:vm');
const { load } = require('../helpers/memory-sandbox.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { shared } = require('../../../lib/paths.cjs');

const SCRIPT = 'layouts/codegen-key-legend-js.cjs';
const INPUT = path.join(repoPaths.abs('site'), 'lib', 'keyboard', 'keyLegend.js');

const MODULE = [
	'const HIDDEN = 2;',
	'export const DOUBLE = HIDDEN * 2;',
	'export function legend$1(text) {',
	'\treturn `${text} export const kept`;',
	'}',
	''
].join('\n');

const codegen = (text, main = false) => load(SCRIPT, { main, files: { [INPUT]: text } });
const build = (text) => codegen(text).exports.buildSource();

test('the classic script defines KEY_LEGEND with the exported names only', () => {
	const source = build(MODULE);
	const sandbox = {};
	vm.createContext(sandbox);
	vm.runInContext(source, sandbox);
	const api = vm.runInContext('KEY_LEGEND', sandbox);
	assert.deepEqual(Object.keys(api), ['DOUBLE', 'legend$1']);
	assert.equal(api.DOUBLE, 4);
	// Only the export statements lose their keyword, not the same words in text.
	assert.equal(api['legend$1']('a'), 'a export const kept');
	assert.equal(vm.runInContext('typeof HIDDEN', sandbox), 'undefined');
});

test('the module body is kept verbatim under a generated banner', () => {
	const source = build(MODULE);
	assert.ok(source.startsWith('// _shared/ui/_generated/key_legend.js\n\n'));
	assert.match(source, /\/\/ AUTO-GENERATED — do not edit manually\n/);
	assert.ok(
		source.includes(
			'var KEY_LEGEND = (function () {\nconst HIDDEN = 2;\nconst DOUBLE = HIDDEN * 2;\n' +
				'function legend$1(text) {\n\treturn `${text} export const kept`;\n}\n' +
				'\treturn { DOUBLE, legend$1 };\n})();\n'
		),
		source
	);
	assert.equal(source.endsWith('\n\n'), false);
});

test('a module that imports is refused', () => {
	for (const line of ["import x from './x.js';", "\timport './x.js';"])
		assert.throws(() => build(`${line}\n${MODULE}`), /keyLegend\.js imports; the page cannot/);
});

test('each export form the wrapper cannot keep is refused', () => {
	for (const line of [
		'export default 1;',
		'export { a };',
		'export let a = 1;',
		'export var a = 1;',
		'export class A {}',
		'export async function a() {}'
	])
		assert.throws(() => build(`${MODULE}${line}\n`), /has an export the wrapper cannot keep/, line);
});

test('a module that exports nothing is refused', () => {
	assert.throws(() => build('const a = 1;\n'), /keyLegend\.js exports nothing/);
});

test('running the generator writes the built script into the shared UI tree', () => {
	const run = codegen(MODULE, true);
	const out = shared('ui', '_generated', 'key_legend.js');
	assert.equal(run.exports.OUT_PATH, out);
	assert.equal(run.exports.SOURCE_PATH, INPUT);
	assert.deepEqual([...run.writes], [[out, build(MODULE)]]);
	assert.match(run.logs.at(-1), /wrote .*key_legend\.js$/);
	assert.equal(codegen(MODULE).writes.size, 0);
});
