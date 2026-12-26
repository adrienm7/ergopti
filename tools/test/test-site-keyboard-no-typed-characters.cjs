// tools/test/test-site-keyboard-no-typed-characters.cjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Without Hand-Typed Characters
 * DESCRIPTION:
 * The site's keyboards take every character from a .keylayout (maintainer,
 * 2026-12-17): the hand-kept JSON that spelled each key and dead key, and
 * drifted from the layout, is gone. This gate refuses a layout character typed
 * by hand in the site's keyboard data and customization and in the package's
 * geometries, and refuses the retired data folder and display patch.
 *
 * FEATURES & RATIONALE:
 * 1. A layout character is what a key types: a string literal of one or two
 *    code points that is not plain ASCII letters or digits (« é », « ★ »,
 *    « ^ », « ¨ ») or a property key spelled with one. Words (labels, codes,
 *    legend ids) pass; template literals that format data pass.
 * 2. Admitted with a reason: the package's functional legend table and its
 *    accent table, which spell symbols that are not layout characters.
 * 3. The detector is proved able to fail on planted characters.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('acorn');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SITE_LIB = repoPaths.rel('site.lib');
const KEYVIZ = repoPaths.rel('keyviz');

// The data and customization the site's keyboards are drawn with.
const SCANNED = [
	`${SITE_LIB}/keyboard/referenceLayouts.js`,
	`${SITE_LIB}/server/layout-keys.server.js`,
	`${KEYVIZ}/src/common/geometry.js`,
	`${KEYVIZ}/src/common/keycodes.js`,
	`${KEYVIZ}/src/common/view_model.js`,
	`${KEYVIZ}/src/common/render.js`,
	...fs
		.readdirSync(path.join(ROOT, KEYVIZ, 'src', 'common', 'geometries'))
		.map((name) => `${KEYVIZ}/src/common/geometries/${name}`)
];
const ADMITTED = new Map([
	[`${KEYVIZ}/src/common/legends.js`, 'the symbols of keys that type no character, one table'],
	[
		`${KEYVIZ}/src/common/text.js`,
		'the spacing accent of each combining mark and the stand-ins of spaces'
	]
]);
// The retired hand-kept data must not come back.
const RETIRED = [
	`${repoPaths.rel('layouts')}/visualisation`,
	`${SITE_LIB}/keyboard/data/ergopti_display_patch.json`,
	`${SITE_LIB}/keyboard/data/getKeyboardData.js`
];

const STRING_METHODS = new Set([
	'split',
	'join',
	'startsWith',
	'endsWith',
	'includes',
	'indexOf',
	'replace',
	'replaceAll',
	'trim'
]);

/** Whether a string is a hand-typed layout character. */
function isLayoutCharacter(value) {
	const points = Array.from(value);
	return (
		points.length >= 1 &&
		points.length <= 2 &&
		!/^[A-Za-z0-9 ]+$/.test(value) &&
		value.trim() !== ''
	);
}

/**
 * The hand-typed layout characters of a module's source.
 * @param {string} text - The source.
 * @returns {string[]} One entry per refused literal.
 */
function typedCharacters(text) {
	const found = [];
	const ast = parse(text, { ecmaVersion: 'latest', sourceType: 'module', locations: true });
	const visit = (node, parent) => {
		if (!node || typeof node.type !== 'string') return;
		if (
			node.type === 'Literal' &&
			typeof node.value === 'string' &&
			isLayoutCharacter(node.value)
		) {
			// An import specifier is a path and a string method's argument a
			// separator of the code, never a character a key types.
			const operand =
				parent &&
				parent.type === 'CallExpression' &&
				parent.callee.type === 'MemberExpression' &&
				STRING_METHODS.has(parent.callee.property.name);
			if (!(parent && /Import|Export/.test(parent.type)) && !operand)
				found.push(`line ${node.loc.start.line}: « ${node.value} »`);
		}
		for (const key of Object.keys(node)) {
			if (key === 'loc') continue;
			const child = node[key];
			if (Array.isArray(child)) for (const item of child) visit(item, node);
			else if (child && typeof child.type === 'string') visit(child, node);
		}
	};
	visit(ast, null);
	return found;
}

// Planted characters: the detector can fail.
assert.ok(typedCharacters("const a = { KeyA: 'é' };").length === 1, 'a typed letter');
assert.ok(typedCharacters("const a = { '★': 'KeyC' };").length === 1, 'a character as a key');
assert.ok(typedCharacters("const a = ['^', '\\u00A8'];").length === 2, 'accents, escaped or not');
assert.deepEqual(
	typedCharacters(
		"const a = { KeyA: 'KeyQ', legend: 'shift', d: 'x' }; b.split(':'); c.join('; ');"
	),
	[]
);

const problems = [];
for (const rel of SCANNED) {
	if (ADMITTED.has(rel)) continue;
	const found = typedCharacters(fs.readFileSync(path.join(ROOT, rel), 'utf8'));
	for (const entry of found) problems.push(`${rel} ${entry}`);
}
for (const rel of ADMITTED.keys())
	assert.ok(fs.existsSync(path.join(ROOT, rel)), `admitted file ${rel} is gone: drop its entry`);
for (const rel of RETIRED)
	if (fs.existsSync(path.join(ROOT, rel)))
		problems.push(`${rel} is retired: draw from a .keylayout`);
assert.deepEqual(
	problems,
	[],
	`hand-typed layout characters in the site keyboard data:\n${problems.join('\n')}`
);
console.log(
	`[OK] ${SCANNED.length} site keyboard file(s) type no layout character by hand; ${ADMITTED.size} admitted symbol table(s).`
);
