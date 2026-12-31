// tools/test/test-field-report-row.cjs

/**
 * ==============================================================================
 * MODULE: Field Report Row Tests
 * DESCRIPTION:
 * Pins Débogage's « Lancer le field report (tous les tests) » on every driver
 * (maintainer decisions, 2026-11-24):
 * 1. the row stands in the Debug menu just before the « Tests » submenu, is
 *    offered on every driver and is not a row of Tests;
 * 2. each driver routes it to its in-app field report, which hands the
 *    driver's own field run session its steps (no second runner: no plan file
 *    lists steps);
 * 3. the Windows driver includes its report and the AHK suite runs its tests
 *    (AutoHotkey cannot run here, so its wiring is read from source);
 * 4. every step a driver declares has its own title in every locale, and every
 *    literal value a field check step reports has its text in every locale
 *    (field report 2026-12-09: steps 7 to 36 read as raw ids and about twenty
 *    values were looked up as missing keys).
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/product/products.cjs');

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.resolve(__dirname, '../..');
const BASE = path.join(ROOT, 'apps/ergoptia/src');
const ROW = 'field_report';
// The source line that routes the row on each driver
const ROUTES = {
	ahk: [
		'windows/menu/ui/builder/menu_init.ahk',
		'MenuCommand.FIELD_REPORT, (*) => FieldReport_Command(),'
	],
	hs: [
		'macos/menu/ui/builder/builder.lua',
		'[COMMAND.FIELD_REPORT] = function() require("diagnostics.ui.field_check").run_field_report() end,'
	],
	linux: [
		'linux/diagnostics/ui/menu_debug.lua',
		'[COMMAND.FIELD_REPORT] = function() require("diagnostics.ui.field_check.field_report").run() end,'
	]
};
// Each driver's in-app submit on its field run session
const SUBMITS = {
	ahk: [
		'windows/diagnostics/ui/field_check/field_report.ahk',
		'Session.SubmitInApp(Observer, &Reason)'
	],
	hs: ['macos/diagnostics/ui/field_check/init.lua', 'session:submit_in_app({'],
	linux: ['linux/diagnostics/ui/field_check/field_report.lua', 'session:submit_in_app({']
};

const readText = (relative) => fs.readFileSync(path.join(BASE, relative), 'utf8');
const manifest = JSON.parse(readText('common/menu/_generated/menu_manifest.json'));
let checks = 0;

/** Runs one named check. */
function check(name, body) {
	body();
	checks++;
	console.log(`PASS ${name}`);
}

check('the row stands just before Tests on every driver and is not a row of Tests', () => {
	const debug = manifest.debug_menu;
	const at = debug.findIndex((row) => row.id === ROW);
	assert(at >= 0, 'the Debug menu declares the field report row');
	assert.equal(debug[at].type, 'command');
	assert.equal(debug[at + 1].id, 'debug_tests', 'it stands just before Tests');
	assert.equal(debug[at].platforms, undefined, 'every driver offers it');
	assert(!manifest.debug_tests_menu.some((row) => row.id === ROW), 'it is not inside Tests');
});

check('each driver routes the row to its in-app run on its own field run session', () => {
	for (const [platform, [file, line]] of Object.entries(ROUTES))
		assert(readText(file).includes(line), `${platform}: ${file} does not route ${ROW}`);
	for (const [platform, [file, line]] of Object.entries(SUBMITS))
		assert(
			readText(file).includes(line),
			`${platform}: ${file} does not hand the session its steps`
		);
	assert(
		!fs.existsSync(path.join(BASE, 'common/diagnostics/data/field_check_all.json')),
		'no plan file lists the steps a second time'
	);
});

check('the Windows driver includes its report and the AHK suite runs its tests', () => {
	assert(
		/^#Include diagnostics\/ui\/field_check\/field_report\.ahk$/m.test(
			readText('windows/Ergoptia.ahk')
		),
		'the Windows driver includes its report'
	);
	const runner = readText('windows/tests/run_all.ahk');
	assert(
		/^#Include \.\.\/diagnostics\/ui\/field_check\/field_report\.ahk$/m.test(runner),
		'the AHK suite loads it'
	);
	assert(
		/^#Include unit\/diagnostics\/ui\/test_field_report\.ahk$/m.test(runner),
		'the AHK suite runs its tests'
	);
});

