// tools/test/tools-codegen/a-g/app-categories.test.cjs

/**
 * ==============================================================================
 * MODULE: Application Category Generator Tests
 * DESCRIPTION:
 * Runs codegen-app-categories.cjs on a small table: the category each type reaches
 * in Lua and in the screen time page, the tables it refuses, and the two committed
 * files, which must be what it writes.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const { REPO_ROOT, rel } = require('#paths');
const { load } = require('../helpers/memory-sandbox.cjs');
const { loadLua } = require('../helpers/script-tree-site.cjs');

const SCRIPT = 'metrics/codegen-app-categories.cjs';
const LUA = rel('metrics', '_generated', 'view', 'app_categories.lua');
const JS = rel('metrics', '_generated', 'web', 'metrics_app_categories.js');

/** The table a Lua driver reads from a generated text. */
function readLua(text) {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'app-categories-'));
	try {
		const file = path.join(dir, 'app_categories.lua');
		fs.writeFileSync(file, text);
		return loadLua(file);
	} finally {
		fs.rmSync(dir, { recursive: true });
	}
}

/** What the generator publishes, over a table or over the committed one. */
function published(categories) {
	const calls = [];
	const modules = {
		'../../lib/host/generated-outputs.cjs': { publish: (...call) => calls.push(call) }
	};
	if (categories) modules.fs = { readFileSync: () => JSON.stringify({ categories }) };
	load(SCRIPT, { modules });
	assert.equal(calls.length, 1);
	assert.equal(calls[0][0], 'application categories');
	return calls[0][1];
}

test('each type reaches its category under the spelling of each reader', () => {
	const outputs = published({
		health: ['healthcare-fitness'],
		games: ['games', 'role-playing-games']
	});
	assert.deepEqual(Object.keys(outputs), [LUA, JS]);
	assert.deepEqual(readLua(outputs[LUA]), {
		'healthcare-fitness': 'health',
		games: 'games',
		'role-playing-games': 'games'
	});
	const names = { 'Healthcare fitness': 'health', Games: 'games', 'Role playing games': 'games' };
	const window = {};
	vm.runInNewContext(outputs[JS], { window });
	assert.deepEqual({ ...window.APP_CATEGORY_IDS }, names);
	assert.ok(Object.isFrozen(window.APP_CATEGORY_IDS));
	const worker = {};
	vm.runInNewContext(outputs[JS], worker);
	assert.deepEqual({ ...worker.APP_CATEGORY_IDS }, names, 'a page without a window reads it too');
});

test('a type listed twice or misspelled stops the build', () => {
	assert.throws(
		() => published({ health: ['medical'], medical: ['medical'] }),
		/^Error: application categories: medical is listed twice\.$/
	);
	for (const type of ['Games', 'word games', '-games', 'games-', 'a--b', 'a1', ''])
		assert.throws(() => published({ games: [type] }), {
			message: `application categories: ${type} is no type.`
		});
});

test('the two committed tables are what the generator writes', () => {
	for (const [file, content] of Object.entries(published()))
		assert.equal(content, fs.readFileSync(path.join(REPO_ROOT, file), 'utf8'), file);
});
