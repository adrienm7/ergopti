// tools/test/tools-codegen/a-g/config-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Config-Key Codegen Behaviour Tests
 * DESCRIPTION:
 * Feeds fixture schema, menu manifest and extras to the generator, then loads
 * each emitted table in its own runtime (Lua, JavaScript, CommonJS) and checks
 * that a known constant resolves and an unknown one raises.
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
const { REPO, withTree, runScript, read } = require('../helpers/script-tree.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/settings/codegen-config-keys.cjs`;
const codegen = require(path.join(REPO, SCRIPT));

// ==========================================
// ==========================================
// ======= 1/ Fixtures =====================
// ==========================================
// ==========================================

const schema = {
	$defs: {
		toggle: { type: 'object', properties: { enabled: { type: 'boolean' } } },
		alias: { $ref: '#/$defs/toggle' }
	},
	properties: {
		shortcuts: { type: 'object', properties: { caps_word: { $ref: '#/$defs/alias' } } },
		version: { type: 'number' },
		empty: null,
		flag: true
	}
};

const manifest = {
	menus: [
		{ type: 'group', id: 'group_id', path: 'menu.section' },
		{ type: 'command', id: 'open_it' },
		{ type: 'check', id: 'check_it', path: 'script.private.filter' },
		{ type: 'toggle', id: 'toggle_it' },
		{ type: 'choice', id: 'choose_it' },
		{ type: 'label', id: 'label_id' },
		{ type: 'command' },
		{ type: 'command', id: 7, path: 9 },
		null,
		'text',
		[{ type: 'command', id: 'nested_array' }]
	],
	_comment: { path: 'hidden.path', type: 'command', id: 'hidden_command' }
};

const extras = { paths: ['tap_hold.tap_keys'] };

const fixtureFiles = (over = {}) => ({
	[codegen.SCHEMA]: JSON.stringify(over.schema || schema),
	[codegen.MENU_MANIFEST]: JSON.stringify(over.manifest || manifest),
	[codegen.EXTRAS]: JSON.stringify(over.extras || extras)
});

const collectFrom = (over, body) =>
	withTree({ files: fixtureFiles(over) }, (root) => body(() => codegen.collect(root), root));

const values = (table) => table.map(([, value]) => value);

// ==========================================
// ==========================================
// ======= 2/ Collection ===================
// ==========================================
// ==========================================

test('keys come from the schema, the manifest, the extras and every ancestor', () => {
	collectFrom({}, (collect) => {
		const tables = collect();
		assert.deepEqual(tables.KEY, [
			['EMPTY', 'empty'],
			['FLAG', 'flag'],
			['MENU', 'menu'],
			['MENU_SECTION', 'menu.section'],
			['SCRIPT', 'script'],
			['SCRIPT_PRIVATE', 'script.private'],
			['SCRIPT_PRIVATE_FILTER', 'script.private.filter'],
			['SHORTCUTS', 'shortcuts'],
			['SHORTCUTS_CAPS_WORD', 'shortcuts.caps_word'],
			['SHORTCUTS_CAPS_WORD_ENABLED', 'shortcuts.caps_word.enabled'],
			['TAP_HOLD', 'tap_hold'],
			['TAP_HOLD_TAP_KEYS', 'tap_hold.tap_keys'],
			['VERSION', 'version']
		]);
		assert.deepEqual(values(tables.LEAF), [
			'caps_word',
			'empty',
			'enabled',
			'filter',
			'flag',
			'menu',
			'private',
			'script',
			'section',
			'shortcuts',
			'tap_hold',
			'tap_keys',
			'version'
		]);
		// Only what neither the schema nor a manifest row declares.
		assert.deepEqual(tables.SECTION, [
			'menu',
			'script',
			'script.private',
			'tap_hold',
			'tap_hold.tap_keys'
		]);
	});
});

test('only dispatchable manifest rows become command ids, private branches skipped', () => {
	collectFrom({}, (collect) => {
		assert.deepEqual(values(collect().COMMAND), [
			'check_it',
			'choose_it',
			'nested_array',
			'open_it',
			'toggle_it'
		]);
	});
});

test('a schema without definitions is read', () => {
	collectFrom({ schema: { properties: { solo: {} } } }, (collect) => {
		assert.ok(values(collect().KEY).includes('solo'));
	});
});

for (const [name, over, message] of [
	[
		'a reference cycle',
		{
			schema: {
				$defs: { a: { $ref: '#/$defs/b' }, b: { $ref: '#/$defs/a' } },
				properties: { x: { $ref: '#/$defs/a' } }
			}
		},
		'config.schema.json: $ref cycle at #/$defs/a'
	],
	[
		'an unresolved reference',
		{ schema: { properties: { x: { $ref: '#/$defs/gone' } } } },
		'config.schema.json: unresolved $ref #/$defs/gone'
	],
	['extras without a paths array', { extras: { paths: 'x' } }, 'expected a "paths" array'],
	[
		'no key at all',
		{ schema: {}, manifest: { rows: [{ type: 'command', id: 'a' }] }, extras: { paths: [] } },
		'no configuration key found in either source'
	],
	['no command id', { manifest: { rows: [] } }, 'menu_manifest.json names no command id'],
	[
		'a capitalised segment',
		{ extras: { paths: ['a.Bad'] } },
		'KEY: "a.Bad" is not a dotted lower-case identifier'
	],
	[
		'two keys folding to one constant',
		{ extras: { paths: ['a.b', 'a_b'] } },
		'KEY: "a.b" and "a_b" both fold to A_B'
	]
]) {
	test(`${name} is refused`, () => {
		collectFrom(over, (collect) => {
			assert.throws(collect, (error) => error.message.includes(message));
		});
	});
}

test('a table refuses a digit-led or empty segment and merges a repeated value', () => {
	for (const bad of ['1a', 'a..b', 'a-b', 'a b', ''])
		assert.throws(() => codegen.table('T', [bad]), /is not a dotted lower-case identifier/, bad);
	assert.deepEqual(codegen.table('T', ['b2', 'a', 'a', '_c']), [
		['A', 'a'],
		['B2', 'b2'],
		['_C', '_c']
	]);
});

test('a constant name upper-cases the value and folds every dot', () => {
	assert.equal(codegen.constantName('a.b.c_d'), 'A_B_C_D');
});

// ==========================================
// ==========================================
// ======= 3/ Emitted modules ===============
// ==========================================
// ==========================================

const TABLES = {
	KEY: [
		['A_B', 'a.b'],
		['C', 'c']
	],
	LEAF: [
		['B', 'b'],
		['C', 'c']
	],
	SECTION: ['a'],
	COMMAND: [
		['OPEN', 'open'],
		['SHUT', 'shut']
	]
};

test('the Lua module resolves constants and refuses unknown names and writes', () => {
	withTree({ files: { 'keys.lua': codegen.emitLua(TABLES) } }, (root) => {
		const probe = `
			local M = dofile(arg[1])
			print(M.KEY.A_B, M.KEY.C, M.LEAF.B, M.LEAF.C, M.COMMAND.OPEN, M.COMMAND.SHUT, M.SECTION)
			for _, name in ipairs({ "KEY", "LEAF", "COMMAND" }) do
				print(select(2, pcall(function() return M[name].NOPE end)))
				print(select(2, pcall(function() M[name].NOPE = 1 end)))
			end`;
		fs.writeFileSync(path.join(root, 'probe.lua'), probe);
		const lines = execFileSync('lua', [path.join(root, 'probe.lua'), path.join(root, 'keys.lua')], {
			encoding: 'utf8'
		})
			.trim()
			.split('\n');
		assert.equal(lines[0], 'a.b\tc\tb\tc\topen\tshut\tnil');
		for (const [i, name] of ['KEY', 'LEAF', 'COMMAND'].entries()) {
			// Level 2 errors point at the caller, so the typo's line is reported.
			assert.match(lines[1 + i * 2], /probe\.lua:5: /);
			assert.ok(lines[1 + i * 2].endsWith(`config_keys.${name} has no constant NOPE`));
			assert.match(lines[2 + i * 2], /probe\.lua:6: /);
			assert.ok(lines[2 + i * 2].endsWith(`config_keys.${name} is read-only (NOPE)`));
		}
	});
});

/** Checks the strict tables of one emitted JavaScript module. */
function checkStrict(tables, label) {
	assert.equal(tables.KEY.A_B, 'a.b');
	assert.equal(tables.KEY.C, 'c');
	assert.equal(tables.LEAF.B, 'b');
	assert.equal(tables.COMMAND.SHUT, 'shut');
	assert.equal(tables.KEY[Symbol.toPrimitive], undefined);
	for (const name of ['KEY', 'LEAF', 'COMMAND']) {
		assert.throws(() => tables[name].NOPE, {
			message: `${label}.${name} has no constant NOPE`
		});
		assert.throws(() => tables[name].toString, /has no constant toString/);
		assert.throws(() => {
			'use strict';
			tables[name].NOPE = 1;
		}, TypeError);
	}
	assert.ok(Object.isFrozen(tables));
}

test('the web script exposes strict tables to a page and to Node', () => {
	const source = codegen.emitJs(TABLES);
	const page = { window: {} };
	vm.runInContext(source, vm.createContext(page));
	checkStrict(page.window.ERGOPTI_CONFIG_KEYS, 'ERGOPTI_CONFIG_KEYS');

	const module = { exports: {} };
	const node = { module };
	const context = vm.createContext(node);
	vm.runInContext(source, context);
	assert.equal(module.exports, vm.runInContext('globalThis.ERGOPTI_CONFIG_KEYS', context));
	checkStrict(module.exports, 'ERGOPTI_CONFIG_KEYS');
});

test('the CommonJS module exports strict tables', () => {
	withTree({ files: { 'keys.cjs': codegen.emitCjs(TABLES) } }, (root) => {
		checkStrict(require(path.join(root, 'keys.cjs')), 'config_keys');
	});
});

test('the AutoHotkey classes declare one static per constant, after one BOM', () => {
	const text = codegen.emitAhk(TABLES);
	assert.equal(text.indexOf('\uFEFF'), 0);
	assert.equal(text.lastIndexOf('\uFEFF'), 0);
	assert.ok(!text.includes('\r'));
	const code = text
		.split('\n')
		.filter((line) => line && !line.startsWith(';') && !line.startsWith('\uFEFF'));
	assert.deepEqual(code, [
		'#Requires AutoHotkey v2.0',
		'class ConfigKey {',
		'\tstatic A_B := "a.b"',
		'\tstatic C := "c"',
		'}',
		'class ConfigLeaf {',
		'\tstatic B := "b"',
		'\tstatic C := "c"',
		'}',
		'class MenuCommand {',
		'\tstatic OPEN := "open"',
		'\tstatic SHUT := "shut"',
		'}'
	]);
});

// ==========================================
// ==========================================
// ======= 4/ Writing ======================
// ==========================================
// ==========================================

const OUTPUTS = [
	[codegen.LUA_OUTPUT, codegen.emitLua],
	[codegen.JS_OUTPUT, codegen.emitJs],
	[codegen.CJS_OUTPUT, codegen.emitCjs],
	[codegen.AHK_OUTPUT, codegen.emitAhk]
];

test('main writes the four outputs under the given root and returns the tables', () => {
	withTree({ files: fixtureFiles() }, (root) => {
		const tables = codegen.main(root);
		for (const [rel, emit] of OUTPUTS) assert.equal(read(root, rel), emit(tables), rel);
	});
});

test('the command line reports how many constants it wrote; requiring it writes nothing', () => {
	withTree({ copy: [SCRIPT], files: fixtureFiles() }, (root) => {
		const loaded = runScript(root, 'package.json', [], {
			node: ['-e', `require(${JSON.stringify(path.join(root, SCRIPT))})`, '--']
		});
		assert.equal(loaded.status, 0, loaded.stderr);
		assert.equal(loaded.stdout, '');
		assert.ok(!fs.existsSync(path.join(root, codegen.LUA_OUTPUT)));

		const run = runScript(root, SCRIPT);
		assert.equal(run.status, 0, run.stderr);
		assert.equal(
			run.stdout,
			'[OK] config-key constants generated: 13 key(s), 13 leaf name(s), 5 command id(s).\n'
		);
		assert.ok(fs.existsSync(path.join(root, codegen.AHK_OUTPUT)));
	});
});

test('the shipped sources regenerate the committed files', () => {
	const tables = codegen.collect();
	for (const [rel, emit] of OUTPUTS)
		assert.equal(fs.readFileSync(path.join(REPO, rel), 'utf8'), emit(tables), rel);
});
