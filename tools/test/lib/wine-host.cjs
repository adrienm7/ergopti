// tools/test/lib/wine-host.cjs

/**
 * ==============================================================================
 * MODULE: Wine Host
 * DESCRIPTION:
 * Owns the pinned AutoHotkey under Wine on a Linux host: whether this host has
 * it, how it is installed, and the disposable Windows desktops a run uses.
 *
 * FEATURES & RATIONALE:
 * 1. One pin. The interpreter is the archive the release toolchain contract
 *    names, checked against its sha256 before each session, so a gate never
 *    runs another AutoHotkey than the Windows CI.
 * 2. One Wine prefix per worker, and one X display each. run_all.ahk is
 *    #SingleInstance Force, and the clipboard and the focus belong to the
 *    display: workers sharing either one break each other's tests.
 * 3. A session clones the cached prefix and removes the clones at the end. The
 *    Windows system files are hard links (no test writes there) and the
 *    registry and profile are copies, so a clone takes milliseconds and no run
 *    inherits what an earlier test left behind.
 *
 * 4. Windows ships System32\curl.exe and Wine does not. The prefix receives the
 *    pinned official build, so the tests of the driver's transfers run for real.
 *    It also receives the official node.exe of the repository's own version,
 *    which the Windows CI has and several tests start as a child.
 * 5. A hosted Windows names its temporary folder below C:\Users\RUNNER~1, a short
 *    form that Windows sometimes spells in full: about a hundred tests passed here
 *    and failed there (2026-12-26). Each desktop has such a folder too.
 *
 * USAGE:  node wine-host.cjs --install | --status
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { execFile, spawn, spawnSync } = require('node:child_process');
const { promisify } = require('node:util');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { FORWARDS, OVERRIDE, completeKernel32 } = require('./wine-kernel32.cjs');

const INSTALL_COMMAND = `sudo bash ${repoPaths.rel('tools', 'dev', 'install-cloud-host.sh')}`;
const INTERPRETER = 'AutoHotkey64.exe';
const TEMPLATE = 'prefix';
const STAMP = 'prefix-contents';
const CURL = 'curl.exe';
const NODE = 'node.exe';
const PRIVATE_SERVER = '/usr/lib/x86_64-linux-gnu/wine/wineserver';
const REGISTRY = [
	// Wine asks a window manager to withdraw a window it hides or closes and waits
	// 2 s for the answer. The virtual display has none: Wine places windows itself.
	['HKCU\\Software\\Wine\\X11 Driver', '/v', 'Managed', '/d', 'N'],
	// Every Windows has the revision of its build; Wine leaves it out.
	[
		'HKLM\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion',
		'/v',
		'UBR',
		'/t',
		'REG_DWORD',
		'/d',
		'1'
	]
];
// Longer than eight letters, so that it has a short form as « runneradmin » has.
const LONG_PROFILE = 'runneradministrator';
const WINEBOOT_TIMEOUT_MS = 180000;
const DISPLAY_TIMEOUT_MS = 60000;
const DISPLAY_POLL_MS = 50;
const SCREEN = '1280x1024';
const DISPLAY_SCREEN = `${SCREEN}x24`;
// The windows of a desktop live inside one X window. Otherwise Wine gives the foreground
// to the desktop itself, for good, when the X server reports late that a window lost the
// keyboard: 5 windows in 156, each opened as another closed, then never became active.
const OWN_DESKTOP = [
	['HKCU\\Software\\Wine\\Explorer', '/v', 'Desktop', '/d', 'Default'],
	['HKCU\\Software\\Wine\\Explorer\\Desktops', '/v', 'Default', '/d', SCREEN]
];

const execFileLater = promisify(execFile);

/**
 * Reads the AutoHotkey runtime the Windows CI and releases use.
 * @returns {{version: string, asset: string, url: string, sha256: string}} The pin.
 */
function pinnedRuntime() {
	const file = repoPaths.abs('updater', 'data', 'windows_release_toolchain.json');
	return JSON.parse(fs.readFileSync(file, 'utf8')).runtime;
}

/**
 * Reads the Windows programs a prefix receives.
 * @returns {Record<'curl'|'node', {version: string, asset: string, url: string, sha256: string}>}
 */
