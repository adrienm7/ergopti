// tools/test/tools-codegen/a-g/derive-repo-paths-readers.test.cjs

/**
 * ==============================================================================
 * MODULE: Repository Path Codemod, Readers And Facts
 * DESCRIPTION:
 * What the codemod needs beside a literal: the line that loads the reader of a
 * script, the data whose loader expands the ids, and the paths that stay
 * because they state a fact.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { IDS, ROOTS, find, lib, run } = require('../helpers/path-codemod-fixture.cjs');
const { globToRegExp, scannedFiles } = require('../../../lib/quality/literal-ratchet.cjs');
const { makeFinder, tally } = lib('hits.cjs');
const { DECLARED, withoutHistory } = lib('history.cjs');
const { exemptFiles, find: findHere } = lib('scope.cjs');

// ===========================
// ===========================
// ======= 1/ Loaders =======
// ===========================
// ===========================

test('the line that loads the reader is not written with what it loads', () => {
	const load = '\t. "$R/kit/lib/_generated/paths.env"\n';
	const { text, left } = run('prog/a.sh', `f\n${load}g "$R/kit/test/x"\n`);
	assert.equal(text, `f\n${load}g "$R/\${P_TOOLS_TEST}/x"\n`);
	assert.match(left[0].reason, /before this line/);
});

test('a script without its reader, and a module path being built, are left', () => {
	assert.match(run('kit/a.sh', 'cat kit/test/x').reasons[0], /does not load its path reader/);
	assert.match(run('kit/a.ps1', "F 'kit/test/x'").reasons[0], /does not load its path reader/);
	const early = 'package.path = r .. "/prog/app/?.lua;" .. package.path';
	assert.match(run('prog/app/tests/a.lua', early).reasons[0], /does not load its path reader/);
});

test('a Lua script gets the ids beside the manifest, where it knows its root', () => {
	const load = (root) =>
		`local path_ids = dofile(${root} .. "/manifest/_generated/paths.lua").ids\n`;
	const path = (root, tail) => `package.path = ${root} .. "/kit/test/?.lua;"${tail}\n`;
	const read = (root, tail) =>
		`package.path = ${root} .. "/" .. path_ids["tools.test"] .. "/?.lua;"${tail}\n`;
	const tail = '\n\t.. package.path';
	for (const [before, root, loaded] of [
		['local root = assert(arg[1])\n', 'root', (l) => `local root = assert(arg[1])\n${l}`],
		['f()\n', 'config.repo', (l) => `f()\n${l}`],
		['f()\n', 'assert(arg[3])', (l) => `f()\n${l}`]
	]) {
		const { text, left } = run('kit/a.lua', before + path(root, tail) + path(root, tail));
		assert.equal(text, loaded(load(root)) + read(root, tail) + read(root, tail));
		assert.deepEqual(left, []);
	}
	const closed =
		'do\n\tlocal root = a\n\tf(root .. "/kit/test/x")\nend\ng(root .. "/kit/test/x")\n';
	assert.equal(run('kit/a.lua', closed).left.length, 1, 'the ids are not read outside their block');
	assert.match(
		run('prog/app/a.lua', `local root = a\n${path('root', tail)}`).reasons[0],
		/does not load/
	);
});

test('the ids a function loaded are not read below it, however its body is indented', () => {
	const body = (name) =>
		`local function ${name}()\nlocal root = arg[1]\nif root then g("end") end -- end\nf(root .. "/kit/test/x")\nend\n`;
	const { text, left } = run('kit/a.lua', body('a') + body('b'));
	assert.equal(text.match(/local path_ids = dofile\(root/g).length, 2);
	assert.deepEqual(left, []);
});

test('a JavaScript source loads its paths above the first use it is given', () => {
	const late =
		"const ROOT = path.resolve(__dirname, '..', '..');\nconst P = require('#paths');\nf(P);";
	const raised = "'use strict';\n\nconst P = require('#paths');\n";
	assert.equal(
		run('kit/test/a.cjs', `'use strict';\n${late}`).text,
		`${raised}const ROOT = P.REPO_ROOT;\nf(P);`
	);
	const early = `${raised}f('kit/x');\n`;
	assert.equal(
		run('kit/test/a.cjs', early).text,
		`${raised}f(P.expand('{tools}/x'));\n`,
		'a load that comes first stays where it is'
	);
});

test('the load a JavaScript source gains joins the loads it stands above', () => {
	const gained = (after) => run('kit/a.cjs', `'use strict';\n\n${after}f('kit/x');\n`).text;
	const load = String.raw`const \{[^\n]*\} = require\('[^']*'\);\n`;
	assert.match(
		gained("const fs = require('fs');\n"),
		new RegExp(`^'use strict';\n\n${load}const fs`)
	);
	for (const other of ["/** Files. */\nconst fs = require('fs');\n", 'const a = 1;\n'])
		assert.match(gained(other), new RegExp(`^'use strict';\n\n${load}\n`), other);
});

test('a Lua text in long brackets is split where it is a plain operand', () => {
	const id = 'require("core.text._generated.repo_paths").ids["tools.test"]';
	const lua = (text) => run('prog/app/mac/tests/a.lua', text);
	assert.equal(
		lua("local s = [=[\np/'kit/test/x']=]\n").text,
		`local s = [=[\np/']=] .. ${id} .. [=[/x']=]\n`
	);
	for (const text of [
		'f [[\na kit/test/x]]',
		's = [[a kit/test\n]]',
		's = ([[a kit/test/x]]):len()'
	])
		assert.equal(lua(text).left.length, text.startsWith('s = (') ? 0 : 1, text);
	assert.equal(lua('s = [[a kit/test/x]]:len()').left.length, 1);
});

