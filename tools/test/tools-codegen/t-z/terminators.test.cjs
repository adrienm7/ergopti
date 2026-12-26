// tools/test/tools-codegen/t-z/terminators.test.cjs

/**
 * ==============================================================================
 * MODULE: Terminators Codegen Behaviour Tests
 * DESCRIPTION:
 * Runs the generator in a disposable tree over a fixture catalogue and reads
 * each output the way its driver does: the Lua and JavaScript are executed,
 * the AutoHotkey entries are compared line by line.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { execFileSync } = require('node:child_process');
const { REPO, repoPaths, withTree, runScript, read } = require('../helpers/script-tree.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/hotstrings/codegen-terminators.cjs`;
const SHARED = repoPaths.rel('ergoptia.shared');
const SPEC = `${SHARED}/core/text/data/domain/Terminators.spec.js`;
const AHK = `${repoPath('{ergoptia.windows}')}/_generated/terminators.ahk`;
const LUA = `${repoPaths.rel('layouts')}/_generated/common/engine/layers/terminators_catalogue.lua`;
const JS = `${SHARED}/ui/_generated/terminators.js`;

// ==========================================
// ==========================================
// ======= 1/ Fixtures =====================
// ==========================================
// ==========================================

/** A built-in slot with its mandatory label key. */
const slot = (key, chars, extra = {}) => ({
	key,
	chars,
	label_key: `terminators.label_${key}`,
	default_enabled: true,
	consume: false,
	...extra
});

// Every character that needs an escape in one of the two target languages, several
// times each so a first-match-only replacement shows.
const HOSTILE = ['"', '`', '\\', '\r', '\n', '\t', '""', '``', '\\\\', '\r\r', '\n\n', '\t\t'];

const DEFS = [
	slot('space', [' ']),
	{ type: 'separator' },
	slot('hostile', HOSTILE),
	slot('off', ['-'], { default_enabled: false }),
	{ type: 'separator' },
	slot('star', ['★'], { consume: true }),
	slot('enter', ['\r', '\n'])
];

const spec = (defs) => `module.exports = { TERMINATOR_DEFS: ${JSON.stringify(defs)} };\n`;

/** Generates from a catalogue and hands the tree over. */
function generate(defs, body) {
	withTree({ copy: [SCRIPT], files: { [SPEC]: spec(defs) } }, (root) =>
		body(root, runScript(root, SCRIPT))
	);
}

// ==========================================
// ==========================================
// ======= 2/ Outputs ======================
// ==========================================
// ==========================================

test('the Lua catalogue holds every slot in order with its exact characters', () => {
	generate(DEFS, (root, run) => {
		assert.equal(run.status, 0, run.stderr);
		// Lua prints each entry with its characters as byte lists, so no escaping is trusted.
		const dump = `
			local list = dofile(arg[1])
			for i, d in ipairs(list) do
				local chars = {}
				for _, c in ipairs(d.chars or {}) do chars[#chars + 1] = table.concat({ c:byte(1, -1) }, ".") end
				print(table.concat({ i, tostring(d.key), tostring(d.type), tostring(d.label),
					tostring(d.label_key), tostring(d.default_enabled), tostring(d.consume),
					table.concat(chars, " ") }, "|"))
			end`;
		const script = path.join(root, 'dump.lua');
		fs.writeFileSync(script, dump);
		const printed = execFileSync('lua', [script, path.join(root, LUA)], { encoding: 'utf8' })
			.trim()
			.split('\n');
		const expected = DEFS.map((d, i) =>
			d.type === 'separator'
				? `${i + 1}|nil|separator|-|nil|nil|nil|`
				: `${i + 1}|${d.key}|nil|nil|${d.label_key}|${d.default_enabled}|${d.consume}|${d.chars
						.map((c) => [...Buffer.from(c)].join('.'))
						.join(' ')}`
		);
		assert.deepEqual(printed, expected);
	});
});

