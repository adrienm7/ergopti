// tools/test/tools-codegen/h-l/keyviz-bundle-bundler.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyviz Bundle Bundler Contract
 * DESCRIPTION:
 * How the generator treats the bundler (quiet, one chunk, always closed), and the
 * two stylesheet cases a real package does not show: a list kept whole, a name
 * that merely starts like an absent one, and keyframe steps.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO, sandbox } = require('../helpers/script-tree-apps.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-keyviz-bundle.cjs`;
const PKG = repoPath('{keyviz}');
const STYLE = `${repoPath('{lab.ui}')}/_generated/keyviz_drawing.css`;
const ENTRY = (file) => `./${path.posix.join('src', 'web', file)}`;

const EXPORTS = 'buildViewModel renderSvg validateGeometry nearestKey rowEdge'.split(' ');
const DRAWING = EXPORTS.map((name) => `export const ${name} = () => 'keyviz-key';`).join('\n');
const INDEX = `export * from './drawing.js';
export const mountKeyviz = () => 'keyviz-legend';
export const getGeometry = () => 1;
export const DEFAULT_LABELS = {};
`;

function tree(t, { drawing = DRAWING, css = '.keyviz-legend { a: 1 }\n' } = {}) {
	const box = sandbox({
		copy: [
			SCRIPT,
			`${repoPath('{tools.lib}')}/paths.cjs`,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			'manifest/paths.json'
		],
		files: {
			[`${PKG}/package.json`]: JSON.stringify({
				type: 'module',
				exports: { '.': ENTRY('index.js'), './drawing': ENTRY('drawing.js') }
			}),
			[`${PKG}/src/web/index.js`]: INDEX,
			[`${PKG}/src/web/drawing.js`]: drawing,
			[`${PKG}/src/web/keyviz.css`]: css
		}
	});
	t.after(() => box.remove());
	return box;
}

/** Replaces the bundler by one that returns the given number of chunks. */
function fakeBundler(box, chunks) {
	fs.rmSync(box.path('node_modules'));
	box.write('node_modules/rolldown/package.json', '{"main":"index.js"}');
	box.write(
		'node_modules/rolldown/index.js',
		`const fs = require('node:fs');
exports.rolldown = async () => ({
	generate: async () => ({ output: Array.from({ length: ${chunks} }, () => ({ code: '' })) }),
	close: async () => fs.appendFileSync('closed', 'x')
});
`
	);
	fs.symlinkSync(
		path.join(REPO, 'node_modules', 'postcss'),
		box.path('node_modules/postcss'),
		'dir'
	);
}

test('the bundler stays quiet about what it dislikes in the package', (t) => {
	const box = tree(t, { drawing: `${DRAWING}\nexport const run = (text) => eval(text);` });
	const result = box.run(SCRIPT);
	assert.equal(result.status, 0, result.stderr);
	assert.equal(result.stderr, '');
});

test('a bundle in any number of chunks but one is refused, and the bundler closed', (t) => {
	for (const chunks of [0, 2]) {
		const box = tree(t);
		fakeBundler(box, chunks);
		const result = box.run(SCRIPT);
		assert.equal(result.status, 1);
		assert.ok(result.stderr.includes(`keyviz bundle: ${chunks} chunks, expected 1`), result.stderr);
		assert.equal(box.read('closed'), 'x');
	}
});

test('only unwritable selectors go: the rest of the stylesheet is kept as written', (t) => {
	const css = `.keyviz-key, .keyviz-key:hover,\n.keyviz-key:focus { a: 1 }
.keyviz-legend-wide { a: 2 }
@keyframes pulse {
	.keyviz-legend { a: 3 }
}
.keyviz-legend { a: 4 }
`;
	const box = tree(t, { css });
	const result = box.run(SCRIPT);
	assert.equal(result.status, 0, result.stderr);
	const style = box.read(STYLE);
	assert.ok(style.includes('.keyviz-key, .keyviz-key:hover,\n.keyviz-key:focus { a: 1 }'), style);
	// A name that only starts like a class of the legend is another class.
	assert.ok(style.includes('.keyviz-legend-wide { a: 2 }'), style);
	// The steps of an animation are not selectors to filter.
	assert.ok(style.includes('.keyviz-legend { a: 3 }'), style);
	assert.ok(!style.includes('a: 4'), style);
});
