// tools/test/tools-codegen/a-g/derive-repo-paths.test.cjs

/**
 * ==============================================================================
 * MODULE: Repository Path Codemod, Behavior
 * DESCRIPTION:
 * Rewrites small sources of each language against a manifest of its own, so that
 * no test holds a path of this repository. Every case is also run a second time,
 * which must change nothing, and what is left must say why.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const repoPaths = require('#paths');

const lib = (name) => require(repoPaths.abs('tools.lib', 'path-literals', name));
const { makeFinder, manifestValues, tally } = lib('hits.cjs');
const { regionsOf } = lib('lexer.cjs');
const { rewrite } = lib('rewrite.cjs');
const { languageOf, specifierOf } = require(
	repoPaths.abs('tools.maintainer', 'derive-repo-paths.cjs')
);

const GITHUB = repoPaths.rel('github');
const WORKFLOW = `${GITHUB}/workflows/a.yml`;
const IDS = {
	tools: 'kit',
	'tools.test': 'kit/test',
	app: 'prog/app',
	'app.mac': 'prog/app/mac',
	github: GITHUB
};
const FORMER = { app: ['old/app'] };
const ROOTS = ['kit', 'prog/app', GITHUB];
const find = makeFinder(manifestValues({ former: FORMER }, IDS), ROOTS, [], { rooted: true });
const specifier = () => '#paths';

/** Rewrites a text and checks what every rewrite owes. */
function run(rel, text, specifierFor = specifier) {
	const repository = { find, ids: IDS, specifierOf: specifierFor };
	const first = rewrite(rel, text, repository);
	const second = rewrite(rel, first.text, repository);
	assert.equal(second.text, first.text, 'a second run changes nothing');
	assert.equal(second.done, 0);
	assert.equal(second.left.length, first.left.length);
	return { ...first, reasons: first.left.map(({ reason }) => reason) };
}

/** The text after the import the codemod adds. */
const body = (text) => text.split('\n').at(-1);
const js = (line, rel = 'kit/test/a.cjs') => run(rel, `'use strict';\n${line}`);

// ==============================
// ==============================
// ======= 1/ JavaScript ========
// ==============================
// ==============================

for (const [name, before, after] of [
	['a string', "f('kit/test/x.cjs')", "f(repoPath('{tools.test}/x.cjs'))"],
	['a command', "f('node ./kit/test/x.cjs')", "f(repoPath('node ./{tools.test}/x.cjs'))"],
	['a key', "f({ 'kit/test/x': 1 })", "f({ [repoPath('{tools.test}/x')]: 1 })"],
	['a template', 'f(`${a} prog/app/mac/${b}`)', "f(`${a} ${repoPath('{app.mac}')}/${b}`)"],
	['a rooted template', 'f(`${ROOT}/kit/x`)', "f(`${ROOT}/${repoPath('{tools}')}/x`)"],
	['a text with braces', "f('{b} kit/test/x')", "f(`{b} ${repoPath('{tools.test}')}/x`)"],
	[
		'folder names',
		"path.join(ROOT, 'prog', 'app', 'z')",
		"path.join(ROOT, repoPath('{app}'), 'z')"
	],
	['a one-folder root', "path.join(ROOT, 'kit', z)", "path.join(ROOT, repoPath('{tools}'), z)"],
	['a climb', "path.resolve(__dirname, '../../prog/app/mac/i.lua')", "repoAbs('app.mac', 'i.lua')"],
	[
		'a climb and more',
		"path.join(__dirname, '..', '..', 'prog', 'app', z)",
		"path.join(repoAbs('app'), z)"
	],
	[
		'the repository',
		"const R = path.resolve(__dirname, '..', '..');",
		"const R = require('#paths').REPO_ROOT;"
	],
	[
		'a file of no id',
		"path.join(__dirname, '../../LICENSE')",
		"path.join(require('#paths').REPO_ROOT, 'LICENSE')"
	],
	['a climbing require', "require('../../prog/app/x.cjs')", "require(repoAbs('app', 'x.cjs'))"]
])
	test(`JavaScript: ${name} reads the manifest`, () => {
		const { text, left } = js(before);
		assert.equal(body(text), after);
		assert.deepEqual(left, []);
	});

