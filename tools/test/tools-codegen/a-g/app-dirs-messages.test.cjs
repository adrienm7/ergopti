// tools/test/tools-codegen/a-g/app-dirs-messages.test.cjs

/**
 * ==============================================================================
 * MODULE: Application Folders Codegen Edge Declarations
 * DESCRIPTION:
 * Absent or scalar tables, path files that are only a sibling of the root folder,
 * nested roots and fallbacks, and the line endings of the written files.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const {
	LUA,
	AHK,
	SWIFT,
	generate,
	loadLua,
	refuses,
	refusesAll
} = require('../helpers/app-dirs-fixture.cjs');

test('an absent [app] table is refused by the field it should hold', () => {
	refusesAll([
		[
			'no app table',
			'[app]\nfolder_name_field = "file_stem"\nxdg_folder_name_field = "folder"\n',
			'',
			'app.folder_name_field must be a non-empty string.'
		]
	]);
});

test('a purpose table whose whole parent is absent, or a scalar, is missing', () => {
	const macos = '[support.macos]\nbase = "HOME"\nsegments = ["Library", "Support", "{app}"]\n';
	const windows = '[support.windows]\nbase = "WINSUPPORT"\nsegments = ["{app}"]\n';
	const reason = '[support.macos] is missing.';
	refuses(
		'no support',
		{
			edits: [
				[macos, ''],
				[windows, '']
			]
		},
		reason
	);
	refuses(
		'scalar',
		{
			edits: [
				[macos, ''],
				[windows, ''],
				['[app]', 'support = { macos = "x" }\n[app]']
			]
		},
		reason
	);
});

test('a refused paths file names its own table', () => {
	refusesAll([
		[
			'macOS',
			'paths_file = ["Library", "Support", "{app}", "paths.toml"]',
			'paths_file = []',
			'config.macos.paths_file must be a non-empty array.'
		],
		[
			'Windows',
			'paths_file = ["{app}", "paths.toml"]',
			'paths_file = []',
			'config.windows.paths_file must be a non-empty array.'
		]
	]);
});

test('a folder that only starts like the support root is outside it', () => {
	refusesAll([
		[
			'macOS sibling',
			'["Library", "Support", "{app}", "paths.toml"]',
			'["Library", "Support", "Acme2", "{app}"]',
			'config.macos.paths_file must live inside support.macos'
		],
		[
			'Windows sibling',
			'paths_file = ["{app}", "paths.toml"]',
			'paths_file = ["Acme2", "{app}"]',
			'config.windows.paths_file must live inside support.windows'
		]
	]);
});

test('nested Windows roots and XDG fallbacks keep their separators', () => {
	const edits = [
		['segments = ["{app}"]\n[cache.macos]', 'segments = ["Vendor", "{app}"]\n[cache.macos]'],
		['segments = ["{app}", "config"]', 'segments = ["Vendor", "{app}", "config"]'],
		['paths_file = ["{app}", "paths.toml"]', 'paths_file = ["Vendor", "{app}", "paths.toml"]'],
		['config_fallback = [".config"]', 'config_fallback = [".home", ".config"]']
	];
	generate({ edits }, (result, box) => {
		assert.equal(result.status, 0, result.stderr);
		const written = [LUA, AHK].map((file) => fs.readFileSync(box.path(file), 'utf8')).join('');
		assert.ok(written.includes('Vendor\\Acme'), written);
		assert.equal(loadLua(box.path(LUA)).linux.config_fallback, '.home/.config');
	});
});

test('the written files hold LF only, even for a value declared with CRLF', () => {
	const edits = [['override_key = "K_logs"', 'override_key = "K\\r\\nlogs"']];
	generate({ edits }, (result, box) => {
		assert.equal(result.status, 0, result.stderr);
		for (const file of [LUA, AHK, SWIFT]) {
			const text = fs.readFileSync(box.path(file), 'utf8');
			assert.ok(!text.includes('\r'), file);
		}
		// The break survives, whether written raw or escaped.
		assert.match(fs.readFileSync(box.path(LUA), 'utf8'), /K(\\r)?(\n|\\n)logs/);
	});
});
