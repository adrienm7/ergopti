// tools/test/tools-codegen/m-s/metrics-constants.test.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Constants Generators Behaviour
 * DESCRIPTION:
 * Runs codegen-metrics-vault.cjs and codegen-ledger-rows.cjs on fixture
 * catalogs, loads the Lua they wrote, reads the AutoHotkey and checks refusals.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { REPO, sandbox } = require('../helpers/script-tree-icons.cjs');

const VAULT = `${repoPath('{tools.codegen}')}/metrics/codegen-metrics-vault.cjs`;
const LEDGER = `${repoPath('{tools.codegen}')}/metrics/codegen-ledger-rows.cjs`;
const CATALOG = `${repoPath('{metrics}')}/catalog/common`;
const GENERATED = `${repoPath('{metrics}')}/_generated`;
const WINDOWS = `${repoPath('{ergoptia.windows}')}/_generated`;

function fixture(t, script, name, data) {
	const box = sandbox(
		(cleanup) => t.after(cleanup),
		[
			script,
			`${repoPath('{tools.lib}')}/host/generated-outputs.cjs`,
			`${repoPath('{tools.lib}')}/flat-constants.cjs`
		]
	);
	box.write(`${CATALOG}/${name}`, JSON.stringify(data));
	return box;
}

/** Loads a generated Lua table and returns it as « dotted.path=value » lines. */
function luaRows(box, file) {
	box.write(
		'probe.lua',
		[
			'local function walk(v, at)',
			'  if type(v) ~= "table" then print(at .. "=" .. type(v) .. ":" .. (tostring(v):gsub("\\n", "LF"):gsub("\\r", "CR"):gsub("\\t", "TAB"))) return end',
			'  for k, item in pairs(v) do walk(item, at .. "." .. (tostring(k):gsub("\\n", "LF"):gsub("\\r", "CR"):gsub("\\t", "TAB"))) end',
			'end',
			'walk(dofile(arg[1]), "")'
		].join('\n')
	);
	return execFileSync('luajit', [box.abs('probe.lua'), box.abs(file)], { encoding: 'utf8' })
		.trimEnd()
		.split('\n')
		.sort();
}

// ==================================
// ==================================
// ======= 1/ Vault constants =======
// ==================================
// ==================================

// The real catalog's shape, so every constant Windows reads has a value.
const vault = () => JSON.parse(fs.readFileSync(path.join(REPO, CATALOG, 'vault.json'), 'utf8'));

test('each vault value reaches Lua and its Windows constant with its type', (t) => {
	const data = vault();
	data.envelope.marker = 'MARK 1';
	data.envelope.key_bytes = 77;
	data.extra = { only_lua: 'x', count: 3 };
	const box = fixture(t, VAULT, 'vault.json', data);
	const run = box.run(VAULT);
	assert.equal(run.status, 0, run.stderr);
	const rows = luaRows(box, `${GENERATED}/privacy/vault_data.lua`);
	const expected = Object.entries(data)
		.filter(([name]) => name !== '_description')
		.flatMap(([group, values]) =>
			Object.entries(values).map(([name, value]) => `.${group}.${name}=${typeof value}:${value}`)
		);
	assert.deepEqual(rows, expected.sort());
	const ahk = box.read(`${WINDOWS}/metrics_vault.ahk`);
	assert.ok(ahk.startsWith('\uFEFF; windows/_generated/metrics_vault.ahk\n'));
	assert.match(ahk, /^global KL_VAULT_MARKER := "MARK 1"$/m);
	assert.match(ahk, /^global KL_VAULT_KEY_BYTES := 77$/m);
	assert.doesNotMatch(ahk, /only_lua|"x"/);
});

test('the committed vault outputs are current for --check, and drift fails it', (t) => {
	const box = fixture(t, VAULT, 'vault.json', vault());
	const missing = box.run(VAULT, ['--check']);
	assert.equal(missing.status, 1);
	assert.match(
		missing.stderr,
		/Stale metrics vault constants: .*vault_data\.lua, .*metrics_vault\.ahk\./
	);
	for (const file of [`${GENERATED}/privacy/vault_data.lua`, `${WINDOWS}/metrics_vault.ahk`])
		box.write(file, fs.readFileSync(path.join(REPO, file)));
	const current = box.run(VAULT, ['--check']);
	assert.equal(current.status, 0, current.stderr);
});

