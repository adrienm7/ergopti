// tools/test/test-linux-compositor-focus-install.cjs

/**
 * ==============================================================================
 * MODULE: Linux Desktop Focus Integration Installer
 * DESCRIPTION:
 * Runs the real linux/install/compositor_focus.sh in a throwaway HOME with
 * gnome-extensions, gsettings, kwriteconfig6 and gdbus replaced by recording
 * stubs. Pins what the per-application rules depend on under GNOME and KDE
 * Wayland: the extension and the KWin script are copied for the running
 * desktop only, enabled on the first install (for the next login when the
 * Shell refuses), left as the user set them on an update, and removed with
 * their enablement by uninstall, without touching a folder of the same name
 * the installer did not write.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { isLocalWindowsHost, reportNotExecuted } = require('./lib/host-capabilities.cjs');

if (isLocalWindowsHost()) {
	reportNotExecuted(
		'Linux desktop focus integration installer',
		'the helper writes Linux desktop folders through a POSIX shell'
	);
	process.exit(0);
}

const ROOT = path.resolve(__dirname, '..', '..');
const DRIVER = path.join(ROOT, 'apps', 'ergoptia', 'src', 'linux');
const HELPER = path.join(DRIVER, 'install', 'compositor_focus.sh');
const UUID = 'focus@ergopti.fr';

function stub(dir, name, body) {
	fs.writeFileSync(path.join(dir, name), `#!/usr/bin/env bash\n${body}\n`, { mode: 0o755 });
}

/** One sandbox: a HOME, recording stubs and a gsettings value kept in a file. */
function sandbox({
	gnomeEnable = false,
	enabled = "['user-theme@gnome-shell-extensions.gcampax.github.com']"
} = {}) {
	const top = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-focus-install-'));
	const home = path.join(top, 'home');
	const stubs = path.join(top, 'stubs');
	const log = path.join(top, 'calls');
	const setting = path.join(top, 'enabled-extensions');
	fs.mkdirSync(home);
	fs.mkdirSync(stubs);
	fs.writeFileSync(setting, enabled);
	const record = `printf '%s %s\\n' "$(basename "$0")" "$*" >> ${JSON.stringify(log)}`;
	stub(
		stubs,
		'gnome-extensions',
		`${record}\n[ "$1" = enable ] && exit ${gnomeEnable ? 0 : 1}\nexit 0`
	);
	stub(
		stubs,
		'gsettings',
		`${record}\nif [ "$1" = get ]; then cat ${JSON.stringify(setting)}; exit 0; fi\n` +
			`if [ "$1" = set ]; then printf '%s' "$4" > ${JSON.stringify(setting)}; fi\nexit 0`
	);
	// kwinrc's ergopti-focusEnabled value, as kwriteconfig6 writes and
	// kreadconfig6 reads it; no file means the key was never written.
	const kwinValue = path.join(top, 'kwinrc-enabled');
	stub(
		stubs,
		'kwriteconfig6',
		`${record}\nfor last in "$@"; do :; done\n` +
			`[ "$last" = --delete ] && rm -f ${JSON.stringify(kwinValue)} || printf '%s' "$last" > ${JSON.stringify(kwinValue)}\nexit 0`
	);
	stub(
		stubs,
		'kreadconfig6',
		`[ -f ${JSON.stringify(kwinValue)} ] && cat ${JSON.stringify(kwinValue)}\nexit 0`
	);
	stub(stubs, 'gdbus', `${record}\nexit 0`);
	const run = (args, desktop, { env = {}, script = HELPER, status = 0 } = {}) => {
		const result = spawnSync(bashExecutable(), [script, ...args], {
			encoding: 'utf8',
			cwd: top,
			env: {
				HOME: home,
				PATH: `${stubs}:/usr/bin:/bin`,
				LANG: 'C.UTF-8',
				...(desktop ? { XDG_CURRENT_DESKTOP: desktop } : {}),
				...env
			}
		});
		assert.equal(result.status, status, `${args.join(' ')} failed: ${result.stderr}`);
		return result.stdout + result.stderr;
	};
	const calls = () => (fs.existsSync(log) ? fs.readFileSync(log, 'utf8') : '');
	return {
		top,
		home,
		run,
		// A null body takes the program away.
		stub: (name, body) =>
			body === null ? fs.rmSync(path.join(stubs, name)) : stub(stubs, name, body),
		calls,
		setting: () => fs.readFileSync(setting, 'utf8'),
		setKwinValue: (value) =>
			value === null ? fs.rmSync(kwinValue, { force: true }) : fs.writeFileSync(kwinValue, value),
		gnome: path.join(home, '.local/share/gnome-shell/extensions', UUID),
		kwin: path.join(home, '.local/share/kwin/scripts/ergopti-focus'),
		cleanup: () => fs.rmSync(top, { recursive: true, force: true })
	};
}

