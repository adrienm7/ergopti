// tools/test/test-compact-bundle-sources.cjs

/**
 * ==============================================================================
 * MODULE: Bundle Source Compactor Guard
 * DESCRIPTION:
 * Proves that compact-bundle-sources.cjs takes comments out of the Windows
 * executable and nothing else: every script keeps its tokens on their lines, every
 * style sheet its rules, every TOML document its values, and every copyright or
 * licence comment stays.
 *
 * FEATURES & RATIONALE:
 * 1. The real files: the list is the one build_static_bundle.py compacts.
 * 2. The real archive: a fixture repository goes through the builder, so the
 *    archive holds the compacted bytes and the compiled inventory hashes those.
 * 3. Can fail: a lost token, a moved line, a changed rule and a lost notice are
 *    each planted and must be reported.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { isDeepStrictEqual } = require('node:util');
const babel = require('@babel/parser');
const postcss = require('postcss');
const { parse: parseToml } = require('smol-toml');
const repoPaths = require('#paths');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { compactSource, leftOut } = require('../build/compact-bundle-sources.cjs');
const { compactLua } = require('../build/compact-lua-payload.cjs');

const BUILDER = repoPaths.abs('tools.build', 'build_static_bundle.py');
const MANIFEST_REL = repoPaths.rel('tools.build', 'windows_bundle_manifest.json');
const OUTPUT_LIMIT = 64 * 1024 * 1024;
const NOTICE = /copyright|licen[cs]e|spdx|©/i;

// ==================================
// ==================================
// ======= 1/ What must stay ========
// ==================================
// ==================================

/** @param {string} source A script. @returns {{tokens: string[], comments: string[]}} It, read. */
function readScript(source) {
	const { tokens, comments } = babel.parse(source, { sourceType: 'unambiguous', tokens: true });
	return {
		tokens: tokens
			.filter((token) => !token.type.startsWith?.('Comment'))
			.map((token) =>
				[token.loc.start.line, token.loc.end.line, source.slice(token.start, token.end)].join(' ')
			),
		comments: comments.map((comment) => comment.value)
	};
}

/** @param {string} source A style sheet. @returns {{tokens: string[], comments: string[]}} It, read. */
function readStyle(source) {
	const tokens = [];
	const comments = [];
	postcss.parse(source).walk((node) => {
		if (node.type === 'comment') {
			comments.push(node.text);
			return;
		}
		const { line } = node.source.start;
		const text = node.selector ?? node.value ?? node.params;
		tokens.push(
			[line, node.type, node.prop ?? node.name, node.important, text].join(' ').replace(/\s+/g, ' ')
		);
	});
	return { tokens, comments };
}

