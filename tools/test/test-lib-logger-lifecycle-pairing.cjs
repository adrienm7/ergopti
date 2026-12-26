// tools/test/test-lib-logger-lifecycle-pairing.cjs

/**
 * ==============================================================================
 * MODULE: Logger Lifecycle Census Test
 * DESCRIPTION:
 * Counts the lifecycle calls of planted Lua and AutoHotkey sources, one shape per
 * row, and runs the census over a planted tree.
 *
 * ROOT CAUSE ENCODED:
 * A START that never closes hides a failed operation in the log. A call shape the
 * census does not see is an unpaired START it cannot report.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const pairing = require('../lib/drivers/logger-lifecycle-pairing.cjs');

const counts = (source, extension) => {
	const { start, success, trace, done, ...other } = pairing.lifecycleCounts(source, extension);
	assert.deepEqual(other, {}, 'no other call is counted');
	return [start, success, trace, done];
};
const NONE = [0, 0, 0, 0];

for (const [source, expected] of [
	['Logger.start(LOG, "x") Logger.success(LOG) Logger.trace(LOG) Logger.done(LOG)', [1, 1, 1, 1]],
	['log.start("x") LOG:start("x") M.Logger.start("x")', [3, 0, 0, 0]],
	['Logger.info("x") Logger.started("x")', NONE],
	['start("x") other.start("x") mylogger.start("x") logger2.start("x")', NONE],
	['Logger = start("x")', NONE],
	['"Logger".start("x")', NONE],
	['Logger "." start("x")', NONE],
	['"Logger.start(" -- Logger.start(LOG)', NONE],
	['function Logger.start(tag) end', NONE],
	['function M.Logger.start(tag) end', NONE],
	['function A.B.Logger.start(tag) end', NONE],
	['return Logger.start(LOG)', [1, 0, 0, 0]],
	['x = Logger.start', NONE],
	['f(Logger.start, LOG)', NONE],
	['pcall(Logger.start, LOG, "x") xpcall(M.Logger.done, handler)', [1, 0, 0, 1]],
	['pcall(Logger.start)', NONE],
	['pcall{Logger.start, LOG}', NONE],
	['pcall "(" Logger.start, LOG', NONE],
	['"pcall"(Logger.start, LOG)', NONE],
	['(Logger.start, LOG)', NONE],
	['Logger.start "x"', NONE],
	['Logger.start', NONE],
	['Logger.start "("', NONE],
	['Logger."start"(LOG)', NONE],
	['function M "." Logger.start(LOG)', [1, 0, 0, 0]],
	['function ).Logger.start(LOG)', [1, 0, 0, 0]],
	['\uFEFFLogger.start(LOG)', [1, 0, 0, 0]],
	['function run() Logger.start(LOG) end', [1, 0, 0, 0]],
	['"function" Logger.start(LOG)', [1, 0, 0, 0]],
	['x:Logger.start(LOG)', [1, 0, 0, 0]],
	['', NONE]
])
	assert.deepEqual(counts(source, '.lua'), expected, `Lua: ${source}`);

for (const [source, expected] of [
	['LoggerStart("x")\nLoggerSuccess("x")\nLoggerTrace("x")\nLoggerDone("x")', [1, 1, 1, 1]],
	['loggerstart("x")', [1, 0, 0, 0]],
	['LoggerStart', NONE],
	['LoggerStart "x"', NONE],
	['LoggerInfo("x")', NONE],
	['this.LoggerStart("x")', NONE],
	['"." LoggerStart("x")', [1, 0, 0, 0]],
	['f(LoggerStart("x"))', [1, 0, 0, 0]],
	['LoggerStart(Tag) {\n}', NONE],
	['x := 1\nLoggerStart(Tag, Other := (1)) {\n}', NONE],
	['if LoggerStart(Tag) {\n}', [1, 0, 0, 0]],
	['LoggerStart(Tag)\nx := {}', [1, 0, 0, 0]],
	['LoggerStart(Tag) "{"', [1, 0, 0, 0]],
	['LoggerStart((1), ")", 2)\n', [1, 0, 0, 0]],
	['LoggerStart(Tag := ")") {\n}', NONE],
	['LoggerStart(A, B := 1) {\n}', NONE],
	['LoggerStart(A := 1) {\n}', NONE],
	['LoggerStart(A, B) {\n}', NONE],
	['LoggerStart(Tag := "(") {\n}', NONE],
	['\uFEFFLoggerStart(Tag) {\n}', NONE],
	['"LoggerStart"("x")', NONE],
	['LoggerStart + 1', NONE],
	['LoggerStart(Tag', [1, 0, 0, 0]],
	['; LoggerStart(Tag)', NONE]
])
	assert.deepEqual(counts(source, '.ahk'), expected, `AutoHotkey: ${source}`);

for (const [start, success, trace, done, expected] of [
	[0, 0, 0, 0, []],
	[2, 1, 0, 0, []],
	[2, 0, 0, 0, ['2 START but no SUCCESS']],
	[0, 1, 1, 1, []],
	[0, 0, 2, 1, ['2 TRACE but 1 DONE']],
	[0, 0, 1, 2, []],
	[1, 0, 1, 0, ['1 START but no SUCCESS', '1 TRACE but 0 DONE']]
])
	assert.deepEqual(pairing.pairingViolations({ start, success, trace, done }), expected);

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lifecycle-'));
try {
	const open = 'Logger.start(LOG)\nLogger.trace(LOG)\n';
	for (const [file, text] of Object.entries({
		'zed.lua': open,
		'a/b/deep.lua': `${open}Logger.success(LOG)\nLogger.done(LOG)`,
		'a/exempt.lua': open,
		'a/other.ahk': 'LoggerStart("x")',
		...Object.fromEntries(
			['tests', 'vendor', 'build', '_generated', 'node_modules'].map((dir) => [
				`a/${dir}/x.lua`,
				open
			])
		)
	})) {
		fs.mkdirSync(path.join(root, path.dirname(file)), { recursive: true });
		fs.writeFileSync(path.join(root, file), text);
	}
	fs.mkdirSync(path.join(root, 'folder.lua'));
	const read = fs.readdirSync;
	fs.readdirSync = (...args) => read(...args).reverse();
	try {
		assert.deepEqual(pairing.productionSources(root, '.lua'), [
			'a/b/deep.lua',
			'a/exempt.lua',
			'zed.lua'
		]);
	} finally {
		fs.readdirSync = read;
	}
	assert.deepEqual(
		pairing.censusTree(root, '.lua', 'macos', new Map([['macos/a/exempt.lua', 'why']])),
		{
			files: 3,
			producers: 5,
			violations: [
				'macos/a/exempt.lua: 1 TRACE but 0 DONE',
				'macos/zed.lua: 1 START but no SUCCESS',
				'macos/zed.lua: 1 TRACE but 0 DONE'
			],
			exemptUsed: ['macos/a/exempt.lua']
		}
	);
	assert.equal(pairing.censusTree(root, '.lua', 'macos').violations.length, 4);
	assert.deepEqual(pairing.censusTree(root, '.ahk', 'windows').violations, [
		'windows/a/other.ahk: 1 START but no SUCCESS'
	]);
	assert.throws(
		() => pairing.productionSources(path.join(root, 'absent'), '.lua'),
		/existing directory: .*absent/
	);
	assert.throws(
		() => pairing.productionSources(path.join(root, 'zed.lua'), '.lua'),
		/existing directory: .*zed\.lua/
	);
	assert.throws(() => pairing.productionSources(root, '.js'), /found no \.js file in /);
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
assert.ok(pairing.EXEMPT.size > 0);
for (const [file, why] of pairing.EXEMPT) {
	assert.match(file, /^(windows|macos|linux)\/.+\.(ahk|lua)$/);
	assert.ok(why.length > 40, `${file}: an exemption says where its START closes`);
}
console.log('[OK] logger lifecycle census: every call shape is counted once.');