for (const [name, damage, message] of [
	['a capitalised name', (d) => (d.envelope.Bad = 1), 'envelope.Bad is no constant name.'],
	['a capitalised group', (d) => (d.Group = { a: 1 }), 'Group.a is no constant name.'],
	['a name with a dash', (d) => (d.envelope['a-b'] = 1), 'envelope.a-b is no constant name.'],
	['a double quote', (d) => (d.envelope.marker = 'a"b'), 'envelope.marker must be'],
	['a backslash', (d) => (d.envelope.marker = 'a\\b'), 'envelope.marker must be'],
	['a backtick', (d) => (d.envelope.marker = 'a`b'), 'envelope.marker must be'],
	['a newline', (d) => (d.envelope.marker = 'a\nb'), 'envelope.marker must be'],
	['a non ASCII letter', (d) => (d.envelope.marker = 'é'), 'envelope.marker must be'],
	['an empty text', (d) => (d.envelope.marker = ''), 'envelope.marker must be'],
	['zero', (d) => (d.envelope.key_bytes = 0), 'envelope.key_bytes must be'],
	['a fraction', (d) => (d.envelope.key_bytes = 1.5), 'envelope.key_bytes must be'],
	['a boolean', (d) => (d.envelope.key_bytes = true), 'envelope.key_bytes must be'],
	[
		'a value Windows reads removed',
		(d) => delete d.envelope.marker,
		'KL_VAULT_MARKER reads the missing envelope.marker.'
	],
	[
		'a whole group Windows reads removed',
		(d) => delete d.backup,
		'KL_BACKUP_STATE_FILE reads the missing backup.state_file.'
	]
])
	test(`a vault catalog with ${name} is refused`, (t) => {
		const data = vault();
		damage(data);
		const box = fixture(t, VAULT, 'vault.json', data);
		const run = box.run(VAULT);
		assert.notEqual(run.status, 0);
		assert.ok(run.stderr.includes(message), run.stderr);
		assert.equal(box.exists(`${GENERATED}/privacy/vault_data.lua`), false);
	});

// ==================================
// ==================================
// ======= 2/ Ledger rows ===========
// ==================================
// ==================================

const ledger = () => ({
	format_version: 3,
	ledger_version: 7,
	idle_cut_ms: 500,
	max_events: 40,
	max_events_json_bytes_per_keystroke: 90,
	boundary_markers: ['[ENTER]', '[TAB2]'],
	control_tokens: { '\r\n': '[ENTER]', '\t': '[TAB2]' },
	meta_keys: { dt: 'delay', src: 'source' }
});

