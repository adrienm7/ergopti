// tools/maintainer/windows-live-checks-steps.cjs

/**
 * ==============================================================================
 * MODULE: Windows Live Checks, the steps
 * DESCRIPTION:
 * What the checks of windows-live-checks-list.cjs and windows-live-checks-tray.cjs
 * share: booting a driver in English, typing with real keys, reading rows, logs and
 * configuration files, and judging a scoped row.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');
const { fillCatalogue } = require('../lib/product/products.cjs');
const { spawnSync } = require('child_process');
const { configSnapshot, diffSnapshots } = require('./windows-live-checks-config.cjs');
const live = require('./windows-live-checks-session.cjs');

const pass = (detail) => ({ state: 'PASS', detail });
const fail = (detail) => ({ state: 'FAIL', detail });
const notExecuted = (detail) => ({ state: 'NOT EXECUTED', detail });
const ENGLISH = "[script]\nlocale = 'en'\n";
const RELOAD_ROW = 're:Reload$';
const SUSPEND_ROW = 're:Suspend$';
// A modifier group counts its assigned slots: « Win shortcuts (3) ».
const WIN_GROUP = 're:^Win shortcuts \\(';

/**
 * Boots an English driver, optionally over a seeded configuration.
 * @param {object} context The check context.
 * @param {string} name Session label.
 * @param {string} [extraToml] TOML appended to the English locale line.
 * @returns {Promise<{session: object, pid: number}>}
 */
async function bootEnglish(context, name, extraToml = '') {
	const session = context.newSession(name);
	session.seed('autohotkey/config.toml', ENGLISH + extraToml);
	const pid = await session.start();
	return { session, pid };
}

/**
 * Boots an English driver with the Metrics category on, switched on through its own
 * menu row (the stored key has been renamed before), then boots it again over the
 * same profile so a click can happen while that second driver starts.
 * @param {object} context The check context.
 * @param {string} name Session label.
 * @param {object} [restartOptions] Options of the second boot (startupClicks, expectReload).
 * @returns {Promise<{session: object, pid: number}>}
 */
async function bootWithMetrics(context, name, restartOptions = {}) {
	const { session, pid } = await bootEnglish(context, name);
	// Enabling the metrics may first show a security warning to confirm.
	await session.run(
		'click_confirming',
		['Security Warning', 're:Metrics$', 're:Enable metrics'],
		180000,
		{
			followReload: true
		}
	);
	await session.quiesce(pid);
	const second = await session.restart(restartOptions);
	return { session, pid: second };
}

/**
 * Runs request_driver_reload.ps1 against a session's control folder.
 * @param {object} session The session whose driver is asked.
 * @param {number} [timeoutMs] The script's own wait for completion.
 * @returns {{code: number, outcome: object|null, text: string}}
 */