function pinnedPrograms() {
	const file = repoPaths.abs('tools', 'dev', 'cloud-host-pins.json');
	const pins = JSON.parse(fs.readFileSync(file, 'utf8'));
	return { curl: pins.windows_curl, node: pins.windows_node };
}

/** @returns {string} What the cached prefix must hold: its Wine, its programs, the completed exports and registry. */
function prefixContents(version) {
	const { curl, node } = pinnedPrograms();
	return `${version} curl ${curl.version} node ${node.version} kernel32 ${Object.values(FORWARDS).join(' ')} registry ${REGISTRY.map((value) => value[2]).join(' ')}`;
}

/** @returns {string} The per-user folder holding the archive and the prefix. */
function cacheDir() {
	if (process.env.ERGOPTI_WINE_CACHE) return process.env.ERGOPTI_WINE_CACHE;
	const base = process.env.XDG_CACHE_HOME || path.join(os.homedir(), '.cache');
	return path.join(base, 'ergopti-wine');
}

/**
 * @param {string} file File to hash.
 * @returns {string|null} Its lowercase sha256, or null when it does not exist.
 */
function sha256(file) {
	if (!fs.existsSync(file)) return null;
	return createHash('sha256').update(fs.readFileSync(file)).digest('hex');
}

/** @returns {string|null} The installed Wine version, or null without Wine. */
function wineVersion() {
	const probe = spawnSync('wine', ['--version'], { encoding: 'utf8' });
	return probe.error || probe.status !== 0 ? null : probe.stdout.trim();
}

/**
 * @param {string} tool Command name.
 * @returns {string|null} Where PATH finds it, or null.
 */
function onPath(tool) {
	const folders = (process.env.PATH || '').split(path.delimiter);
	return (
		folders.map((folder) => path.join(folder, tool)).find((file) => fs.existsSync(file)) || null
	);
}

/**
 * The server that ends a prefix. Ubuntu 24.04 puts it on PATH; 26.04 keeps it in
 * Wine's own folder, where only `wine` finds it.
 * @param {string} [privateServer] Where Wine's own folder holds it.
 * @returns {string} Its path.
 */
function wineServer(privateServer = PRIVATE_SERVER) {
	const server = onPath('wineserver') || privateServer;
	if (!fs.existsSync(server)) throw new Error(`no wineserver on PATH or at ${privateServer}`);
	return server;
}

/**
 * Says why this host cannot run the Windows driver's suite, or null when it can.
 * @returns {string|null} The reason, ending with the command that repairs it.
 */
function unavailable() {
	const repair = (why) => `${why}; install it with: ${INSTALL_COMMAND}`;
	if (process.platform !== 'linux') return 'Wine runs the AutoHotkey suite on Linux hosts only';
	const version = wineVersion();
	if (version === null) return repair('Wine is not installed');
	for (const tool of ['Xvfb', 'unzip'])
		if (onPath(tool) === null) return repair(`${tool} is not installed`);
	const pin = pinnedRuntime();
	if (sha256(path.join(cacheDir(), pin.asset)) !== pin.sha256)
		return repair(`the pinned AutoHotkey ${pin.version} archive is not in ${cacheDir()}`);
	const stamp = path.join(cacheDir(), TEMPLATE, STAMP);
	const wanted = prefixContents(version);
	if (!fs.existsSync(stamp) || fs.readFileSync(stamp, 'utf8').trim() !== wanted)
		return repair(`${cacheDir()} holds no prefix of ${wanted}`);
	return null;
}

/**
 * Runs a command to completion and throws with its output when it fails.
 * @param {string} command Executable.
 * @param {string[]} args Arguments.
 * @param {object} [options] spawnSync options.
 */
function must(command, args, options = {}) {
	const result = spawnSync(command, args, { encoding: 'utf8', ...options });
	if (result.error) throw result.error;
	if (result.status !== 0)
		throw new Error(
			`${command} ${args.join(' ')} exited ${result.status ?? result.signal}: ${(result.stderr || '').trim()}`
		);
}

/**
 * Starts an X server on a free display.
 * @returns {{display: string, child: import('node:child_process').ChildProcess}}
 */
