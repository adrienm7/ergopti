// tools/test/tools-codegen/h-l/log-export.test.cjs

/**
 * ==============================================================================
 * MODULE: Log Export Codegen Behaviour
 * DESCRIPTION:
 * codegen-log-export.cjs carries the privacy scrub rules to the drivers, so a
 * bad value must stop it before it writes, and a good one must arrive as the
 * same string in Lua and in AutoHotkey.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { load } = require('../helpers/memory-sandbox.cjs');
const { appPath } = require('../../../lib/paths.cjs');

const SOURCE = appPath('common/core/logger/data/log_export.toml');
const LUA = appPath('common/core/logger/_generated/log_export_data.lua');
const AHK = appPath('windows/_generated/log_export_data.ahk');

/** A TOML basic string: JSON escapes are all valid TOML escapes. */
const q = (value) => JSON.stringify(value);

const ARCHIVE = {
	days: '3',
	name_prefix: q('ergopti_logs'),
	extension: q('zip'),
	crash_report_extension: q('json')
};
const RULES = [
	{ marker: q('typed='), cut: q('') },
	{ marker: q('prompt'), cut: q(']') }
];

/** The source file from raw TOML values; an undefined value leaves its key out. */
function toml({ archive = {}, withheld = q('<withheld>'), rules = RULES, head = null } = {}) {
	if (head !== null) return head;
	const table = (values) =>
		Object.entries(values)
			.filter(([, value]) => value !== undefined)
			.map(([key, value]) => `${key} = ${value}\n`)
			.join('');
	return (
		`[archive]\n${table({ ...ARCHIVE, ...archive })}` +
		`[scrub]\n${table({ withheld })}` +
		rules.map((rule) => `[[scrub.rules]]\n${table(rule)}`).join('')
	);
}

const generate = (options) =>
	load('metrics/codegen-log-export.cjs', { files: { [SOURCE]: toml(options) } });

test('the Lua data is a table of the archive settings and rules in order', () => {
	const { writes, exit, logs } = generate();
	assert.equal(exit, null);
	const lua = writes.get(LUA);
	assert.ok(
		lua.endsWith(
			'\nreturn {\n' +
				'\tdays = 3,\n' +
				'\tname_prefix = "ergopti_logs",\n' +
				'\textension = "zip",\n' +
				'\tcrash_report_extension = "json",\n' +
				'\twithheld = "<withheld>",\n' +
				'\trules = {\n' +
				'\t\t{ marker = "typed=", cut = "" },\n' +
				'\t\t{ marker = "prompt", cut = "]" },\n' +
				'\t},\n' +
				'}\n'
		),
		lua
	);
	assert.ok(lua.startsWith('--- common/core/logger/_generated/log_export_data.lua\n'));
	assert.equal(logs.at(-1), '[OK] log export data generated: 3 day(s), 2 scrub rule(s).');
});