/** @param {string} source A TOML document. @returns {{tokens: object, comments: string[]}} It, read. */
function readToml(source) {
	return {
		tokens: { values: parseToml(source), lines: source.split('\n').length },
		comments: source.split('\n').filter((line) => /^\s*#/.test(line))
	};
}

/**
 * A Lua module; test-compact-lua-payload.cjs compares the chunks each one compiles to.
 * @param {string} source
 * @returns {{tokens: object, comments: string[]}} It, read.
 */
function readLua(source) {
	return { tokens: { code: compactLua(source), lines: source.split('\n').length }, comments: [] };
}

/**
 * A locale file; the texts a package leaves out are named by bundle-texts.json,
 * which test-bundle-texts.cjs judges.
 * @param {string} source
 * @returns {{tokens: object, comments: string[]}} It, read.
 */
function readLocale(source) {
	const texts = Object.entries(JSON.parse(source)).filter(([key]) => !leftOut(key, 'windows'));
	return { tokens: texts, comments: [] };
}

const READERS = {
	'.js': readScript,
	'.json': readLocale,
	'.css': readStyle,
	'.lua': readLua,
	'.toml': readToml
};

/**
 * What a compacted source lost beside its comments.
 * @param {string} file Its path, for the extension.
 * @param {string} before The source.
 * @param {string} after The compacted source.
 * @returns {string[]} Problems.
 */
function losses(file, before, after) {
	const read = READERS[path.extname(file)];
	const [source, compacted] = [read(before), read(after)];
	const problems = [];
	if (!isDeepStrictEqual(source.tokens, compacted.tokens))
		problems.push(`${file}: its code, or the line of some code, changed`);
	const kept = new Set(compacted.comments);
	if (source.comments.some((comment) => NOTICE.test(comment) && !kept.has(comment)))
		problems.push(`${file}: a copyright or licence comment is gone`);
	if (compacted.comments.length > 0 && !compacted.comments.some((comment) => NOTICE.test(comment)))
		problems.push(`${file}: a comment that states no notice stayed`);
	return problems;
}

// =================================
// =================================
// ======= 2/ Lexer traps ==========
// =================================
// =================================

for (const [file, source, expected] of [
	['a.js', 'a(); // note\nb();', 'a();  \nb();'],
	['a.js', '/* one\ntwo */ c();', '\n c();'],
	['a.js', 'typeof/**/a;', 'typeof a;'],
	['a.js', "d('// kept', `/* kept */`, /\\/\\*/);", "d('// kept', `/* kept */`, /\\/\\*/);"],
	['a.js', '// Copyright Someone\n// All rights reserved\ne();', null],
	['a.js', '// Copyright Someone\n\n// a note\nf();', '// Copyright Someone\n\n \nf();'],
	[
		'a.json',
		'{"linux_shell.a": "x", "mlx.b": "y", "mlx.use_ollama": "é"}',
		'{\n\t"mlx.use_ollama": "é"\n}\n'
	],
	['a.css', 'a { b: c; /* note */ }', 'a { b: c;   }'],
	['a.css', 'a::before { content: "/* kept */"; }', null],
	['a.css', '/* SPDX-License-Identifier: OFL-1.1 */\na { b: c; }', null],
	['a.lua', 'a() -- note\nb("-- kept")\n', 'a()\nb("-- kept")\n'],
	['a.toml', '# note\na = 1 # kept\n', ' \na = 1 # kept\n'],
	['a.toml', '# Licence CC BY\na = "# kept"\n', null]
]) {
	assert.equal(compactSource(file, source, 'windows'), expected ?? source, JSON.stringify(source));
}
assert.throws(
	() => compactSource('a.toml', 'a = """\n# text\n"""\n', 'windows'),
	/a\.toml: .*multi-line/
);
assert.throws(() => compactSource('a.js', 'a(', 'windows'), /a\.js: /);
assert.throws(() => compactSource('a.js', '', 'phone'), /unknown system/);
assert.throws(() => compactSource('a.html', '', 'windows'), /no compactor/);

// The reader reports each loss it exists for.
for (const [file, before, after] of [
	['a.js', 'a(); b();', 'a();'],
	['a.js', '// x\na();', 'a();'],
	['a.js', '// Copyright\na();', '\na();'],
	['a.js', '// note\na();', '// note\na();'],
	['a.css', 'a { b: c; }', 'a { b: d; }'],
	['a.toml', 'a = 1\n', 'a = 2\n']
])
	assert.equal(losses(file, before, after).length, 1, `${before} -> ${after} must be reported`);

// ===================================
// ===================================
// ======= 3/ The real bundle ========
// ===================================
// ===================================

/**
 * Runs the bundle builder with the Python of the host.
 * @param {string[]} args Its arguments.
 * @returns {string} Its output.
 */
function builder(args) {
	const run = spawnSync(pythonExecutable(), args, { encoding: 'utf8', maxBuffer: OUTPUT_LIMIT });
	assert.equal(run.status, 0, `${args.join(' ')}: ${run.stderr}`);
	return run.stdout;
}

const { compacted } = JSON.parse(builder([BUILDER, '--list']));
const kinds = new Set(compacted.map((file) => path.extname(file)));
assert.deepEqual(
	[...kinds].sort(),
	Object.keys(READERS).sort(),
	'every kind of source is compacted'
);
let before = 0;
let after = 0;
const problems = compacted.flatMap((file) => {
	const source = fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8');
	const result = compactSource(file, source, 'windows');
	before += Buffer.byteLength(source);
	after += Buffer.byteLength(result);
	return losses(file, source, result);
});
assert.deepEqual(problems, []);

const READ_ARCHIVE =
	'import json,sys,zipfile; z=zipfile.ZipFile(sys.argv[1]); print(json.dumps({n:z.read(n).decode() for n in z.namelist()}))';
const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-compact-bundle-'));
try {
	const script = '// é note\nrun("é");\n';
	for (const [file, text] of [
		['tree/a.js', script],
		['tree/vendor/b.js', script],
		[
			MANIFEST_REL,
			JSON.stringify({
				schema_version: 1,
				include: [{ source: 'tree', dest: 'shipped', why: 'fixture' }],
				exclude: [],
				not_shipped: [],
				required: [],
				compact: { globs: ['**/*.js'], except: ['**/vendor/**'], why: 'fixture' }
			})
		]
	]) {
		fs.mkdirSync(path.dirname(path.join(fixture, file)), { recursive: true });
		fs.writeFileSync(path.join(fixture, file), text);
	}
	const archive = path.join(fixture, 'build', 'static_bundle.zip');
	builder([BUILDER, '--repo-root', fixture, '--output', archive]);
	const members = JSON.parse(builder(['-c', READ_ARCHIVE, archive]));
	assert.deepEqual(members, { 'shipped/a.js': ' \nrun("é");\n', 'shipped/vendor/b.js': script });
	const inventory = fs.readFileSync(path.join(fixture, 'build', 'bundle_inventory.ahk'), 'utf8');
	for (const [name, text] of Object.entries(members)) {
		const digest = crypto.createHash('sha256').update(text).digest('hex');
		assert.ok(inventory.includes(`["${name}", ${Buffer.byteLength(text)}, "${digest}"]`), name);
	}
} finally {
	fs.rmSync(fixture, { recursive: true, force: true });
}

// ============================================
// ============================================
// ======= 4/ The macOS and Linux trees =======
// ============================================
// ============================================

const COMPACTOR = repoPaths.abs('tools.build', 'compact-bundle-sources.cjs');
const SHARED = repoPaths.rel('ergoptia.shared');
const staged = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-compact-tree-'));
try {
	const note = '# note\na = 1\n';
	const files = {
		'ui/a.js': ['// note\na();\n', ' \na();\n'],
		'ui/vendor/b.js': ['// note\nb();\n', null],
		'settings/data/c.toml': [note, ' \na = 1\n'],
		// The user reads this one as an example of their own files.
		'hotstrings/data/d.toml': [note, null]
	};
	for (const [name, [text]] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(staged, name)), { recursive: true });
		fs.writeFileSync(path.join(staged, name), text);
	}
	const run = (...args) =>
		spawnSync(process.execPath, [COMPACTOR, 'linux', '--tree', ...args], { encoding: 'utf8' });
	assert.equal(run(staged, SHARED).status, 0);
	for (const [name, [text, expected]] of Object.entries(files))
		assert.equal(fs.readFileSync(path.join(staged, name), 'utf8'), expected ?? text, name);
	assert.match(
		run(path.join(staged, 'hotstrings'), `${SHARED}/hotstrings`).stderr,
		/names no file/
	);
	assert.match(run(repoPaths.abs('ergoptia.shared'), SHARED).stderr, /Refusing to compact tracked/);
	assert.equal(run(staged).status, 2);
} finally {
	fs.rmSync(staged, { recursive: true, force: true });
}
// Each package that ships the shared tree asks for it, before anything seals or packs it.
for (const [file, next] of [
	[repoPaths.abs('tools.build', 'build_macos_app.sh'), 'write_build_stamp.sh" write'],
	[
		path.join(repoPaths.REPO_ROOT, '.github', 'actions', 'build-linux', 'action.yml'),
		'appimage-oldest-lts.sh build'
	]
]) {
	const text = fs.readFileSync(file, 'utf8');
	const asked = text.search(/^[^#\n]*compact-bundle-sources\.cjs"? (?:linux|macos) --tree /m);
	assert.ok(asked > 0 && asked < text.indexOf(next), `${file} ships its pages with their comments`);
}

console.log(
	`[OK] ${compacted.length} bundled sources without comments keep their code, their lines and their notices (${before} -> ${after} bytes).`
);