function startDisplay() {
	const report = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-xvfb-')), 'display');
	const out = fs.openSync(report, 'w');
	try {
		const child = spawn(
			'Xvfb',
			['-displayfd', '3', '-screen', '0', DISPLAY_SCREEN, '-nolisten', 'tcp', '-noreset'],
			{ stdio: ['ignore', 'ignore', 'ignore', out] }
		);
		const deadline = Date.now() + DISPLAY_TIMEOUT_MS;
		// The server writes its display number once it accepts clients.
		while (!fs.readFileSync(report, 'utf8').endsWith('\n')) {
			if (Date.now() > deadline) {
				child.kill();
				throw new Error('Xvfb did not start');
			}
			Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, DISPLAY_POLL_MS);
		}
		return { display: `:${fs.readFileSync(report, 'utf8').trim()}`, child };
	} finally {
		fs.closeSync(out);
		fs.rmSync(path.dirname(report), { recursive: true, force: true });
	}
}

// Opens the desktop's own window and ends once the X server shows it. Explorer stays.
const SHOW_DESKTOP = `import ctypes, signal, subprocess, sys
SUBSTRUCTURE_NOTIFY, MAP_NOTIFY = 1 << 19, 19
signal.alarm(int(sys.argv[1]))
x = ctypes.CDLL("libX11.so.6")
x.XOpenDisplay.restype = ctypes.c_void_p
display = ctypes.c_void_p(x.XOpenDisplay(None))
root = ctypes.c_ulong(x.XDefaultRootWindow(display))
x.XSelectInput(display, root, ctypes.c_long(SUBSTRUCTURE_NOTIFY))
x.XSync(display, 0)
subprocess.Popen(["wine", "explorer.exe", sys.argv[2]], start_new_session=True,
    stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
event = (ctypes.c_long * 24)()
while ctypes.cast(event, ctypes.POINTER(ctypes.c_int))[0] != MAP_NOTIFY:
    x.XNextEvent(display, event)`;

/**
 * What shows a desktop before any program uses it. The first program opened it otherwise,
 * and those that started with it died on a window that was not there yet, or hung.
 * @param {{env: NodeJS.ProcessEnv}} desktop The desktop.
 * @returns {[string, string[], object]} The command, its arguments and its options.
 */
function desktopShower({ env }) {
	const seconds = String(DISPLAY_TIMEOUT_MS / 1000);
	return [
		'python3',
		['-c', SHOW_DESKTOP, seconds, `/desktop=Default,${SCREEN}`],
		{ env, timeout: WINEBOOT_TIMEOUT_MS }
	];
}

/**
 * Whether a variable of the host is passed on to the Wine desktops.
 * @param {string} name Variable name.
 * @returns {boolean} False for the kinds that break a run.
 */
function reachesWindows(name) {
	// Another cloud host reported Wine 9 aborting at start with TMPDIR set
	// (« free(): invalid pointer »); a desktop has its own temporary folder.
	if (name === 'TMPDIR') return false;
	// A Wine desktop is no Windows runner of CI: told it was one, the driver's tests
	// asked for the layouts and the certificate store that the Windows lane sets up.
	if (name === 'CI' || name.startsWith('GITHUB_')) return false;
	// The proxy a cloud host needs is not the tested machine's: the driver reads
	// these variables, and its network tests refuse to run under an inherited one.
	return !/^(?:https?|all|no)_proxy$/i.test(name);
}

/**
 * The environment of one Wine desktop.
 * @param {string} prefix WINEPREFIX.
 * @param {string} display X display.
 * @returns {NodeJS.ProcessEnv} Variables for every process of that desktop.
 */
function desktopEnv(prefix, display) {
	const inherited = Object.entries(process.env).filter(([name]) => reachesWindows(name));
	return {
		...Object.fromEntries(inherited),
		WINEPREFIX: prefix,
		WINEDEBUG: '-all',
		// No Mono or Gecko installer dialog: neither is used, and nobody answers it.
		// No menu builder either: Wine starts one for every shortcut a test creates,
		// and it holds the file open while the test deletes it.
		WINEDLLOVERRIDES: `mscoree=;mshtml=;winemenubuilder.exe=;${OVERRIDE}`,
		DISPLAY: display,
		LC_ALL: 'C.UTF-8'
	};
}

/**
 * Writes one registry value of a desktop.
 * @param {{env: NodeJS.ProcessEnv}} desktop The desktop.
 * @param {string[]} value Key and options of `reg add`.
 */
