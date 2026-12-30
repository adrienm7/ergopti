// tools/test/tools-codegen/helpers/path-codemod-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Path Codemod Fixture
 * DESCRIPTION:
 * A small manifest of its own for the tests of the path codemod, so that none
 * holds a path of this repository, and the run every case goes through.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const repoPaths = require('#paths');

const lib = (name) => require(repoPaths.abs('tools.lib', 'path-literals', name));
const { makeFinder, manifestValues } = lib('hits.cjs');
const { rewrite } = lib('rewrite.cjs');

const GITHUB = repoPaths.rel('github');
const WORKFLOW = `${GITHUB}/workflows/a.yml`;
const IDS = {
	tools: 'kit',
	'tools.test': 'kit/test',
	'tools.lib': 'kit/lib',
	app: 'prog/app',
	'app.mac': 'prog/app/mac',
	github: GITHUB
};
const FORMER = { app: ['old/app'] };
const ROOTS = ['kit', 'prog/app', GITHUB];
const find = makeFinder(manifestValues({ former: FORMER }, IDS), ROOTS, [], { rooted: true });
const specifier = () => '#paths';
const isExpanded = (rel) => rel.startsWith('kit/read/');

/**
 * Rewrites a text and checks what every rewrite owes.
 * @param {string} rel Its path in the fixture's tree.
 * @param {string} text Its text.
 * @param {(rel: string) => string} [specifierFor] How a JavaScript file imports the paths.
 * @returns {{text: string, done: number, left: object[], reasons: string[]}}
 */
function run(rel, text, specifierFor = specifier) {
	const repository = { find, ids: IDS, isExpanded, specifierOf: specifierFor };
	const first = rewrite(rel, text, repository);
	const second = rewrite(rel, first.text, repository);
	assert.equal(second.text, first.text, 'a second run changes nothing');
	assert.equal(second.done, 0);
	assert.equal(second.left.length, first.left.length);
	return { ...first, reasons: first.left.map(({ reason }) => reason) };
}

module.exports = { GITHUB, IDS, ROOTS, find, lib, run };
