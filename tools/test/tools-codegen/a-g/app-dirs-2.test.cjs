// tools/test/tools-codegen/a-g/app-dirs-2.test.cjs

/**
 * ==============================================================================
 * MODULE: Application Folders Codegen Behaviour
 * DESCRIPTION:
 * Runs a copy of codegen-app-dirs.cjs on a fixture declaration and product
 * manifest, then reads the three generated files back the way their consumers
 * do (LuaJIT loads the Lua table; the AHK functions and Swift constants are
 * decoded with their own escaping rules). Every refusal is driven by one
 * planted fault in an otherwise valid declaration.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const { products, refuses, refusesAll } = require('../helpers/app-dirs-fixture.cjs');

test('retired topical names must be undated application log names', () => {
	const line = 'retired_topical_logs = ["Old_menu.log", "Acme_tray2.log"]';
	const where = 'logs.files.retired_topical_logs';
	const rows = [
		['not a list', line, 'retired_topical_logs = "x"', `${where} must be a non-empty array.`],
		['empty', line, 'retired_topical_logs = []', `${where} must be a non-empty array.`]
	];
	const invalid = [
		'[4]',
		'["notes.log"]',
		'["Old_menu.txt"]',
		'["Old_.log"]',
		'["Old_Menu.log"]',
		'["Old_1menu.log"]',
		'["Old_me-nu.log"]',
		'["Acme_err_x.log"]',
		'["Old_menu.log", "Old_menu.log"]'
	];
	for (const list of invalid)
		rows.push([
			list,
			line,
			`retired_topical_logs = ${list}`,
			`${where} holds an invalid or repeated name`
		]);
	refusesAll(rows);
	refuses(
		'the bootstrap log itself',
		{
			edits: [
				['bootstrap_log = "boot.log"', 'bootstrap_log = "Acme_boot.log"'],
				['"Old_menu.log"', '"Acme_boot.log"']
			]
		},
		`${where} holds an invalid or repeated name "Acme_boot.log"`
	);
});

test('segment lists must be non-empty plain names holding the app folder once', () => {
	const line = 'segments = ["Library", "Logs", "{app}"]';
	const where = 'logs.macos.segments';
	const rows = [
		['not a list', line, 'segments = "Logs"', `${where} must be a non-empty array.`],
		['empty', line, 'segments = []', `${where} must be a non-empty array.`]
	];
	for (const list of ['["", "{app}"]', '[1, "{app}"]', '["a/b", "{app}"]', '["a\\\\b", "{app}"]'])
		rows.push([list, line, `segments = ${list}`, `${where} holds an invalid segment`]);
	for (const list of ['["Logs"]', '["{app}", "{app}"]', '["{app}", "{xdg_app}"]'])
		rows.push([
			list,
			line,
			`segments = ${list}`,
			`${where} must name "{app}" or "{xdg_app}" exactly once.`
		]);
	rows.push([
		'linux fallback',
		'base_fallback = [".local", "state"]',
		'base_fallback = []',
		'logs.linux.base_fallback must be a non-empty array.'
	]);
	for (const [key, value] of [
		['config_fallback', '[".config"]'],
		['data_fallback', '[".local", "share"]'],
		['cache_fallback', '[".cache", "x"]']
	])
		rows.push([
			key,
			`${key} = ${value}`,
			`${key} = ["a/b"]`,
			`xdg.linux.${key} holds an invalid segment`
		]);
	refusesAll(rows);
});

test('the macOS logs and support folders must end with the application folder', () => {
	refusesAll([
		[
			'logs',
			'segments = ["Library", "Logs", "{app}"]',
			'segments = ["Library", "{app}", "Logs"]',
			'logs.macos.segments must end with the application folder'
		]
	]);
	refuses(
		'support',
		{
			edits: [
				['["Library", "Support", "{app}"]', '["Library", "{app}", "Support"]'],
				['["Library", "Support", "{app}", "paths.toml"]', '["Library", "Acme", "Support", "{app}"]']
			]
		},
		'support.macos.segments must end with the application folder.'
	);
});

test('each OS keeps one root, the macOS configuration alone outside it', () => {
	refusesAll([
		[
			'mac paths file outside',
			'["Library", "Support", "{app}", "paths.toml"]',
			'["Library", "{app}", "paths.toml"]',
			'config.macos.paths_file must live inside support.macos'
		],
		[
			'windows paths file outside',
			'paths_file = ["{app}", "paths.toml"]',
			'paths_file = ["elsewhere", "{app}", "paths.toml"]',
			'config.windows.paths_file must live inside support.windows'
		],
		[
			'mac config inside',
			'segments = [".config", "{xdg_app}"]',
			'segments = ["Library", "Support", "{app}", "config"]',
			'config.macos must live outside support.macos'
		],
		[
			'windows config outside',
			'segments = ["{app}", "config"]',
			'segments = ["other", "{app}"]',
			'config.windows must live inside support.windows'
		]
	]);
});

test('every macOS folder shares the logs base variable', () => {
	for (const table of ['support.macos', 'cache.macos', 'config.macos'])
		refusesAll([
			[
				table,
				`[${table}]\nbase = "HOME"`,
				`[${table}]\nbase = "TMPDIR"`,
				`${table}.base must be HOME, as logs.macos.base is.`
			]
		]);
});

test('the backup folder must be one plain name', () => {
	for (const name of ['a/b', 'a b', 'é'])
		refusesAll([
			[
				name,
				'backup_folder = "old-things_1.0"',
				`backup_folder = "${name}"`,
				'migration.backup_folder must be one plain folder name.'
			]
		]);
});

test('a former name that is no folder, or the current one, is refused', () => {
	for (const bad of ['.', '..', 'a/b', 'a\\b'])
		refuses(
			bad,
			{ manifest: products({ former: [{ file_stem: bad, folder: 'x' }] }) },
			`the former folder name ${JSON.stringify(bad)} must be one path component.`
		);
	refuses(
		'current spelling',
		{ manifest: products({ former: [{ file_stem: 'ACME', folder: 'other' }] }) },
		'the former folder name "ACME" must differ from the current folder name.'
	);
});

test('a legacy Ollama folder may not be the runtime or the application folder', () => {
	refuses(
		'runtime',
		{ edits: [['= "ollama"', '= "Second_Name_OLLAMA"']] },
		'the legacy Ollama folder "second_name_ollama" must differ from the managed runtime folder.'
	);
	refuses(
		'application',
		{
			edits: [['legacy_ollama_folder_suffix = "_ollama"', 'legacy_ollama_folder_suffix = "me"']],
			manifest: products({ former: [{ file_stem: 'Zed', folder: 'ac' }] })
		},
		'the legacy Ollama folder "acme" must differ from the current folder name.'
	);
});
