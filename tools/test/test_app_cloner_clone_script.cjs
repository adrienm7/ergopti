// tools/test/test_app_cloner_clone_script.cjs

/**
 * ==============================================================================
 * MODULE: The Whole Clone Script Of App Cloner
 * DESCRIPTION:
 * Runs the shipped clone_app.sh from its first line to its last, under zsh as
 * on a Mac, over a source application, a Dock and a home folder made here.
 *
 * ROOT CAUSE ENCODED: the other App Cloner checks run the parts of this script
 * a bash can read, or search its text. Its family detection uses zsh patterns,
 * so nothing before this check executed the profile folder, the icon, the
 * bundle, the launcher and the Dock entry it writes in the user's home, nor
 * proved that a clone that fails half-way leaves nothing behind.
 *
 * Linux has no zsh by default: without one the check says so and stops there.
 * It is part of macOS, where the check runs too.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
	CLONE_ID,
	launch,
	leavesNothing,
	plist,
	prepare,
	readPlist,
	TARGET_COLOR,
	ZSH
} = require('./lib/app_cloner_host.cjs');
const { quote, runScenarios } = require('./lib/macos_script_host.cjs');

if (!ZSH) {
	console.log('[SKIP] clone_app.sh is a zsh script and this host has no zsh; macOS has one.');
	process.exit(0);
}

/** A log without what changes from one run to the next. */
function stable(host, text) {
	return text
		.replaceAll(host.root, '<root>')
		.replace(/^(=== AppCloner \(stub mode\) —|=== Post-create diagnostic —) .*$/gm, '$1 <date>')
		.replace(/^\S+(\t<root>\/home\/Applications\/.*\.app)$/gm, '<size>$1')
		.replace(/^(total) .*$/gm, '$1 <blocks>')
		.replace(/^(-[rwx-]{9}|d[rwx-]{9})\S*\s.*\s(\S+)$/gm, '$1 $2')
		.replace(/work\.\w{6}/g, '<work>');
}