function requestReload(session, timeoutMs = 90000) {
	const script = repoPaths.abs('tools', 'control', 'request_driver_reload.ps1');
	const out = spawnSync(
		'powershell.exe',
		['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script, '-TimeoutMs', String(timeoutMs)],
		{
			env: { ...process.env, LOCALAPPDATA: session.root },
			encoding: 'utf8',
			timeout: timeoutMs + 60000,
			windowsHide: true
		}
	);
	const text = (out.stdout || '').trim();
	let outcome = null;
	try {
		outcome = JSON.parse(text.split(/\r?\n/).pop());
	} catch {
		outcome = null;
	}
	return { code: out.status, outcome, text: text || (out.stderr || '').trim() };
}

// The shipped French magic-key pack, without the layout emulation: c★ gives c’est.
const MAGIC_KEY_CONFIG = [
	'[category_enabled]',
	'hotstrings = true',
	'french_magickey = true',
	// Pinned: the default follows the OS layout family (';' on US QWERTY), and the
	// checks type ★.
	'[hotstrings]',
	'trigger_char = "★"',
	'[hotstrings.french_magickey.abbreviations_everyday]',
	'enabled = true',
	'[hotstrings.french_magickey.text_expansion_emojis]',
	'enabled = true',
	''
].join('\n');

/**
 * Waits for a log line (the driver flushes its logs in batches).
 * @param {object} session The session.
 * @param {string} fragment Text the line must contain.
 * @param {Set<string>} before The log lines that existed before the action.
 * @param {number} timeoutMs Limit.
 * @returns {Promise<string|null>} The first such new line, or null.
 */
async function waitForLog(session, fragment, before, timeoutMs) {
	const deadline = Date.now() + timeoutMs;
	while (Date.now() < deadline) {
		const line = session.logLines(fragment).find((candidate) => !before.has(candidate));
		if (line) return line;
		await live.sleep(250);
	}
	return null;
}

/**
 * Closes Windows Search if it holds the foreground: a Win+S the driver missed
 * opens it, and left there it takes the keys and the focus of the checks after.
 * @returns {boolean} Whether it was open.
 */
function closeWindowsSearch() {
	const script = `Add-Type -Namespace LiveChecks -Name Foreground -MemberDefinition '[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow(); [DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out int p);'; $owner = 0; [void][LiveChecks.Foreground]::GetWindowThreadProcessId([LiveChecks.Foreground]::GetForegroundWindow(), [ref]$owner); if ((Get-Process -Id $owner).ProcessName -eq 'SearchHost') { (New-Object -ComObject WScript.Shell).SendKeys('{ESC}'); Start-Sleep -Milliseconds 600; 'closed' }`;
	const out = spawnSync('powershell.exe', ['-NoProfile', '-Command', script], {
		encoding: 'utf8',
		windowsHide: true,
		timeout: 30000
	});
	return (out.stdout || '').includes('closed');
}

/**
 * Closes the Explorer windows showing a folder, so a check leaves none behind.
 * @param {string} folder The folder a check opened.
 */
function closeExplorerWindows(folder) {
	const script = `$wanted = '${folder.replace(/'/g, "''")}'; (New-Object -ComObject Shell.Application).Windows() | Where-Object { $_.Document -and $_.Document.Folder -and $_.Document.Folder.Self.Path -eq $wanted } | ForEach-Object { $_.Quit() }`;
	spawnSync('powershell.exe', ['-NoProfile', '-Command', script], {
		windowsHide: true,
		timeout: 30000
	});
}

/** The count of driver processes of a session, successors included. */
const driverCount = (session) => session.processes().length;

/**
 * The shipped English locale, which names every row of an English driver.
 * @returns {Object<string, string>}
 */
function englishLocale() {
	// The drivers show the catalogue with its product placeholders filled.
	return fillCatalogue(
		JSON.parse(fs.readFileSync(repoPaths.abs('i18n', 'data', 'locales', 'en.json'), 'utf8'))
	);
}

/** A literal text as a regular expression that matches only it. */
const escapeRegExp = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/** The layout category's tray parent, named by its locale key so a caption change follows. */
const LAYOUT_MENU_KEY = 'menu.layout.title';
const LAYOUT_MENU = englishLocale()[LAYOUT_MENU_KEY];

/** Collapses every run of white space, so a dialog's line breaks compare as spaces. */
const squash = (text) => text.replace(/\s+/g, ' ').trim();

/**
 * Finds a rule in a shipped hotstring file, so a check typing it says when the
 * data it relies on moved instead of failing on the driver.
 * @param {string} relative Path under _shared/modules/hotstrings.
 * @param {string} trigger The rule's trigger.
 * @returns {{section: string, line: string}|null}
 */
function shippedRule(relative, trigger) {
	const file = repoPaths.abs('ergoptia.shared', 'hotstrings', 'data', 'catalogue');
	let section = '';
	for (const line of fs.readFileSync(path.join(file, relative), 'utf8').split(/\r?\n/)) {
		const header = /^\[\[([a-z0-9_]+)\]\]/.exec(line);
		if (header) section = header[1];
		else if (line.startsWith(`${JSON.stringify(trigger)} = {`)) return { section, line };
	}
	return null;
}

/**
 * Types a script into a fresh typing target and reads back what it holds.
 * No hse_reset: it makes the word start unknown, and word-start rules refuse.
 * @param {object} session The session.
 * @param {string[][]} steps Typist lines after the common head.
 * @param {number} [gap] Milliseconds after each key.
 * @returns {Promise<string>} The target's text, line breaks as backslash-n.
 */
async function typeInto(session, steps, gap = 120) {
	await session.run('edit_open');
	session.type([
		['mode', 'event'],
		['level', '100'],
		['gap', String(gap)],
		...steps,
		['wait', '900']
	]);
	const value = (await session.run('edit_value')).replace(/^value=/, '');
	await session.run('edit_close');
	return value;
}

/**
 * Reads the `rows` command's answer as rows.
 * @param {string} answer "A > B > C  [checked]  [disabled] | ..." as LiveCmdRows writes it.
 * @returns {{path: string[], checked: boolean, disabled: boolean}[]}
 */
function parseRows(answer) {
	return answer
		.split(' | ')
		.filter(Boolean)
		.map((line) => ({
			path: line.replace(/ {2}\[(checked|disabled)\]/g, '').split(' > '),
			checked: line.includes('  [checked]'),
			disabled: line.includes('  [disabled]')
		}));
}

/** Parses "key=value" pairs out of a command's detail line. */
function fields(detail) {
	const found = {};
	for (const match of (detail || '').matchAll(/(\w+)=(.*?)(?= \w+=|$)/g))
		found[match[1]] = match[2];
	return found;
}

/**
 * A file of the driver's configuration folder, as exact bytes.
 * @param {object} session The session.
 * @param {string} relative Path under the configuration folder.
 * @returns {Buffer|null} The bytes, or null when absent.
 */
function configBytes(session, relative) {
	const file = path.join(session.config, relative);
	return fs.existsSync(file) ? fs.readFileSync(file) : null;
}

/**
 * The names of the driver's backup files for one base name.
 * @param {object} session The session.
 * @param {RegExp} pattern What a backup's name looks like.
 * @returns {string[]}
 */
function backupNames(session, pattern) {
	const folder = path.join(session.config, 'autohotkey');
	return fs.existsSync(folder) ? fs.readdirSync(folder).filter((name) => pattern.test(name)) : [];
}

/**
 * The current version of a migration registry, read from its file.
 * @param {string} relative Path under _shared.
 * @returns {number}
 */
function registryVersion(relative) {
	const text = fs.readFileSync(repoPaths.abs('ergoptia.shared', relative), 'utf8');
	return Number(/^current_version = (\d+)/m.exec(text)[1]);
}

/**
 * The oldest config.toml version the shipped registry still migrates.
 * @returns {number}
 */
function oldestVersion() {
	const text = fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'settings', 'data', 'config_schema', 'migrations.toml'),
		'utf8'
	);
	return Number(/^oldest_version = (\d+)/m.exec(text)[1]);
}