test('a shell or PowerShell tool gets the reader at the start of its work, once', () => {
	const load =
		'# shellcheck source=/dev/null\n. "$(dirname "${BASH_SOURCE[0]}")/../lib/_generated/paths.env"\n';
	const shell = (rest) => `#!/usr/bin/env bash\nset -eu\n${rest}`;
	const { text, left } = run(
		'kit/run/a.sh',
		shell('f "$R/kit/test/x"\n. "$R/kit/lib/_generated/paths.env"\ng\n')
	);
	assert.equal(text, shell(`${load}f "$R/\${P_TOOLS_TEST}/x"\ng\n`));
	assert.deepEqual(left, []);
	const helper = '#!/usr/bin/env bash\n# a\n\n# ==\n# b\n# ==\n\n';
	assert.equal(
		run('kit/run/b.sh', `${helper}# c\ng() { f kit/test/x; }\n`).text,
		`${helper}${load}# c\ng() { f \${P_TOOLS_TEST}/x; }\n`,
		'a file others source sets no option'
	);
	const power = "param($A)\n$ErrorActionPreference = 'Stop'\n";
	assert.equal(
		run('kit/a.ps1', `${power}f 'kit/test/x'\n`).text,
		`${power}Import-Module (Join-Path $PSScriptRoot 'lib/RepoPaths.psm1')\nf (Get-RepoRel -Id 'tools.test' -Child 'x')\n`
	);
	for (const [rel, source] of [
		['prog/app/a.sh', shell('f kit/test/x\n')],
		['kit/a.sh', '#!/bin/sh\nset -eu\nf kit/test/x\n']
	])
		assert.match(run(rel, source).reasons[0], /does not load its path reader/);
	const followed = '# shellcheck source=kit/test/x.sh\n';
	assert.equal(run('kit/a.sh', followed).text, '# shellcheck source=/dev/null\n');
});

// ========================
// ========================
// ======= 2/ Data =======
// ========================
// ========================

test('data takes the ids once its reader expands them', () => {
	const data = '{\n "a": "kit/test/x",\n "b": "run kit/test/x",\n "_why": "see kit/test/x"\n}';
	const read = run('kit/read/a.json', data);
	assert.equal(
		read.text,
		'{\n "a": "{tools.test}/x",\n "b": "run {tools.test}/x",\n "_why": "see {tools.test}/x"\n}'
	);
	assert.deepEqual(read.reasons, []);
	const unread = run('kit/a.json', data);
	assert.ok(unread.text.includes('"a": "kit/test/x"'));
	assert.ok(unread.text.includes('"_why": "see {tools.test}/x"'));
	assert.equal(run('kit/read/a.toml', 'a = "kit/test/x"').text, 'a = "{tools.test}/x"');
	assert.match(run('kit/read/b.json', '{ "a": "old/app/x" }').reasons[0], /former path/);
});

test('a reader of data expands the ids that start a text or a key, and nothing else', () => {
	const tools = repoPaths.rel('tools');
	const data = {
		'{tools}/a': ['{tools}', '^a{2}$', 'see {tools}/b', 'a {word}', '{2}', 3, null, { b: true }]
	};
	assert.deepEqual(repoPaths.expandData(data), {
		[`${tools}/a`]: [tools, '^a{2}$', `see ${tools}/b`, 'a {word}', '{2}', 3, null, { b: true }]
	});
	assert.throws(() => repoPaths.expandData(['{no.such.id}/a']), /unknown path id "no\.such\.id"/);
});

// ===================================
// ===================================
// ======= 3/ What Is Counted =======
// ===================================
// ===================================

test('a rooted path is found where it is asked for, and not in an address', () => {
	const unrooted = makeFinder(Object.values(IDS), ROOTS, []);
	const text = '"$ROOT/kit/test/x" `${P_TOOLS}/kit/x` https://zz.org/prog/app/x';
	assert.deepEqual(tally(unrooted('kit/a.sh', text)), {});
	assert.deepEqual(tally(find('kit/a.sh', text)), { rooted: 1 });
	assert.deepEqual(tally(findHere('a.sh', `f "$ROOT/${repoPaths.rel('tools.test')}/x"`)), {
		rooted: 1
	});
});

test('a path marked as history is no hit, by its line or by its block', () => {
	const kept = [
		"f('kit/test/x'); // move-folder: history",
		'# move-folder: history-begin\nkit/test/x\n# move-folder: history-end'
	];
	for (const text of kept) assert.equal(withoutHistory('kit/a.cjs', text).trim(), '');
	const [marked] = kept;
	assert.equal(
		withoutHistory('kit/a.cjs', `${marked}\nkit/y`),
		`${' '.repeat(marked.length)}\nkit/y`
	);
	assert.equal(withoutHistory('kit/a.cjs', 'kit/x'), 'kit/x');
});

test('every declared history still hides a path, and only in its own field', () => {
	const files = scannedFiles({ exemptGlobs: [], exemptFiles: exemptFiles() });
	const bare = (rel, text) => findHere(`${rel}.undeclared`, text).length;
	for (const { files: glob, field, why } of DECLARED) {
		assert.ok(why.length > 20, glob);
		const matching = files.filter((file) => globToRegExp(repoPaths.expand(glob)).test(file));
		const texts = matching.map((file) => [
			file,
			fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8')
		]);
		assert.ok(
			texts.some(([file, text]) => bare(file, text) > findHere(file, text).length),
			`${glob} hides no path: remove its declaration`
		);
		if (!field) continue;
		const [[file]] = texts;
		const other = `"zz": "${repoPaths.rel('tools.test')}/x"`;
		assert.equal(findHere(file, other).length, 1, `${glob} keeps the rule for its other fields`);
	}
});