test('the AutoHotkey entries escape every character with a backtick', () => {
	generate(DEFS, (root) => {
		const text = read(root, AHK);
		const entries = text
			.split('\n')
			.filter((line) => line.startsWith('        Map("key"'))
			.map((line) => line.trim().replace(/,$/, ''));
		const separator = (i) =>
			`Map("key", "separator_${i}", "chars", [], "label", "-", "default_enabled", false, "consume", false, "type", "separator")`;
		const entry = (key, chars, enabled, consume) =>
			`Map("key", "${key}", "chars", [${chars}], "label_key", "terminators.label_${key}", "default_enabled", ${enabled}, "consume", ${consume})`;
		assert.deepEqual(entries, [
			entry('space', '" "', true, false),
			separator(1),
			entry(
				'hostile',
				'"`"", "``", "\\", "`r", "`n", "`t", "`"`"", "````", "\\\\", "`r`r", "`n`n", "`t`t"',
				true,
				false
			),
			entry('off', '"-"', false, false),
			separator(4),
			entry('star', '"★"', true, true),
			entry('enter', '"`r", "`n"', true, false)
		]);
		// The entries are one array literal: comma-separated, none dangling.
		assert.match(text, /this\._catalogue := \[\n( {8}Map\(.*\),\n){6} {8}Map\(.*\)\n {8}\]\n/);
	});
});

test('the AutoHotkey file starts with one BOM and uses LF only', () => {
	generate(DEFS, (root) => {
		const bytes = fs.readFileSync(path.join(root, AHK));
		assert.deepEqual([...bytes.subarray(0, 3)], [0xef, 0xbb, 0xbf]);
		assert.equal(bytes.indexOf(Buffer.from([0xef, 0xbb, 0xbf]), 3), -1);
		assert.ok(!bytes.includes(13), 'no carriage return');
		// Only AutoHotkey wants the BOM.
		assert.notEqual(fs.readFileSync(path.join(root, LUA))[0], 0xef);
		assert.notEqual(fs.readFileSync(path.join(root, JS))[0], 0xef);
	});
});

test('a CR or CRLF reaching the AutoHotkey text is folded to LF', () => {
	const key = 'a\r\nb\rc';
	generate([slot(key, ['x'])], (root) => {
		assert.ok(read(root, AHK).includes('Map("key", "a\nb\nc", '));
	});
});

test('the page list holds only the characters enabled by default, without the magic key', () => {
	generate(DEFS, (root) => {
		const context = vm.createContext({});
		vm.runInContext(read(root, JS), context);
		const chars = vm.runInContext('DEFAULT_TERMINATOR_CHARS', context);
		assert.deepEqual([...chars], [' ', ...HOSTILE, '\r', '\n']);
		assert.ok(vm.runInContext('Object.isFrozen(DEFAULT_TERMINATOR_CHARS)', context));
	});
});

test('the run names each file it wrote, relative to the repository', () => {
	generate(DEFS, (root, run) => {
		const lines = run.stdout.trim().split('\n');
		assert.deepEqual(
			lines.slice(1, 4),
			[AHK, LUA, JS].map((rel) => `  written: ${path.normalize(rel)}`)
		);
		assert.match(lines[0], /^codegen:terminators — generating/);
		assert.equal(lines[4], 'codegen:terminators — done.');
	});
});

test('the shipped catalogue regenerates the three committed files', () => {
	withTree({ copy: [SCRIPT, SPEC] }, (root) => {
		assert.equal(runScript(root, SCRIPT).status, 0);
		for (const rel of [AHK, LUA, JS])
			assert.equal(read(root, rel), fs.readFileSync(path.join(REPO, rel), 'utf8'), rel);
	});
});

// ==========================================
// ==========================================
// ======= 3/ Refusals =====================
// ==========================================
// ==========================================

for (const [name, extra] of [
	['a literal label', { label: 'Space' }],
	['an empty literal label', { label: '' }],
	['no label key', { label_key: undefined }],
	['the label key of another slot', { label_key: 'terminators.label_tab' }]
]) {
	test(`a built-in slot with ${name} stops the run before anything is written`, () => {
		generate([slot('space', [' '], extra)], (root, run) => {
			assert.notEqual(run.status, 0);
			assert.ok(
				run.stderr.includes(
					'terminator "space" must declare label_key "terminators.label_space" and no literal label'
				),
				run.stderr
			);
			for (const rel of [AHK, LUA, JS]) assert.ok(!fs.existsSync(path.join(root, rel)), rel);
		});
	});
}
