// tools/test/tools-codegen/a-g/app-dirs.test.cjs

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

const PRODUCTS = require('../../../lib/product/products.cjs').manifest;
const test = require('node:test');
const assert = require('node:assert/strict');
const {
	LUA,
	AHK,
	SWIFT,
	products,
	generate,
	loadLua,
	readAhk,
	readSwift,
	refuses,
	refusesAll
} = require('../helpers/app-dirs-fixture.cjs');

// ==========================================
// ==========================================
// ======= 1/ Output ========================
// ==========================================
// ==========================================

test('the shared Lua table carries every declared value', () => {
	generate({}, (result, box) => {
		assert.equal(result.status, 0, result.stderr);
		assert.deepEqual(loadLua(box.path(LUA)), {
			override_key: 'K_logs',
			linux_storage_key: 'K_linux',
			crash_reports_dir: 'crashes',
			files: {
				unified_prefix: 'Acme_',
				errors_prefix: 'Acme_err_',
				extension: '.log',
				bootstrap_log: 'boot.log',
				retired_topical_logs: ['Old_menu.log', 'Acme_tray2.log'],
				retired_prefixes: ['Old_err_', 'Old_']
			},
			macos: {
				folder_name: 'Acme',
				base_env: 'HOME',
				relative: 'Library/Logs/Acme',
				support_relative: 'Library/Support/Acme',
				cache_relative: 'Library/Caches/Acme',
				launcher_log: 'launcher.log',
				boot_journal: 'journal.log',
				fatal_report: 'fatal.txt',
				reload_breadcrumb: 'crumb.txt'
			},
			linux: {
				folder_name: 'acme',
				base_env: 'XDG_STATE_HOME',
				base_fallback: '.local/state',
				relative: 'acme/logs',
				config_env: 'CFG',
				config_fallback: '.config',
				data_env: 'DATA',
				data_fallback: '.local/share',
				cache_env: 'CACHE',
				cache_fallback: '.cache/x',
				runtime_env: 'RUN'
			},
			config: {
				override_key: 'K_config',
				hotstrings_dir: 'hs',
				personal_hotstrings_file: 'mine.toml',
				macos_base_env: 'HOME',
				macos_relative: '.config/acme',
				macos_paths_file: 'Library/Support/Acme/paths.toml'
			},
			owned_runtime: {
				macos_folder_name: 'Acme',
				macos_user_config_folder: 'remapper',
				macos_system_folder_name: 'Acme',
				macos_former_system_folder_names: ['SecondName', 'FirstName']
			},
			migration: {
				backup_suffix: '.bak',
				backup_folder: 'old-things_1.0',
				// Newest former name first; both spellings on macOS, the XDG one on Linux.
				former_macos: ['SecondName', 'second_name', 'FirstName', 'first_name'],
				former_linux: ['second_name', 'first_name'],
				macos_config_moved_marker: 'moved.txt',
				macos_previous_config_entry: 'config_entry'
			}
		});
		assert.ok(!box.read(LUA).startsWith('﻿'));
	});
});

test('the AutoHotkey functions carry every declared value, with a BOM', () => {
	generate({}, (result, box) => {
		assert.equal(result.status, 0, result.stderr);
		const text = box.read(AHK);
		assert.ok(text.startsWith('﻿; _generated/app_dirs.ahk\n'));
		assert.ok(text.includes('\n#Requires AutoHotkey v2.0\n'));
		assert.ok(!text.includes('\r'));
		assert.deepEqual(readAhk(text), {
			AppDirsFolderName: 'Acme',
			AppDirsWindowsManagedOllamaFolderName: 'ollama',
			AppDirsLogsOverrideKey: 'K_logs',
			AppDirsCrashReportsDir: 'crashes',
			AppDirsLogUnifiedPrefix: 'Acme_',
			AppDirsLogErrorsPrefix: 'Acme_err_',
			AppDirsLogExtension: '.log',
			AppDirsLogBootstrapName: 'boot.log',
			AppDirsRetiredTopicalLogs: ['Old_menu.log', 'Acme_tray2.log'],
			AppDirsRetiredLogPrefixes: ['Old_err_', 'Old_'],
			AppDirsWindowsLogsBaseEnv: 'WINBASE',
			AppDirsWindowsLogsRelative: 'Acme\\logs',
			AppDirsWindowsSupportBaseEnv: 'WINSUPPORT',
			AppDirsWindowsSupportRelative: 'Acme',
			AppDirsWindowsConfigBaseEnv: 'WINCONFIG',
			AppDirsWindowsConfigRelative: 'Acme\\config',
			AppDirsWindowsPathsFileRelative: 'Acme\\paths.toml',
			AppDirsWindowsCacheBaseEnv: 'WINCACHE',
			AppDirsWindowsCacheRelative: 'Acme\\cache',
			AppDirsMigrationBackupSuffix: '.bak',
			AppDirsMigrationBackupFolder: 'old-things_1.0',
			AppDirsMigrationWindowsLegacyPathsFileBaseEnv: 'ROAMING',
			AppDirsMigrationWindowsLegacyConfigBaseEnv: 'PROFILE',
			AppDirsMigrationWindowsLegacyConfigParent: '.cfg',
			AppDirsMigrationFormerFolderNames: ['SecondName', 'second_name', 'FirstName', 'first_name'],
			AppDirsMigrationWindowsLegacyOllamaFolders: [
				'second_name_ollama',
				'SecondName-ollama',
				'first_name_ollama',
				'FirstName-ollama'
			]
		});
	});
});