function addRegistryValue({ env }, value) {
	must('wine', ['reg', 'add', ...value, '/f'], { env, timeout: WINEBOOT_TIMEOUT_MS });
}

/**
 * Gives a desktop the temporary folder of a hosted Windows, spelled in its short form.
 * It is set as the desktop opens: in the cached prefix, it would ask every host to
 * install Wine again.
 * @param {{env: NodeJS.ProcessEnv}} desktop The desktop.
 * @returns {string} The folder, as Windows programs read it.
 */
function shortenTemp({ env }) {
	fs.mkdirSync(path.join(env.WINEPREFIX, 'drive_c', 'users', LONG_PROFILE, 'Temp'), {
		recursive: true
	});
	const set = (name) => `reg add HKCU\\Environment /v ${name} /d %~sI /f >nul`;
	const command = `for %I in (C:\\users\\${LONG_PROFILE}\\Temp) do @${set('TEMP')} && ${set('TMP')} && echo %~sI`;
	const result = spawnSync('wine', ['cmd', '/c', command], {
		env,
		encoding: 'utf8',
		timeout: WINEBOOT_TIMEOUT_MS
	});
	const folder = (result.stdout || '').trim();
	if (result.status !== 0 || !/~[^\\]*\\Temp$/.test(folder))
		throw new Error(`the short temporary folder was not set: ${folder || result.stderr}`);
	return folder;
}

/**
 * Downloads a pinned archive into the cache unless it is there; a file whose
 * digest differs is never kept.
 * @param {{asset: string, url: string, sha256: string}} pin The pin.
 * @returns {string} The archive.
 */
function fetchPinned(pin) {
	const archive = path.join(cacheDir(), pin.asset);
	if (sha256(archive) === pin.sha256) return archive;
	must('curl', ['-fsSL', '--retry', '4', '-o', `${archive}.part`, pin.url]);
	if (sha256(`${archive}.part`) !== pin.sha256) {
		fs.rmSync(`${archive}.part`);
		throw new Error(`the sha256 of ${pin.url} is not the pinned one`);
	}
	fs.renameSync(`${archive}.part`, archive);
	return archive;
}

/**
 * Stores the pinned archives and initialises the prefix sessions are cloned from.
 */
function install() {
	const version = wineVersion();
	if (version === null) throw new Error(`Wine is not installed; run: ${INSTALL_COMMAND}`);
	const cache = cacheDir();
	fs.mkdirSync(cache, { recursive: true });
	const pin = pinnedRuntime();
	fetchPinned(pin);
	const prefix = path.join(cache, TEMPLATE);
	const stamp = path.join(prefix, STAMP);
	const wanted = prefixContents(version);
	if (!fs.existsSync(stamp) || fs.readFileSync(stamp, 'utf8').trim() !== wanted) {
		const programs = pinnedPrograms();
		const curl = fetchPinned(programs.curl);
		const node = fetchPinned(programs.node);
		fs.rmSync(prefix, { recursive: true, force: true });
		const { display, child } = startDisplay();
		try {
			const env = desktopEnv(prefix, display);
			must('wineboot', ['--init'], { env, timeout: WINEBOOT_TIMEOUT_MS });
			for (const value of REGISTRY) addRegistryValue({ env }, value);
			// The registry reaches the disk when the prefix's server ends.
			must(wineServer(), ['--wait'], { env, timeout: WINEBOOT_TIMEOUT_MS });
		} finally {
			child.kill();
		}
		const system = path.join(prefix, 'drive_c', 'windows', 'system32');
		must('unzip', ['-q', '-j', curl, `*/bin/${CURL}`, '-d', system]);
		fs.copyFileSync(node, path.join(system, NODE));
		completeKernel32(path.join(system, 'kernel32.dll'));
		fs.writeFileSync(stamp, `${wanted}\n`);
	}
	console.log(`wine-host: ${version} with AutoHotkey ${pin.version} is ready in ${cache}`);
}

/**
 * Clones the cached prefix.
 * @param {string} target Folder to create.
 */
