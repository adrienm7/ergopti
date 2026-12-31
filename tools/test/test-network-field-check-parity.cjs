// tools/test/test-network-field-check-parity.cjs

/**
 * ==============================================================================
 * MODULE: Network Field Check Parity
 * DESCRIPTION:
 * The Debug menu's « Test network (PAC, proxy, download) » exists on every
 * driver: macOS and Linux run the shared Lua steps
 * (common/core/network/engine/field_check_network.lua), Windows runs the same steps in
 * AutoHotkey (windows/diagnostics/ui/field_check/network_check.ahk). This gate pins what
 * keeps the three reports comparable when a maintainer pastes one back:
 * 1. the Lua and AutoHotkey step lists are the same identities in the same order
 *    (macOS and Linux then report the PLAN_STEPS the Windows check does not have yet);
 * 2. every step has its label in every locale;
 * 3. the menu row is declared once, for every platform, with no platform reason,
 *    and each driver routes it to its check;
 * 4. no driver spells a URL into the evidence: the check files carry no
 *    literal address except the documented Atom feed template.
 * ==============================================================================
 */

'use strict';
const { LOCALE_COUNT } = require('../lib/text/locale-set.cjs');

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
// The Linux tray root is read with its split section modules folded back in.
const { readSourceFile } = require('../lib/menu/linux-menu-parts.cjs');

const root = path.resolve(__dirname, '..', '..');
const sp = path.join(root, 'apps', 'ergoptia', 'src');
const read = (...parts) => readSourceFile(path.join(sp, ...parts));

let passed = 0;
const check = (label, action) => {
	try {
		action();
	} catch (error) {
		error.message = `${label}: ${error.message}`;
		throw error;
	}
	passed++;
};

const luaSource = read('common', 'core', 'network', 'engine', 'field_check_network.lua');
const ahkSource = read('windows', 'diagnostics', 'ui', 'field_check', 'network_check.ahk');

/** The quoted identities of a Lua `{ "a", "b" }` or AutoHotkey `["a", "b"]` list. */
const identities = (list) => [...list.matchAll(/"([a-z_]+)"/g)].map((match) => match[1]);

const luaSteps = identities(/M\.STEP_IDS = \{([^}]*)\}/.exec(luaSource)?.[1] ?? '');
const ahkSteps = identities(/NETWORK_CHECK_STEPS := \[([^\]]*)\]/.exec(ahkSource)?.[1] ?? '');

check('the Lua step list is declared', () => {
	assert.ok(luaSteps.length >= 7, `only ${luaSteps.length} step(s) found in the Lua definition`);
});

check('Windows reports the same steps in the same order as macOS and Linux', () => {
	assert.deepEqual(ahkSteps, luaSteps);
});

const planSteps = identities(/M\.PLAN_STEPS = \{([^}]*)\}/.exec(luaSource)?.[1] ?? '');

check('the macOS and Linux only steps are declared apart from the shared list', () => {
	assert.deepEqual(planSteps, ['route_plan', 'proxy_relay']);
	for (const step of planSteps)
		assert.equal(luaSteps.includes(step), false, `${step} is in the Windows list`);
});

check('the Lua chain steps are a suffix of the full list', () => {
	const chain = identities(/M\.CHAIN_STEPS = \{([^}]*)\}/.exec(luaSource)?.[1] ?? '');
	assert.deepEqual(luaSteps.slice(luaSteps.length - chain.length), chain);
});

check('every step has a label in every locale', () => {
	const dir = path.join(sp, 'common', 'core', 'i18n', 'data', 'locales');
	const locales = fs.readdirSync(dir).filter((file) => file.endsWith('.json'));
	assert.equal(locales.length, LOCALE_COUNT);
	for (const file of locales) {
		const strings = JSON.parse(fs.readFileSync(path.join(dir, file), 'utf8'));
		for (const id of [...luaSteps, ...planSteps, 'internal_error']) {
			const key = `field_check.step.${id}`;
			assert.equal(typeof strings[key], 'string', `${file} misses ${key}`);
			assert.notEqual(strings[key], '', `${file} has an empty ${key}`);
		}
		assert.equal(
			typeof strings['menu.debug.field_check_network'],
			'string',
			`${file} misses the row label`
		);
	}
});

check('the menu row is declared once, for every platform, without a platform reason', () => {
	const manifest = JSON.parse(read('common', 'menu', '_generated', 'menu_manifest.json'));
	const rows = [];
	(function walk(node) {
		if (Array.isArray(node)) node.forEach(walk);
		else if (node && typeof node === 'object') {
			if (node.id === 'field_check_network') rows.push(node);
			Object.values(node).forEach(walk);
		}
	})(manifest);
	assert.equal(rows.length, 1, `the row is declared ${rows.length} time(s)`);
	assert.equal(rows[0].platforms, undefined, 'the row is limited to some platforms');
	assert.equal(rows[0].reason_key, undefined, 'a row for every platform needs no platform reason');
	assert.equal(rows[0].i18n, 'menu.debug.field_check_network');
});

check('each driver routes the row to its check', () => {
	assert.match(
		read('macos', 'diagnostics', 'ui', 'field_check', 'init.lua'),
		/field_check_network = \{ check = "network"/
	);
	assert.match(
		read('windows', 'menu', 'ui', 'builder', 'menu_init.ahk'),
		/MenuCommand\.FIELD_CHECK_NETWORK, NetworkCheck_Command/
	);
	assert.match(
		read('linux', 'menu', 'ui', 'builder', 'builder.lua'),
		/\[COMMAND\.FIELD_CHECK_NETWORK\] = function\(\) require\("diagnostics\.ui\.field_check\.network_check"\)\.run\(\) end/
	);
});

check('the Windows file is included by the driver and by the suite', () => {
	assert.match(
		read('windows', 'Ergoptia.ahk'),
		/^#Include diagnostics\/ui\/field_check\/network_check\.ahk$/m
	);
	assert.match(
		read('windows', 'tests', 'run_all.ahk'),
		/^#Include \.\.\/diagnostics\/ui\/field_check\/network_check\.ahk$/m
	);
	assert.match(
		read('windows', 'tests', 'run_all.ahk'),
		/^#Include unit\/diagnostics\/ui\/test_network_check\.ahk$/m
	);
});

check('the check files spell no address of their own', () => {
	const files = [
		luaSource,
		ahkSource,
		read('linux', 'core', 'network', 'adapters', 'check_ports.lua'),
		read('linux', 'diagnostics', 'ui', 'field_check', 'network_check.lua')
	];
	for (const source of files) {
		const addresses = source.match(/https?:\/\/[^\s"')]+/g) ?? [];
		assert.deepEqual(
			addresses,
			[],
			`an address is spelled in a check file: ${addresses.join(', ')}`
		);
	}
});

console.log(`[OK] network field check parity: ${passed} check(s)`);
