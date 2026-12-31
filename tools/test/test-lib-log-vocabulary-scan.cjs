// tools/test/test-lib-log-vocabulary-scan.cjs

/**
 * ==============================================================================
 * MODULE: Log Vocabulary Scan Boundary Test
 * DESCRIPTION:
 * Scans planted sources for the exact edges of each shape: the line a literal is
 * on, what follows it, where a call ends, and which files of a tree are read.
 *
 * ROOT CAUSE ENCODED:
 * The scanner's own test gives one sample per shape. A shape that also matched its
 * neighbour, or reported the wrong line, changed no result there.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

// The mounts of a planted tree, in place of the repository's own.
let mounts = [];
const mountModule = require.resolve('../build/mounts/build-module-mounts.cjs');
require(mountModule);
require.cache[mountModule].exports = {
	mountFiles: (names, root) => {
		assert.equal(names, undefined);
		assert.ok(fs.statSync(root).isDirectory());
		return mounts;
	}
};
const scan = require('../lib/drivers/log-vocabulary-scan.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { isolateProcessGitEnv } = require('./lib/isolated-git-env.cjs');

isolateProcessGitEnv();
const PACKAGES = repoPaths.rel('packages');
const TOOLS = repoPaths.rel('tools');

const found = (text) =>
	scan
		.scanText(text)
		.map(({ kind, value, line, free }) => `${kind}:${value}@${line}${free ? '~' : ''}`);

assert.deepEqual(scan.KINDS, ['reason', 'phase', 'log_tag', 'evidence_field']);
for (const [value, shaped] of [
	['read_failed', true],
	['http2.bad-gateway', true],
	['a', true],
	['Read', false],
	['2read', false],
	['read__failed', false],
	['read_', false],
	['_read', false],
	['read failed', false]
])
	assert.equal(scan.CODE_SHAPED.test(value), shaped, value);

for (const [text, expected] of [
	['\uFEFF\n\nreason = "x"\r\nphase="y"', ['reason:x@3', 'phase:y@4']],
	["reason  :=  'x'", ['reason:x@1']],
	['Phase: "x"', ['phase:x@1']],
	['reason ~= "x" reason != "y" reason === "z"', ['reason:x@1', 'reason:y@1', 'reason:z@1']],
	['r[ "reason" ] == "x"', ['reason:x@1']],
	["r['phase']='x'", ['phase:x@1']],
	['r["phase"] ~= "x"', ['phase:x@1']],
	["Map('phase' , 'x')", ['phase:x@1']],
	['reason = "a\\"b"', []],
	['reason = "a\nb"', []],
	['reasons = "x" my_reason = "y"', []],
	['reason = "x".y', ['reason:x@1']],
	['reason = "x" . Y', ['reason:x@1~']],
	['reason = "x"..Y', ['reason:x@1~']],
	['reason = "x"+Y', ['reason:x@1~']],
	['reason = "x"++', ['reason:x@1']],
	['reason = "x"   .. Y', ['reason:x@1']],
	['reason = "" .. Y', ['reason:@1~']],
	['reason = ""', ['reason:@1']],
	['reason = "Not shaped"', ['reason:Not shaped@1~']],
	['  -- reason = "x"\n// reason = "x"\n /* reason = "x"\n * reason = "x"\n;reason = "x"', []],
	['x -- reason = "x"', ['reason:x@1']]
])
	assert.deepEqual(found(text), expected, text);

// Tags: the first or the second text of a logger call, and only at its start.
for (const [text, expected] of [
	['\nLogger.warn("[AB-C_2] x")', ['log_tag:AB-C_2@2']],
	['Logger.warn("[AB-CDE] x")', ['log_tag:AB-CDE@1']],
	['run("echo [AB-CDE] x")', ['log_tag:AB-CDE@1']],
	['f("[ONE] x") Logger.warn(it\'s, "[TAG] y"', ['log_tag:TAG@1']],
	['Logger.done(LOG, "x", "[TAG] y")', ['log_tag:TAG@1']],
	['Logger.done("x", "y", "[TAG] z")', []],
	['Logger.done("[ONE] x", "[TWO] y")', ['log_tag:ONE@1']],
	['Logger.done("x [TAG]")', []],
	['Logger.done("[TAG x")', []],
	['Logger.done("[2TAG] x")', []],
	['Logger.done("[TAG-] x")', []],
	['Logger.other("[TAG] x")', []],
	['MyLogger.done("[TAG] x")', []],
	['LoggerDone ("[TAG] x")', ['log_tag:TAG@1']],
	['LoggerDone = 1 f("[TAG] x")', []],
	['Logger.done', []],
	['Logger.done(f(1), g()) h("[TAG] x")', []],
	['Logger.done(f("x"), "[TAG] y")', ['log_tag:TAG@1']],
	['Logger.done("", "[TAG] a) b")', ['log_tag:TAG@1']],
	["Logger.done('[TAG] y')", ['log_tag:TAG@1']],
	['Logger.done(")", "[TAG] y")', ['log_tag:TAG@1']],
	["Logger.done('(', x) h('[TAG] x')", []],
	[`Logger.done(${'x'.repeat(3900)}, "[TAG] y")`, ['log_tag:TAG@1']],
	[`Logger.done(${'x'.repeat(3999)}, "[TAG] y")`, []],
	// The span holds 4000 characters: a literal that ends on the next is cut.
	[`Logger.done(${'x'.repeat(3990)}"[TAG] y")`, ['log_tag:TAG@1']],
	[`Logger.done(${'x'.repeat(3991)}"[TAG] y")`, []],
	// A quote never closed is read to the end only when it opens inside the span.
	[`Logger.done(${'x'.repeat(3998)}" '[TAG] y'`, ['log_tag:TAG@1']],
	[`Logger.done(${'x'.repeat(3999)}" '[TAG] y'`, []],
	['Logger.done(x, "[TAG] y"', ['log_tag:TAG@1']],
	["\nrun('echo [TAG] x')", ['log_tag:TAG@2']],
	['run("echo  \\"[TAG-2] x\\"")', ['log_tag:TAG-2@1']],
	['run("echo \'[TAG] x\'")', ['log_tag:TAG@1']],
	['run("myecho [TAG] x")', []],
	['run("echo x [TAG]")', []],
	['run("echo [tag]")', []]
])
	assert.deepEqual(found(text), expected, text.slice(0, 60));

// Fields of an evidence record: a name, an equals sign, after a separator.
for (const [text, fields] of [
	['Logger.evidence(LOG, "a=1 b2_c=%s,d=%s;e=1 (f=1) g:h=1")', ['a', 'b2_c', 'd', 'e', 'f', 'h']],
	['LoggerEvidence("Tag", "x=" . y . " z=")', ['x', 'z']],
	['Logger.evidence(LOG, "A=1 2b=1 -c=1 d =1")', []],
	['Logger.start(LOG, "a=1")', []]
])
	assert.deepEqual(
		found(`\n${text}`),
		fields.map((field) => `evidence_field:${field}@2`),
		text
	);

// A decision on a sentence is reported with its line, whichever side it is on.
for (const [text, expected] of [
	['\nif result.error == "Not found" then', [{ line: 2, value: 'Not found' }]],
	['if "Not found" ~= last_error then', [{ line: 1, value: 'Not found' }]],
	["if (delivery_error === 'Not found') {", [{ line: 1, value: 'Not found' }]],
	['if cause != "Not found" {', [{ line: 1, value: 'Not found' }]],
	['if phase_name !== "Not found" {', [{ line: 1, value: 'Not found' }]],
	['if reason == "not_found" then', []],
	['if reason == "" then', []],
	['if name == "Not found" then', []],
	['reason = "Not found"', []],
	['\uFEFF-- if reason == "Not found"', []]
])
	assert.deepEqual(scan.freeFormMatchers(text), expected, text);

for (const [text, name, expected] of [
	['local function fmt(r)\n\treturn "a=" .. r\nend\nlocal x = "b=1"', 'fmt', ['a']],
	['x = 1\n  function M.fmt (r)\n\treturn "a=" .. r\n  end\nend\n"b=1"', 'M.fmt', ['a']],
	['function Mxfmt(r)\n\treturn "a="\nend', 'M.fmt', null],
	['function A()\n"z="\nend\nfunction B()\n"a="\nend', 'B', ['a']],
	['function B()\nx(function()\nend)\n"a="\nend\n"z="', 'B', ['a']],
	['x fmt(r) {\n"a="\n}', 'fmt', null],
	['Fmt(a, b) {\n\tif x {\n\t\ty := "a="\n\t}\n\treturn "b="\n}\nz := "c="', 'Fmt', ['a', 'b']],
	['Fmt(a) {"a="\n}', 'Fmt', ['a']],
	['Fmt(a) {\n\treturn "a="', 'Fmt', ['a']],
	['Fmt(a)\nx := "a="', 'Fmt', null],
	['\uFEFFFmt(a) {\n; "no="\nreturn "a="\n}', 'Fmt', ['a']],
	['function $fmt() {\nreturn "a="\n}', '$fmt', ['a']]
])
	assert.deepEqual(scan.formatterFields(text, name), expected, text);

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-vocabulary-'));
try {
	const driver = path.posix.dirname(repoPaths.rel('ergoptia.linux'));
	const matcher = 'if error == "Not found" then';
	const sources = {
		[`${driver}/z.lua`]: `reason = "z"\n${matcher}`,
		[`${driver}/a.js`]: `phase = "a"\n${matcher}`,
		[`${driver}/b.ahk`]: `Reason := "b"\n${matcher}`,
		[`${driver}/c.py`]: 'reason = "c"',
		[`${driver}/k.js.ahk`]: `Reason := "k"\n${matcher}`,
		[`${driver}/z.lua.txt`]: 'reason = "text"',
		'a-package/first.lua': 'reason = "first"',
		'vendor/x.lua': 'reason = "vendored"',
		[`${driver}/tests/d.lua`]: 'reason = "d"',
		[`${driver}/x/test/d.lua`]: 'reason = "d"',
		[`${driver}/vendor/d.lua`]: 'reason = "d"',
		[`${driver}/node_modules/d.js`]: 'reason = "d"',
		[`${driver}/made.lua`]: 'reason = "made"',
		[`${driver}/gone.lua`]: 'reason = "gone"',
		[`${PACKAGES}/ai/bridge.lua`]: 'reason = "mounted"',
		[`${PACKAGES}/ai/other.lua`]: 'reason = "elsewhere"',
		[`${TOOLS}/e.lua`]: 'reason = "e"',
		[`${driver}/fmt.lua`]: 'function Fmt()\n\treturn "a= b="\nend\nfunction Silent()\nend'
	};
	for (const [file, text] of Object.entries(sources)) {
		fs.mkdirSync(path.join(root, path.dirname(file)), { recursive: true });
		fs.writeFileSync(path.join(root, file), text);
	}
	execFileSync('git', ['init', '-q'], { cwd: root });
	execFileSync('git', ['add', '-f', '.'], { cwd: root });
	fs.rmSync(path.join(root, driver, 'gone.lua'));
	fs.writeFileSync(path.join(root, driver, 'untracked.lua'), 'reason = "untracked"');
	mounts = [
		{ mount: `${driver}/ai/first.lua`, source: 'a-package/first.lua' },
		{ mount: `${driver}/ai/x.lua`, source: 'vendor/x.lua' },
		{ mount: `${driver}/ai/bridge.lua`, source: `${PACKAGES}/ai/bridge.lua` },
		{ mount: `${driver}/ai/bridge2.lua`, source: `${PACKAGES}/ai/bridge.lua` },
		{ mount: `${driver}/tests/other.lua`, source: `${PACKAGES}/ai/other.lua` },
		{ mount: 'apps/site/other.lua', source: `${PACKAGES}/ai/other.lua` },
		{ mount: `${driver}/ai/made.lua`, source: `${driver}/made.lua` }
	];
	const formatters = [
		{ file: `${driver}/fmt.lua`, function: 'Fmt' },
		{ file: `${driver}/fmt.lua`, function: 'Absent' },
		{ file: `${driver}/absent.lua`, function: 'Fmt' },
		{ file: `${driver}/fmt.lua`, function: 'Silent' }
	];
	const result = scan.scanTree(root, { generated: new Set([`${driver}/made.lua`]), formatters });
	assert.deepEqual(
		result.hits.map(({ file, kind, value, line, free }) => [file, kind, value, line, free]),
		[
			['a-package/first.lua', 'reason', 'first', 1, false],
			[`${driver}/a.js`, 'phase', 'a', 1, false],
			[`${driver}/b.ahk`, 'reason', 'b', 1, false],
			[`${driver}/k.js.ahk`, 'reason', 'k', 1, false],
			[`${driver}/z.lua`, 'reason', 'z', 1, false],
			[`${PACKAGES}/ai/bridge.lua`, 'reason', 'mounted', 1, false],
			[`${driver}/fmt.lua`, 'evidence_field', 'a', 0, false],
			[`${driver}/fmt.lua`, 'evidence_field', 'b', 0, false]
		]
	);
	assert.deepEqual(result.matchers, [
		{ line: 2, value: 'Not found', file: `${driver}/a.js` },
		{ line: 2, value: 'Not found', file: `${driver}/z.lua` }
	]);
	assert.deepEqual(result.missingFormatters, [
		`${driver}/fmt.lua: Absent`,
		`${driver}/absent.lua: Fmt`,
		`${driver}/fmt.lua: Silent`
	]);
	assert.ok(scan.scanTree(root).hits.some(({ value }) => value === 'made'));
	assert.deepEqual(scan.scanTree(root).missingFormatters, []);
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
console.log('[OK] log vocabulary scan: every shape stops where it should, on its own line.');