/**
 * The machine's HKCU touchpad values, read only: an isolated driver must never
 * change them (on 2026-11-11 a Gestures Clear all reset them to the factory values).
 * @returns {string}
 */
function touchpadRegistry() {
	const out = spawnSync(
		'reg.exe',
		['query', 'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\PrecisionTouchPad', '/s'],
		{ encoding: 'utf8', windowsHide: true }
	);
	return out.stdout || '';
}

/**
 * The private touchpad key an isolated driver writes instead of the machine's
 * (TouchpadRegistryPrivatePath in gestures/adapters/touchpad_registry.ahk).
 * @param {object} session The session.
 * @returns {Map<string, number>|null} name => DWORD, or null when the driver wrote none.
 */
function privateTouchpadKey(session) {
	const file = path.join(session.root, 'touchpad_registry_private.txt');
	if (!fs.existsSync(file)) return null;
	const lines = fs.readFileSync(file, 'utf8').replace(/^﻿/, '').split('\n').filter(Boolean);
	if (lines[0] !== 'ergopti-touchpad-private-key 1')
		throw new Error(`${file} does not start with the private key header`);
	return new Map(
		lines.slice(2).map((line) => {
			const [name, , value] = line.split(' ');
			return [name, Number(value)];
		})
	);
}

/**
 * The Windows factory touchpad values, which a Clear all writes without a backup.
 * @returns {Map<string, number>}
 */
function touchpadFactoryDefaults() {
	const { buildContract, SOURCE } = require('../codegen/actions/codegen-touchpad-registry.cjs');
	const contract = buildContract(require('smol-toml').parse(fs.readFileSync(SOURCE, 'utf8')));
	return new Map(contract.factoryDefaults.map((entry) => [entry.name, entry.value]));
}

/**
 * Says how a private touchpad key differs from the factory values, or '' when it holds them.
 * @param {Map<string, number>|null} key privateTouchpadKey().
 * @param {string} after What the driver had just done.
 * @returns {string}
 */
function touchpadFactoryProblem(key, after) {
	if (!key) return `${after} wrote no private touchpad key`;
	const factory = touchpadFactoryDefaults();
	const wrong = [...new Set([...factory.keys(), ...key.keys()])].filter(
		(name) => key.get(name) !== factory.get(name)
	);
	return wrong.length > 0
		? `${after} left the private touchpad key off its factory values: ${wrong.join(', ')}`
		: '';
}

// What Clear all and Restore recommended must leave alone in every category.
const SENTINELS_TOML = [
	'# a comment the user wrote',
	'[zz_live_unknown]',
	"keep = 'unknown key'",
	'[llm]',
	"trigger_shortcut = '^!a'",
	''
].join('\n');

/**
 * Ticks a category's enable row when it reads off. Since 77f417280e an off category
 * greys every other row of its menu (menu.category_off_reason), its Restore and
 * Clear included, and a fresh profile starts with the categories off.
 * @param {object} session The session.
 * @param {number} pid The serving driver.
 * @param {string} menu The category submenu's click specifier ('re:Shortcuts$').
 * @param {string} enable The enable row's English caption, unique in the tray.
 * @param {string} [dialog] A confirmation the switch shows ('.' for none).
 * @returns {Promise<number>} The driver serving afterwards.
 */