test('the Swift constants carry every value the launcher reads', () => {
	generate({}, (result, box) => {
		assert.equal(result.status, 0, result.stderr);
		const text = box.read(SWIFT);
		assert.ok(
			text.startsWith(
				`// Sources/${PRODUCTS.products.app.former[0].file_stem}/_generated/AppDirs.generated.swift\n`
			)
		);
		assert.deepEqual(readSwift(text), {
			kAppFolderName: 'Acme',
			kLogUnifiedPrefix: 'Acme_',
			kLogErrorsPrefix: 'Acme_err_',
			kLogFileExtension: '.log',
			kRetiredTopicalLogNames: ['Old_menu.log', 'Acme_tray2.log'],
			kRetiredLogPrefixes: ['Old_err_', 'Old_'],
			kMacOSLogsHomeRelativePath: 'Library/Logs/Acme',
			kLauncherLogFileName: 'launcher.log',
			kFatalReportFileName: 'fatal.txt',
			kMacOSPathsFileHomeRelativePath: 'Library/Support/Acme/paths.toml',
			kMacOSConfigHomeRelativePath: '.config/acme',
			kMacOSSupportHomeRelativePath: 'Library/Support/Acme',
			kMacOSCacheHomeRelativePath: 'Library/Caches/Acme',
			kMacOSOwnedRuntimeFolderName: 'Acme',
			kMacOSOwnedRuntimeSystemFolderName: 'Acme',
			kMacOSFormerAppFolderNames: ['SecondName', 'second_name', 'FirstName', 'first_name'],
			kMacOSFormerOwnedRuntimeSystemFolderNames: ['SecondName', 'FirstName']
		});
	});
});

