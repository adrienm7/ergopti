// tools/test/lib/android-fake-link.cjs

/**
 * ==============================================================================
 * MODULE: Android Fake Link
 * DESCRIPTION:
 * A phone whose link breaks: what reads it asks once more, what types never does,
 * and the run says whose fault it was. Also starts, with programs made of a few
 * lines, the emulator as the workflow does.
 *
 * FEATURES & RATIONALE:
 * 1. A log is read again only from the same start of the phone: after another one it
 *    is empty, and a crash of the keyboard would be gone from it.
 * 2. It runs in a process of its own: it takes the place of adb.
 *
 * USAGE:  node {tools.test}/lib/android-fake-link.cjs breaks|gone|restarts|types|unheard|anew
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const programs = require('node:child_process');
const { mock } = require('node:test');
const { bashExecutable } = require('../../lib/host/git-bash.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const START = 'Start it';
const TOOLS = repoPaths.abs('ergoptia.android', 'tools');
/** Loaded late: the phone takes hold of the programs, which a play replaces first. */
const phone = () => require(path.join(TOOLS, 'phone.cjs'));
const KEYBOARD_SHOWN = JSON.stringify({ shown: true, keys: [{ says: 'e' }] });

/** What a phone within reach answers. */
function told(line, starts, isOwner) {
	if (line.startsWith('logcat')) return 'the log';
	if (line.includes('version.sdk')) return '34';
	if (line.includes('ime list')) return [phone().SERVICE, phone().OTHER].join('\n');
	if (line.includes('am broadcast'))
		return `Broadcast completed: result=1, data="${KEYBOARD_SHOWN}"`;
	// Android 8 tells its properties of the start to the owner alone
	if (line.includes('getprop')) return isOwner ? starts : '';
	return line.includes('boot_count') ? starts : '12-30 18:54:38.000';
}

/** Plays one break of the link; prints what adb was asked and what the run says. */
function play(how) {
	const asked = [];
	let cut = false;
	let starts = 1;
	let isOwner = false;
	const fail = (stderr) => ({ status: 1, stdout: Buffer.from(''), stderr });
	const say = (text) => ({ status: 0, stdout: Buffer.from(text), stderr: '' });
	mock.method(programs, 'spawnSync', (_program, args) => {
		const line = args.join(' ');
		asked.push(line);
		if (args[0] === 'get-state') return cut ? fail('error: device offline') : say('device\n');
		if (args[0] === 'wait-for-device') {
			if (how === 'gone') return fail('timed out');
			cut = false;
			return say('');
		}
		const breaks = { types: 'shell input', unheard: 'shell getprop' }[how] ?? 'logcat';
		if (line.startsWith(breaks) && !cut && asked.filter((one) => one === line).length === 1) {
			// The phone is still there, and closed the question before its answer
			if (how === 'unheard') return { ...fail(''), status: 255 };
			cut = true;
			if (how === 'restarts') starts++;
			return fail('');
		}
		if (cut) return fail('adb: device offline');
		isOwner ||= args[0] === 'root';
		return say(told(line, how === 'silent' ? 'null' : String(starts), isOwner));
	});
	const Phone = phone();
	const printed = [];
	const { log } = console;
	console.log = (text) => printed.push(text);
	const result = {};
	try {
		const logged = Phone.listen();
		if (how === 'types') Phone.tap({ x: 1, y: 2 });
		if (how === 'unheard') ['Field', 'Field'].forEach(Phone.openPage);
		if (how === 'owner') Phone.adb(['root']);
		if (how === 'anew')
			require(path.join(TOOLS, 'type-on-systems.cjs')).start(
				() => Phone.install('test.apk'),
				TOOLS
			);
		result.log = logged();
	} catch (error) {
		result.error = error.message;
	}
	console.log = log;
	console.log(JSON.stringify({ ...result, asked, printed }));
}

const played = (how) => {
	const { status, stdout, stderr } = programs.spawnSync(process.execPath, [__filename, how], {
		encoding: 'utf8'
	});
	assert.equal(status, 0, stderr);
	return JSON.parse(stdout);
};
const times = ({ asked }, start) => asked.filter((line) => line.startsWith(start)).length;

/**
 * The probe stops the keyboard as it enters its process. Android 36 kept a dead link to it when a field of an
 * application had it, and no keyboard came (2026-12-31): another one is chosen before, and ours after.
 */
