// tools/test/test-lib-config-key-source-view.cjs

/**
 * ==============================================================================
 * MODULE: Config-Key Source View Test
 * DESCRIPTION:
 * Reads planted files through the installed view: text reads of driver Lua and
 * AutoHotkey sources change, and every other read is returned as it was.
 *
 * ROOT CAUSE ENCODED:
 * The view replaces the reader of the whole process, so a read it changed by
 * mistake would falsify checks that never asked for it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const view = require('../lib/drivers/config-key-source-view.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const TOOLS = repoPaths.rel('tools');

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-view-'));
const TEXT = { lua: 'f(ConfigKeys.KEY.LLM_ENABLED)', ahk: 'f(ConfigKey.LLM_ENABLED)' };
const plant = (relative, text) => {
	const file = path.join(root, relative);
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, text);
	return file;
};
const original = fs.readFileSync;
try {
	const driver = path.posix.dirname(repoPaths.rel('ergoptia.linux'));
	const app = repoPaths.expand('{ergoptia}');
	const onWindows = ['C:', 'repo', ...app.split('/')].join('\\');
	const lua = plant(`${driver}/a.lua`, TEXT.lua);
	const ahk = plant(`${driver}/a.ahk`, TEXT.ahk);
	view.install();
	const installed = fs.readFileSync;
	assert.notEqual(installed, original);
	view.install();
	assert.equal(fs.readFileSync, installed, 'the view is installed once');

	for (const options of [
		'utf8',
		'utf-8',
		'UTF8',
		{ encoding: 'utf8' },
		{ encoding: 'utf-8', flag: 'r' }
	]) {
		assert.equal(fs.readFileSync(lua, options), 'f("llm.enabled")', JSON.stringify(options));
		assert.equal(fs.readFileSync(ahk, options), 'f("llm.enabled")', JSON.stringify(options));
	}
	for (const options of ['latin1', { encoding: 'ascii' }, 'utf16le', 'binary'])
		assert.equal(
			fs.readFileSync(lua, options),
			original(lua, options),
			`${JSON.stringify(options)} is not a source read`
		);
	for (const options of [undefined, null, {}])
		assert.deepEqual(fs.readFileSync(lua, options), Buffer.from(TEXT.lua), 'bytes stay bytes');
	assert.equal(fs.readFileSync(pathToFileURL(lua), 'utf8'), TEXT.lua, 'a URL is left alone');

	for (const [relative, text] of [
		[`${driver}/a.json`, TEXT.lua],
		[`${driver}/a.lua.bak`, TEXT.lua],
		[`${driver}/a.ahk.bak`, TEXT.ahk],
		[`${driver}/a_lua`, TEXT.lua],
		[`${driver}/a_ahk`, TEXT.ahk],
		[`${TOOLS}/a.lua`, TEXT.lua],
		[`${TOOLS}/a.ahk`, TEXT.ahk],
		[`my${app}/a.lua`, TEXT.lua],
		[`${app}-old/a.ahk`, TEXT.ahk]
	])
		assert.equal(fs.readFileSync(plant(relative, text), 'utf8'), text, relative);
	for (const [name, text] of [
		[`${onWindows}\\a.lua`, TEXT.lua],
		[`${onWindows}\\a.ahk`, TEXT.ahk]
	])
		if (path.sep === '/')
			assert.equal(
				fs.readFileSync(path.relative(process.cwd(), plant(name, text)), 'utf8'),
				'f("llm.enabled")',
				`${name}: a Windows path is a driver path too`
			);
	assert.throws(() => fs.readFileSync(path.join(root, 'absent.lua'), 'utf8'), { code: 'ENOENT' });
} finally {
	fs.readFileSync = original;
	fs.rmSync(root, { recursive: true, force: true });
}
console.log('[OK] config-key source view: only the text of driver sources changes.');
