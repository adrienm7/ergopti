// tools/test/tools-codegen/a-g/game-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Game Keys Names Generator Tests
 * DESCRIPTION:
 * Runs a copy of codegen-game-keys.cjs on fixture game keys: the names the Lua
 * drivers and AutoHotkey receive, their escaping and order, and every malformed
 * source it refuses before writing anything.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { makeTree, loadLua } = require('../helpers/script-tree-site.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/actions/codegen-game-keys.cjs`;
const SHARED = repoPath('{ergoptia.shared}');
const DATA = `${SHARED}/layouts/data/game_keys.json`;
const SCHEMA = `${SHARED}/settings/data/config_schema/config.schema.json`;
const KEYS = `${SHARED}/layouts/data/keycodes/physical_keys.json`;
const LUA = `${repoPath('{layouts}')}/_generated/common/engine/emulation/game_keys_data.lua`;
const AHK = `${repoPath('{ergoptia.windows}')}/_generated/game_keys_names.ahk`;

// ==========================
// ==========================
// ======= 1/ Fixture =======
// ==========================
// ==========================

function fixture() {
	const choices = ['off', 'zqsd_2'];
	return {
		data: {
			modes: ['mode_b', 'mode_a'],
			strategies: ['swap'],
			reasons: { no_hook: 'platform_reason.no_hook', later_2: 'platform_reason.later' },
			chat: {
				states: ['none', 'game', 'chat', 'menu'],
				send: ['Enter', 'KeyT'],
				cancel: ['Escape'],
				keys: { KeyT: 'T', Backquote: '`', Quote: '"', Backslash: '\\' }
			}
		},
		schema: {
			$defs: {
				layout: {
					properties: {
						game_keys: { enum: choices },
						game_keys_apps: { additionalProperties: { enum: [...choices] } }
					}
				}
			}
		},
		keys: {
			keys: {
				Enter: { kind: 'key', ahk: 'SC01C' },
				Escape: { kind: 'key', ahk: 'SC001' },
				KeyT: { kind: 'key', ahk: 'SC014' },
				Backquote: { kind: 'key', ahk: 'SC029' },
				Quote: { kind: 'key', ahk: 'SC028' },
				Backslash: { kind: 'key', ahk: 'SC02B' },
				Mouse1: { kind: 'button', ahk: 'LButton' }
			}
		}
	};
}

function tree(t, edit = () => {}) {
	const f = fixture();
	edit(f);
	const repo = makeTree(
		t,
		[SCRIPT, `${repoPath('{tools.lib}')}/repo-paths.cjs`, `${repoPath('{tools.lib}')}/paths.cjs`],
		{
			[DATA]: f.data,
			[SCHEMA]: f.schema,
			[KEYS]: f.keys
		}
	);
	for (const file of [LUA, AHK]) fs.mkdirSync(path.dirname(repo.at(file)), { recursive: true });
	return repo;
}

function generate(t, edit) {
	const repo = tree(t, edit);
	repo.ok(SCRIPT);
	return repo;
}

function refused(t, edit, pattern) {
	const repo = tree(t, edit);
	repo.refuses(SCRIPT, pattern);
	assert.equal(repo.exists(LUA), false);
	assert.equal(repo.exists(AHK), false);
}

// ==============================
// ==============================
// ======= 2/ Projections =======
// ==============================
// ==============================

test('the Lua table names every choice, mode, reason and chat key', (t) => {
	assert.deepEqual(loadLua(generate(t).at(LUA)), {
		choices: { OFF: 'off', ZQSD_2: 'zqsd_2' },
		modes: { MODE_B: 'mode_b', MODE_A: 'mode_a' },
		strategies: { SWAP: 'swap' },
		reasons: { no_hook: 'platform_reason.no_hook', later_2: 'platform_reason.later' },
		chat_states: { NONE: 'none', GAME: 'game', CHAT: 'chat', MENU: 'menu' },
		chat_send: ['Enter', 'KeyT'],
		chat_cancel: ['Escape'],
		chat_keys: [
			['KeyT', 'T'],
			['Backquote', '`'],
			['Quote', '"'],
			['Backslash', '\\']
		]
	});
});

test('the AutoHotkey class holds the same names, escaped for AutoHotkey', (t) => {
	const ahk = generate(t).read(AHK);
	assert.equal(ahk.charCodeAt(0), 0xfeff);
	const body = ahk.slice(ahk.indexOf('class GameKeysName {'));
	assert.equal(
		body,
		[
			'class GameKeysName {',
			'\tclass Choice {',
			'\t\tstatic OFF := "off"',
			'\t\tstatic ZQSD_2 := "zqsd_2"',
			'\t}',
			'\tclass Mode {',
			'\t\tstatic MODE_B := "mode_b"',
			'\t\tstatic MODE_A := "mode_a"',
			'\t}',
			'\tclass Strategy {',
			'\t\tstatic SWAP := "swap"',
			'\t}',
			'\tclass Reason {',
			'\t\tstatic NO_HOOK := "platform_reason.no_hook"',
			'\t\tstatic LATER_2 := "platform_reason.later"',
			'\t}',
			'\tclass ChatState {',
			'\t\tstatic NONE := "none"',
			'\t\tstatic GAME := "game"',
			'\t\tstatic CHAT := "chat"',
			'\t\tstatic MENU := "menu"',
			'\t}',
			'\tstatic ChatSend := ["Enter", "KeyT"]',
			'\tstatic ChatCancel := ["Escape"]',
			"\t; Code and label, in the prompt's order.",
			'\tstatic ChatKeys := [',
			'\t\t["KeyT", "T"],',
			'\t\t["Backquote", "``"],',
			'\t\t["Quote", "`""],',
			'\t\t["Backslash", "\\"]',
			'\t]',
			'\t; The AutoHotkey scan code of every code above.',
			'\tstatic ChatScans := Map(',
			'\t\t"KeyT", "SC014",',
			'\t\t"Backquote", "SC029",',
			'\t\t"Quote", "SC028",',
			'\t\t"Backslash", "SC02B",',
			'\t\t"Enter", "SC01C",',
			'\t\t"Escape", "SC001"',
			'\t)',
			'}',
			''
		].join('\n')
	);
});

// ===========================
// ===========================
// ======= 3/ Refusals =======
// ===========================
// ===========================

test('every list of names must be a non-empty list of distinct identifiers', async (t) => {
	const lists = {
		'layout.game_keys enum': (f, v) => {
			const props = f.schema.$defs.layout.properties;
			props.game_keys.enum = v;
			props.game_keys_apps.additionalProperties.enum = v;
		},
		modes: (f, v) => (f.data.modes = v),
		strategies: (f, v) => (f.data.strategies = v),
		'chat.states': (f, v) => (f.data.chat.states = v)
	};
	const values = [
		['not a list', 'off', 'is not a list of names'],
		['empty', [], 'is not a list of names'],
		['repeated', ['none', 'game', 'chat', 'game'], 'repeats a name'],
		['number', ['none', 'game', 'chat', 3], 'holds a name that is not an identifier: 3'],
		['upper case', ['none', 'game', 'chat', 'Ab'], 'is not an identifier: Ab'],
		['leading digit', ['none', 'game', 'chat', '1a'], 'is not an identifier: 1a'],
		['dash', ['none', 'game', 'chat', 'a-b'], 'is not an identifier: a-b']
	];
	for (const [list, set] of Object.entries(lists))
		for (const [name, value, message] of values)
			await t.test(`${list}: ${name}`, (st) =>
				refused(st, (f) => set(f, value), new RegExp(`${list.replace('.', '\\.')}.*${message}`))
			);
});

test('a malformed schema or source is refused with its reason', async (t) => {
	const none = /config\.schema\.json declares no layout\.game_keys or layout\.game_keys_apps/;
	const apps = /layout\.game_keys_apps does not allow exactly the layout\.game_keys choices/;
	const noKey = (label, code) =>
		new RegExp(`${label} names ${code}, which is no key of physical_keys\\.json`);
	const cases = [
		['no $defs', (f) => delete f.schema.$defs, none],
		['no layout', (f) => delete f.schema.$defs.layout, none],
		['no properties', (f) => delete f.schema.$defs.layout.properties, none],
		['no game_keys', (f) => delete f.schema.$defs.layout.properties.game_keys, none],
		['no game_keys_apps', (f) => delete f.schema.$defs.layout.properties.game_keys_apps, none],
		['apps without enum', (f) => (f.schema.$defs.layout.properties.game_keys_apps = {}), apps],
		[
			'apps in another order',
			(f) => f.schema.$defs.layout.properties.game_keys_apps.additionalProperties.enum.reverse(),
			apps
		],
		['no reasons', (f) => delete f.data.reasons, /reasons is not a map of names to locale keys/],
		['reasons as text', (f) => (f.data.reasons = 'x'), /reasons is not a map/],
		['empty reasons', (f) => (f.data.reasons = {}), /reasons is not a list of names/],
		[
			'bad reason name',
			(f) => (f.data.reasons = { A: 'platform_reason.a' }),
			/reasons holds a name/
		],
		[
			'reason not text',
			(f) => (f.data.reasons.no_hook = 2),
			/reason no_hook is not a platform_reason/
		],
		[
			'reason of another namespace',
			(f) => (f.data.reasons.no_hook = 'x.platform_reason.a'),
			/reason no_hook is not a platform_reason\.\* locale key/
		],
		[
			'reason with a suffix',
			(f) => (f.data.reasons.no_hook = 'platform_reason.a.b'),
			/reason no_hook is not/
		],
		['reason without dot', (f) => (f.data.reasons.no_hook = 'platform_reasonXa'), /reason no_hook/],
		['no chat', (f) => delete f.data.chat, /game_keys\.json has no chat section/],
		['chat as text', (f) => (f.data.chat = 'x'), /game_keys\.json has no chat section/],
		...['none', 'game', 'chat'].map((state) => [
			`state ${state} absent`,
			(f) => (f.data.chat.states = f.data.chat.states.filter((s) => s !== state)),
			new RegExp(`chat\\.states lacks ${state}`)
		]),
		['send not a list', (f) => (f.data.chat.send = 'Enter'), /chat\.send is not a list of codes/],
		['empty send', (f) => (f.data.chat.send = []), /chat\.send is not a list of codes/],
		['empty cancel', (f) => (f.data.chat.cancel = []), /chat\.cancel is not a list of codes/],
		['unknown send', (f) => f.data.chat.send.push('Nope'), noKey('chat.send', 'Nope')],
		['button cancel', (f) => f.data.chat.cancel.push('Mouse1'), noKey('chat.cancel', 'Mouse1')],
		['numeric code', (f) => f.data.chat.send.push(5), noKey('chat.send', '5')],
		['no registry', (f) => (f.keys = {}), noKey('chat.send', 'Enter')],
		['no keys', (f) => delete f.data.chat.keys, /chat\.keys is not a map of codes to labels/],
		['keys as text', (f) => (f.data.chat.keys = 'x'), /chat\.keys is not a map/],
		['unknown chat key', (f) => (f.data.chat.keys.Nope = 'n'), noKey('chat.keys', 'Nope')],
		[
			'cancel as chat key',
			(f) => (f.data.chat.keys.Escape = 'Esc'),
			/chat\.keys holds Escape, which always cancels the chat/
		],
		['empty label', (f) => (f.data.chat.keys.KeyT = ''), /chat\.keys gives KeyT no label/],
		['numeric label', (f) => (f.data.chat.keys.KeyT = 4), /chat\.keys gives KeyT no label/],
		[
			'label repeated in another case',
			(f) => (f.data.chat.keys.Enter = 't'),
			/chat\.keys repeats a label/
		]
	];
	for (const [name, edit, pattern] of cases) await t.test(name, (st) => refused(st, edit, pattern));
});
