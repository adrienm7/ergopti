// apps/ergoptia/src/android/tools/restore-backup.cjs

/**
 * ==============================================================================
 * MODULE: Backups Of A Running Android
 * DESCRIPTION:
 * On a running Android, has the keyboard backed up by the system, takes the
 * keyboard away, installs it again as on a new phone, and reads what came back.
 *
 * FEATURES & RATIONALE:
 * 1. Android keeps the backup itself (its « local » transport), so no account and
 *    no network are needed; that transport also plays the encrypted cloud and the
 *    phone beside, and it has the limit of the real one.
 * 2. The files are written and read as the owner of an emulated phone: the page
 *    of the settings is enough to start the application, and nothing is typed.
 *
 * USAGE:  node {ergoptia.android}/tools/restore-backup.cjs   (after build-probe.cjs)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Phone = require('./phone.cjs');
const libraries = require('./libraries.cjs');
const { APP, OUT, adb, shell } = Phone;

const KEPT = path.join(OUT, 'backups');
const DATA = `/data/data/${APP}`;
const SETTINGS = 'shared_prefs/clavier.xml';
const WORDS = 'files/mots-appris.json';
const PRIVATE = 'files/sensibles.bin';
const SECRET = 's3cret';
/** Android tells an application how a backup travels since its version 9. */
const TELLS_HOW_SINCE = 28; // system-api: Build.VERSION_CODES.P, the first with getTransportFlags
/** The setting that says what the local transport pretends to be. */
const PRETENDS = 'backup_local_transport_parameters';

/** The ways a backup travels, and whether what was typed goes with it. */
const WAYS = [
	{ name: 'plain-cloud', pretends: '', typed: false },
	{ name: 'encrypted-cloud', pretends: 'is_encrypted=true', typed: true },
	{ name: 'phone-beside', pretends: 'is_device_transfer=true', typed: true },
	{ name: 'turned-off', pretends: 'is_encrypted=true', typed: false, off: true }
];

const settingsOf = (off) => `<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
    <string name="theme">dark</string>
    <string name="mails">ada@example.org 3&#10;</string>
    <string name="gifKey_giphy">${SECRET}</string>
    <boolean name="systemBackup" value="${!off}" />
</map>
`;
const LEARNED = JSON.stringify({ words: { Zorblax: [4, 20000] }, pairs: {} });

/** The local transport of this Android, whose name changed with the versions. */
function localTransport(list) {
	const found = /\S+LocalTransport\b/.exec(list);
	if (!found) throw new Error(`no local transport among:\n${list}`);
	return found[0];
}

/** What a file of the application holds, or nothing without it. */
function held(file) {
	const at = `${DATA}/${file}`;
	return shell(`if [ -f ${at} ]; then cat ${at}; fi`);
}

/** Puts a file in the application, which owns it as if it had written it. */
function put(file, text) {
	const from = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'backup-')), 'file');
	fs.writeFileSync(from, text);
	const at = `${DATA}/${file}`;
	const folder = path.posix.dirname(at);
	shell(`mkdir -p ${folder}`);
	adb(['push', from, at]);
	fs.rmSync(path.dirname(from), { recursive: true });
	shell(`chown -R $(stat -c %u:%g ${DATA}) ${folder}`);
	// Since Android 9 each installation has a label of its own. The phone gives a pushed file that of the first
	// one it met: the application could not read it, and its backup was empty.
	const [label] = /\bu:object_r:\S+/.exec(shell('ls', '-dZ', DATA));
	shell('chcon', '-R', label, folder);
}

/** Opens the settings, then leaves them: Android backs up no application that was never started. */
function startOnce() {
	shell('am', 'start', '-n', `${APP}/keyboard.Reglages`);
	Phone.sleep(3 * Phone.WAIT_MS);
	shell('input', 'keyevent', 'KEYCODE_HOME');
	Phone.sleep(Phone.WAIT_MS);
}

/** Takes the application away with all it kept. */
function uninstall() {
	if (shell('pm', 'list', 'packages', APP).split(/\s+/).includes(`package:${APP}`))
		adb(['uninstall', APP]);
}

function installAnew() {
	uninstall();
	Phone.install('test.apk');
}

/** Becomes the owner of an emulated phone, who reads and writes what an application keeps. */
function beOwner() {
	adb(['root']);
	adb(['wait-for-device']);
	Phone.until('Its owner', () => shell('id', '-u').trim() === '0');
}

/** Uses the keyboard, backs it up and installs it again; what is wrong with what came back. */
function follow({ name, pretends, typed, off = false }, transport, tells) {
	shell(`settings put secure ${PRETENDS} '${pretends || 'is_encrypted=false'}'`);
	// What the former way left would come back to this one
	shell('bmgr', 'wipe', transport, APP);
	installAnew();
	startOnce();
	shell('am', 'force-stop', APP);
	put(SETTINGS, settingsOf(off));
	put(WORDS, LEARNED);
	put(PRIVATE, SECRET);
	startOnce();
	const said = shell('bmgr', 'backupnow', APP);
	if (!said.includes(`Package ${APP} with result: Success`)) return [`refused:\n${said}`];
	installAnew();
	try {
		Phone.until('The settings', () => held(SETTINGS));
	} catch (error) {
		return [error.message];
	}
	const settings = held(SETTINGS);
	const words = held(WORDS);
	fs.writeFileSync(path.join(KEPT, `${name}.xml`), settings);
	const follows = typed && tells;
	const expected = {
		settings: [settings.includes('dark'), !off],
		addresses: [settings.includes('ada@example.org'), follows],
		words: [words.includes('Zorblax'), follows],
		off: [/name="systemBackup" value="false"/.test(settings), off],
		secret: [settings.includes(SECRET) || held(PRIVATE) !== '', false],
		travelling: [held('files/sauvegarde.json') !== '', false]
	};
	return Object.entries(expected)
		.filter(([, [came, wanted]]) => came !== wanted)
		.map(([what, [came]]) => `${what} ${came ? 'came' : 'missing'}`);
}

function main() {
	fs.rmSync(KEPT, { recursive: true, force: true });
	fs.mkdirSync(KEPT, { recursive: true });
	const logged = Phone.listen();
	beOwner();
	shell('bmgr', 'enable', 'true');
	const transport = localTransport(shell('bmgr', 'list', 'transports'));
	console.log(shell('bmgr', 'transport', transport).trim());
	const tells = Phone.api() >= TELLS_HOW_SINCE;
	const problems = [];
	for (const way of WAYS) {
		const wrong = follow(way, transport, tells);
		console.log(`${way.name}: ${wrong.join('; ') || 'as expected'}`);
		problems.push(...wrong.map((what) => `${way.name}: ${what}`));
	}
	const log = logged();
	fs.writeFileSync(path.join(KEPT, 'logcat.txt'), log);
	problems.push(...Phone.crashes(log));
	if (problems.length > 0) throw new Error(problems.join('\n'));
}

if (require.main === module) libraries.runTool(main);

module.exports = Object.freeze({ DATA, beOwner, held, localTransport, put, startOnce, uninstall });