const LOCALES_DIR = path.join(BASE, 'common/core/i18n/data/locales');
const locales = fs
	.readdirSync(LOCALES_DIR)
	.filter((name) => name.endsWith('.json'))
	.map((name) => [
		name,
		fillCatalogue(JSON.parse(fs.readFileSync(path.join(LOCALES_DIR, name), 'utf8')))
	]);

/**
 * Asserts that every locale holds every key.
 * @param {string[]} keys
 * @param {string} what
 */
function assertEveryLocale(keys, what) {
	assert(locales.length === 21, `21 locales, found ${locales.length}`);
	const missing = [];
	for (const [name, catalogue] of locales)
		for (const key of keys)
			if (typeof catalogue[key] !== 'string' || catalogue[key] === '')
				missing.push(`${name}:${key}`);
	assert.deepEqual(missing, [], `${what} missing`);
}

check('every field run step of every driver has its title in every locale', () => {
	const ids = new Set();
	for (const file of [
		'macos/diagnostics/data/field_run.json',
		'linux/diagnostics/data/field_run_steps.json',
		'windows/diagnostics/data/field_run_steps.json'
	]) {
		const declaration = JSON.parse(readText(file));
		for (const step of declaration.steps) ids.add(step.id);
		if (declaration.guard_step) ids.add(declaration.guard_step);
	}
	assert(ids.size > 40, 'the declarations list the steps');
	assertEveryLocale(
		[...ids].map((id) => `field_report.step_title.${id}`),
		'step titles'
	);
});

/**
 * The arguments of the call whose opening parenthesis is at `start`.
 * @param {string} source
 * @param {number} start
 * @returns {string[]}
 */
function callArguments(source, start) {
	const args = [];
	let depth = 0;
	let current = '';
	let quote = null;
	for (let index = start; index < source.length; index++) {
		const char = source[index];
		if (quote) {
			current += char;
			if (char === '\\') current += source[++index];
			else if (char === quote) quote = null;
		} else if (char === '"' || char === "'") {
			quote = char;
			current += char;
		} else if (char === '(') {
			if (depth++ > 0) current += char;
		} else if (char === ')') {
			if (--depth === 0) return [...args, current];
			current += char;
		} else if (char === ',' && depth === 1) {
			args.push(current);
			current = '';
		} else current += char;
	}
	return args;
}

/** Every Lua file under a folder. */
function luaFiles(relative) {
	const folder = path.join(BASE, relative);
	return fs
		.readdirSync(folder, { recursive: true })
		.filter((name) => name.endsWith('.lua'))
		.map((name) => path.join(relative, name));
}

check('every literal value a field check step reports has its text in every locale', () => {
	// The value families field_check/report.lua fills from one template
	const families = [/^http_\d+_direct$/, /^http_\d+$/, /^required_\w+$/];
	const tokens = new Set();
	const files = [
		...luaFiles('macos/diagnostics/engine/field_check'),
		...luaFiles('common/core/network/engine'),
		...luaFiles('common/layouts/engine/composer')
	];
	for (const file of files) {
		const source = readText(file);
		for (const call of source.matchAll(/report\.step\(/g)) {
			const args = callArguments(source, call.index + call[0].length - 1);
			if (args.length < 3) continue;
			const value = args.slice(2).join(' ');
			for (const literal of value.matchAll(/"([^"]*)"/g)) {
				const before = value.slice(0, literal.index).trimEnd();
				const after = value.slice(literal.index + literal[0].length).trimStart();
				// A prefix, a comparison or an index is not a reported token
				if (/(\.\.|==|~=|\[)$/.test(before) || /^(\.\.|==|~=|\])/.test(after)) continue;
				if (!/^[a-z][a-z0-9_-]*$/.test(literal[1])) continue;
				if (families.some((family) => family.test(literal[1]))) continue;
				tokens.add(literal[1]);
			}
			if (value.includes('yes_no(')) tokens.add('yes').add('no');
		}
	}
	assert(tokens.size > 50, `the scan finds the reported values (${tokens.size})`);
	assertEveryLocale(
		[...tokens].map((token) => `field_check.value.${token}`),
		'step values'
	);
});

console.log(`[OK] field report row (${checks} checks).`);
