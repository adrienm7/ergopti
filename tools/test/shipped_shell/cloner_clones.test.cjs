// tools/test/shipped_shell/cloner_clones.test.cjs

/**
 * ==============================================================================
 * MODULE: App Cloner Clones
 * DESCRIPTION:
 * clone_app.sh makes a small application that starts another one under an
 * identity and a profile of its own, or that shows a page of the web. A clone which
 * could not be finished leaves nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { icon } = require('./lib/apps_world.cjs');
const { ICONUTIL, IDENTITY, ZSH, plantClone } = require('./lib/clone_world.cjs');

linuxOnly('App Cloner Clones');

const cases = openCases('app cloner clones');
const { check, plant, finish } = cases;
const plantCloner = (options) => plantClone(cases, options);
const unquoted = (text) => text.replace(/^'(.*)'$/, '$1');

function identities() {
	check('a clone has its own identity, icon and program', () => {
		const at = plantCloner();
		const run = at.clone({ name: ' A & B: x/y ', open: '/some file' });
		assert.equal(run.status, 0, run.stdout);
		const name = 'A & B- x-y';
		const made = at.made(name);
		assert.equal(run.last, made);
		assert.deepEqual(Object.keys(at.files(made)).sort(), [
			'Contents/Info.plist',
			'Contents/MacOS/launcher',
			'Contents/Resources/AppIcon.icns'
		]);
		const plist = fs.readFileSync(path.join(made, 'Contents', 'Info.plist'), 'utf8');
		assert.ok(plist.includes(`<key>CFBundleIdentifier</key><string>${IDENTITY}</string>`));
		assert.ok(plist.includes('<key>CFBundleName</key><string>A &amp; B- x-y</string>'));
		assert.equal(at.icon(name), icon('tint 10,31,255 of icon_512x512@2x of own'));
		const program = path.join(made, 'Contents', 'MacOS', 'launcher');
		assert.equal(fs.statSync(program).mode & 0o777, 0o700, 'for its owner alone');
		const text = fs.readFileSync(program, 'utf8');
		assert.match(text, /^#!\S*zsh\n/);
		assert.ok(text.includes('wait "$APP_PID"'));
		const profile = path.join(at.profiles, name);
		for (const [key, value] of Object.entries({
			UNIQUE_ID: IDENTITY,
			APP_FAMILY: 'native',
			USER_DATA_DIR: profile,
			SHARED_EXT_DIR: path.join(at.home, '.vscode', 'extensions'),
			OPEN_ARG: '/some file',
			SRC_EXE: path.join(at.source, 'Contents', 'MacOS', 'Tool'),
			SOURCE_APP: at.source
		}))
			assert.equal(unquoted(at.assigned(key, name)), value, key);
		assert.ok(fs.statSync(profile).isDirectory());
		assert.deepEqual(at.calls('plutil'), [['-lint', path.join(made, 'Contents', 'Info.plist')]]);
		assert.deepEqual(at.calls('codesign')[0], ['--force', '--sign', '-', made]);
		assert.deepEqual(at.calls('lsregister')[0], ['-f', made]);
		assert.equal(at.played().at(-1), `dock|${made}|${IDENTITY}|${at.source}|${profile}|`);
		assert.deepEqual(fs.readdirSync(at.temporary), []);
	});
}

function diagnostics() {
	check('its log tells every step, then what was made', () => {
		const at = plantCloner();
		assert.equal(at.clone().status, 0);
		const made = at.made();
		const resources = path.join(at.source, 'Contents', 'Resources');
		const lines = at.logged();
		const program = path.join(at.source, 'Contents', 'MacOS', 'Tool');
		const steps = [
			'='.repeat(60),
			/^=== AppCloner \(stub mode\) — ./,
			`=== SOURCE=${at.source}`,
			'=== NAME=My clone  COLOR=#0A1fff  ARG=',
			'=== ICON_MODE=tint  ICON_PATH=  PWA=0',
			'='.repeat(60),
			`SRC_EXE=${program}`,
			`DEST=${made}`,
			`UNIQUE_ID=${IDENTITY}`,
			'APP_FAMILY=native',
			`USER_DATA_DIR=${at.profiles}/My clone`,
			`SRC_ICNS=${resources}/Own.icns`,
			'PNG: icon_512x512@2x',
			'icns built',
			`launcher written (direct exec of ${program})`,
			'codesign --force',
			'stub signed',
			'='.repeat(60),
			/^=== Post-create diagnostic — ./,
			'='.repeat(60),
			/^── Stub bundle ─/,
			`DEST=${made}`,
			new RegExp(`^\\S+\\t${made}$`),
			/^── Info\.plist ─/,
			'<plist version="1.0">',
			/^── launcher ─/,
			`UNIQUE_ID=${IDENTITY}`,
			/^── Resources ─/,
			/AppIcon\.icns$/,
			/^── codesign -dv ─/,
			'codesign -dv',
			/^── LaunchServices registration ─/,
			'=== End of diagnostic ==='
		];
		let from = 0;
		for (const step of steps) {
			const found = lines.findIndex(
				(line, index) => index >= from && (step instanceof RegExp ? step.test(line) : line === step)
			);
			assert.notEqual(found, -1, `no « ${step} » after line ${from}`);
			from = found + 1;
		}
	});
	check('the registration of the clone is looked up by its identity', () => {
		const at = plantCloner();
		at.stub(
			'lsregister',
			`[ "$1" != -dump ] || { echo other; echo "found ${IDENTITY}"; echo after; }`
		);
		assert.equal(at.clone().status, 0);
		assert.ok(at.logged().includes(`found ${IDENTITY}`) && !at.logged().includes('other'));
	});
	check('a name already taken gets a number, and a profile of its own', () => {
		const at = plantCloner();
		plant(path.join(at.made(), 'keep'));
		assert.equal(at.clone().last, at.made('My clone_1'));
		assert.deepEqual(fs.readdirSync(at.made()), ['keep']);
		assert.equal(
			unquoted(at.assigned('USER_DATA_DIR', 'My clone_1')),
			path.join(at.profiles, 'My clone_1')
		);
	});
	check('a clone without a name is called Clone', () => {
		const at = plantCloner();
		assert.equal(at.clone({ name: '  ' }).last, at.made('Clone'));
	});
}

function obstacles() {
	check('what does not concern the clone is no obstacle', () => {
		const at = plantCloner();
		for (const program of ['codesign', 'lsregister', 'sips']) at.stub(program, 'exit 1');
		const run = at.clone();
		assert.deepEqual([run.status, run.last], [0, at.made()]);
	});
	check('an icon alone may be made', () => {
		const at = plantCloner();
		assert.equal(
			at.clone({}, { APPCLONER_SKIP_STUB: '1' }).status,
			1,
			'the diagnostic has no program to show'
		);
		assert.deepEqual(at.calls('codesign'), []);
	});
}
const without = (at) => fs.rmSync(path.join(at.source, 'Contents/Resources/Own.icns'));

/** A clone that is a page of the web. */
function pages() {
	check('a web clone has a program of its own, and says what it will ask', () => {
		const at = plantCloner();
		const run = at.clone({ open: "https://a.invalid/'x'", web: true });
		assert.equal(run.status, 0, run.stdout);
		const made = at.made();
		const program = path.join(made, 'Contents', 'MacOS', 'launcher');
		const text = fs.readFileSync(program, 'utf8');
		assert.equal(fs.statSync(program).mode & 0o777, 0o700);
		assert.match(text, /^#!\S*zsh\n/);
		assert.ok(
			text.includes(`CLONE_PYTHON=${at.env.ERGOPTI_CLONER_PYTHON}\n`) &&
				text.includes('exec "$CLONE_PYTHON"')
		);
		assert.ok(!text.includes('APP_FAMILY'));
		const page = fs.readFileSync(
			path.join(made, 'Contents', 'Resources', 'pwa_launcher.py'),
			'utf8'
		);
		for (const line of [
			`OPEN_ARG = "https://a.invalid/'x'"`,
			"CLONE_NAME = 'My clone'",
			`SOURCE_APP = '${at.source}'`,
			'_app.run()'
		])
			assert.ok(page.includes(`${line}\n`), line);
		const plist = path.join(made, 'Contents', 'Info.plist');
		const asked = at.calls('PlistBuddy').slice(1);
		assert.deepEqual(asked, [
			[
				'-c',
				'Add :NSCameraUsageDescription string My clone a besoin de la caméra pour les appels vidéo.',
				plist
			],
			[
				'-c',
				'Add :NSMicrophoneUsageDescription string My clone a besoin du micro pour les appels vidéo.',
				plist
			],
			['-c', 'Add :NSAppTransportSecurity dict', plist],
			['-c', 'Add :NSAppTransportSecurity:NSAllowsArbitraryLoads bool true', plist]
		]);
		for (const line of [
			'PWA mode: WKWebView launcher (no external browser)',
			`PWA Python launcher written → ${program} (no compilation needed)`,
			"PWA WKWebView launcher ready — URL=https://a.invalid/'x'",
			'stub signed'
		])
			assert.ok(at.logged().includes(line), line);
	});
	check('a permission already described is described again', () => {
		const at = plantCloner();
		at.stub(
			'PlistBuddy',
			'case "$2" in Print*) echo "$EXECUTABLE" ;; Add*) echo already there >&2; exit 1 ;; esac'
		);
		const run = at.clone({ open: 'https://a.invalid', web: true });
		assert.equal(run.status, 0, run.stdout);
		assert.ok(!run.stdout.includes('already there'));
		assert.deepEqual(
			at
				.calls('PlistBuddy')
				.filter(([, words]) => words.startsWith('Set'))
				.map(([, words]) => words),
			[
				'Set :NSCameraUsageDescription My clone a besoin de la caméra pour les appels vidéo.',
				'Set :NSMicrophoneUsageDescription My clone a besoin du micro pour les appels vidéo.'
			]
		);
	});
	for (const key of ['Camera', 'Microphone'])
		check(`a ${key} that cannot be described stops the clone`, () => {
			const at = plantCloner();
			at.stub('PlistBuddy', `case "$2" in Print*) echo "$EXECUTABLE" ;; *${key}*) exit 4 ;; esac`);
			assert.equal(at.clone({ open: 'https://a.invalid', web: true }).status, 4);
			assert.deepEqual(fs.readdirSync(at.applications), []);
		});
}

const refused = (name, arrange, status, said, options = {}) =>
	check(name, () => {
		const at = plantCloner();
		const { env, ...more } = arrange(at) || {};
		const run = at.clone({ ...options, ...more }, env);
		assert.equal(run.status, status, run.stdout);
		assert.ok(run.stdout.endsWith(typeof said === 'function' ? said(at) : said), run.stdout);
		const left = fs.existsSync(at.applications) ? fs.readdirSync(at.applications) : [];
		assert.deepEqual([left, fs.readdirSync(at.temporary)], [[], []]);
		assert.ok(!at.played().some((line) => line.startsWith('dock')), 'the Dock is left alone');
	});

/** Nothing half made stays, and the reason is said. */
function earlyFailures() {
	refused('no application is told', () => {}, 1, 'Error: SOURCE_APP missing\n', { source: '' });
	refused(
		'an application that is gone is told',
		() => {},
		1,
		'Error: source not found: /absent.app\n',
		{ source: '/absent.app' }
	);
	refused(
		'without its helper nothing is made',
		(at) => fs.rmSync(path.join(at.resources, 'quote_launcher_values.py')),
		1,
		'Error: launcher literal helper missing\n'
	);
	refused(
		'without the managed Python nothing is made',
		() => ({ env: { ERGOPTI_CLONER_PYTHON: undefined } }),
		1,
		'App Cloner needs the managed Python link in ERGOPTI_CLONER_PYTHON\n'
	);
	for (const python of ['python3', '/usr/bin/python'])
		refused(
			`the Python « ${python} » is refused`,
			() => ({ env: { ERGOPTI_CLONER_PYTHON: python } }),
			64,
			'Error: the managed Python link is not an absolute python3 path\n'
		);
	refused(
		'a Python that does not run stops first',
		(at) => fs.writeFileSync(at.env.ERGOPTI_CLONER_PYTHON, '#!/bin/bash\nexit 9\n'),
		9,
		''
	);
	refused(
		'an identity that cannot be made stops first',
		(at) => at.stub('uuidgen', 'exit 3'),
		3,
		'Error: clone bundle identity generation failed\n'
	);
	refused(
		'an application without a program is told',
		() => ({ env: { EXECUTABLE: '' } }),
		1,
		(at) => `Error: cannot resolve source executable (${at.source}/Contents/MacOS/)\n`
	);
	refused(
		'a program that is gone is told',
		() => ({ env: { EXECUTABLE: 'Gone' } }),
		1,
		(at) => `Error: cannot resolve source executable (${at.source}/Contents/MacOS/Gone)\n`
	);
	refused(
		'an application that does not say its program is told',
		(at) => at.stub('PlistBuddy', 'exit 1'),
		1,
		(at) => `Error: cannot resolve source executable (${at.source}/Contents/MacOS/)\n`
	);
	refused(
		'an icon that cannot be made removes the clone',
		(at) => at.stub('iconutil', `[ "$2" != icns ] || exit 5\n${ICONUTIL}`),
		5,
		''
	);
	refused(
		'a description that is not valid removes the clone',
		(at) => at.stub('plutil', 'exit 6'),
		6,
		''
	);
	refused(
		'a program that cannot be made runnable removes the clone',
		(at) => at.stub('chmod', 'exit 7'),
		7,
		''
	);
}

function lateFailures() {
	refused(
		'a web program that cannot be made runnable too',
		(at) => at.stub('chmod', 'exit 7'),
		7,
		'',
		{ web: true }
	);
	refused(
		'no picture at all removes the clone',
		(at) => {
			fs.rmSync(path.join(at.source, 'Contents/Resources/Own.icns'));
			at.stub('qlmanage', 'exit 0');
			at.stub('cp', '[ "$1" != "" ] || exit 1; exec cp "$@"');
			return { mode: 'custom' };
		},
		1,
		''
	);
	check('a Dock that refuses removes the clone', () => {
		const at = plantCloner();
		const python = at.env.ERGOPTI_CLONER_PYTHON;
		fs.writeFileSync(`${python}.real`, fs.readFileSync(python), { mode: 0o755 });
		fs.writeFileSync(
			python,
			`#!/bin/bash\n[ "$3" != '${IDENTITY}' ] || exit 8\nexec '${python}.real' "$@"\n`,
			{ mode: 0o755 }
		);
		assert.equal(at.clone().status, 8);
		assert.deepEqual(fs.readdirSync(at.applications), []);
	});
	check('a clone that is made but cannot be announced is told by the status', () => {
		const at = plantCloner();
		at.stub('cat', 'exec cat "$@"');
		at.hook('cat', 'exit 8', 1);
		fs.renameSync(path.join(at.tools, 'cat'), path.join(at.tools, 'cat-only'));
		const file = path.join(at.resources, 'reserve_bundle.sh');
		fs.writeFileSync(
			file,
			fs.readFileSync(file, 'utf8').replaceAll(`${at.tools}/cat`, `${at.tools}/cat-only`)
		);
		assert.equal(at.clone().status, 8);
	});
}

/** The log belongs to this very run. */
function logs() {
	const without = (name, arrange) =>
		check(name, () => {
			const at = plantCloner();
			const log = arrange(at);
			const before = fs.existsSync(log) ? fs.readFileSync(log, 'utf8') : null;
			const run = at.clone({ log });
			assert.deepEqual([run.status, run.last], [0, at.made()]);
			assert.equal(fs.existsSync(log) ? fs.readFileSync(log, 'utf8') : null, before);
		});
	without('a log that is not there is not made', (at) => path.join(at.base, 'absent.log'));
	without('a linked log is not written through', (at) => {
		plant(path.join(at.base, 'other.log'), 'mine\n');
		fs.symlinkSync('other.log', path.join(at.base, 'linked.log'));
		return path.join(at.base, 'linked.log');
	});
	without('a log that may not be written is no obstacle', (at) => {
		fs.chmodSync(at.log, 0o400);
		return at.log;
	});
	check('without a log the clone is made all the same', () => {
		const at = plantCloner();
		const run = at.run('clone_app.sh', [at.source, 'Name', '#000000'], { shell: ZSH });
		assert.equal(run.status, 0, run.stdout);
		assert.equal(run.stdout.trimEnd().split('\n').at(-1), at.made('Name'));
		assert.equal(at.icon('Name'), icon('tint 0,0,0 of icon_512x512@2x of own'));
	});
	check('a log that cannot grow ends the clone with a status of its own', () => {
		const at = plantCloner();
		const { spawnSync } = require('node:child_process');
		const script = path.join(at.resources, 'clone_app.sh');
		// No file may grow: the first line of the log is one too many.
		const run = spawnSync(
			'/bin/bash',
			[
				'-c',
				`ulimit -f 0; exec ${ZSH} "$0" "$@"`,
				script,
				at.source,
				'Name',
				'#000000',
				'',
				'tint',
				'',
				'0',
				at.log
			],
			{ encoding: 'utf8', env: at.env }
		);
		assert.equal(run.status, 128 + 25, run.stdout);
		assert.ok(!fs.existsSync(at.applications));
	});
}

try {
	identities();
	diagnostics();
	obstacles();
	pages();
	earlyFailures();
	lateFailures();
	logs();
} finally {
	finish();
}
