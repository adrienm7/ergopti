// tools/test/tools-codegen/a-g/game-keys-lists.test.cjs

/**
 * ==============================================================================
 * MODULE: Game Keys Generator Lists
 * DESCRIPTION:
 * Two keys may close the chat: both drivers must read them as two, and the run
 * says it wrote the names.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { load } = require('../helpers/memory-sandbox.cjs');
const { loadLua } = require('../helpers/script-tree-theme.cjs');
const { shared, appPath } = require('../../../lib/paths.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');

const DATA = shared('layouts', 'data', 'game_keys.json');
const LUA = repoPaths.abs(
	'layouts',
	'_generated',
	'common',
	'engine',
	'emulation',
	'game_keys_data.lua'
);
const AHK = appPath('windows', '_generated', 'game_keys_names.ahk');

test('several cancel keys stay separate list items in both outputs', () => {
	const data = JSON.parse(fs.readFileSync(DATA, 'utf8'));
	data.chat.cancel = ['Escape', 'F12'];
	delete data.chat.keys.F12;
	const run = load('actions/codegen-game-keys.cjs', { files: { [DATA]: JSON.stringify(data) } });

	assert.deepEqual(Object.values(loadLua(run.writes.get(LUA)).chat_cancel), ['Escape', 'F12']);
	assert.ok(run.writes.get(AHK).includes('\tstatic ChatCancel := ["Escape", "F12"]\n'));
	assert.deepEqual(run.logs, ['[OK] Generated the game keys names.']);
});