async function ensureCategoryOn(session, pid, menu, enable, dialog = '.') {
	const rows = (await session.run('rows', [`^${enable}`])).split(' | ').filter(Boolean);
	if (rows.length !== 1) throw new Error(`${rows.length} "${enable}" rows in the tray`);
	if (rows[0].includes('[checked]')) return pid;
	await session.run('click_confirming', [dialog, menu, `re:^${enable}`], 180000, {
		followReload: true
	});
	return (await session.quiesce(pid)).pid;
}

/**
 * Clicks one Clear or Restore row and judges what any scoped change must respect.
 * @param {object} session The session.
 * @param {number} pid The serving pid.
 * @param {string[]} row The row's path.
 * @param {string} label The name in a failure.
 * @param {RegExp} scope The configuration keys the row may change.
 * @param {string[]} problems Collects failures.
 * @returns {Promise<{pid: number, config: object, changed: number}>}
 */
async function clickScoped(session, pid, row, label, scope, problems) {
	const before = configBytes(session, 'autohotkey/config.toml');
	const beforeTap = configBytes(session, 'autohotkey/tap_hold.toml');
	const snapshot = configSnapshot(session);
	const backups = new Set(backupNames(session, /\.backup-/));
	try {
		await session.run('click_confirming', ['.', ...row], 180000, { followReload: true });
	} catch (error) {
		throw new Error(`${label}: ${error.message}`);
	}
	const settled = await session.quiesce(pid);
	const config = configSnapshot(session);
	const changes = diffSnapshots(snapshot, config);
	const stray = changes.filter((change) => !scope.test(change.key));
	if (stray.length > 0)
		problems.push(`${label}: outside its scope: ${stray.map((c) => c.key).join(', ')}`);
	if (config['zz_live_unknown.keep'] !== JSON.stringify('unknown key'))
		problems.push(`${label}: the unknown key is gone`);
	if (config['llm.trigger_shortcut'] !== JSON.stringify('^!a'))
		problems.push(`${label}: the outdated key is gone`);
	const after = configBytes(session, 'autohotkey/config.toml');
	if (!after.equals(before)) {
		const fresh = backupNames(session, /\.backup-/).filter((name) => !backups.has(name));
		// Whole stems: a literal ending in "." reads as a locale key prefix to
		// audit-translations.cjs and kept the dead tap_hold.picker keys alive.
		const config = fresh.filter((name) => name.startsWith('config.backup-'));
		const tap = fresh.filter((name) => name.startsWith('tap_hold.backup-'));
		if (config.length !== 1) problems.push(`${label}: ${config.length} configuration backups`);
		else if (!configBytes(session, `autohotkey/${config[0]}`).equals(before))
			problems.push(`${label}: the backup ${config[0]} is not the exact earlier file`);
		// With no tap_hold.toml yet the backup holds the empty source it replaced.
		for (const name of tap)
			if (!configBytes(session, `autohotkey/${name}`).equals(beforeTap ?? Buffer.alloc(0)))
				problems.push(`${label}: the backup ${name} is not the exact earlier file`);
	}
	const dialogs = await session.run('dialogs');
	if (dialogs !== 'dialogs=') problems.push(`${label}: a dialog stays open: ${dialogs}`);
	const afterTap = configBytes(session, 'autohotkey/tap_hold.toml');
	const tapChanged = (afterTap ?? Buffer.alloc(0)).equals(beforeTap ?? Buffer.alloc(0)) ? 0 : 1;
	return { pid: settled.pid, config, changed: changes.length + tapChanged };
}

module.exports = {
	backupNames,
	bootEnglish,
	bootWithMetrics,
	clickScoped,
	closeExplorerWindows,
	closeWindowsSearch,
	configBytes,
	driverCount,
	ENGLISH,
	englishLocale,
	ensureCategoryOn,
	escapeRegExp,
	fail,
	fields,
	LAYOUT_MENU,
	LAYOUT_MENU_KEY,
	MAGIC_KEY_CONFIG,
	notExecuted,
	oldestVersion,
	parseRows,
	pass,
	privateTouchpadKey,
	registryVersion,
	RELOAD_ROW,
	requestReload,
	SENTINELS_TOML,
	shippedRule,
	squash,
	SUSPEND_ROW,
	touchpadFactoryProblem,
	touchpadRegistry,
	typeInto,
	waitForLog,
	WIN_GROUP
};
