// tools/test/tools-codegen/fixes/app-dirs-control-characters.test.cjs

/**
 * ==============================================================================
 * MODULE: Application Folders Control Character Regression
 * DESCRIPTION:
 * A declared value holding a line break was accepted and written raw into a Lua
 * and an AutoHotkey string literal, which neither language loads.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const { refusesAll } = require('../helpers/app-dirs-fixture.cjs');

test('a value or a path segment holding a control character is refused', () => {
	refusesAll([
		[
			'a line break in a value',
			'override_key = "K_logs"',
			'override_key = "K\\r\\nlogs"',
			'logs.override_key holds a control character.'
		],
		[
			'a tab in a segment',
			'config_fallback = [".config"]',
			'config_fallback = [".con\\tfig"]',
			'xdg.linux.config_fallback holds an invalid segment ".con\\tfig".'
		]
	]);
});