test('JavaScript: the rewritten source runs and gives the texts it had', () => {
	const source =
		"'use strict';\n[`${1}/kit/test/q`, 'kit/test', { 'prog/app/mac': 'a {b} kit/x' }]";
	const { text } = run('kit/test/a.cjs', source);
	const expand = (template) => template.replace(/\{([\w.]+)\}/g, (all, id) => IDS[id]);
	const read = (code) => JSON.stringify(vm.runInNewContext(code, { require: () => ({ expand }) }));
	assert.equal(read(text), read(source));
});

test('JavaScript: a file that reads paths keeps its own names', () => {
	const start = "'use strict';\n";
	const whole = run('kit/test/a.cjs', `${start}const p = require('#paths');\nf('kit/test/x')`);
	assert.equal(body(whole.text), "f(p.expand('{tools.test}/x'))");
	const parts = run(
		'kit/test/a.cjs',
		`${start}const { rel } = require('#paths');\nf('kit/test/x')`
	);
	assert.match(parts.text, /const \{ rel, expand: repoPath \} = require\('#paths'\);/);
	const taken = js("const repoPath = 1; f('kit/test/x')");
	assert.ok(body(taken.text).includes("f(repoPathOf('{tools.test}/x'))"));
});

test('JavaScript: a module imports the reader, above the comment of its first statement', () => {
	const { text } = run('kit/test/a.mjs', "// zz\n\n/** One. */\nexport const a = 'kit/test/x';");
	assert.equal(
		text,
		"// zz\n\nimport repoPaths from '#paths';\n/** One. */\nexport const a = repoPaths.expand('{tools.test}/x');"
	);
});

for (const [name, line, reason] of [
	['a list of folder names', "f(['prog', 'app'].join('/'))", /outside a path join/],
	['a source held in a text', "f(\"path.join(ROOT, 'prog', 'app')\")", /outside a path join/],
	['a Windows spelling', "f('prog\\\\app\\\\mac\\\\x')", /Windows spelling/],
	['a former path', "f('old/app/x')", /former path/],
	['a climb of another start', "f(z, '../../prog/app/x')", /does not start at __dirname/],
	['a marked line', "f('kit/test/x'); // move-folder: history", /marked as history/]
])
	test(`JavaScript: ${name} is left with its reason`, () => {
		const { text, reasons } = js(line);
		assert.equal(body(text), line);
		assert.equal(reasons.length, 1);
		assert.match(reasons[0], reason);
	});

test('JavaScript: a page script and a package of its own are left', () => {
	assert.match(run('prog/app/page.js', "f('kit/test/x')").reasons[0], /page script/);
	assert.match(run('kit/test/a.cjs', "f('kit/test/x')", () => '').reasons[0], /package of its own/);
	const imported = run('kit/test/a.mjs', "import x from 'kit/test/x';");
	assert.match(imported.reasons[0], /static import/);
});

// ==============================
// ==============================
// ======= 2/ Python ============
// ==============================
// ==============================

const PY = 'from repo_paths import rel\n';
for (const [name, before, after] of [
	['a path', 'f("kit/test/x.py")', 'f(rel("tools.test", "x.py"))'],
	['a folder', "f('prog/app/mac')", "f(rel('app.mac'))"],
	['a folder and its slash', 'f("prog/app/mac/")', 'f(f"{rel(\'app.mac\')}/")'],
	['a sentence', 'f("run kit/test/x {}")', 'f(f"run {rel(\'tools.test\')}/x {{}}")'],
	['a formatted text', 'f(f"{a} kit/test/x")', 'f(f"{a} {rel(\'tools.test\')}/x")'],
	['a joined text', 'f("a" "kit/test/x")', 'f("a" f"{rel(\'tools.test\')}/x")']
])
	test(`Python: ${name} reads the manifest`, () => {
		const { text, left } = run('kit/test/a.py', PY + before);
		assert.equal(text, PY + after);
		assert.deepEqual(left, []);
	});

