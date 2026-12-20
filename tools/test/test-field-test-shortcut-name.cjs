// tools/test/test-field-test-shortcut-name.cjs

/**
 * ==============================================================================
 * MODULE: Field Test Shortcut Name Gate
 * DESCRIPTION:
 * The macOS field run runs a Shortcuts shortcut named after the app,
 * « <app display name> Field Test » (maintainer decision 2026-12-20), so a
 * product rename (rename-product.cjs, the maintainer tool) renames it with no edit:
 * 1. no tracked source or data file types a product display name before
 *    « Field Test »; the field run declarations write {@app} Field Test;
 * 2. the macOS check derives the name from the generated product names;
 * 3. the field report summary (field-todo-summary.py, a dev tool), which renders
 *    the coverage texts on all three OS, fills the placeholder with the
 *    current display name.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/products.cjs');
const { gitPaths } = require('../lib/git-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SELF = path.relative(ROOT, __filename).split(path.sep).join('/');
const SUFFIX = 'Field Test';

/**
 * The one anchor id ending with a role suffix, found by role so no product
 * name is typed here.
 * @param {string} suffix The role, such as .macos.
 * @returns {string}
 */
function anchorByRole(suffix) {
	const found = Object.keys(repoPaths.manifest.anchors).filter((id) => id.endsWith(suffix));
	assert.equal(found.length, 1, `exactly one ${suffix} anchor`);
	return found[0];
}

/** Every display name a product has, current or former. */
function displayNames() {
	const names = new Set();
	for (const product of Object.values(products.manifest.products)) {
		if (!product || typeof product !== 'object' || !product.current) continue;
		for (const field of ['display', 'display_plus'])
			if (product.current[field]) names.add(product.current[field]);
		for (const former of product.former || [])
			if (former && typeof former === 'object' && former.display) names.add(former.display);
	}
	assert.ok(names.size >= 3, 'the products manifest names its products');
	return [...names];
}

const escapeRegExp = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const TYPED = new RegExp(
	`(?:${displayNames()
		.sort((a, b) => b.length - a.length)
		.map(escapeRegExp)
		.join('|')})\\s+${SUFFIX}`,
	'u'
);

/**
 * The files that type a product name before « Field Test ».
 * @param {Record<string, string>} texts File texts by repository path.
 * @returns {string[]}
 */
function typedNames(texts) {
	return Object.keys(texts).filter((rel) => TYPED.test(texts[rel]));
}

// The check itself refuses a typed name and admits the placeholder.
const app = products.name('app', 'display');
const layout = products.manifest.products.layout.current.display;
assert.deepEqual(
	typedNames({
		'a.json': `"named ${app} ${SUFFIX}"`,
		'b.json': `"named ${layout} ${SUFFIX}"`,
		'c.json': `"named {@app} ${SUFFIX}"`
	}),
	['a.json', 'b.json']
);

// 1. No tracked source or data file types the name.
const scanned = gitPaths(ROOT, [
	'ls-files',
	'-z',
	'--',
	repoPaths.rel('site_static'),
	// The app folder, the parent of its shared tree.
	path.posix.dirname(repoPaths.rel('ergoptia.shared')),
	repoPaths.rel('tools')
]).filter((rel) => rel !== SELF && /\.(?:json|lua|ahk|py|cjs|js|mjs|sh|ps1|swift|toml)$/.test(rel));
assert.ok(scanned.length > 1000, 'the sources were listed');
const texts = {};
for (const rel of scanned) texts[rel] = fs.readFileSync(path.join(ROOT, rel), 'utf8');
assert.deepEqual(
	typedNames(texts),
	[],
	`write {@app} ${SUFFIX} (or derive it from the product names), never a typed product name`
);

const macos = anchorByRole('.macos');
for (const rel of [
	repoPaths.rel(macos, 'diagnostics/data/field_run.json'),
	repoPaths.rel(macos, 'diagnostics/data/field_todo_coverage.json')
])
	assert.ok(texts[rel].includes(`{@app} ${SUFFIX}`), `${rel} names the shortcut {@app} ${SUFFIX}`);

// 2. The macOS check derives the name it runs.
const check = texts[repoPaths.rel(macos, 'diagnostics/engine/field_check/apple_shortcuts.lua')];
assert.match(
	check,
	/M\.TEST_SHORTCUT = require\("core\.text\.engine\.identifiers"\)\.product_names\.app \.\. " Field Test"/,
	'the macOS field check derives the shortcut name from the product names'
);

// 3. The summary every OS renders fills the placeholder.
const doc = spawnSync(
	'python3',
	[repoPaths.abs('tools', 'dev', 'field-todo-summary.py'), '--doc'],
	{
		cwd: ROOT,
		encoding: 'utf8',
		env: { ...process.env, PYTHONDONTWRITEBYTECODE: '1' }
	}
);
assert.equal(doc.status, 0, doc.stderr);
assert.ok(doc.stdout.includes(`${app} ${SUFFIX}`), `the summary names « ${app} ${SUFFIX} »`);
assert.ok(!doc.stdout.includes('{@'), 'the summary fills every product placeholder');

console.log(`field test shortcut name: OK (${scanned.length} files, « ${app} ${SUFFIX} »)`);
