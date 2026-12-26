// tools/test/tools-codegen/m-s/personal-info-defaults.test.cjs

/**
 * ==============================================================================
 * MODULE: Personal-Info Defaults Codegen Behaviour
 * DESCRIPTION:
 * Calls the exported renderer and main() of
 * codegen-personal-info-defaults.cjs on fixtures: the Lua module is loaded with
 * LuaJIT, the AutoHotkey maps are decoded, and every malformed declaration must
 * be refused before anything is written.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const codegen = require('../../../codegen/hotstrings/codegen-personal-info-defaults.cjs');

const data = () => ({
	$comment: 'fixture',
	info: { last_name: 'Doe "D" \\ `x` ; y', first_name: 'Zoé' },
	letters: { n: 'last_name', p: 'first_name' }
});

// ==========================================
// ==========================================
// ======= 1/ Helpers =======================
// ==========================================
// ==========================================

function inTemp(body) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'g4-personal-'));
	try {
		return body(root);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** Evaluates the Lua module and returns "table key value" lines, sorted. */
function loadLua(source) {
	return inTemp((root) => {
		const file = path.join(root, 'defaults.lua');
		fs.writeFileSync(file, source);
		const result = spawnSync(
			'luajit',
			[
				'-e',
				'local m = dofile(arg[1]) for n, t in pairs(m) do for k, v in pairs(t) do print(n .. "\\t" .. k .. "\\t" .. v) end end',
				'-',
				file
			],
			{ encoding: 'utf8', input: '' }
		);
		assert.equal(result.status, 0, result.stderr);
		return result.stdout.trim().split('\n').sort();
	});
}

/** Decodes the Map() a named AutoHotkey function returns, in source order. */
function ahkMap(source, name) {
	const body = source.match(
		new RegExp(`\\n${name}\\(\\) \\{\\n\\treturn Map\\(\\n([\\s\\S]*?)\\n\\t\\)\\n\\}\\n`)
	);
	assert.ok(body, `${name} returns one map`);
	const lines = body[1].split(',\n');
	return lines.map((line) => {
		const match = line.match(/^\t\t"((?:`.|[^"`])*)", "((?:`.|[^"`])*)"$/);
		assert.ok(match, line);
		return match.slice(1).map((s) => s.replace(/`(.)/g, '$1'));
	});
}

// ==========================================
// ==========================================
// ======= 2/ Output ========================
// ==========================================
// ==========================================

test('the Lua module returns the info and letters tables', () => {
	const { lua } = codegen.render(data());
	assert.deepEqual(loadLua(lua), [
		'info\tfirst_name\tZoé',
		'info\tlast_name\tDoe "D" \\ `x` ; y',
		'letters\tn\tlast_name',
		'letters\tp\tfirst_name'
	]);
	assert.ok(lua.startsWith('--- _shared/hotstrings/engine/personal_info/defaults.lua\n'));
	assert.ok(lua.includes('codegen-personal-info-defaults.cjs; do not edit.'));
});

test('the AutoHotkey maps hold the same pairs in source order', () => {
	const { ahk } = codegen.render(data());
	assert.deepEqual(ahkMap(ahk, 'PersonalInfoDefaultInfo'), [
		['last_name', 'Doe "D" \\ `x` ; y'],
		['first_name', 'Zoé']
	]);
	assert.deepEqual(ahkMap(ahk, 'PersonalInfoDefaultLetters'), [
		['n', 'last_name'],
		['p', 'first_name']
	]);
	// AutoHotkey escapes: backtick doubled, `" for a quote, `; so a comment cannot start.
	assert.ok(ahk.includes('"Doe `"D`" \\ ``x`` `; y"'), ahk);
});

test('main() writes both files under the given root, the AutoHotkey one with a BOM', () => {
	inTemp((root) => {
		const source = path.join(root, codegen.SOURCE);
		fs.mkdirSync(path.dirname(source), { recursive: true });
		fs.writeFileSync(source, JSON.stringify(data()));
		codegen.main(root);
		const expected = codegen.render(data());
		assert.equal(fs.readFileSync(path.join(root, codegen.LUA_OUTPUT), 'utf8'), expected.lua);
		assert.equal(fs.readFileSync(path.join(root, codegen.AHK_OUTPUT), 'utf8'), `﻿${expected.ahk}`);
		assert.ok(expected.ahk.startsWith('; _generated/personal_info_defaults.ahk\n'));
	});
});

test('main() writes nothing when the declaration is refused', () => {
	inTemp((root) => {
		const source = path.join(root, codegen.SOURCE);
		fs.mkdirSync(path.dirname(source), { recursive: true });
		fs.writeFileSync(source, JSON.stringify({ ...data(), info: {} }));
		assert.throws(() => codegen.main(root), /info is empty/);
		assert.ok(!fs.existsSync(path.join(root, codegen.LUA_OUTPUT)));
		assert.ok(!fs.existsSync(path.join(root, codegen.AHK_OUTPUT)));
	});
});

// ==========================================
// ==========================================
// ======= 3/ Refusals ======================
// ==========================================
// ==========================================

test('a declaration that is not exactly the three tables is refused', () => {
	for (const bad of [null, undefined, 3, 'text', 0, ''])
		assert.throws(() => codegen.render(bad), /must hold an object/, String(bad));
	const { $comment, info, letters } = data();
	for (const bad of [
		{ info, letters },
		{ $comment, info },
		{ $comment, letters },
		{ ...data(), extra: 1 },
		[]
	])
		assert.throws(() => codegen.render(bad), /holds exactly \$comment, info and letters/);
});

test('an empty table is refused by name', () => {
	for (const table of ['info', 'letters'])
		for (const empty of [{}, null])
			assert.throws(
				() => codegen.render({ ...data(), [table]: empty }),
				new RegExp(`${table} is empty`)
			);
});

test('a key that is no lowercase identifier or a value that is no one line is refused', () => {
	const bad = [
		['Name', 'x'],
		['_name', 'x'],
		['1name', 'x'],
		['na-me', 'x'],
		['na me', 'x'],
		['name', ''],
		['name', 3],
		['name', null],
		['name', 'a\nb'],
		['name', 'a\tb'],
		['name', 'a\u0000b'],
		['name', 'a\u001fb'],
		['name', 'a\u007fb']
	];
	for (const [key, value] of bad) {
		const info = { ...data().info, [key]: value };
		assert.throws(
			() => codegen.render({ ...data(), info }),
			{ message: `defaults.json: invalid info entry ${key}.` },
			JSON.stringify([key, value])
		);
		const letters = { ...data().letters, [key]: value };
		assert.throws(
			() => codegen.render({ ...data(), letters }),
			{ message: `defaults.json: invalid letters entry ${key}.` },
			JSON.stringify([key, value])
		);
	}
});

test('a shortcut letter must name a declared field', () => {
	for (const field of ['phone', 'constructor'])
		assert.throws(() => codegen.render({ ...data(), letters: { t: field } }), {
			message: `defaults.json: letter t names the unknown field ${field}.`
		});
});