function checkChosenAnew({ error, asked }) {
	const { OTHER, SERVICE } = phone();
	assert.equal(error, undefined);
	const probe = asked.findIndex((line) => line.startsWith('shell am instrument'));
	const chosen = (lines) => lines.filter((line) => line.startsWith('shell ime set'));
	assert.deepEqual(chosen(asked.slice(0, probe)), [`shell ime set ${OTHER}`]);
	assert.deepEqual(chosen(asked.slice(probe)), [`shell ime set ${SERVICE}`]);
}

/** A link that breaks while the log is read, for a moment, for good, or as the phone starts again; and while it types. */
function checkLink() {
	const broken = played('breaks');
	assert.equal(broken.log, 'the log', 'the log was still there');
	assert.equal(times(broken, 'logcat'), 2);
	assert.equal(broken.printed.length, 1, 'the run says that it asked twice');
	assert.match(broken.printed[0], /^::warning::.*link to the emulated phone is cut/);
	assert.match(played('gone').error, /went away and did not come back/);
	assert.match(played('restarts').error, /started again by itself/);
	assert.match(played('silent').error, /does not say how often it started/);
	assert.equal(
		played('owner').log,
		'the log',
		'to become the owner of a phone starts nothing again'
	);
	const unheard = played('unheard');
	assert.equal(unheard.error, undefined, 'one question without an answer stops no run');
	assert.equal(times(unheard, 'shell getprop'), 2, 'the version is asked once, and once more');
	assert.equal(times(unheard, 'shell am start'), 2, 'each page is opened once');
	assert.match(unheard.printed[0], /^::warning::.*failed \(255\)/);
	checkChosenAnew(played('anew'));
	const typed = played('types');
	assert.match(typed.error, /no fault of the keyboard.*shell input tap 1 2/);
	assert.equal(times(typed, 'shell input'), 1, 'what types is never tried again');
}

/**
 * Starts the phone with the commands of the workflow, on an emulator that stops at once so many times.
 * @returns {{status: number, stdout: string, starts: number}}
 */
function startAfter(failures, script) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'android-start-'));
	try {
		for (const folder of ['emulator', 'platform-tools'])
			fs.mkdirSync(path.join(root, folder), { recursive: true });
		const program = (file, lines) =>
			fs.writeFileSync(path.join(root, file), `#!/bin/bash\n${lines}\n`, { mode: 0o755 });
		program(
			'emulator/emulator',
			`echo start >> "${root}/starts"\n[ "$(wc -l < "${root}/starts")" -gt ${failures} ] || exit 1\ntouch "${root}/up"\nexec sleep 20 > /dev/null 2>&1`
		);
		program('platform-tools/adb', `if [ -e "${root}/up" ]; then echo 1; else exit 1; fi`);
		const { status, stdout } = programs.spawnSync(
			bashExecutable(),
			['-e', '-c', `${script}\nkill "$phone"`],
			{
				encoding: 'utf8',
				env: {
					...{ PATH: process.env.PATH, ANDROID_HOME: root, RUNNER_TEMP: root },
					GITHUB_PATH: path.join(root, 'path')
				}
			}
		);
		const starts = fs.readFileSync(path.join(root, 'starts'), 'utf8').trim().split('\n').length;
		return { status, stdout, starts };
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** The phone is started twice at most, before the first step that types, and the run says so. */
function checkStart(steps) {
	const at = steps.findIndex(({ name }) => name === START);
	assert.ok(at >= 0 && at < steps.findIndex(({ run }) => run?.includes('type-on-systems.cjs')));
	const others = steps.filter(({ run }, i) => i !== at && /emulator -avd/.test(run ?? ''));
	assert.deepEqual(others, [], 'no phone starts again once something was typed');
	if (process.platform !== 'linux') return;
	const { run } = steps[at];
	assert.deepEqual([startAfter(0, run).status, startAfter(0, run).starts], [0, 1]);
	const second = startAfter(1, run);
	assert.deepEqual([second.status, second.starts], [0, 2], second.stdout);
	assert.match(second.stdout, /::warning::The emulated phone did not start \(try 1 of 2\)/);
	const never = startAfter(2, run);
	assert.deepEqual([never.status, never.starts], [1, 2], never.stdout);
	assert.match(never.stdout, /::error::.*the keyboard was not tried/);
}

module.exports = Object.freeze({ checkLink, checkStart });

if (require.main === module) play(process.argv[2]);