test('Python: a tool gets the reader, after its imports', () => {
	const { text } = run(
		'kit/test/deep/a.py',
		'"""Reads kit/test/x."""\n\nimport os\n\nX = "kit/test/x"\n'
	);
	assert.equal(
		text,
		'"""Reads {tools.test}/x."""\n\nimport os\nimport sys\nfrom pathlib import Path\n\n' +
			'sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "lib" / "_generated"))\n' +
			'from repo_paths import rel  # noqa: E402  (the generated projection)\n\nX = rel("tools.test", "x")\n'
	);
});

test('Python: the parent that is the repository is found by its manifest', () => {
	const { text } = run('kit/test/a.py', `${PY}ROOT = Path(__file__).resolve().parents[2]\n`);
	assert.equal(text, 'from repo_paths import rel, repo_root\nROOT = repo_root()\n');
});

test('Python: bytes, a use above the import and a file outside the tools are left', () => {
	assert.match(run('kit/test/a.py', `${PY}f(b"kit/test/x")`).reasons[0], /bytes/);
	assert.match(run('kit/test/a.py', `X = "kit/test/x"\n${PY}`).reasons[0], /above the import/);
	assert.match(run('prog/app/a.py', 'import os\nX = "kit/test/x"\n').reasons[0], /no reader here/);
});

// =================================
// =================================
// ======= 3/ Other languages ======
// =================================
// =================================

for (const [rel, before, after] of [
	[
		'prog/app/tests/a.lua',
		'f("kit/test/x")',
		'f(require("core.text.engine.repo_paths").ids["tools.test"] .. "/x")'
	],
	[
		'prog/app/tests/a.lua',
		'f(r .. "/prog/app/mac")',
		'f(r .. "/" .. require("core.text.engine.repo_paths").ids["app.mac"])'
	],
	['prog/app/tests/a.ahk', 'F(R . "/prog/app/x")', 'F(R . "/" . RepoPaths.Ids["app"] . "/x")'],
	[
		'kit/a.sh',
		'. "$L/_generated/paths.env"\ncat "$ROOT/kit/test/x"',
		'. "$L/_generated/paths.env"\ncat "$ROOT/${P_TOOLS_TEST}/x"'
	],
	[
		'kit/a.ps1',
		"Import-Module (Join-Path $P 'RepoPaths.psm1')\nF 'prog\\app\\mac\\x.cs'",
		"Import-Module (Join-Path $P 'RepoPaths.psm1')\nF (Get-RepoRel -Id 'app.mac' -Child 'x.cs')"
	],
	[
		'prog/app/launcher/Sources/A.swift',
		'let a = "R prog/app/mac/x"',
		'let a = "R \\(RepoPaths.appMac)/x"'
	]
])
	test(`${rel}: ${JSON.stringify(before)}`, () => {
		assert.equal(run(rel, before).text, after);
	});

test('a script without its reader, and a module path being built, are left', () => {
	assert.match(run('kit/a.sh', 'cat kit/test/x').reasons[0], /does not load its path reader/);
	assert.match(run('kit/a.ps1', "F 'kit/test/x'").reasons[0], /does not load its path reader/);
	const early = 'package.path = r .. "/prog/app/?.lua;" .. package.path';
	assert.match(run('prog/app/tests/a.lua', early).reasons[0], /does not load its path reader/);
});

test('a comment names the id, or this file, in every language', () => {
	for (const [rel, open, close = ''] of [
		['kit/b.cjs', '// '],
		['kit/b.py', '# '],
		['kit/b.lua', '-- '],
		['kit/b.ahk', '; '],
		['kit/b.sh', '# '],
		['kit/b.ps1', '# '],
		['kit/b.swift', '// '],
		['kit/b.java', '// '],
		['kit/b.go', '// '],
		['kit/b.c', '/* ', ' */'],
		['kit/b.cs', '// '],
		['kit/b.css', '/* ', ' */'],
		['kit/b.sql', '-- '],
		['kit/b.toml', '# '],
		['kit/b.yml', '# '],
		['kit/b.xml', '<!-- ', ' -->']
	]) {
		const header = `${open}${rel}${close}\n`;
		const { text, left } = run(rel, `${header}\n${open}See kit/test/x and ${rel}.${close}\n`);
		assert.equal(text, `${header}\n${open}See {tools.test}/x and <this file>.${close}\n`, rel);
		assert.deepEqual(left, [], rel);
	}
});