runScenarios('app cloner script', [
	[
		'a clone gets its own identity, profile, icon, launcher and Dock entry',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone({ open: '/Volumes/work/My folder' });
			assert.equal(run.status, 0, run.stdout + run.stderr);
			const app = path.join(mac.applications, 'My Notes.app');
			assert.equal(run.stdout.split('\n').at(-2), app, 'the last line is the new application');
			assert.ok(run.stdout.endsWith(`${app}\n`));
			const info = readPlist(host, path.join(app, 'Contents/Info.plist'));
			assert.equal(info.CFBundleIdentifier, CLONE_ID);
			assert.equal(info.CFBundleExecutable, 'launcher');
			assert.equal(info.CFBundleName, 'My Notes');
			assert.deepEqual(fs.readdirSync(mac.profiles).sort(), ['.dock-update.lock', 'My Notes']);
			assert.deepEqual(mac.leftWork(), []);
			assert.ok(Date.now() - fs.statSync(app).mtimeMs < 1e8, 'the Finder is told it changed');
			assert.equal(fs.statSync(app).mode & 0o777, 0o700, 'the clone is private to its user');
			// A red icon takes the hue of the chosen color and keeps its light.
			const [red, green, blue] = mac.final();
			assert.ok(blue === 200 && red < 80 && green < 80, `tinted as ${[red, green, blue]}`);
			assert.deepEqual(
				fs.readFileSync(path.join(app, 'Contents/Resources/AppIcon.icns'), 'utf8').split('\n'),
				[
					'icon_128x128.png at 128x128',
					'icon_128x128@2x.png at 256x256',
					'icon_16x16.png at 16x16',
					'icon_16x16@2x.png at 32x32',
					'icon_256x256.png at 256x256',
					'icon_256x256@2x.png at 512x512',
					'icon_32x32.png at 32x32',
					'icon_32x32@2x.png at 64x64',
					'icon_512x512.png at 512x512',
					'icon_512x512@2x.png picture',
					''
				]
			);
			const [mail, tile] = readPlist(host, mac.dock)['persistent-apps'];
			assert.equal(mail['tile-data']['file-label'], 'Mail', 'the other tiles stay');
			assert.equal(tile['tile-data']['bundle-identifier'], CLONE_ID);
			assert.equal(tile['tile-data'].book, `bookmark of ${app}`);
			assert.deepEqual(host.calls('killall'), [['Dock']]);
			assert.deepEqual(host.calls('plutil')[0], ['-lint', path.join(app, 'Contents/Info.plist')]);
			assert.deepEqual(host.calls('codesign')[0], ['--force', '--sign', '-', app]);
			assert.deepEqual(host.calls('lsregister').slice(0, 3), [
				['-f', app],
				['-u', app],
				['-f', '-r', app]
			]);
			const executable = path.join(mac.source, 'Contents/MacOS/Notes');
			const { started, opened } = launch(host, mac, app);
			assert.deepEqual(started, ['-arm64', executable, '/Volumes/work/My folder']);
			assert.deepEqual(opened, []);
		}
	],
	[
		'the log tells every step, with the bundle as it was written',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone();
			assert.equal(run.status, 0, run.stdout + run.stderr);
			const app = path.join(mac.applications, 'My Notes.app');
			const bar = '='.repeat(60);
			const title = (name) => `── ${name} `.padEnd(60, '─');
			const file = (name) => fs.readFileSync(path.join(app, 'Contents', name), 'utf8').trimEnd();
			const written = stable(host, fs.readFileSync(mac.log, 'utf8'));
			const expected = [
				bar,
				'=== AppCloner (stub mode) — <date>',
				'=== SOURCE=<root>/Source.app',
				`=== NAME=My Notes  COLOR=${TARGET_COLOR}  ARG=`,
				'=== ICON_MODE=tint  ICON_PATH=  PWA=0',
				bar,
				'SRC_EXE=<root>/Source.app/Contents/MacOS/Notes',
				'DEST=<root>/home/Applications/My Notes.app',
				`UNIQUE_ID=${CLONE_ID}`,
				'APP_FAMILY=native',
				'USER_DATA_DIR=<root>/home/Library/Application Support/AppCloner/My Notes',
				'SRC_ICNS=<root>/Source.app/Contents/Resources/icon.icns',
				'PNG: icon_512x512',
				'icns built',
				'launcher written (direct exec of <root>/Source.app/Contents/MacOS/Notes)',
				'stub signed',
				'',
				bar,
				'=== Post-create diagnostic — <date>',
				bar,
				'',
				title('Stub bundle'),
				'DEST=<root>/home/Applications/My Notes.app',
				'<size>\t<root>/home/Applications/My Notes.app',
				'',
				title('Info.plist'),
				...stable(host, file('Info.plist')).split('\n'),
				'',
				title('launcher'),
				...stable(host, file('MacOS/launcher')).split('\n'),
				'',
				title('Resources'),
				'total <blocks>',
				'drwx------ .',
				'drwx------ ..',
				'-rw------- AppIcon.icns',
				'',
				title('codesign -dv'),
				'Signature=adhoc',
				'',
				title('LaunchServices registration'),
				`identifier: ${CLONE_ID}`,
				'path: here',
				'',
				'=== End of diagnostic ==='
			];
			// What the commands print reaches the log through a pipe, at any time.
			const piped = [
				/^icon OK mode=tint/,
				/^Space assignment/,
				/^Tip: /,
				/^Added to Dock: /,
				/^<root>\/home\/Applications\/My Notes\.app$/
			];
			const lines = written.trimEnd().split('\n');
			assert.deepEqual(
				lines.filter((line) => !piped.some((shape) => shape.test(line))),
				expected
			);
			for (const shape of piped)
				assert.ok(
					lines.some((line) => shape.test(line)),
					`the log keeps ${shape}`
				);
		}
	],
	[
		'the log is only ever the private file the launcher made',
		(host) => {
			const mac = prepare(host);
			const target = host.write('elsewhere.txt', 'mine');
			const link = path.join(host.root, 'link.log');
			fs.symlinkSync(target, link);
			const absent = path.join(host.root, 'absent.log');
			const closed = host.write('closed.log', '', 0o444);
			for (const log of [link, absent, closed]) {
				const run = mac.clone({ log });
				assert.equal(run.status, 0, run.stdout + run.stderr);
				assert.doesNotMatch(run.stdout, /no such file|denied/i);
			}
			assert.equal(fs.readFileSync(target, 'utf8'), 'mine', 'a link is never written through');
			assert.equal(fs.existsSync(absent), false);
			assert.equal(fs.readFileSync(closed, 'utf8'), '');
		}
	],
	[
		'four arguments are enough: a tinted clone without a log',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone({ args: [mac.source, 'Bare', TARGET_COLOR, ''] });
			assert.equal(run.status, 0, run.stdout + run.stderr);
			assert.ok(mac.final()[2] === 200 && mac.final()[0] < 80, 'the icon is tinted');
			assert.match(run.stdout, /icon OK mode=tint /);
			const launcher = path.join(mac.applications, 'Bare.app/Contents/MacOS/launcher');
			assert.match(fs.readFileSync(launcher, 'utf8'), /^APP_FAMILY=native$/m);
		}
	],
	[
		'a source that is missing, unnamed or without an executable is refused',
		(host) => {
			const mac = prepare(host);
			const none = mac.clone({ args: [] });
			assert.equal(none.status, 1);
			assert.equal(none.stdout, 'Error: SOURCE_APP missing\n');
			const gone = mac.clone({ source: '/nowhere/Gone.app' });
			assert.equal(gone.status, 1);
			assert.match(gone.stdout, /Error: source not found: \/nowhere\/Gone\.app/);
			assert.equal(fs.existsSync(mac.applications), false, 'nothing was started');
			const executable = path.join(mac.source, 'Contents/MacOS/Notes');
			fs.rmSync(executable);
			const hollow = mac.clone();
			assert.equal(hollow.status, 1);
			assert.ok(hollow.stdout.includes(`Error: cannot resolve source executable (${executable})`));
			leavesNothing(host, mac);
			plist(host, path.join(mac.source, 'Contents/Info.plist'), { CFBundleName: 'Notes' });
			const unnamed = mac.clone();
			assert.equal(unnamed.status, 1);
			assert.match(unnamed.stdout, /Error: cannot resolve source executable \(.*MacOS\/\)/);
			leavesNothing(host, mac);
		}
	],
	[
		'without the managed Python nothing is created',
		(host) => {
			const mac = prepare(host);
			const none = mac.clone({}, { ERGOPTI_CLONER_PYTHON: undefined });
			assert.notEqual(none.status, 0);
			assert.match(none.stdout, /App Cloner needs the managed Python link/);
			for (const python of ['python3', '/usr/bin/python3.11', '/usr/bin/']) {
				const run = mac.clone({}, { ERGOPTI_CLONER_PYTHON: python });
				assert.equal(run.status, 64, `${python}: ${run.stdout}`);
				assert.match(run.stdout, /managed Python link is not an absolute python3 path/);
			}
			const broken = mac.clone({}, { PYTHON_REFUSES: '1' });
			assert.equal(broken.status, 9, 'an interpreter that does not start is found first');
			assert.equal(fs.existsSync(mac.applications), false);
			const helper = path.join(mac.scripts, 'quote_launcher_values.py');
			fs.renameSync(helper, `${helper}.away`);
			const unquoted = mac.clone();
			assert.equal(unquoted.status, 1);
			assert.match(unquoted.stdout, /Error: launcher literal helper missing/);
			assert.equal(fs.existsSync(mac.applications), false);
		}
	],
	[
		'without an identity of its own no bundle is created',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone({}, { UUID_REFUSES: '1' });
			assert.equal(run.status, 7, 'the status of the generator is kept');
			assert.match(run.stdout, /Error: clone bundle identity generation failed/);
			assert.equal(fs.existsSync(mac.applications), false);
		}
	],
	[
		'a name becomes one file name, and a taken one gets a number and a profile of its own',
		(host) => {
			const mac = prepare(host);
			const cases = [
				['  a/b:c <&> "d"  ', 'a-b-c <&> "d"'],
				['   ', 'Clone'],
				['Twice', 'Twice'],
				['Twice', 'Twice_1']
			];
			for (const [name, expected] of cases) {
				const run = mac.clone({ name });
				assert.equal(run.status, 0, run.stdout + run.stderr);
				const app = path.join(mac.applications, `${expected}.app`);
				assert.ok(run.stdout.endsWith(`${app}\n`), run.stdout);
				const profile = path.join(mac.profiles, expected);
				assert.ok(fs.statSync(profile).isDirectory(), `the profile ${expected}`);
				const launcher = fs.readFileSync(path.join(app, 'Contents/MacOS/launcher'), 'utf8');
				assert.ok(launcher.includes(`USER_DATA_DIR=${quote(profile)}`), launcher);
			}
			const info = readPlist(
				host,
				path.join(mac.applications, 'a-b-c <&> "d".app/Contents/Info.plist')
			);
			assert.equal(info.CFBundleDisplayName, 'a-b-c <&> "d"');
		}
	],
	[
		'each family of applications starts with its own profile arguments',
		(host) => {
			const frameworks = 'Contents/Frameworks';
			const cases = [
				['Notes', [], 'native'],
				['Unknown', [`${frameworks}/Electron Framework.framework`], 'electron'],
				['Unknown', [`${frameworks}/Chromium Embedded Framework.framework`], 'electron'],
				['Unknown', [`${frameworks}/Other.framework`], 'native'],
				['Slack', [], 'electron'],
				['Google Chrome', [], 'chromium'],
				['firefox', [`${frameworks}/Electron Framework.framework`], 'firefox'],
				['Code', [], 'vscode'],
				['Code - Insiders', [], 'vscode'],
				['Electron', ['Contents/Resources/app/bin/code'], 'vscode']
			];
			for (const [index, [executable, extras, family]] of cases.entries()) {
				const mac = prepare(host, { executable });
				for (const extra of extras) {
					if (extra.endsWith('.framework')) host.folder('Source.app', extra);
					else host.write(path.join('Source.app', extra), '');
				}
				const run = mac.clone({ name: `App ${index}`, open: 'https://site.example/page' });
				assert.equal(run.status, 0, run.stdout + run.stderr);
				host.forget();
				const { started, opened } = launch(
					host,
					mac,
					path.join(mac.applications, `App ${index}.app`)
				);
				const profile = path.join(mac.profiles, `App ${index}`);
				const url = 'https://site.example/page';
				const extensions = executable.includes('Insiders') ? '.vscode-insiders' : '.vscode';
				const expected = {
					native: [],
					electron: ['--user-data-dir', profile],
					chromium: ['--user-data-dir', profile, url],
					firefox: ['--no-remote', '--profile', profile, url],
					vscode: [
						'--user-data-dir',
						profile,
						'--extensions-dir',
						path.join(host.home, extensions, 'extensions'),
						'--new-window'
					]
				}[family];
				assert.deepEqual(started.slice(2), expected, `${executable} is ${family}`);
				const itself = ['chromium', 'firefox'].includes(family);
				assert.deepEqual(opened, itself ? [] : [['-a', mac.source, url]], executable);
				fs.rmSync(mac.source, { recursive: true });
			}
		}
	],
	[
		'a clone of VS Code shares the settings and extensions of its own variant',
		(host) => {
			const cases = [
				['code', 'Code', '.vscode'],
				['code-insiders', 'Code - Insiders', '.vscode-insiders'],
				['codium', 'VSCodium', '.vscode-oss']
			];
			const support = path.join(host.home, 'Library/Application Support');
			for (const [cli, settings, extensions] of cases) {
				const mac = prepare(host, { executable: 'Electron' });
				host.write(`Source.app/Contents/Resources/app/bin/${cli}`, '');
				// Without settings yet, nothing is linked.
				assert.equal(mac.clone({ name: `${cli} early` }).status, 0);
				assert.deepEqual(fs.readdirSync(path.join(mac.profiles, `${cli} early`)), []);
				const user = path.join(support, settings, 'User');
				fs.mkdirSync(user, { recursive: true });
				const run = mac.clone({ name: cli });
				assert.equal(run.status, 0, run.stdout + run.stderr);
				assert.equal(fs.readlinkSync(path.join(mac.profiles, cli, 'User')), user);
				assert.match(fs.readFileSync(mac.log, 'utf8'), /^Symlinked User\/ → main VSCode/m);
				const launcher = path.join(mac.applications, `${cli}.app/Contents/MacOS/launcher`);
				assert.ok(
					fs
						.readFileSync(launcher, 'utf8')
						.includes(`SHARED_EXT_DIR=${quote(path.join(host.home, extensions, 'extensions'))}`)
				);
				// The settings a former clone of that name kept are its own.
				const kept = path.join(mac.profiles, 'Kept', 'User');
				host.write(path.join(kept, 'settings.json'), cli);
				fs.rmSync(path.join(mac.applications, 'Kept.app'), { recursive: true, force: true });
				assert.equal(mac.clone({ name: 'Kept' }).status, 0);
				assert.deepEqual(fs.readdirSync(kept), ['settings.json'], 'no link inside it');
				fs.rmSync(mac.source, { recursive: true });
			}
			const mac = prepare(host);
			assert.equal(mac.clone({ name: 'Plain' }).status, 0);
			assert.deepEqual(fs.readdirSync(path.join(mac.profiles, 'Plain')), [], 'only VS Code links');
		}
	],
	[
		'a clone that fails late leaves neither its bundle nor its work folder',
		(host) => {
			const mac = prepare(host);
			assert.notEqual(mac.clone({}, { ICNS_REFUSES: '1' }).status, 0);
			leavesNothing(host, mac);
			fs.rmSync(mac.dock);
			const run = mac.clone();
			assert.notEqual(run.status, 0, 'a Dock that cannot be read is an error');
			assert.deepEqual(fs.readdirSync(mac.applications), []);
			assert.deepEqual(mac.leftWork(), []);
			assert.deepEqual(host.calls('killall'), [], 'and the Dock is not restarted');
		}
	],
	[
		'the web mode hosts the page itself, with the managed Python',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone({ web: '1', open: 'https://site.example/it\'s "here"' });
			assert.equal(run.status, 0, run.stdout + run.stderr);
			const app = path.join(mac.applications, 'My Notes.app');
			const info = readPlist(host, path.join(app, 'Contents/Info.plist'));
			assert.match(info.NSCameraUsageDescription, /^My Notes a besoin de la caméra/);
			assert.match(info.NSMicrophoneUsageDescription, /^My Notes a besoin du micro/);
			assert.deepEqual(info.NSAppTransportSecurity, { NSAllowsArbitraryLoads: true });
			const launcher = path.join(app, 'Contents/MacOS/launcher');
			assert.equal(fs.statSync(launcher).mode & 0o111, 0o100);
			const text = fs.readFileSync(launcher, 'utf8');
			assert.doesNotMatch(text, /APP_FAMILY/, 'the source application is not started');
			assert.ok(text.includes(`CLONE_PYTHON=${quote(mac.managed)}`), text);
			// Started, it hands the page to the managed Python.
			const page = host.write(
				path.join(app, 'Contents/Resources/pwa_launcher.py'),
				fs
					.readFileSync(path.join(app, 'Contents/Resources/pwa_launcher.py'), 'utf8')
					.split('\nimport os\n')[0] + '\nprint(OPEN_ARG, CLONE_NAME, SOURCE_APP, sep="|")\n'
			);
			assert.ok(page);
			assert.equal(
				host.run(ZSH, ['-f', launcher], { SEEN: path.join(host.root, 'seen') }).status,
				0
			);
			const [folder] = mac.leftWork();
			assert.ok(
				fs
					.readFileSync(path.join(folder, 'pwa.log'), 'utf8')
					.includes(`https://site.example/it's "here"|My Notes|${mac.source}\n`)
			);
			const log = fs.readFileSync(mac.log, 'utf8');
			assert.match(log, /^PWA mode: WKWebView launcher \(no external browser\)$/m);
			assert.match(
				log,
				/^PWA Python launcher written → .*\/MacOS\/launcher \(no compilation needed\)$/m
			);
			assert.match(log, /^PWA WKWebView launcher ready — URL=https:\/\/site\.example\//m);
		}
	],
	[
		'the reasons of a web clone hold its name, whatever it is made of',
		(host) => {
			const mac = prepare(host);
			for (const name of ["L'équipe", 'Say "hi"', 'Back\\slash', '-dash', 'R&D <1>']) {
				const run = mac.clone({ name, web: '1', open: 'https://site.example/' });
				assert.equal(run.status, 0, `${name}: ${run.stdout}${run.stderr}`);
				const info = readPlist(
					host,
					path.join(mac.applications, `${name}.app`, 'Contents/Info.plist')
				);
				assert.equal(
					info.NSCameraUsageDescription,
					`${name} a besoin de la caméra pour les appels vidéo.`
				);
				assert.equal(
					info.NSMicrophoneUsageDescription,
					`${name} a besoin du micro pour les appels vidéo.`
				);
			}
		}
	],
	[
		'a web clone without its camera reasons is refused, one without the network key is not',
		(host) => {
			const mac = prepare(host);
			const web = { web: '1', open: 'https://site.example/' };
			for (const key of ['NSCameraUsageDescription', 'NSMicrophoneUsageDescription']) {
				// macOS ends an application that asks for a device without saying why.
				assert.notEqual(mac.clone(web, { PLUTIL_REFUSES: key }).status, 0, key);
				leavesNothing(host, mac);
			}
			const run = mac.clone(web, { BUDDY_REFUSES: 'NSAppTransportSecurity' });
			assert.equal(run.status, 0, run.stdout + run.stderr);
		}
	],
	[
		'a log says the mode it was not told, and a copy that fails costs one size only',
		(host) => {
			const mac = prepare(host);
			assert.equal(mac.clone({ web: '' }).status, 0);
			assert.match(fs.readFileSync(mac.log, 'utf8'), /PWA=0$/m);
			host.refusing('cp')('*/tinted.png *.iconset/*');
			const run = mac.clone({ name: 'Small' });
			assert.equal(run.status, 0, run.stdout + run.stderr);
		}
	],
	[
		'a name that cannot be read stops the clone before anything is made',
		(host) => {
			const mac = prepare(host);
			host.double('tr', 'exit 1');
			assert.notEqual(mac.clone().status, 0);
			assert.equal(fs.existsSync(mac.applications), false);
		}
	]
]);