test('quotes, backslashes and backticks survive each language literal', () => {
	const nasty = 'a"b\\c`d';
	const edits = [['override_key = "K_logs"', `override_key = ${JSON.stringify(nasty)}`]];
	edits.push(['unified_prefix = "Acme_"', `unified_prefix = ${JSON.stringify('U"\\`_')}`]);
	// The topical names must still carry a current or retired prefix.
	edits.push(['"Acme_tray2.log"', '"Old_tray2.log"']);
	generate({ edits }, (result, box) => {
		assert.equal(result.status, 0, result.stderr);
		assert.equal(loadLua(box.path(LUA)).override_key, nasty);
		assert.equal(readAhk(box.read(AHK)).AppDirsLogsOverrideKey, nasty);
		assert.equal(readSwift(box.read(SWIFT)).kLogUnifiedPrefix, 'U"\\`_');
		// A backtick is AutoHotkey's escape and a quote is written `".
		assert.ok(box.read(AHK).includes('return "a`"b\\c``d"'));
	});
});

test('a name two former entries share is listed once', () => {
	const former = [
		{ file_stem: 'Same', folder: 'same' },
		{ file_stem: 'Newer', folder: 'same' }
	];
	generate({ manifest: products({ former }) }, (result, box) => {
		assert.equal(result.status, 0, result.stderr);
		const ahk = readAhk(box.read(AHK));
		assert.deepEqual(ahk.AppDirsMigrationFormerFolderNames, ['Newer', 'same', 'Same']);
		assert.deepEqual(ahk.AppDirsMigrationWindowsLegacyOllamaFolders, [
			'same_ollama',
			'Newer-ollama',
			'Same-ollama'
		]);
		assert.deepEqual(loadLua(box.path(LUA)).migration.former_linux, ['same']);
		const swift = readSwift(box.read(SWIFT));
		assert.deepEqual(swift.kMacOSFormerOwnedRuntimeSystemFolderNames, ['Newer', 'Same']);
	});
});

test('a successful run reports the three files and the folder of each OS', () => {
	generate({}, (result) => {
		assert.equal(result.status, 0, result.stderr);
		for (const file of [LUA, AHK, SWIFT]) assert.ok(result.stdout.includes(`wrote ${file}\n`));
		assert.ok(
			result.stdout.includes(
				'folder "Acme" (Linux "acme"), macOS ~/Library/Logs/Acme, ' +
					'Windows %WINBASE%\\Acme\\logs, Linux $XDG_STATE_HOME/acme/logs.'
			),
			result.stdout
		);
	});
});

test('look-alikes of Windows reserved names are accepted as the runtime folder', () => {
	for (const name of ['console', 'com0', 'nul_x', 'a.b', 'lpt10']) {
		const edits = [['= "ollama"', `= "${name}"`]];
		generate({ edits }, (result, box) => {
			assert.equal(result.status, 0, `${name}: ${result.stderr}`);
			assert.equal(readAhk(box.read(AHK)).AppDirsWindowsManagedOllamaFolderName, name);
		});
	}
});

test('a missing, empty or non-string field is refused by its dotted name', () => {
	const rows = [];
	const strings = [
		['folder_name_field = "file_stem"', 'app.folder_name_field'],
		['xdg_folder_name_field = "folder"', 'app.xdg_folder_name_field'],
		['override_key = "K_logs"', 'logs.override_key'],
		['linux_storage_key = "K_linux"', 'logs.linux_storage_key'],
		['crash_reports_dir = "crashes"', 'logs.crash_reports_dir'],
		['unified_prefix = "Acme_"', 'logs.files.unified_prefix'],
		['errors_prefix = "Acme_err_"', 'logs.files.errors_prefix'],
		['extension = ".log"', 'logs.files.extension'],
		['bootstrap_log = "boot.log"', 'logs.files.bootstrap_log'],
		['base = "HOME"', 'logs.macos.base'],
		['launcher_log = "launcher.log"', 'logs.macos.launcher_log'],
		['boot_journal = "journal.log"', 'logs.macos.boot_journal'],
		['fatal_report = "fatal.txt"', 'logs.macos.fatal_report'],
		['reload_breadcrumb = "crumb.txt"', 'logs.macos.reload_breadcrumb'],
		['base = "WINBASE"', 'logs.windows.base'],
		['base = "XDG_STATE_HOME"', 'logs.linux.base'],
		['base = "WINSUPPORT"', 'support.windows.base'],
		['base = "WINCACHE"', 'cache.windows.base'],
		['base = "WINCONFIG"', 'config.windows.base'],
		['override_key = "K_config"', 'config.override_key'],
		['hotstrings_dir = "hs"', 'config.hotstrings_dir'],
		['personal_hotstrings_file = "mine.toml"', 'config.personal_hotstrings_file'],
		['config_base = "CFG"', 'xdg.linux.config_base'],
		['data_base = "DATA"', 'xdg.linux.data_base'],
		['cache_base = "CACHE"', 'xdg.linux.cache_base'],
		['runtime_base = "RUN"', 'xdg.linux.runtime_base'],
		['user_config_folder = "remapper"', 'owned_runtime.macos.user_config_folder'],
		['backup_suffix = ".bak"', 'migration.backup_suffix'],
		['backup_folder = "old-things_1.0"', 'migration.backup_folder'],
		['config_moved_marker = "moved.txt"', 'migration.macos.config_moved_marker'],
		['previous_config_entry = "config_entry"', 'migration.macos.previous_config_entry'],
		['legacy_paths_file_base = "ROAMING"', 'migration.windows.legacy_paths_file_base'],
		['legacy_config_base = "PROFILE"', 'migration.windows.legacy_config_base'],
		['legacy_config_parent = ".cfg"', 'migration.windows.legacy_config_parent'],
		['legacy_ollama_folder_suffix = "_ollama"', 'migration.windows.legacy_ollama_folder_suffix'],
		['legacy_ollama_stem_suffix = "-ollama"', 'migration.windows.legacy_ollama_stem_suffix']
	];
	for (const [line, dotted] of strings) {
		const key = line.split(' =')[0];
		rows.push([`${dotted} empty`, line, `${key} = ""`, `${dotted} must be a non-empty string.`]);
		rows.push([`${dotted} absent`, line, '', `${dotted} must be a non-empty string.`]);
	}
	rows.push([
		'number',
		'override_key = "K_logs"',
		'override_key = 7',
		'logs.override_key must be a non-empty string.'
	]);
	refusesAll(rows);
});

test('a missing table is refused by name', () => {
	const rows = [
		['files', '[logs.files]', '[logs.other]', '[logs.files]'],
		['logs.macos', '[logs.macos]', '[logs.x_macos]', '[logs.macos]'],
		['logs.windows', '[logs.windows]', '[logs.x_windows]', '[logs.windows]'],
		['logs.linux', '[logs.linux]', '[logs.x_linux]', '[logs.linux]'],
		['config.macos', '[config.macos]', '[config.x_macos]', '[config.macos]'],
		['config.windows', '[config.windows]', '[config.x_windows]', '[config.windows]'],
		['support.macos', '[support.macos]', '[support.x_macos]', '[support.macos]'],
		['cache.windows', '[cache.windows]', '[cache.x_windows]', '[cache.windows]'],
		['xdg.linux', '[xdg.linux]', '[xdg.x_linux]', '[xdg.linux]'],
		['owned_runtime', '[owned_runtime.macos]', '[owned_runtime.x]', '[owned_runtime.macos]'],
		['migration.macos', '[migration.macos]', '[migration.x_macos]', '[migration.macos]'],
		['migration.windows', '[migration.windows]', '[migration.x_win]', '[migration.windows]']
	];
	refusesAll(rows.map(([l, from, to, name]) => [l, from, to, `${name} is missing.`]));
	// [logs] exists as long as one of its sub-tables does: drop every one.
	const sections = ['[logs]', '[logs.files]', '[logs.macos]', '[logs.windows]', '[logs.linux]'];
	refuses(
		'logs',
		{ edits: sections.map((head) => [head, head.replace('[logs', '[gone')]) },
		'[logs] is missing.'
	);
});

test('folder names that are not one component, or differ in more than case, are refused', () => {
	for (const bad of ['Ac/me', 'Ac\\me']) {
		refuses(
			bad,
			{ manifest: products({ current: { file_stem: bad } }) },
			'the application folder name must be one path component.'
		);
		refuses(
			`xdg ${bad}`,
			{ manifest: products({ current: { folder: bad } }) },
			'the XDG folder name must be one path component.'
		);
	}
	for (const folder of ['Acme', 'acme_app'])
		refuses(
			folder,
			{ manifest: products({ current: { folder } }) },
			'the XDG folder name must be the application folder name in lower case'
		);
});

test('a managed runtime folder Windows cannot create is refused', () => {
	const bad = [
		'',
		'.',
		'..',
		...['<', '>', ':', '"', '/', '\\', '|', '?', '*', '\u0001'].map((c) => `a${c}b`),
		'name.',
		'name ',
		'con',
		'CON.txt',
		'prn',
		'aux',
		'nul',
		'com1',
		'COM9',
		'com¹',
		'lpt1',
		'lpt³',
		'conin$',
		'conout$.log'
	];
	const rows = bad.map((name) => [
		JSON.stringify(name),
		'= "ollama"',
		`= ${JSON.stringify(name)}`,
		'runtime.windows.managed_ollama_folder_name must be a valid single Windows directory component.'
	]);
	rows.push([
		'non-string',
		'= "ollama"',
		'= 3',
		'runtime.windows.managed_ollama_folder_name must be a valid'
	]);
	rows.push([
		'absent',
		'[runtime.windows]',
		'[runtime.other]',
		'runtime.windows.managed_ollama_folder_name must be a valid'
	]);
	rows.push([
		'same as app',
		'= "ollama"',
		'= "ACME"',
		'runtime.windows.managed_ollama_folder_name must differ from app.folder_name.'
	]);
	refusesAll(rows);
});

test('retired prefixes must be distinct names that cannot match a current log', () => {
	const line = 'retired_prefixes = ["Old_err_", "Old_"]';
	const where = 'logs.files.retired_prefixes';
	const rows = [
		['not a list', line, 'retired_prefixes = "Old_"', `${where} must be a non-empty array.`],
		['empty', line, 'retired_prefixes = []', `${where} must be a non-empty array.`]
	];
	const invalid = [
		'[7]',
		'["Old"]',
		'["1Old_"]',
		'["_Old_"]',
		'["Ol d_"]',
		// The current names start with it.
		'["Acme_"]',
		// It starts with a current name.
		'["Acme_more_"]',
		'["Old_", "Old_"]'
	];
	for (const list of invalid)
		rows.push([
			list,
			line,
			`retired_prefixes = ${list}`,
			`${where} holds an invalid, repeated or overlapping prefix`
		]);
	refusesAll(rows);
});

test('a prefix the errors prefix merely contains is refused', () => {
	// "Ac_" overlaps neither; "Ac_me_" is what the errors prefix starts with.
	refusesAll([
		[
			'errors prefix starts with it',
			'errors_prefix = "Acme_err_"',
			'errors_prefix = "Old_err_x_"',
			'logs.files.retired_prefixes holds an invalid, repeated or overlapping prefix "Old_err_"'
		]
	]);
});

test('the two current prefixes must differ', () => {
	refusesAll([
		[
			'same',
			'errors_prefix = "Acme_err_"',
			'errors_prefix = "Acme_"',
			'the unified and errors prefixes must differ.'
		]
	]);
});
