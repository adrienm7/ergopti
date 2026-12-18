// tools/test/test-keyviz-boundary.cjs

/**
 * ==============================================================================
 * MODULE: Keyviz Package Boundary
 * DESCRIPTION:
 * @ergopti/keyviz (the paths manifest's `keyviz` folder) is consumed like an external package
 * (maintainer, 2026-12-17): the site, the Lab and the app WebViews import it
 * by its name and its declared entries only, and the package imports nothing
 * of the repository. This gate refuses both kinds of crossing, and pins the
 * ISO Enter outline the package draws to the one of the layout editor's board
 * (key_shape.js of the shared web UI), the two copies a self-contained package forces.
 *
 * FEATURES & RATIONALE:
 * 1. Inside: every import and dynamic import of the package's sources and
 *    tests is relative and stays in the package, or names a node: builtin.
 * 2. Outside: a specifier naming @ergopti/keyviz is the package or one of the
 *    subpaths its `exports` declares; a path into the package's folder is refused.
 * 3. The scan is proved able to fail: planted crossings are refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const PACKAGE_REL = repoPaths.rel('keyviz');
const PACKAGE = path.join(ROOT, PACKAGE_REL);
const manifest = JSON.parse(fs.readFileSync(path.join(PACKAGE, 'package.json'), 'utf8'));
const NAME = manifest.name;
const ENTRIES = new Set(
	Object.keys(manifest.exports).map((key) => (key === '.' ? NAME : `${NAME}/${key.slice(2)}`))
);
const OUTSIDE_ROOTS = ['site', 'lab.ui', 'tools'].map((id) => path.join(ROOT, repoPaths.rel(id)));
const SOURCE = /\.(?:js|mjs|cjs|ts|svelte)$/;
const SKIPPED = /node_modules|_generated|\.site-static|[\\/]build[\\/]/;
// import … from 'x', import 'x', export … from 'x', import('x'), require('x').
const SPECIFIER =
	/(?:\bimport\s*(?:[\w*{}\s,$]+\s*from\s*)?|\bexport\s*[\w*{}\s,$]*\s*from\s*|\bimport\s*\(\s*|\brequire\s*\(\s*)(['"`])([^'"`]+)\1/g;

/** Every source file under a folder. */
function sources(directory) {
	const out = [];
	for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
		const full = path.join(directory, entry.name);
		if (SKIPPED.test(full)) continue;
		if (entry.isDirectory()) out.push(...sources(full));
		else if (SOURCE.test(entry.name)) out.push(full);
	}
	return out;
}

/** The module specifiers a source text imports. */
function specifiers(text) {
	return [...text.matchAll(SPECIFIER)].map((match) => match[2]);
}

/**
 * The crossings of one file inside the package.
 * @param {string} file - Absolute path.
 * @param {string} text - Its content.
 * @returns {string[]}
 */
function insideProblems(file, text) {
	const problems = [];
	for (const spec of specifiers(text)) {
		if (spec.startsWith('node:')) continue;
		if (!spec.startsWith('.')) {
			problems.push(`${path.relative(ROOT, file)} imports « ${spec} », outside the package`);
			continue;
		}
		const target = path.resolve(path.dirname(file), spec);
		if (!target.startsWith(PACKAGE + path.sep))
			problems.push(`${path.relative(ROOT, file)} reaches « ${spec} », outside the package`);
	}
	return problems;
}

/**
 * The crossings of one file outside the package.
 * @param {string} file - Absolute path.
 * @param {string} text - Its content.
 * @returns {string[]}
 */
function outsideProblems(file, text) {
	const problems = [];
	const rel = path.relative(ROOT, file).split(path.sep).join('/');
	for (const spec of specifiers(text)) {
		if (spec === NAME || spec.startsWith(NAME + '/')) {
			if (!ENTRIES.has(spec)) problems.push(`${rel} imports « ${spec} », not an entry of ${NAME}`);
			continue;
		}
		const resolved = spec.startsWith('.')
			? path.resolve(path.dirname(file), spec)
			: path.resolve(ROOT, spec);
		if (resolved.startsWith(PACKAGE + path.sep) || spec.includes(PACKAGE_REL + '/'))
			problems.push(`${rel} reaches into the package through « ${spec} »: import ${NAME}`);
	}
	return problems;
}

// Planted crossings: the scan can fail.
const fakeInside = path.join(PACKAGE, 'src', 'probe.js');
assert.ok(insideProblems(fakeInside, "import x from '#lib/thing.js';").length, 'a package alias');
const hop = '../'.repeat(3);
assert.ok(insideProblems(fakeInside, `import x from '${hop}lib/x.js';`).length, 'a hop out');
assert.ok(insideProblems(fakeInside, "const x = await import('svelte');").length, 'a bare import');
assert.deepEqual(
	insideProblems(fakeInside, "import { a } from './a.js';\nimport fs from 'node:fs';"),
	[]
);
const fakeOutside = path.join(ROOT, repoPaths.rel('site'), 'lib', 'probe.js');
assert.ok(
	outsideProblems(fakeOutside, `import x from '${NAME}/src/render.js';`).length,
	'a private file'
);
assert.ok(
	outsideProblems(fakeOutside, `import x from '${hop}${PACKAGE_REL}/src/index.js';`).length,
	'a relative path into the package'
);
assert.deepEqual(
	outsideProblems(
		fakeOutside,
		`import { renderSvg } from '${NAME}';\nimport '${NAME}/keyviz.css';`
	),
	[]
);

const problems = [];
const inside = sources(path.join(PACKAGE, 'src')).concat(sources(path.join(PACKAGE, 'tests')));
assert.ok(inside.length >= 10, 'the package sources are found');
for (const file of inside) problems.push(...insideProblems(file, fs.readFileSync(file, 'utf8')));
let consumers = 0;
for (const root of OUTSIDE_ROOTS)
	for (const file of sources(root)) {
		const text = fs.readFileSync(file, 'utf8');
		if (text.includes(NAME)) consumers++;
		problems.push(...outsideProblems(file, text));
	}
assert.ok(consumers > 0, `no consumer of ${NAME} found: the outside scan is blind`);
assert.deepEqual(problems, [], problems.join('\n'));

// The package's ISO Enter outline is the layout editor's, for the same key.
(async () => {
	const { lPath, getGeometry } = await import(NAME);
	const context = vm.createContext({});
	vm.runInContext(
		fs.readFileSync(path.join(ROOT, repoPaths.rel('lab.ui'), 'key_shape.js'), 'utf8'),
		context
	);
	const editor = vm.runInContext('KEY_SHAPE', context);
	const enter = getGeometry('iso').keys.find((key) => key.code === 'Enter');
	const drawing = { gap: 0.1, radius: 0.12 };
	const ours = lPath(enter, drawing);
	const theirs = editor.lPath(
		{
			col: enter.x,
			width: enter.w,
			height: enter.h,
			bottom_col: enter.bottom.x,
			bottom_width: enter.bottom.w
		},
		drawing
	);
	assert.equal(ours.d, theirs.d, 'the ISO Enter outline matches the layout editor board');
	console.log(
		`[OK] ${NAME}: ${inside.length} package file(s) import nothing outside it, ${consumers} consumer(s) use its entries only, one ISO Enter outline.`
	);
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
