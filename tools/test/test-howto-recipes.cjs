// tools/test/test-howto-recipes.cjs

/**
 * ==============================================================================
 * MODULE: How-to Recipes Gate
 * DESCRIPTION:
 * Keeps the how-to recipes true to the tree: a recipe that names a moved file or a
 * renamed npm script sends a contributor nowhere, and nothing else fails.
 * 1. Every recipe is listed in their README.md, and every listed link
 *    is a recipe.
 * 2. Every repository path a recipe spells in code (`<root>/...`
 *    under a root of ROOTS) exists; a path with a placeholder (`<id>`) is checked up to
 *    its first placeholder.
 * 3. Every `npm run <script>` a recipe spells is a script of the root
 *    package.json, and every relative Markdown link resolves.
 * The checker is pure and proven against a planted recipe first.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const HOWTO_REL = repoPaths.rel('docs', 'howto');
// A folder no package group holds, for the planted recipe.
const ABSENT_PACKAGE = repoPaths.rel('packages', 'a');
const INDEX = 'README.md';
const ROOTS = Object.freeze([
	'apps/',
	repoPaths.expand('{packages}/'),
	repoPaths.expand('{tools}/'),
	repoPaths.expand('{docs}/'),
	repoPaths.expand('{github}/'),
	'manifest/'
]);

/**
 * Lists the problems of one recipe.
 * @param {string} rel The recipe's repository path.
 * @param {string} text Its content.
 * @param {{exists: (rel: string) => boolean, scripts: Set<string>}} tree The tree.
 * @returns {string[]} The problems.
 */
function checkRecipe(rel, text, tree) {
	const problems = [];
	for (const [, code] of text.matchAll(/`([^`\n]+)`/g)) {
		for (const [, script] of code.matchAll(/\bnpm run ([a-z0-9:_-]+)/g))
			if (!tree.scripts.has(script))
				problems.push(`${rel}: npm script « ${script} » does not exist`);
		for (const token of code.split(/\s+/)) {
			if (!ROOTS.some((r) => token.startsWith(r))) continue;
			const clean = token.replace(/[),.;:]+$/, '');
			const cut = clean.search(/[<*]/);
			// A placeholder or a glob is checked up to the folder that holds it.
			const dir =
				cut === -1 ? clean.replace(/\/$/, '') : clean.slice(0, clean.lastIndexOf('/', cut));
			if (!tree.exists(dir)) problems.push(`${rel}: path « ${token} » does not exist`);
		}
	}
	for (const [, link] of text.matchAll(/\]\(([^)#\s]+)(?:#[^)]*)?\)/g)) {
		if (/^[a-z]+:/.test(link)) continue;
		const target = path.posix.normalize(path.posix.join(path.posix.dirname(rel), link));
		if (!tree.exists(target)) problems.push(`${rel}: link « ${link} » does not resolve`);
	}
	return problems;
}

const planted = checkRecipe(
	`${HOWTO_REL}/x.md`,
	`Run \`npm run no-such-script\` on \`${repoPaths.rel('tools', 'no', 'such.cjs')}\`, see [x](missing.md).`,
	{ exists: () => false, scripts: new Set() }
);
assert.equal(planted.length, 3, planted.join('\n'));
assert.deepEqual(
	checkRecipe(`${HOWTO_REL}/x.md`, `Edit \`${ABSENT_PACKAGE}/<id>/b.toml\`.`, {
		exists: (rel) => rel === ABSENT_PACKAGE,
		scripts: new Set()
	}),
	[]
);

const scripts = new Set(
	Object.keys(JSON.parse(fs.readFileSync(path.join(ROOT, 'package.json'), 'utf8')).scripts)
);
const tree = { exists: (rel) => fs.existsSync(path.join(ROOT, rel)), scripts };
const dir = path.join(ROOT, HOWTO_REL);
const recipes = fs
	.readdirSync(dir)
	.filter((name) => name.endsWith('.md') && name !== INDEX)
	.sort();
assert.ok(recipes.length >= 4, `only ${recipes.length} recipe(s) in ${HOWTO_REL}`);
const index = fs.readFileSync(path.join(dir, INDEX), 'utf8');
const listed = [...index.matchAll(/\]\(([a-z0-9-]+\.md)\)/g)].map((match) => match[1]).sort();
const failures = [];
if (JSON.stringify(listed) !== JSON.stringify(recipes))
	failures.push(
		`${HOWTO_REL}/${INDEX} must list exactly ${recipes.join(', ')} (lists ${listed.join(', ')})`
	);
for (const name of [INDEX, ...recipes]) {
	const rel = `${HOWTO_REL}/${name}`;
	failures.push(...checkRecipe(rel, fs.readFileSync(path.join(ROOT, rel), 'utf8'), tree));
}

if (failures.length > 0) {
	for (const failure of failures) console.error(`FAIL ${failure}`);
	process.exit(1);
}
console.log(`how-to recipes: ok (${recipes.length} recipes, every path and npm script exists)`);
