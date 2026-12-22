// tools/test/lib/session-window-geometry.cjs

/**
 * ==============================================================================
 * MODULE: Session Window Geometry
 * DESCRIPTION:
 * Tells whether a macOS window sizes itself through the shared session host: it
 * passes its app id to core/ui/ui/session_window.lua, which resolves the geometry
 * of that id from apps.manifest.json.
 *
 * FEATURES & RATIONALE:
 * 1. Code only: a comment that names the host proves nothing.
 * 2. The id comes from the portable session the window requires, so the id read
 *    here is the one the running window passes.
 * 3. Its counterexamples run when the module loads, before any verdict.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/** The Lua source without its comments. */
function luaCode(source) {
	return source.replace(/--\[(=*)\[[\s\S]*?\]\1\]|--[^\r\n]*/g, '');
}

/**
 * Whether a macOS window hands its app id to the shared session host.
 * @param {string} source The window module.
 * @param {string} id The manifest app id.
 * @param {(moduleName: string) => string} readShared Reads a shared Lua module.
 * @returns {boolean}
 */
function delegatesToSessionHost(source, id, readShared) {
	const code = luaCode(source);
	const host = /^local (\w+) = require\("core\.ui\.ui\.session_window"\)$/m.exec(code);
	if (!host) return false;
	const call = new RegExp(`= ${host[1]}\\.new\\(\\{\\s*app_id = (\\w+)\\.APP_ID\\b`).exec(code);
	if (!call) return false;
	const session = new RegExp(`^local ${call[1]} = require\\("([\\w.]+)"\\)$`, 'm').exec(code);
	if (!session) return false;
	return new RegExp(`^M\\.APP_ID = "${id}"$`, 'm').test(luaCode(readShared(session[1])));
}

const sessionWindowFixture = [
	'local Session = require("example.session")',
	'local SessionWindow = require("core.ui.ui.session_window")',
	'local window = SessionWindow.new({ app_id = Session.APP_ID, name = "x" })'
].join('\n');
for (const [name, source, shared, expected] of [
	['delegated', sessionWindowFixture, 'M.APP_ID = "prompt_editor"', true],
	['another app id', sessionWindowFixture, 'M.APP_ID = "another_editor"', false],
	['commented app id', sessionWindowFixture, '-- M.APP_ID = "prompt_editor"', false],
	[
		'another host',
		sessionWindowFixture.replace('core.ui.ui.session_window', 'core.ui.ui.other'),
		'M.APP_ID = "prompt_editor"',
		false
	],
	[
		'commented call',
		sessionWindowFixture.replace('local window', '-- local window'),
		'M.APP_ID = "prompt_editor"',
		false
	]
])
	assert.equal(
		delegatesToSessionHost(source, 'prompt_editor', () => shared),
		expected,
		`session window fixture: ${name}`
	);

module.exports = { delegatesToSessionHost, luaCode };