const errors = [];
function check(label, fn) {
	try {
		fn();
		console.log(`  ✔ ${label}`);
	} catch (error) {
		errors.push(`${label}: ${error.message}`);
		console.log(`  ✘ ${label}`);
	}
}

check('GNOME: a first install copies and enables the extension for the next login', () => {
	const box = sandbox();
	try {
		const output = box.run(['install', DRIVER], 'ubuntu:GNOME');
		assert.ok(fs.existsSync(path.join(box.gnome, 'extension.js')));
		assert.ok(fs.existsSync(path.join(box.gnome, 'metadata.json')));
		assert.ok(!fs.existsSync(box.kwin), 'the KWin script is for KDE only');
		assert.equal(
			box.setting(),
			`['user-theme@gnome-shell-extensions.gcampax.github.com', '${UUID}']`,
			'merged into the user list, not replacing it'
		);
		assert.match(output, /effective at the next login/);
	} finally {
		box.cleanup();
	}
});

check('GNOME: an update refreshes the files and keeps a user-disabled extension off', () => {
	const box = sandbox({ gnomeEnable: true });
	try {
		box.run(['install', DRIVER], 'GNOME');
		assert.match(box.calls(), new RegExp(`gnome-extensions enable ${UUID}`));
		fs.writeFileSync(path.join(box.gnome, 'extension.js'), 'stale');
		const before = box.calls();
		const output = box.run(['install', DRIVER], 'GNOME');
		assert.equal(
			fs.readFileSync(path.join(box.gnome, 'extension.js'), 'utf8'),
			fs.readFileSync(path.join(DRIVER, 'platform/desktop_focus/gnome/extension.js'), 'utf8')
		);
		assert.equal(box.calls(), before, 'no enable on an update');
		assert.match(output, /focus integration updated/);
		assert.equal(box.run(['install', DRIVER], 'GNOME'), '', 'an unchanged copy says nothing');
	} finally {
		box.cleanup();
	}
});

check('KDE: a first install copies, enables in kwinrc and asks KWin to load it', () => {
	const box = sandbox();
	try {
		box.run(['install', DRIVER], 'KDE');
		assert.ok(fs.existsSync(path.join(box.kwin, 'contents/code/main.js')));
		assert.ok(!fs.existsSync(box.gnome));
		const calls = box.calls();
		assert.match(
			calls,
			/kwriteconfig6 --file kwinrc --group Plugins --key ergopti-focusEnabled true/
		);
		assert.match(
			calls,
			/gdbus call --session --dest org\.kde\.KWin --object-path \/Scripting --method org\.kde\.kwin\.Scripting\.start/
		);
	} finally {
		box.cleanup();
	}
});

check('KDE: the first install makes KWin reparse kwinrc before loading the script', () => {
	// Field report, Plasma 6.8 Wayland, 2026-11-25: Scripting.start read the
	// kwinrc KWin parsed at login, so the script just enabled stayed unloaded.
	const box = sandbox();
	try {
		box.run(['install', DRIVER], 'KDE');
		const calls = box.calls();
		const reconfigure = calls.indexOf('--object-path /KWin --method org.kde.KWin.reconfigure');
		const start = calls.indexOf('--method org.kde.kwin.Scripting.start');
		assert.ok(reconfigure >= 0, 'KWin is asked to reparse its configuration');
		assert.ok(reconfigure < start, 'before the scripts are loaded');
	} finally {
		box.cleanup();
	}
});

check('KDE: files copied without the Enabled key are enabled at the next start', () => {
	const box = sandbox();
	try {
		box.run(['install', DRIVER], 'KDE');
		box.setKwinValue(null);
		const before = box.calls().length;
		box.run(['install', DRIVER], 'KDE');
		assert.match(
			box.calls().slice(before),
			/kwriteconfig6 --file kwinrc --group Plugins --key ergopti-focusEnabled true/
		);
	} finally {
		box.cleanup();
	}
});

check('KDE: a script the user switched off stays off', () => {
	const box = sandbox();
	try {
		box.run(['install', DRIVER], 'KDE');
		box.setKwinValue('false');
		const before = box.calls();
		assert.equal(box.run(['install', DRIVER], 'KDE'), '', 'an unchanged copy says nothing');
		assert.equal(box.calls(), before, 'no enable over the user choice');
	} finally {
		box.cleanup();
	}
});

check('other desktops: nothing is installed', () => {
	const box = sandbox();
	try {
		box.run(['install', DRIVER], 'COSMIC');
		box.run(['install', DRIVER], undefined);
		assert.ok(!fs.existsSync(path.join(box.home, '.local')));
		assert.equal(box.calls(), '');
	} finally {
		box.cleanup();
	}
});

