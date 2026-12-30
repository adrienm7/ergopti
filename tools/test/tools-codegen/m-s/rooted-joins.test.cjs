// tools/test/tools-codegen/m-s/rooted-joins.test.cjs

/**
 * ==============================================================================
 * MODULE: Rooted Joins Test
 * DESCRIPTION:
 * The joins of the root that a converted JavaScript source is left with become
 * absolute reads, only where both give the same path, and the loads that nothing
 * uses any more go with them.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { run } = require('../helpers/path-codemod-fixture.cjs');

const REL = 'kit/test/a.cjs';
const HEAD = "'use strict';\n\n";
const PATH = "const path = require('node:path');\n";
const READER = "const P = require('#paths');\n";
const ROOT = "const ROOT = path.resolve(__dirname, '..', '..');\n";

/** The converted text of a source, without its directive. */
const converted = (body) => {
	const { text } = run(REL, HEAD + body);
	assert.ok(text.startsWith(HEAD), text);
	return text.slice(HEAD.length);
};

/** A text as a pattern of itself. */
const exactly = (text) => new RegExp(text.replace(/[\\^$.*+?()[\]{}|]/g, String.raw`\$&`));

test('a join of the root is an absolute read, and the loads it was the last to use go', () => {
	assert.equal(
		converted(`${PATH}${READER}${ROOT}f(path.join(ROOT, 'kit/test/x.cjs'));\n`),
		`${READER}f(P.abs('tools.test', 'x.cjs'));\n`
	);
	assert.equal(
		converted(`${PATH}${READER}\n/** The root. */\n${ROOT}f(path.resolve(ROOT, 'kit/test'));\n`),
		`${READER}\nf(P.abs('tools.test'));\n`
	);
});

test('the reader is known by its file as by its import', () => {
	const file = "const P = require('../lib/repo-paths.cjs');\n";
	assert.equal(
		converted(`${PATH}${file}${ROOT}f(path.join(ROOT, 'kit/test/x.cjs'));\n`),
		`${file}f(P.abs('tools.test', 'x.cjs'));\n`
	);
});

test('the parts after the folder follow it, and a resolve keeps those that may restart it', () => {
	assert.equal(
		converted(`${PATH}${READER}${ROOT}f(path.join(ROOT, 'kit/test/x', name, 'y'));\n`),
		`${READER}f(P.abs('tools.test', 'x', name, 'y'));\n`
	);
	assert.match(
		converted(`${PATH}${READER}${ROOT}f(path.resolve(ROOT, 'kit/test/x', name));\n`),
		exactly("f(path.resolve(ROOT, P.expand('{tools.test}/x'), name));")
	);
});

test('what is still used stays loaded', () => {
	assert.equal(
		converted(`${PATH}${READER}${ROOT}f(path.join(ROOT, 'kit/test/x'), path.sep, ROOT);\n`),
		`${PATH}${READER}const ROOT = P.REPO_ROOT;\nf(P.abs('tools.test', 'x'), path.sep, ROOT);\n`
	);
});

test('a root a function may replace, or another folder, is no root', () => {
	for (const body of [
		`${ROOT}const g = (ROOT) => path.join(ROOT, 'kit/test/x');\n`,
		`const ROOT = fs.mkdtempSync('x');\ng(path.join(ROOT, 'kit/test/x'));\n`,
		`const ROOT = path.resolve(__dirname, '..');\ng(path.join(ROOT, 'kit/test/x'));\n`
	])
		assert.match(
			converted(PATH + READER + body),
			exactly("path.join(ROOT, P.expand('{tools.test}/x'))"),
			body
		);
});

test('a source that only joined the root loads the absolute read alone', () => {
	assert.match(
		converted(`${PATH}${ROOT}f(path.join(ROOT, 'kit/test/x'));\n`),
		new RegExp(
			String.raw`^const \{ abs: repoAbs \} = require\('[^']+'\);\n${exactly("f(repoAbs('tools.test', 'x'));").source}\n$`
		)
	);
});

test('the root is taken with the other members of the reader', () => {
	const uses = "f(ROOT, path.join(ROOT, 'kit/test/x'));\n";
	assert.match(
		converted(`${PATH}${ROOT}${uses}`),
		new RegExp(
			String.raw`^const \{ REPO_ROOT: ROOT, abs: repoAbs \} = require\('[^']+'\);\n${exactly("f(ROOT, repoAbs('tools.test', 'x'));").source}\n$`
		)
	);
	assert.match(
		converted(`${PATH}/** Documented. */\n${ROOT}${uses}`),
		/\/\*\* Documented\. \*\/\nconst ROOT = require\('[^']+'\)\.REPO_ROOT;\n/
	);
});

test('a load stands beside the modules of Node when a comment documents the first statement', () => {
	const first = '// First of all.\nisolate();\n';
	assert.match(
		converted(`${first}${PATH}f('kit/test/x');\n`),
		/^\/\/ First of all\.\nisolate\(\);\nconst path = [^\n]*\nconst \{ expand: repoPath \} = [^\n]*\nf\(/
	);
	assert.match(
		converted(`// First of all.\nisolate('kit/test/x');\n${PATH}`),
		/^const \{ expand: repoPath \} = [^\n]*\n\n\/\/ First of all\.\n/,
		'never after its first use'
	);
});