test('a comment a program reads, and data, are left', () => {
	assert.match(run('kit/a.sh', '# shellcheck source=kit/test/x.sh').reasons[0], /a program reads/);
	assert.match(run('kit/a.json', '{ "a": "kit/test/x" }').reasons[0], /its reader must expand/);
});

// ==============================
// ==============================
// ======= 4/ Workflows =========
// ==============================
// ==============================

const FLOW = `on:
  push:
    paths: ['kit/test/**']
jobs:
  one:
    defaults:
      run:
        working-directory: prog/app
    steps:
      - uses: actions/checkout@v5
      # Tests.
      - run: |
          node kit/test/x.cjs "$GITHUB_WORKSPACE/kit/y"
        working-directory: prog/app/mac
      - if: hashFiles('kit/test/z') != ''
        run: \${{ format('kit/test/z') }}
`;

test('a workflow gets the action after its checkout, and its steps read the environment', () => {
	const { text, reasons } = run(WORKFLOW, FLOW);
	assert.ok(
		text.includes(
			`checkout@v5\n      - name: Read the repository paths\n        uses: ./${GITHUB}/actions/repo-paths\n\n      # Tests.\n`
		),
		text
	);
	assert.ok(
		text.includes('node ${{ env.P_TOOLS_TEST }}/x.cjs "$GITHUB_WORKSPACE/${{ env.P_TOOLS }}/y"')
	);
	assert.ok(text.includes('working-directory: ${{ env.P_APP_MAC }}\n'));
	assert.equal(text.match(/repo-paths/g).length, 1);
	assert.equal(reasons.filter((reason) => /before any step/.test(reason)).length, 2);
});

test('a job without a checkout and a source checked out elsewhere are left', () => {
	const job = (steps) => `jobs:\n  a:\n    steps:\n${steps}      - run: node kit/test/x\n`;
	for (const steps of [
		'',
		'      - uses: actions/checkout@v5\n        with:\n          path: copy\n'
	])
		assert.match(run(WORKFLOW, job(steps)).reasons[0], /checked out in its place/);
});

test('a composite action reads the paths before its first use', () => {
	const { text } = run(
		`${GITHUB}/actions/a/action.yml`,
		'runs:\n  steps:\n    - run: node kit/test/x\n'
	);
	assert.match(text, /steps:\n {4}- name: Read[^\n]*\n {6}uses: [^\n]*\n\n {4}- run: node \$\{\{/);
});

// ==============================
// ==============================
// ======= 5/ Foundations =======
// ==============================
// ==============================

test('the ratchet does not count a rooted path until it asks for it', () => {
	const counted = makeFinder(Object.values(IDS), ROOTS, []);
	const text = '"$ROOT/kit/test/x" `${P_TOOLS}/kit/x` https://zz.org/prog/app/x';
	assert.deepEqual(tally(counted('kit/a.sh', text)), {});
	assert.deepEqual(tally(find('kit/a.sh', text)), { rooted: 1 });
});

test('regions cover a text, and an expression keeps its own quotes', () => {
	const text = 'a "b $(c "kit" \') \') d" # e "\n\'f\'';
	const regions = regionsOf(text, 'shell');
	assert.equal(regions.map(({ start, end }) => text.slice(start, end)).join(''), text);
	assert.deepEqual(
		regions.map(({ type }) => type),
		['code', 'string', 'code', 'comment', 'code', 'string']
	);
	assert.throws(() => regionsOf('"a', 'go'), /a string opened at offset 0 never closes/);
	assert.throws(() => regionsOf('a', 'cobol'), /no region table/);
});

test('a tool names the resolver beside it, a test the import of the root', () => {
	assert.equal(specifierOf(repoPaths.rel('tools.build', 'a.cjs')), '../lib/repo-paths.cjs');
	assert.equal(specifierOf(repoPaths.rel('tools.test', 'a.cjs')), '#paths');
	assert.equal(specifierOf(repoPaths.rel('editor', 'tests', 'a.cjs')), '');
	assert.equal(languageOf('a/b.psm1'), 'powershell');
	assert.equal(languageOf('a/b.raw'), 'data');
});
