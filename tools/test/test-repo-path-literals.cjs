// tools/test/test-repo-path-literals.cjs

/**
 * ==============================================================================
 * MODULE: Repository Path Literal Gate
 * DESCRIPTION:
 * Every repository path is defined once, in manifest/paths.json (restructure
 * plan section 1.5). This gate refuses every literal
 * spelling of a root or an anchor elsewhere:
 *   slash      {ergoptia.windows}, ./{tools.test}
 *   backslash  {ergoptia.windows}
 *   piecewise  the folder names as separate arguments, after a root or not
 *   hop        a ../ chain, a '..' argument run, parents[N] or nested dirname
 *              that climbs above the root folder holding the file
 *   rooted     "$ROOT/{tools.test}", `${root}/{tools.test}`: a path after the
 *              repository's own folder, as a variable
 *   held       a path below any other folder: an application's bundle, a planted clone
 *   escaped    the same with escaped slashes, in a regular expression
 * There is no ledger: the last of the 9,494 went in December 2026. Exempt: the
 * manifest, generated outputs ({tools.build}/generators/generators.cjs), the manifest's
 * literal_holders and history globs, lockfiles and the Claude skill mirror.
 * Three structurally required lines are not counted: a file's first-line header
 * naming its own path (after a shebang), which the convention lint demands, a
 * workflow or action step's `uses: ./…` and the `paths` of a workflow's triggers,
 * which GitHub reads only as literal paths.
 *
 * USAGE: node <this file> [--self-test]
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const repoPaths = require('../lib/repo-paths.cjs');
const { runZeroGate } = require('../lib/quality/zero_gate.cjs');
const { makeFinder, tally } = require('../lib/path-literals/hits.cjs');
const { EXEMPT_GLOBS, exemptFiles, find } = require('../lib/path-literals/scope.cjs');
const { parents, parts, up } = require('./lib/path_spellings.cjs');

const count = (rel, text) => tally(find(rel, text));

/**
 * A counter of other values, for a tool that asks about some roots only.
 * @param {string[]} values The folders to look for, POSIX.
 * @param {string[]} roots The root folders that bound a hop.
 * @param {string[]} independent Folders with their own module roots (packages).
 * @returns {(rel: string, text: string) => Record<string, number>} Counts per kind.
 */
function makeCounter(values, roots, independent) {
	const finder = makeFinder(values, roots, independent);
	return (rel, text) => tally(finder(rel, text));
}

function selfTest() {
	// Planted in a file two folders below the tools root: one literal per kind.
	const windows = repoPaths.rel('ergoptia.windows');
	const planted = [
		`const a = '${windows}/x.ahk';`,
		`const b = "${windows.replaceAll('/', '\\\\')}";`,
		`const c = path.join(ROOT, ${parts('{ergoptia}')});`,
		`const d = require('${up(3)}static/x');`,
		`const e = path.join(__dirname, ${parts(up(3))});`,
		`f = Path(__file__)${parents(5)}`,
		repoPaths.expand("const g = 'node ./{tools.test}/x.cjs';"),
		`const h = path.join(REPO_ROOT, ${parts('{docs}')});`,
		`const i = \`\${root}/${repoPaths.rel('tools.test')}/x.cjs\`;`
	].join('\n');
	const counts = count(repoPaths.expand('{tools.test}/zz/planted.cjs'), planted);
	assert.deepEqual(
		counts,
		{ slash: 2, backslash: 1, piecewise: 2, hop: 3, rooted: 1 },
		JSON.stringify(counts)
	);
	// Module paths inside one root and foreign folders are not repository paths.
	const clean = [
		'#Include ..\\..\\lib\\x.ahk',
		"const z = 'node_modules/@sveltejs/kit/src/core';",
		'see https://github.com/owner/repo/tree/dev/docs/x'
	].join('\n');
	assert.deepEqual(count(repoPaths.expand('{ergoptia.windows}/a/b/c.ahk'), clean), {});
	// A folder of an older release counts only after the repository's own folder.
	const older = "'static/x.css', './src/error.ts', `${file}/src/x`";
	assert.deepEqual(count('zz.cjs', older), {});
	const rooted = `path.join(ROOT, ${parts('static/x')}), \`\${ROOT}/${'src'}/x\``;
	assert.deepEqual(count('zz.cjs', rooted), { piecewise: 1, rooted: 1 });
	// The first-line header naming the file itself is required, after a shebang
	// too; a header naming another file, or the same line further down, counts.
	// The planted paths are built from the manifest, so this file holds none.
	const ci = (name) => repoPaths.rel('tools.ci', name);
	const test = (name) => repoPaths.rel('tools.test', name);
	assert.deepEqual(count(ci('zz.sh'), `#!/usr/bin/env bash\n# ${ci('zz.sh')}\n`), {});
	const swift = `// swift-tools-version: 6.0\n// ${ci('zz.swift')}\n`;
	assert.deepEqual(count(ci('zz.swift'), swift), {});
	assert.deepEqual(count(test('zz.cjs'), `// ${test('zz.cjs')}\n`), {});
	assert.deepEqual(count(test('zz.cjs'), `// ${test('other.cjs')}\n`), { slash: 1 });
	assert.deepEqual(count(test('zz.cjs'), `'use strict';\n// ${test('zz.cjs')}\n`), { slash: 1 });
	// The header of a Lua file is a documentation comment.
	assert.deepEqual(count(test('zz.lua'), `--- ${test('zz.lua')}\n`), {});
	// A stylesheet's header is a block comment.
	assert.deepEqual(count(test('zz.css'), `/* ${test('zz.css')} */\n`), {});
	assert.deepEqual(count(test('zz.css'), `/* ${test('other.css')} */\n`), { slash: 1 });
	// A workflow or action step's local `uses:` is GitHub's literal; anywhere
	// else, or as a run line, it counts.
	const action = repoPaths.rel('github', 'actions', 'zz');
	const workflow = repoPaths.rel('github.workflows', 'zz.yml');
	const uses = `      - uses: ./${action}\n        uses: ./${workflow}\n`;
	assert.deepEqual(count(workflow, uses), {});
	assert.deepEqual(count(`${action}/action.yml`, uses), {});
	assert.deepEqual(count(test('zz.cjs'), uses), { slash: 2 });
	assert.deepEqual(count(workflow, `        run: node ${ci('zz.cjs')}\n`), { slash: 1 });
}

if (require.main === module)
	runZeroGate({
		name: 'repo-path literals',
		hint: `read each from ${repoPaths.MANIFEST_REL} (${repoPaths.rel('docs.tooling', 'repo-paths.md')} shows the reader of each language)`,
		exemptGlobs: EXEMPT_GLOBS,
		exemptFiles: exemptFiles(),
		find,
		selfTest
	});

module.exports = { makeCounter, count };