check('remove: both integrations and their enablement go, a foreign folder stays', () => {
	const box = sandbox();
	try {
		box.run(['install', DRIVER], 'GNOME');
		box.run(['install', DRIVER], 'KDE');
		box.run(['remove'], undefined);
		assert.ok(!fs.existsSync(box.gnome) && !fs.existsSync(box.kwin));
		assert.equal(box.setting(), "['user-theme@gnome-shell-extensions.gcampax.github.com']");
		const calls = box.calls();
		assert.match(calls, /--key ergopti-focusEnabled --delete/);
		assert.match(calls, /Scripting\.unloadScript ergopti-focus/);
		fs.mkdirSync(box.gnome, { recursive: true });
		fs.writeFileSync(path.join(box.gnome, 'metadata.json'), '{"uuid": "someone-else"}');
		box.run(['remove'], undefined);
		assert.ok(fs.existsSync(box.gnome), 'a folder this helper did not write is kept');
	} finally {
		box.cleanup();
	}
});

/** Runs one case in its own sandbox. */
function inSandbox(label, options, fn) {
	check(label, () => {
		const box = sandbox(options);
		try {
			fn(box);
		} finally {
			box.cleanup();
		}
	});
}

const UPDATED = (label) => `  ✔  ${label} focus integration updated\n`;

inSandbox('an update restores a deleted file and says only that', {}, (box) => {
	box.run(['install', DRIVER], 'GNOME');
	box.run(['install', DRIVER], 'KDE');
	fs.rmSync(path.join(box.gnome, 'extension.js'));
	fs.rmSync(path.join(box.kwin, 'contents/code/main.js'));
	assert.equal(box.run(['install', DRIVER], 'GNOME'), UPDATED('GNOME Shell'));
	assert.equal(box.run(['install', DRIVER], 'KDE'), UPDATED('KWin'));
	assert.ok(fs.existsSync(path.join(box.gnome, 'extension.js')));
});

inSandbox('a first install reports what it enabled', { gnomeEnable: true }, (box) => {
	assert.match(box.run(['install', DRIVER], 'GNOME'), /✔.*GNOME Shell focus integration enabled/);
	assert.match(box.run(['install', DRIVER], 'KDE'), /✔.*KWin focus integration enabled/);
});

for (const [enabled, expected] of [
	[`['a@b', '${UUID}']`, `['a@b', '${UUID}']`],
	['@as []', `['${UUID}']`]
])
	inSandbox(`GNOME: the enabled list ${enabled} becomes ${expected}`, { enabled }, (box) => {
		box.run(['install', DRIVER], 'GNOME');
		assert.equal(box.setting(), expected);
	});

inSandbox('remove: the only enabled extension leaves an empty list', { enabled: '[]' }, (box) => {
	box.run(['install', DRIVER], 'GNOME');
	const before = box.calls().length;
	assert.equal(box.run(['remove']), '');
	assert.equal(box.setting(), '[]');
	assert.match(box.calls().slice(before), new RegExp(`gnome-extensions disable ${UUID}`));
	assert.ok(!fs.existsSync(box.gnome));
});

inSandbox('a linked target is refused and what it points at is left alone', {}, (box) => {
	for (const [desktop, target, label] of [
		['GNOME', box.gnome, 'GNOME Shell'],
		['KDE', box.kwin, 'KWin']
	]) {
		const elsewhere = `${target}-mine`;
		fs.mkdirSync(elsewhere, { recursive: true });
		fs.symlinkSync(elsewhere, target);
		assert.match(box.run(['install', DRIVER], desktop), new RegExp(`⚠.*${label}`));
		assert.deepEqual(fs.readdirSync(elsewhere), []);
		// A linked folder that already holds these very files is refused too.
		const shipped = path.join(
			DRIVER,
			'platform/desktop_focus',
			desktop === 'KDE' ? 'kwin' : 'gnome'
		);
		fs.cpSync(shipped, elsewhere, { recursive: true });
		assert.match(box.run(['install', DRIVER], desktop), new RegExp(`⚠.*${label}`));
	}
	const metadata = (name, body) => fs.writeFileSync(path.join(name, 'metadata.json'), body);
	metadata(`${box.gnome}-mine`, `{"uuid": "${UUID}"}`);
	metadata(`${box.kwin}-mine`, '{"Id": "ergopti-focus"}');
	box.run(['remove']);
	assert.ok(fs.lstatSync(box.gnome).isSymbolicLink() && fs.lstatSync(box.kwin).isSymbolicLink());
});

inSandbox('a copy that cannot be made is reported, never announced as done', {}, (box) => {
	for (const [desktop, target, label] of [
		['GNOME', box.gnome, 'GNOME Shell'],
		['KDE', box.kwin, 'KWin']
	]) {
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.writeFileSync(target, 'a file where the folder belongs');
		const output = box.run(['install', DRIVER], desktop);
		assert.match(output, new RegExp(`⚠.*${label}`));
		assert.doesNotMatch(output, /✔/);
	}
});