test('the ledger rule reaches both engines', (t) => {
	const box = fixture(t, LEDGER, 'ledger_rows.json', ledger());
	const run = box.run(LEDGER);
	assert.equal(run.status, 0, run.stderr);
	assert.deepEqual(luaRows(box, `${GENERATED}/journal/row_format_data.lua`), [
		'.boundary_markers.[ENTER]=boolean:true',
		'.boundary_markers.[TAB2]=boolean:true',
		'.control_tokens.CRLF=string:[ENTER]',
		'.control_tokens.TAB=string:[TAB2]',
		'.format_version=number:3',
		'.idle_cut_ms=number:500',
		'.ledger_version=number:7',
		'.max_events=number:40',
		'.max_events_json_bytes_per_keystroke=number:90',
		'.meta_keys.dt=boolean:true',
		'.meta_keys.src=boolean:true'
	]);
	const lua = box.read(`${GENERATED}/journal/row_format_data.lua`);
	assert.ok(
		lua.startsWith(
			'--- common/metrics/engine/journal/row_format_data.lua\n\n' +
				`--- Generated by ${repoPath('{tools.codegen}')}/metrics/codegen-ledger-rows.cjs; do not edit.\n` +
				'--- Source: common/metrics/data/ledger_rows.json.\nreturn {\n'
		)
	);
	// One entry per line, so a change to the catalog diffs as one line.
	assert.ok(lua.includes('\t\t["[ENTER]"] = true,\n\t\t["[TAB2]"] = true,\n'));
	assert.ok(lua.includes('\t\t["\\r\\n"] = "[ENTER]",\n\t\t["\\t"] = "[TAB2]",\n'));
	assert.ok(lua.includes('\t\tdt = true,\n\t\tsrc = true,\n'));
	const checked = box.run(LEDGER, ['--check']);
	assert.equal(checked.stdout, '[OK] The ledger row format constants are current.\n');
	const ahk = box.read(`${WINDOWS}/ledger_rows.ahk`);
	assert.ok(
		ahk.includes(
			`; Generated by ${repoPath('{tools.codegen}')}/metrics/codegen-ledger-rows.cjs; do not edit.\n`
		)
	);
	assert.ok(ahk.includes('; Source: common/metrics/data/ledger_rows.json.\n\n'));
	assert.ok(ahk.includes('; Functions, so the tables exist however early an include runs.\n'));
	assert.ok(ahk.startsWith('\uFEFF; windows/_generated/ledger_rows.ahk\n'));
	for (const line of [
		'global LEDGER_ROW_FORMAT_VERSION := 3',
		'global LEDGER_VERSION := 7',
		'global LEDGER_ROW_IDLE_CUT_MS := 500',
		'global LEDGER_ROW_MAX_EVENTS := 40',
		'global LEDGER_ROW_MAX_EVENTS_JSON_BYTES := 90'
	])
		assert.ok(ahk.split('\n').includes(line), line);
	assert.ok(
		ahk.includes(
			'LedgerRowBoundaryMarkers() {\n\tstatic Markers := Map(\n\t\t"[ENTER]", true,\n\t\t"[TAB2]", true\n\t)\n\treturn Markers\n}\n'
		)
	);
	assert.ok(
		ahk.includes(
			'LedgerRowMetaKeys() {\n\tstatic Keys := Map(\n\t\t"dt", true,\n\t\t"src", true\n\t)\n\treturn Keys\n}\n'
		)
	);
});

const numbers = [
	'format_version',
	'ledger_version',
	'idle_cut_ms',
	'max_events',
	'max_events_json_bytes_per_keystroke'
];
for (const [name, damage, message] of [
	...numbers.flatMap((key) =>
		[0, 1.5, '3'].map((value) => [
			`${key} = ${JSON.stringify(value)}`,
			(d) => (d[key] = value),
			`${key} must be a positive integer.`
		])
	),
	['a marker with a head', (d) => d.boundary_markers.push(' [A]'), 'invalid boundary marker'],
	['a lowercase marker', (d) => d.boundary_markers.push('[a]'), 'invalid boundary marker [a].'],
	['a bare marker', (d) => d.boundary_markers.push('TAB'), 'invalid boundary marker TAB.'],
	['a marker with a tail', (d) => d.boundary_markers.push('[A] '), 'invalid boundary marker'],
	['a printable token', (d) => (d.control_tokens['\ta'] = '[A]'), 'invalid control token "\\ta".'],
	[
		'a token led by text',
		(d) => (d.control_tokens['a\t'] = '[A]'),
		'invalid control token "a\\t".'
	],
	['a token to no marker', (d) => (d.control_tokens['\n'] = 'A'), 'invalid control token "\\n".'],
	['a meta key with a digit', (d) => (d.meta_keys.a1 = ''), 'invalid meta key a1.'],
	['a capitalised meta key', (d) => (d.meta_keys.Ab = ''), 'invalid meta key Ab.']
])
	test(`a ledger catalog with ${name} is refused`, (t) => {
		const data = ledger();
		damage(data);
		const box = fixture(t, LEDGER, 'ledger_rows.json', data);
		const run = box.run(LEDGER);
		assert.notEqual(run.status, 0);
		assert.ok(run.stderr.includes(`ledger_rows.json: ${message}`), run.stderr);
		assert.equal(box.exists(`${WINDOWS}/ledger_rows.ahk`), false);
	});
