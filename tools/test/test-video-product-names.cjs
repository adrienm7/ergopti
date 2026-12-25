// tools/test/test-video-product-names.cjs

/**
 * ==============================================================================
 * MODULE: Video Product Names Gate
 * DESCRIPTION:
 * The promotional film shows the application's name on screen and in its file
 * names; every one of them comes from manifest/products.json, so a product
 * rename renames the film too (maintainer decision, 2026-12-20). No file of the
 * video app may type a current or former display name of the app or the Lab:
 * the scenes read them from the prepared driver data, the scripts from
 * `#products`. The self-tests plant each case, then the real app must pass,
 * and the data step must carry the current name.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');

const VIDEO_REL = repoPaths.rel('video');

/** Text files of the app the gate reads; renders and lockfiles name nothing. */
const TEXT_FILE = /\.(ts|tsx|mjs|cjs|js|json|md|ps1|toml|css)$/;
const SKIPPED = new Set(['package-lock.json']);

/** Every display name the film must not type, current and former. */
const NAMES = products
	.spellings()
	.filter((s) => s.kind === 'app.display' || s.kind === 'lab.display')
	.map((s) => s.literal);

/**
 * Lists the display names a text types, as whole words.
 * @param {string} text
 * @param {string[]} [names]
 * @returns {string[]} The names found.
 */
function typedNames(text, names = NAMES) {
	return names.filter((name) => {
		const escaped = name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
		return new RegExp(`(?<![A-Za-z0-9_])${escaped}(?![A-Za-z0-9_])`).test(text);
	});
}

// Self-tests: a typed name is found, a derived one and a slug are not.
const planted = ['Alpha', 'Alpha+', 'Alpha Lab'];
assert.deepEqual(typedNames('<span>Alpha+</span>', planted), ['Alpha', 'Alpha+']);
assert.deepEqual(typedNames('chapter="Alpha Lab"', planted), ['Alpha', 'Alpha Lab']);
assert.deepEqual(typedNames('title={`${PRODUCT.name} in real life.`}', planted), []);
assert.deepEqual(typedNames("import '../alpha.css'; // Alphabet", planted), []);
assert.ok(NAMES.length >= 2, `manifest/products.json lost its display names: ${NAMES}`);

// The real app types none of them.
const problems = [];
for (const rel of gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z', '--', VIDEO_REL])) {
	if (!TEXT_FILE.test(rel) || SKIPPED.has(path.posix.basename(rel))) continue;
	const text = fs.readFileSync(path.join(repoPaths.REPO_ROOT, rel), 'utf8');
	for (const name of typedNames(text))
		problems.push(`${rel}: types « ${name} »; read it from manifest/products.json`);
}
assert.deepEqual(problems, [], `video product names:\n  ${problems.join('\n  ')}`);

// The data step hands the scenes the current name and route.
const prepare = fs.readFileSync(
	repoPaths.abs('video', 'src', 'common', 'scripts', 'prepare.mjs'),
	'utf8'
);
assert.match(prepare, /name: products\.name\('app', 'display'\)/);
assert.match(prepare, /route: products\.name\('app', 'route'\)/);
console.log(`video product names: ok (${NAMES.length} names refused)`);