inSandbox('a file that cannot be copied is reported', {}, (box) => {
	// Only the first copy fails: the ones after it must not hide that.
	box.stub(
		'install',
		`if mkdir ${JSON.stringify(path.join(box.top, 'failed'))} 2>/dev/null; then exit 1; fi\nexec /usr/bin/install "$@"`
	);
	assert.match(box.run(['install', DRIVER], 'GNOME'), /⚠.*GNOME Shell/);
});

inSandbox('an enabling that fails is reported', {}, (box) => {
	box.stub('gsettings', 'exit 1');
	box.stub('kwriteconfig6', 'exit 1');
	assert.match(box.run(['install', DRIVER], 'GNOME'), /⚠.*GNOME Shell/);
	assert.match(box.run(['install', DRIVER], 'KDE'), /⚠.*KWin/);
});

inSandbox('KDE: without a way to read the choice, only a first install enables', {}, (box) => {
	box.stub('kreadconfig6', null);
	box.run(['install', DRIVER], 'KDE');
	assert.match(box.calls(), /--key ergopti-focusEnabled true/);
	const before = box.calls();
	fs.writeFileSync(path.join(box.kwin, 'contents/code/main.js'), 'stale');
	assert.equal(box.run(['install', DRIVER], 'KDE'), UPDATED('KWin'));
	assert.equal(box.calls(), before);
});

inSandbox('KDE: a choice that cannot be read is left as it is', {}, (box) => {
	box.run(['install', DRIVER], 'KDE');
	box.stub('kreadconfig6', 'exit 1');
	const before = box.calls();
	box.run(['install', DRIVER], 'KDE');
	assert.equal(box.calls(), before);
});

inSandbox('remove: a KWin folder this helper did not write is kept', {}, (box) => {
	fs.mkdirSync(box.kwin, { recursive: true });
	fs.writeFileSync(path.join(box.kwin, 'metadata.json'), '{"Id": "someone-else"}');
	box.run(['remove']);
	assert.ok(fs.existsSync(box.kwin));
});

inSandbox('without an absolute data folder nothing is written or removed', {}, (box) => {
	const relative = path.join(box.top, 'data');
	const owned = path.join(relative, 'kwin/scripts/ergopti-focus');
	const env = { XDG_DATA_HOME: 'data' };
	assert.equal(box.run(['install', DRIVER], 'GNOME', { env }), '');
	assert.ok(!fs.existsSync(relative));
	fs.mkdirSync(owned, { recursive: true });
	fs.writeFileSync(path.join(owned, 'metadata.json'), '{"Id": "ergopti-focus"}');
	assert.equal(box.run(['remove'], undefined, { env }), '');
	assert.ok(fs.existsSync(owned));
});

inSandbox('a Flatpak run installs nothing', {}, (box) => {
	// The marker is the sandbox's own file: a copy reads it from the case folder.
	const marker = path.join(box.top, 'flatpak-info');
	const copy = path.join(box.top, 'install', 'compositor_focus.sh');
	fs.mkdirSync(path.dirname(copy));
	fs.cpSync(
		path.join(DRIVER, '_generated', 'shell_messages'),
		path.join(box.top, '_generated', 'shell_messages'),
		{ recursive: true }
	);
	fs.writeFileSync(marker, '');
	fs.writeFileSync(
		copy,
		fs.readFileSync(HELPER, 'utf8').replaceAll('/.flatpak-info', JSON.stringify(marker))
	);
	fs.copyFileSync(
		path.join(DRIVER, 'install', 'messages.sh'),
		path.join(box.top, 'install', 'messages.sh')
	);
	assert.equal(box.run(['install', DRIVER], 'GNOME', { script: copy }), '');
	assert.ok(!fs.existsSync(box.gnome));
});

inSandbox('a wrong call is a record with its own status', {}, (box) => {
	const usage = box.run(['enable'], undefined, { status: 2 });
	assert.equal(usage, '[compositor_focus] code=usage\n');
	const none = box.run(['install', box.home], 'GNOME', { status: 2 });
	assert.equal(none, '[compositor_focus] code=no-source\n');
});

check('the installer, the uninstaller and the launcher call the helper', () => {
	const read = (relative) => fs.readFileSync(path.join(DRIVER, relative), 'utf8');
	assert.match(read('install.sh'), /install\/compositor_focus\.sh" install "\$\{LIB_DIR\}\/linux"/);
	assert.match(read('uninstall.sh'), /install\/compositor_focus\.sh" remove/);
	assert.match(read('install/launch.sh'), /install\/compositor_focus\.sh" install "\$DRIVER_ROOT"/);
});

if (errors.length) {
	console.error(errors.join('\n'));
	process.exit(1);
}
console.log('Linux desktop focus integration installer: all checks passed.');