test('the AutoHotkey data is a BOM-led function returning the same values', () => {
	const ahk = generate().writes.get(AHK);
	assert.ok(ahk.startsWith('\uFEFF; _generated/log_export_data.ahk\n'));
	assert.match(ahk, /#Requires AutoHotkey v2\.0\n/);
	assert.ok(
		ahk.endsWith(
			'\nLogExportData() {\n' +
				'\treturn Map(\n' +
				'\t\t"days", 3,\n' +
				'\t\t"name_prefix", "ergopti_logs",\n' +
				'\t\t"extension", "zip",\n' +
				'\t\t"crash_report_extension", "json",\n' +
				'\t\t"withheld", "<withheld>",\n' +
				'\t\t"rules", [\n' +
				'\t\t\tMap("marker", "typed=", "cut", ""),\n' +
				'\t\t\tMap("marker", "prompt", "cut", "]"),\n' +
				'\t\t]\n' +
				'\t)\n' +
				'}\n'
		),
		ahk
	);
});

test('quotes, backslashes and backticks arrive as the same characters in both', () => {
	const marker = 'a"b\\c`d';
	const cut = '\\\\""``';
	const { writes } = generate({ rules: [{ marker: q(marker), cut: q(cut) }] });
	const lua = writes.get(LUA);
	const run = spawnSync(
		'lua',
		['-e', 'local t = load(io.read("a"))(); io.write(t.rules[1].marker, "\\n", t.rules[1].cut)'],
		{
			input: lua,
			encoding: 'utf8'
		}
	);
	if (run.error && run.error.code === 'ENOENT')
		assert.ok(lua.includes('{ marker = "a\\"b\\\\c`d", cut = "\\\\\\\\\\"\\"``" },'), lua);
	else assert.equal(run.stdout, `${marker}\n${cut}`);
	// AutoHotkey escapes with the backtick; a backslash is an ordinary character.
	assert.ok(
		writes.get(AHK).includes('Map("marker", "a`"b\\c``d", "cut", "\\\\`"`"````"),'),
		writes.get(AHK)
	);
});

test('every string field is escaped, not only the rules', () => {
	const { writes } = generate({
		archive: {
			name_prefix: q('a`'),
			extension: q('b`'),
			crash_report_extension: q('c`')
		},
		withheld: q('"w"\\')
	});
	for (const text of ['"a``"', '"b``"', '"c``"', '"`"w`"\\"'])
		assert.ok(writes.get(AHK).includes(text), text);
	assert.ok(writes.get(LUA).includes('withheld = "\\"w\\"\\\\",'));
});

test('the days kept run from 1 to 31', () => {
	for (const days of ['1', '31'])
		assert.ok(generate({ archive: { days } }).writes.get(LUA).includes(`days = ${days},`));
});

test('each invalid source stops with its reason before writing anything', () => {
	const range = 'archive.days must be a whole number of days from 1 to 31.';
	const nonEmpty = (field) => `${field} must be a single-line non-empty string.`;
	const cases = [
		[{ head: '[scrub]\nwithheld = "w"\n' }, '[archive] is missing.'],
		[{ head: '[archive]\ndays = 1\n' }, '[scrub] is missing.'],
		[{ archive: { days: '0' } }, range],
		[{ archive: { days: '32' } }, range],
		[{ archive: { days: '1.5' } }, range],
		[{ archive: { days: '"3"' } }, range],
		[{ archive: { days: undefined } }, range],
		[{ archive: { name_prefix: q('') } }, nonEmpty('archive.name_prefix')],
		[{ archive: { extension: '1' } }, nonEmpty('archive.extension')],
		[
			{ archive: { crash_report_extension: undefined } },
			nonEmpty('archive.crash_report_extension')
		],
		[{ withheld: q('') }, nonEmpty('scrub.withheld')],
		[{ withheld: q('a\nb') }, nonEmpty('scrub.withheld')],
		[{ withheld: q('a\rb') }, nonEmpty('scrub.withheld')],
		[{ withheld: q('a\u0000b') }, nonEmpty('scrub.withheld')],
		[{ rules: [] }, '[[scrub.rules]] declares no rule.'],
		[{ head: `${toml({ rules: [] })}rules = []\n` }, '[[scrub.rules]] declares no rule.'],
		[{ head: `${toml({ rules: [] })}rules = "x"\n` }, '[[scrub.rules]] declares no rule.'],
		[{ rules: [RULES[0], { cut: q('') }] }, nonEmpty('scrub.rules[1].marker')],
		[{ rules: [{ marker: q(''), cut: q('') }] }, nonEmpty('scrub.rules[0].marker')],
		[{ rules: [{ marker: q('m') }] }, 'scrub.rules[0].cut must be a single-line string.'],
		[
			{ rules: [{ marker: q('m'), cut: q('\n') }] },
			'scrub.rules[0].cut must be a single-line string.'
		],
		[
			{ rules: [RULES[0], { marker: RULES[0].marker, cut: q('x') }] },
			'scrub.rules[1].marker repeats "typed=".'
		]
	];
	for (const key of ['name_prefix', 'extension', 'crash_report_extension'])
		for (const forbidden of '\\/:*?"<>|')
			cases.push([
				{ archive: { [key]: q(`a${forbidden}b`) } },
				`archive.${key} must be usable in a file name.`
			]);
	for (const [options, message] of cases) {
		const { exit, errors, writes } = generate(options);
		assert.equal(exit, 1, message);
		assert.equal(errors[0], `[ERROR] log_export.toml: ${message}`);
		assert.equal(writes.size, 0, message);
	}
});