function clonePrefix(target) {
	const source = path.join(cacheDir(), TEMPLATE);
	const drive = 'drive_c';
	fs.mkdirSync(path.join(target, drive), { recursive: true });
	for (const entry of fs.readdirSync(source))
		if (entry !== drive) must('cp', ['-a', path.join(source, entry), target]);
	for (const entry of fs.readdirSync(path.join(source, drive)))
		must('cp', [
			// Two filesystems cannot share a hard link; the copy is then real.
			entry === 'windows' && sameDevice(source, target) ? '-al' : '-a',
			path.join(source, drive, entry),
			path.join(target, drive)
		]);
}

/** Whether two paths are on one filesystem. */
function sameDevice(left, right) {
	return fs.statSync(left).dev === fs.statSync(right).dev;
}

/**
 * Removes the sessions a killed run left behind; a live owner keeps its own.
 * @param {string} sessions Folder of the sessions, named after their owner's pid.
 */
function removeDeadSessions(sessions) {
	for (const entry of fs.readdirSync(sessions))
		if (!fs.existsSync(path.join('/proc', String(parseInt(entry, 10)))))
			fs.rmSync(path.join(sessions, entry), { recursive: true, force: true });
}

/**
 * Opens disposable Wine desktops.
 * @param {number} count How many.
 * @returns {{root: string, ahk: string, desktops: {env: NodeJS.ProcessEnv, temp: string}[],
 *   kill: (desktop: object) => void, stop: (desktop: object) => Promise<void>,
 *   dispose: () => void}} The session. kill() ends every process of one desktop,
 *   stop() makes it usable again too.
 */
function openSession(count) {
	const reason = unavailable();
	if (reason) throw new Error(reason);
	const sessions = path.join(cacheDir(), 'sessions');
	fs.mkdirSync(sessions, { recursive: true });
	removeDeadSessions(sessions);
	const root = fs.mkdtempSync(path.join(sessions, `${process.pid}-`));
	const servers = [];
	const desktops = [];
	const kill = (desktop) => {
		// Exits 1 when the prefix has no server left, which is the wanted state.
		spawnSync(wineServer(), ['--kill'], { env: desktop.env, stdio: 'ignore' });
	};
	// Over a second, during which the other desktops go on: a runner that waited here
	// left four of them half the time they had.
	const stop = async (desktop) => {
		kill(desktop);
		await execFileLater(...desktopShower(desktop));
	};
	const dispose = () => {
		for (const desktop of desktops) kill(desktop);
		for (const server of servers) server.kill();
		// Some tests leave a folder nobody may list; only the copied profile is
		// touched, never the system files hard-linked from the cached prefix.
		for (const desktop of desktops)
			spawnSync('chmod', ['-R', 'u+rwX', path.join(desktop.env.WINEPREFIX, 'drive_c', 'users')], {
				stdio: 'ignore'
			});
		fs.rmSync(root, { recursive: true, force: true, maxRetries: 5 });
	};
	try {
		must('unzip', ['-q', path.join(cacheDir(), pinnedRuntime().asset), INTERPRETER, '-d', root]);
		for (let index = 0; index < count; index += 1) {
			const prefix = path.join(root, `prefix-${index}`);
			clonePrefix(prefix);
			const { display, child } = startDisplay();
			servers.push(child);
			desktops.push({ index, env: desktopEnv(prefix, display) });
			for (const value of OWN_DESKTOP) addRegistryValue(desktops[index], value);
			desktops[index].temp = shortenTemp(desktops[index]);
			must(...desktopShower(desktops[index]));
		}
	} catch (error) {
		dispose();
		throw error;
	}
	return { root, ahk: path.join(root, INTERPRETER), desktops, kill, stop, dispose };
}

/**
 * Translates an absolute Unix path to the drive every prefix maps to `/`.
 * @param {string} file Absolute path.
 * @returns {string} Its Windows spelling.
 */
function windowsPath(file) {
	return `Z:${file.replace(/\//g, '\\')}`;
}

module.exports = {
	INSTALL_COMMAND,
	addRegistryValue,
	reachesWindows,
	wineVersion,
	wineServer,
	unavailable,
	openSession,
	windowsPath
};

if (require.main === module) {
	const [mode] = process.argv.slice(2);
	if (mode === '--install') install();
	else if (mode === '--status') {
		const reason = unavailable();
		console.log(reason ? `wine-host: ${reason}` : 'wine-host: ready');
		process.exitCode = reason ? 1 : 0;
	} else {
		console.error('usage: node wine-host.cjs --install | --status');
		process.exitCode = 2;
	}
}
