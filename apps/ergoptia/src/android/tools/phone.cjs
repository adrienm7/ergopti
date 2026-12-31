// apps/ergoptia/src/android/tools/phone.cjs

/**
 * ==============================================================================
 * MODULE: Running Android
 * DESCRIPTION:
 * What every test on a running Android needs: adb, waiting, pressing a place, and
 * the keyboard installed and chosen.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { manifest } = require('#products');
const { adb, read, starts } = require(repoPaths.abs('tools.lib', 'adb-link.cjs'));

const OUT = repoPaths.abs('ergoptia.android', 'out');
const APP = `${manifest.reverse_dns.current}.clavier`;
const SERVICE = `${APP}/keyboard.Clavier`;
/** The keyboard of the probe, which shows nothing. */
const OTHER = `${APP}.probe/probe.Plain`;
const WAIT_MS = 1000;
const TRIES = 20;
const shell = (...args) => adb(['shell', ...args]).toString();
/** What the phone says of itself: a question that changes nothing there, so it is asked again when the link breaks. */
const told = (...args) => read(['shell', ...args]);
const sleep = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
const tap = ({ x, y }) => shell('input', 'tap', String(x), String(y));

let version;
/** The version of Android, asked once: no phone changes it during a test. */
const api = () => (version ??= Number(told('getprop', 'ro.build.version.sdk')));

/** Asks again until there is an answer. */
function until(what, ask) {
	for (let i = 0; i < TRIES; i++) {
		const answer = ask();
		if (answer) return answer;
		sleep(WAIT_MS);
	}
	throw new Error(`${what} never came`);
}

/** Android turns by a command of its own since its version 12, and no longer by the settings. */
const TURNED_BY_COMMAND_SINCE = 31;

/** Turns the screen. */
function turnTo(version, { rotation }) {
	if (version >= TURNED_BY_COMMAND_SINCE) shell('wm', 'user-rotation', 'lock', rotation);
	else shell('settings', 'put', 'system', 'user_rotation', rotation);
}

/** Before it, « am start -W » waits for ever when the page is there already, behind the Home screen for instance. */
const OPENS_AND_SAYS_SINCE = 29;
const OPENED_MS = 1500;

/** Opens a page of the probe, and waits until it is there. */
function openPage(page) {
	const says = api() >= OPENS_AND_SAYS_SINCE;
	shell('am', 'start', ...(says ? ['-W'] : []), '-n', `${APP}.probe/probe.${page}`);
	if (!says) sleep(OPENED_MS);
}

/** The keyboards Android knows. */
const keyboards = () => told('ime', 'list', '-a', '-s').split(/\s+/).filter(Boolean);

/** Installs a file of out/. */
const install = (file) => adb(['install', '-r', path.join(OUT, file)]);

/** Turns an installed keyboard on and chooses it: ours, unless another one is named. */
function choose(service = SERVICE) {
	// Android lists a new keyboard a moment after it has installed it
	until(`The keyboard ${service}`, () => keyboards().includes(service));
	shell('ime', 'enable', service);
	shell('ime', 'set', service);
}

/**
 * Starts reading the log of the system. It is not emptied: Android 8 refuses to.
 * @returns {() => string} What the log holds since this call.
 */
function listen() {
	const started = starts();
	const since = read(['shell', 'date', '"+%m-%d %H:%M:%S.000"']).trim();
	return () => {
		const log = read(['logcat', '-d', '-T', since]);
		if (starts() !== started)
			throw new Error('The emulated phone started again by itself: what its log held is lost');
		return log;
	};
}

/** Keeps what tells why the keyboard is not there: the screen, the state of the keyboards and the log. */
function keepWhy(folder, logged) {
	fs.writeFileSync(path.join(folder, 'red.png'), adb(['exec-out', 'screencap', '-p']));
	for (const service of ['input_method', 'window', 'activity'])
		fs.writeFileSync(path.join(folder, `red-${service}.txt`), told('dumpsys', service));
	fs.writeFileSync(path.join(folder, 'logcat.txt'), logged());
}

/** What to ask an emulated phone, as its owner, about a program that no longer answers. */
const ABOUT_FROZEN = (id) => [
	['debuggerd', '-j', id],
	['debuggerd', '-b', id],
	['kill', '-3', id],
	['sleep', '3'],
	['cat', '/data/anr/traces.txt'],
	['top', '-H', '-b', '-n', '1', '-m', '20'],
	['dumpsys', 'activity', 'broadcasts'],
	['dumpsys', 'activity', 'services', APP]
];

/** Keeps what a keyboard that no longer answers is doing; what one Android does not know is noted and passed over. */
function keepStacks(folder) {
	const said = [];
	const note = (args, ask) => {
		try {
			said.push(`$ ${args.join(' ')}\n${ask()}`);
		} catch (error) {
			said.push(`$ ${args.join(' ')}\n${error.message}`);
		}
	};
	note(['root'], () => adb(['root']) + adb(['wait-for-device']));
	for (const args of ABOUT_FROZEN(shell('pidof', APP).trim())) note(args, () => shell(...args));
	fs.writeFileSync(path.join(folder, 'stacks.txt'), said.join('\n\n'));
}

/** The crashes and the freezes of the keyboard in the log of the system. */
const crashes = (log) => {
	const lines = log.split('\n');
	return lines.filter(
		(line, i) =>
			(line.includes('FATAL EXCEPTION') && lines[i + 1]?.includes(`Process: ${APP},`)) ||
			(line.includes('ANR in ') && line.includes(APP)) ||
			(/>>> \S+ <<</.test(line) && line.includes(`>>> ${APP} <<<`))
	);
};

module.exports = Object.freeze({
	...{ APP, OTHER, OUT, SERVICE, WAIT_MS },
	...{
		adb,
		api,
		choose,
		crashes,
		install,
		keepStacks,
		keepWhy,
		keyboards,
		listen,
		openPage,
		shell,
		sleep,
		tap,
		told,
		turnTo,
		until
	}
});
