// tools/test/test-linux-uninstall-sandbox.cjs

/**
 * ==============================================================================
 * MODULE: Linux Standalone Uninstall Regression
 * DESCRIPTION:
 * Exercises the shipped uninstaller against an isolated prefix. Removal must
 * preserve configuration and unrelated files and reject unowned installations.
 * ==============================================================================
 */

'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { createHash } = require('crypto');
const { bashExecutable, bashPath } = require('../lib/host/git-bash.cjs');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { LOST_STATUS } = require('./lib/bash-lost-status.cjs');
const { provideShellMessages } = require('./lib/shell-messages-fixture.cjs');
const AppDirs = require('./lib/app-dirs.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');

// The application folder under XDG_CONFIG_HOME, where the user's data stays.
const FOLDER = AppDirs.folderName('linux');
// The native package, its command and its desktop entries carry the slug; the
// former file stem still names the secrets an older build stored
// (manifest/products.json).
const SLUG = products.name('app', 'slug');
const DISPLAY = products.name('app', 'display');
const FORMER_STEM = products.manifest.products.app.former[0].file_stem;

const ROOT = path.resolve(__dirname, '../..');
const script = repoPaths.abs('ergoptia.linux', 'uninstall.sh');
assert.ok(fs.existsSync(script), 'Linux must ship an uninstaller beside install.sh');
const sandbox = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-uninstall-'));

try {
	const home = path.join(sandbox, 'home');
	const prefix = path.join(home, 'prefix with spaces');
	const library = path.join(prefix, 'lib/ergopti');
	const wrapper = path.join(prefix, 'bin/ergopti-hotstrings');
	const config = path.join(home, '.config', FOLDER, 'personal.toml');
	const neighbour = path.join(prefix, 'lib/another-app/keep');
	for (const file of [
		config,
		neighbour,
		path.join(library, 'linux/ergopti_hotstrings.lua'),
		path.join(library, '_shared/core/i18n/data/locales/en.json'),
		wrapper
	]) {
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, 'sentinel');
	}
	const stubs = path.join(sandbox, 'stubs');
	let configHome = null;
	fs.mkdirSync(stubs);
	if (process.platform === 'linux') {
		const waitStubs = path.join(sandbox, 'owner-wait-stubs');
		const sleeps = path.join(sandbox, 'owner-wait-sleeps');
		fs.mkdirSync(waitStubs);
		fs.writeFileSync(path.join(waitStubs, 'cat'), '#!/bin/bash\nexit 1\n', { mode: 0o755 });
		fs.writeFileSync(
			path.join(waitStubs, 'sleep'),
			`#!/bin/bash\nprintf . >> ${JSON.stringify(sleeps)}\n`,
			{ mode: 0o755 }
		);
		const failedReads = spawnSync(
			bashExecutable(),
			[bashPath(script), '--wait-owner', `${process.pid}:1`, '--check'],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: { HOME: home, PATH: `${waitStubs}:/usr/bin:/bin`, LANG: 'C' }
			}
		);
		assert.equal(failedReads.status, 1, failedReads.stderr);
		assert.equal(fs.readFileSync(sleeps, 'utf8').length, 300, 'each refused read waits');
	}
	fs.writeFileSync(path.join(stubs, 'systemctl'), '#!/bin/bash\nexit 0\n', { mode: 0o755 });
	const run = (...args) =>
		spawnSync(bashExecutable(), [bashPath(script), '--prefix', bashPath(prefix), ...args], {
			encoding: 'utf8',
			input: '',
			timeout: HANG_BOUND_MS,
			env: {
				HOME: bashPath(home),
				...LOST_STATUS,
				PATH: `${bashPath(stubs)}:/usr/bin:/bin`,
				...(configHome ? { XDG_CONFIG_HOME: bashPath(configHome) } : {})
			}
		});
	if (process.platform === 'linux') {
		// The selected XDG root itself may be a deliberate link. The receipt
		// still admits each startup file and the personal configuration stays.
		const other = path.join(sandbox, 'linked-config-prefix');
		const otherLibrary = path.join(other, 'lib/ergopti');
		const otherWrapper = path.join(other, 'bin/ergopti-hotstrings');
		const configTarget = path.join(sandbox, 'physical-config');
		const configAlias = path.join(sandbox, 'selected-config');
		const driver = path.join(otherLibrary, 'linux/ergopti_hotstrings.lua');
		const locale = path.join(otherLibrary, '_shared/core/i18n/data/locales/en.json');
		const startup = path.join(configTarget, 'autostart/ergopti-hotstrings.desktop');
		const unit = path.join(configTarget, 'systemd/user/ergopti-hotstrings.service');
		const personal = path.join(configTarget, 'ergopti/personal.toml');
		for (const file of [driver, locale, otherWrapper, startup, unit, personal])
			fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(driver, 'driver');
		fs.writeFileSync(locale, 'locale');
		fs.writeFileSync(
			otherWrapper,
			`DRIVER_ROOT="${otherLibrary}/linux"\nexec luajit "\${DRIVER_ROOT}/ergopti_hotstrings.lua" "$@"\n`
		);
		fs.writeFileSync(startup, `Exec=${otherWrapper} --tray\n`);
		fs.writeFileSync(unit, `ExecStart=${otherWrapper} --tray\n`);
		fs.writeFileSync(personal, 'personal data\n');
		fs.symlinkSync(configTarget, configAlias);
		const row = (file, relative) =>
			`${createHash('sha256').update(fs.readFileSync(file)).digest('hex')}\t${relative}\n`;
		fs.writeFileSync(
			path.join(otherLibrary, '.ergopti-owned-files'),
			row(driver, 'linux/ergopti_hotstrings.lua') +
				row(locale, '_shared/core/i18n/data/locales/en.json') +
				row(otherWrapper, '@wrapper') +
				row(startup, '@autostart') +
				row(unit, '@unit')
		);
		const result = spawnSync(
			bashExecutable(),
			[bashPath(script), '--prefix', bashPath(other), '--yes'],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: {
					HOME: bashPath(home),
					XDG_CONFIG_HOME: bashPath(configAlias),
					PATH: `${bashPath(stubs)}:/usr/bin:/bin`
				}
			}
		);
		assert.equal(result.status, 0, `linked XDG root: ${result.stderr}`);
		assert.equal(fs.existsSync(startup), false);
		assert.equal(fs.existsSync(unit), false);
		assert.equal(fs.readFileSync(personal, 'utf8'), 'personal data\n');
		assert.equal(fs.lstatSync(configAlias).isSymbolicLink(), true);
	}
	assert.notEqual(run('--yes').status, 0, 'an unrelated wrapper must prevent removal');
	assert.ok(fs.existsSync(library), 'refusal preserves the installation');
	// The failure is shown in the app's own dialog host, run by the source
	// install's LuaJIT here (no private runtime beside the script); when that
	// dialog cannot open, stderr and notify-send still report the failure.
	const dialogHostLog = path.join(sandbox, 'dialog-host.log');
	const notifyLog = path.join(sandbox, 'notify.log');
	fs.writeFileSync(
		path.join(stubs, 'luajit'),
		`#!/bin/bash\nprintf '%s|' "$@" > "${bashPath(dialogHostLog)}"\n`,
		{ mode: 0o755 }
	);
	assert.notEqual(run('--yes', '--gui', 'Title', 'Body', 'Missing {1}').status, 0);
	assert.match(
		fs.readFileSync(dialogHostLog, 'utf8'),
		/\/ui\/dialog_host\.lua\|--error\|--no-markup\|--title=Title\|--text=Body\|/,
		'the owned dialog host must show the failure'
	);
	fs.writeFileSync(path.join(stubs, 'luajit'), '#!/bin/bash\nexit 69\n', { mode: 0o755 });
	fs.writeFileSync(
		path.join(stubs, 'notify-send'),
		`#!/bin/bash\nprintf '%s|' "$@" > "${bashPath(notifyLog)}"\n`,
		{ mode: 0o755 }
	);
	const bareRun = run('--yes', '--gui', 'Title', 'Body', 'Missing {1}');
	assert.match(bareRun.stderr, /Title: Body/, 'stderr must carry the failure text');
	assert.match(
		fs.readFileSync(notifyLog, 'utf8'),
		/Title\|Body\|/,
		'notify-send is the last resort'
	);
	fs.unlinkSync(path.join(stubs, 'notify-send'));
	fs.unlinkSync(path.join(stubs, 'luajit'));
	fs.writeFileSync(
		wrapper,
		`#!/bin/bash\nDRIVER_ROOT="${bashPath(library)}/linux"\nexec luajit "\${DRIVER_ROOT}/ergopti_hotstrings.lua" "$@"\n`
	);
	const manifest = ['linux/ergopti_hotstrings.lua', '_shared/core/i18n/data/locales/en.json']
		.map(
			(relative) =>
				`${createHash('sha256')
					.update(fs.readFileSync(path.join(library, relative)))
					.digest('hex')}\t${relative}\n`
		)
		.join('');
	const wrapperHash = createHash('sha256').update(fs.readFileSync(wrapper)).digest('hex');
	fs.writeFileSync(
		path.join(library, '.ergopti-owned-files'),
		manifest + `${wrapperHash}\t@wrapper\n`
	);
	const ownershipPath = path.join(library, '.ergopti-owned-files');
	const validOwnership = fs.readFileSync(ownershipPath, 'utf8');
	if (process.platform === 'linux') {
		const alias = path.join(sandbox, 'missing-config-alias');
		fs.symlinkSync(path.join(home, '.config'), alias);
		configHome = path.join(alias, 'missing', 'nested');
		const checked = run('--check');
		assert.equal(checked.status, 0, `missing linked XDG root: ${checked.stderr}`);
		assert.equal(fs.existsSync(path.join(home, '.config/missing')), false);
		configHome = null;
	}
	{
		const noHome = spawnSync(
			bashExecutable(),
			[bashPath(script), '--prefix', bashPath(prefix), '--check'],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: {
					PATH: `${bashPath(stubs)}:/usr/bin:/bin`,
					XDG_CONFIG_HOME: bashPath(path.join(home, '.config'))
				}
			}
		);
		assert.equal(noHome.status, 0, `explicit prefix without HOME: ${noHome.stderr}`);
		if (process.platform === 'linux') {
			const otherPrefix = path.join(sandbox, 'no-home-prefix');
			const otherLibrary = path.join(otherPrefix, 'lib/ergopti');
			const otherWrapper = path.join(otherPrefix, 'bin/ergopti-hotstrings');
			const driver = path.join(otherLibrary, 'linux/ergopti_hotstrings.lua');
			const locale = path.join(otherLibrary, '_shared/core/i18n/data/locales/en.json');
			for (const file of [driver, locale, otherWrapper])
				fs.mkdirSync(path.dirname(file), { recursive: true });
			fs.writeFileSync(driver, 'driver');
			fs.writeFileSync(locale, 'locale');
			fs.writeFileSync(
				otherWrapper,
				`DRIVER_ROOT="${otherLibrary}/linux"\nexec luajit "\${DRIVER_ROOT}/ergopti_hotstrings.lua" "$@"\n`
			);
			const row = (file, relative) =>
				`${createHash('sha256').update(fs.readFileSync(file)).digest('hex')}\t${relative}\n`;
			fs.writeFileSync(
				path.join(otherLibrary, '.ergopti-owned-files'),
				row(driver, 'linux/ergopti_hotstrings.lua') +
					row(locale, '_shared/core/i18n/data/locales/en.json') +
					row(otherWrapper, '@wrapper')
			);
			const runtime = path.join(sandbox, 'no-home-runtime');
			fs.mkdirSync(runtime);
			const noRuntime = spawnSync(
				bashExecutable(),
				[bashPath(script), '--prefix', bashPath(otherPrefix), '--yes'],
				{
					encoding: 'utf8',
					timeout: HANG_BOUND_MS,
					env: {
						PATH: `${bashPath(stubs)}:/usr/bin:/bin`,
						XDG_CONFIG_HOME: bashPath(path.join(home, '.config'))
					}
				}
			);
			assert.notEqual(noRuntime.status, 0, 'removal without a lock root must fail');
			assert.ok(fs.existsSync(otherWrapper), 'failed lock admission preserves the installation');
			const removed = spawnSync(
				bashExecutable(),
				[bashPath(script), '--prefix', bashPath(otherPrefix), '--yes'],
				{
					encoding: 'utf8',
					timeout: HANG_BOUND_MS,
					env: {
						PATH: `${bashPath(stubs)}:/usr/bin:/bin`,
						XDG_CONFIG_HOME: bashPath(path.join(home, '.config')),
						XDG_RUNTIME_DIR: bashPath(runtime)
					}
				}
			);
			assert.equal(removed.status, 0, `explicit removal without HOME: ${removed.stderr}`);
			assert.equal(fs.existsSync(otherWrapper), false);
		}
	}
	fs.writeFileSync(ownershipPath, validOwnership.slice(0, -1));
	assert.equal(run('--check').status, 0, 'a complete final record is valid without a newline');
	fs.writeFileSync(ownershipPath, '');
	const emptyPreflight = run('--check');
	const emptyRemoval = run('--yes');
	assert.notEqual(
		emptyPreflight.status,
		0,
		`empty-owner-receipt: ${JSON.stringify({ preflight: emptyPreflight.status, removal: emptyRemoval.status, receiptRetained: fs.existsSync(ownershipPath), wrapperRetained: fs.existsSync(wrapper) })}`
	);
	assert.notEqual(emptyRemoval.status, 0, 'empty ownership cannot claim successful removal');
	assert.equal(
		fs.readFileSync(ownershipPath, 'utf8'),
		'',
		'refusal preserves the ownership evidence'
	);
	assert.ok(fs.existsSync(wrapper), 'empty receipt refusal preserves the launcher');
	fs.writeFileSync(ownershipPath, validOwnership);
	if (process.platform === 'linux') {
		// The session lock folder is the application's XDG folder name.
		const lockDir = path.join(
			home,
			'.cache',
			require('../lib/product/products.cjs').name('app', 'folder')
		);
		fs.mkdirSync(lockDir, { recursive: true });
		const lockedRemoval = spawnSync(
			pythonExecutable(),
			[
				'-c',
				'import fcntl, os, subprocess, sys\n' +
					'with open(sys.argv[1], "w") as lock:\n' +
					' fcntl.flock(lock, fcntl.LOCK_EX)\n' +
					' result = subprocess.run(["/bin/bash", sys.argv[2], "--prefix", sys.argv[3], "--yes"], env=os.environ.copy())\n' +
					' sys.exit(result.returncode)\n',
				path.join(lockDir, 'ergopti.lock'),
				script,
				prefix
			],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: { ...process.env, HOME: home, XDG_RUNTIME_DIR: '' }
			}
		);
		assert.equal(lockedRemoval.status, 75, lockedRemoval.stderr);
		assert.match(lockedRemoval.stderr, /code=busy role=lock/);
		assert.ok(fs.existsSync(wrapper), 'a running daemon keeps its installed files');
		assert.equal(fs.readFileSync(ownershipPath, 'utf8'), validOwnership);
	}
	for (const invalidPath of [
		'linux/../../another-app/keep', // move-folder: history
		'linux//file',
		'@unknown'
	]) {
		for (const terminator of ['\n', '']) {
			fs.writeFileSync(
				ownershipPath,
				validOwnership + `${wrapperHash}\t${invalidPath}${terminator}`
			);
			assert.notEqual(
				run('--yes').status,
				0,
				`unsafe receipt must be refused with terminator=${JSON.stringify(terminator)}: ${invalidPath}`
			);
			assert.ok(fs.existsSync(wrapper), 'receipt refusal must happen before any deletion');
		}
	}
	fs.writeFileSync(ownershipPath, validOwnership);
	const gitMarker = path.join(prefix, '.git');
	fs.writeFileSync(gitMarker, 'gitdir: elsewhere');
	assert.notEqual(run('--yes').status, 0, 'a registered checkout ancestor prevents removal');
	assert.ok(fs.existsSync(wrapper));
	fs.unlinkSync(gitMarker);
	if (process.platform === 'linux') {
		fs.symlinkSync(path.join(sandbox, 'missing-git-dir'), gitMarker);
		const refused = run('--check');
		assert.notEqual(refused.status, 0, 'a dangling checkout marker prevents removal');
		assert.ok(fs.existsSync(wrapper));
		fs.unlinkSync(gitMarker);
	}
	{
		const checkout = path.join(sandbox, 'checkout\n');
		const nestedPrefix = path.join(checkout, 'prefix');
		const nestedLibrary = path.join(nestedPrefix, 'lib/ergopti');
		const nestedWrapper = path.join(nestedPrefix, 'bin/ergopti-hotstrings');
		fs.cpSync(prefix, nestedPrefix, { recursive: true });
		fs.writeFileSync(path.join(checkout, '.git'), 'gitdir: elsewhere');
		const quoted = spawnSync(
			bashExecutable(),
			['-c', 'printf %q "$1"', 'quote', bashPath(`${nestedLibrary}/linux`)],
			{ encoding: 'utf8' }
		);
		assert.equal(quoted.status, 0, quoted.stderr);
		fs.writeFileSync(
			nestedWrapper,
			`#!/bin/bash\nDRIVER_ROOT=${quoted.stdout}\nexec luajit "\${DRIVER_ROOT}/ergopti_hotstrings.lua" "$@"\n`
		);
		const nested = spawnSync(
			bashExecutable(),
			[bashPath(script), '--prefix', bashPath(nestedPrefix), '--check'],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: { HOME: bashPath(home), PATH: `${bashPath(stubs)}:/usr/bin:/bin` }
			}
		);
		assert.notEqual(nested.status, 0, 'a checkout ancestor ending in newline prevents removal');
		assert.match(nested.stderr, /checkout/i);
		assert.ok(fs.existsSync(nestedWrapper));
	}
	const unit = path.join(home, '.config/systemd/user/ergopti-hotstrings.service');
	fs.mkdirSync(path.dirname(unit), { recursive: true });
	fs.writeFileSync(unit, `[Service]\nExecStart=${bashPath(wrapper)} --tray\n`);
	assert.notEqual(run('--yes').status, 0, 'an unrecorded service prevents removal');
	assert.ok(fs.existsSync(wrapper));
	fs.unlinkSync(unit);
	const desktop = path.join(home, '.config/autostart/ergopti-hotstrings.desktop');
	fs.mkdirSync(path.dirname(desktop), { recursive: true });
	const desktopExec = spawnSync(
		bashExecutable(),
		[
			'-c',
			'source "$1"; ergopti_desktop_exec "$2"',
			'desktop-owner',
			bashPath(repoPaths.abs('ergoptia.linux', 'install', 'startup', 'desktop_entry.sh')),
			bashPath(wrapper)
		],
		{ encoding: 'utf8' }
	);
	assert.equal(desktopExec.status, 0, desktopExec.stderr);
	const systemdExec = spawnSync(
		bashExecutable(),
		[
			'-c',
			'source "$1"; ergopti_systemd_exec "$2"',
			'service-owner',
			bashPath(repoPaths.abs('ergoptia.linux', 'install', 'startup', 'desktop_entry.sh')),
			bashPath(wrapper)
		],
		{ encoding: 'utf8' }
	);
	assert.equal(systemdExec.status, 0, systemdExec.stderr);
	fs.writeFileSync(
		desktop,
		`[Desktop Entry]\nType=Application\nName=Ergopti\n${desktopExec.stdout}Hidden=true\n`
	);
	const desktopHash = createHash('sha256').update(fs.readFileSync(desktop)).digest('hex');
	fs.appendFileSync(ownershipPath, `${desktopHash}\t@autostart\n`);
	assert.equal(run('--check').status, 0, 'preflight validates without removing files');
	assert.ok(fs.existsSync(wrapper));
	// The current installer uses Bash literal assignments and a quoted systemd
	// command. Accept that exact owner as well as the historical wrapper above.
	const quotedRoot = spawnSync(
		bashExecutable(),
		['-c', 'printf "%q" "$1"', 'wrapper-owner', `${bashPath(library)}/linux`],
		{ encoding: 'utf8' }
	);
	assert.equal(quotedRoot.status, 0);
	fs.writeFileSync(
		wrapper,
		`#!/bin/bash\nDRIVER_ROOT=${quotedRoot.stdout}\nexec bash "\${DRIVER_ROOT}/install/launch.sh" --service "$@"\n`
	);
	fs.writeFileSync(unit, `[Service]\n${systemdExec.stdout}`);
	const newWrapperHash = createHash('sha256').update(fs.readFileSync(wrapper)).digest('hex');
	const unitHash = createHash('sha256').update(fs.readFileSync(unit)).digest('hex');
	fs.writeFileSync(
		ownershipPath,
		manifest + `${newWrapperHash}\t@wrapper\n${unitHash}\t@unit\n${desktopHash}\t@autostart\n`
	);
	const currentPreflight = run('--check');
	assert.equal(currentPreflight.status, 0, currentPreflight.stderr);
	const quotedInstall = spawnSync(
		bashExecutable(),
		['-c', 'printf "%q" "$1"', 'wrapper-owner', bashPath(library)],
		{ encoding: 'utf8' }
	);
	assert.equal(quotedInstall.status, 0);
	fs.writeFileSync(
		wrapper,
		`#!/bin/bash\nINSTALL_ROOT=${quotedInstall.stdout}\nexec bash "\${INSTALL_ROOT}/bin/ergopti-hotstrings" "$@"\n`
	);
	const innerLauncher = path.join(library, 'bin/ergopti-hotstrings');
	fs.mkdirSync(path.dirname(innerLauncher), { recursive: true });
	fs.writeFileSync(innerLauncher, '#!/bin/bash\nexit 0\n');
	const versionedHash = createHash('sha256').update(fs.readFileSync(innerLauncher)).digest('hex');
	const forwardingHash = createHash('sha256').update(fs.readFileSync(wrapper)).digest('hex');
	fs.writeFileSync(
		ownershipPath,
		manifest +
			`${forwardingHash}\t@wrapper\n${unitHash}\t@unit\n${desktopHash}\t@autostart\n${versionedHash}\tbin/ergopti-hotstrings\n`
	);
	const forwardingPreflight = run('--check');
	assert.equal(forwardingPreflight.status, 0, forwardingPreflight.stderr);
	const personalInside = path.join(library, 'linux/personal.toml');
	fs.writeFileSync(personalInside, 'personal-inside');
	fs.writeFileSync(path.join(library, '_shared/core/i18n/data/locales/en.json'), 'user-modified');
	assert.notEqual(run().status, 0, 'EOF is not confirmation');
	assert.ok(fs.existsSync(library), 'cancel preserves the installation');
	const removed = run('--yes');
	assert.equal(removed.status, 0, removed.stderr || removed.error?.message);
	assert.ok(
		!fs.existsSync(path.join(library, 'linux/ergopti_hotstrings.lua')),
		'owned runtime removed'
	);
	assert.equal(
		fs.readFileSync(personalInside, 'utf8'),
		'personal-inside',
		'unlisted personal files inside runtime survive'
	);
	assert.equal(
		fs.readFileSync(path.join(library, '_shared/core/i18n/data/locales/en.json'), 'utf8'),
		'user-modified',
		'modified shipped files survive'
	);
	assert.ok(!fs.existsSync(wrapper), 'owned launcher removed');
	assert.ok(!fs.existsSync(innerLauncher), 'versioned launcher removed with its payload');
	assert.ok(!fs.existsSync(desktop), 'menu-created startup entry removed');
	assert.ok(!fs.existsSync(unit), 'quoted service entry removed');
	assert.equal(fs.readFileSync(config, 'utf8'), 'sentinel', 'personal data preserved');
	assert.equal(fs.readFileSync(neighbour, 'utf8'), 'sentinel', 'neighbour application preserved');
	// Replay removal under a custom XDG config root. An ignored @unit receipt
	// otherwise leaves an enabled service pointing to the deleted launcher.
	configHome = path.join(home, 'config with spaces');
	const customUnit = path.join(configHome, 'systemd/user/ergopti-hotstrings.service');
	const customPersonal = path.join(configHome, FOLDER, 'personal.toml');
	const ownedFiles = [
		['linux/ergopti_hotstrings.lua', path.join(library, 'linux/ergopti_hotstrings.lua'), 'runtime'],
		[
			'@wrapper',
			wrapper,
			`#!/bin/bash\nDRIVER_ROOT="${bashPath(library)}/linux"\nexec luajit "\${DRIVER_ROOT}/ergopti_hotstrings.lua" "$@"\n`
		],
		['@unit', customUnit, `[Service]\n${systemdExec.stdout}`]
	];
	let customManifest = '';
	for (const [relative, file, contents] of ownedFiles) {
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, contents);
		customManifest += `${createHash('sha256').update(contents).digest('hex')}\t${relative}\n`;
	}
	fs.mkdirSync(path.dirname(customPersonal), { recursive: true });
	fs.writeFileSync(customPersonal, 'custom-personal');
	fs.writeFileSync(ownershipPath, customManifest);
	const customPreflight = run('--check');
	assert.equal(customPreflight.status, 0, customPreflight.stderr);
	assert.ok(fs.existsSync(customUnit), 'XDG preflight preserves the owned service');
	const customRemoval = run('--yes');
	assert.equal(customRemoval.status, 0, customRemoval.stderr);
	assert.ok(!fs.existsSync(customUnit), 'XDG config service must be removed with its launcher');
	assert.equal(fs.readFileSync(customPersonal, 'utf8'), 'custom-personal');
	// A system installation owned by dpkg on a host without apt-get exits 69
	// after a machine-readable `missing-program apt-get` line, and the menu's
	// localized template reaches the dialog with the program filled in.
	const packaged = path.join(sandbox, 'packaged');
	const bare = path.join(sandbox, 'bare');
	fs.mkdirSync(path.join(packaged, 'install', 'startup'), { recursive: true });
	fs.mkdirSync(bare);
	for (const helper of ['startup/desktop_entry.sh', 'config_home.sh', 'ownership_schema.sh']) {
		fs.copyFileSync(
			path.join(path.dirname(script), 'install', helper),
			path.join(packaged, 'install', helper)
		);
	}
	provideShellMessages(path.join(packaged, 'install'));
	const packagedQuote = spawnSync(
		bashExecutable(),
		['-c', 'printf "%q" "$1"', 'package-owner', bashPath(packaged)],
		{ encoding: 'utf8' }
	);
	assert.equal(packagedQuote.status, 0, packagedQuote.stderr);
	fs.writeFileSync(
		path.join(packaged, 'uninstall.sh'),
		fs
			.readFileSync(script, 'utf8')
			.replace(
				'[ "$SCRIPT_DIR" = /usr/lib/ergopti ]',
				`[ "$SCRIPT_DIR" = ${packagedQuote.stdout} ]`
			)
			.replace(
				`'${SLUG}: /usr/lib/ergopti/uninstall.sh'`,
				`'${SLUG}: ${bashPath(packaged)}/uninstall.sh'`
			)
	);
	for (const name of ['dirname', 'grep', 'cat', 'rm', 'sleep', 'sha256sum']) {
		fs.symlinkSync(
			['/usr/bin', '/bin'].map((d) => path.join(d, name)).find(fs.existsSync),
			path.join(bare, name)
		);
	}
	fs.writeFileSync(
		path.join(bare, 'dpkg-query'),
		`#!/bin/bash\necho '${SLUG}: ${bashPath(packaged)}/uninstall.sh'\n`,
		{ mode: 0o755 }
	);
	// A package carries its private runtime: its LuaJIT runs the dialog host,
	// never one found on PATH (the bare PATH here has none).
	const dialogLog = path.join(sandbox, 'missing-dialog.log');
	fs.mkdirSync(path.join(packaged, 'runtime/bin'), { recursive: true });
	fs.mkdirSync(path.join(packaged, 'core/ui/ui'), { recursive: true });
	fs.writeFileSync(path.join(packaged, 'core/ui/ui/dialog_host.lua'), '-- placeholder\n');
	fs.writeFileSync(
		path.join(packaged, 'runtime/bin/luajit'),
		`#!/bin/bash\nprintf '%s|' "$@" > "${bashPath(dialogLog)}"\n`,
		{ mode: 0o755 }
	);
	const nativeActionLog = path.join(sandbox, 'native-package-action.log');
	let nativePackageOwner = SLUG;
	let nativeActionStatus = '0';
	let nativeQueryStatus = '0';
	const packagedRun = (...args) =>
		spawnSync(bashExecutable(), [bashPath(path.join(packaged, 'uninstall.sh')), ...args], {
			encoding: 'utf8',
			input: '',
			timeout: HANG_BOUND_MS,
			env: {
				HOME: bashPath(home),
				PATH: bashPath(bare),
				ERGOPTI_TEST_PACKAGE_OWNER: nativePackageOwner,
				ERGOPTI_TEST_PACKAGE_STATUS: nativeActionStatus,
				ERGOPTI_TEST_QUERY_STATUS: nativeQueryStatus,
				ERGOPTI_TEST_PACKAGE_LOG: nativeActionLog,
				ERGOPTI_TEST_PACKAGE_FILE: path.join(packaged, 'uninstall.sh')
			}
		});
	const terminal = packagedRun('--yes');
	assert.equal(
		terminal.status,
		69,
		'a missing package manager is EX_UNAVAILABLE: ' + terminal.stderr
	);
	assert.equal(terminal.stderr.trim(), 'missing-program apt-get', 'the program is named on stderr');
	const menu = packagedRun('--yes', '--gui', 'Title', 'Body', 'Install {1} first');
	assert.equal(menu.status, 69);
	assert.match(
		fs.readFileSync(dialogLog, 'utf8'),
		/--text=Install apt-get first\|/,
		'the dialog shows the localized message naming the missing program'
	);
	if (process.platform === 'linux') {
		// Absolute native paths are not payload-relative paths. GNU checksums
		// escape the former when they contain a backslash, even though the
		// receipt's relative names need no escaping at all.
		const nativeRoot = path.join(sandbox, 'native\\path with spaces');
		const nativeSource = path.join(nativeRoot, 'source\\checkout');
		const nativeDriver = path.join(nativeSource, 'linux');
		const nativeShared = path.join(nativeSource, '_shared');
		const nativePrefix = path.join(nativeRoot, 'prefix\\installed');
		const nativeLibrary = path.join(nativePrefix, 'lib/ergopti');
		const nativeWrapper = path.join(nativePrefix, 'bin/ergopti-hotstrings');
		const nativeConfig = path.join(nativeRoot, 'config\\settings');
		const nativeDesktop = path.join(nativeConfig, 'autostart/ergopti-hotstrings.desktop');
		const nativeManifest = path.join(nativeLibrary, '.ergopti-owned-files');
		const nativeEnv = {
			HOME: home,
			XDG_CONFIG_HOME: nativeConfig,
			PATH: `${stubs}:/usr/bin:/bin`
		};
		fs.mkdirSync(path.join(nativeDriver, 'install', 'startup'), { recursive: true });
		fs.mkdirSync(path.join(nativeShared, 'core/i18n/data/locales'), { recursive: true });
		fs.writeFileSync(path.join(nativeDriver, 'ergopti_hotstrings.lua'), 'native-runtime');
		fs.writeFileSync(path.join(nativeShared, 'core/i18n/data/locales/en.json'), '{}');
		for (const helper of [
			'ownership.sh',
			'ownership_schema.sh',
			'start_at_login.sh',
			'startup/desktop_entry.sh',
			'config_home.sh'
		]) {
			fs.copyFileSync(
				path.join(path.dirname(script), 'install', helper),
				path.join(nativeDriver, 'install', helper)
			);
		}
		provideShellMessages(path.join(nativeDriver, 'install'));
		fs.mkdirSync(nativeLibrary, { recursive: true });
		fs.cpSync(nativeDriver, path.join(nativeLibrary, 'linux'), { recursive: true });
		fs.cpSync(nativeShared, path.join(nativeLibrary, '_shared'), { recursive: true });
		fs.mkdirSync(path.dirname(nativeWrapper), { recursive: true });
		const quoteRoot = spawnSync(
			bashExecutable(),
			['-c', 'printf "%q" "$1"', 'native-owner', nativeLibrary],
			{ encoding: 'utf8' }
		);
		assert.equal(quoteRoot.status, 0, quoteRoot.stderr);
		fs.writeFileSync(
			nativeWrapper,
			`#!/bin/bash\nINSTALL_ROOT=${quoteRoot.stdout}\nexec bash "\${INSTALL_ROOT}/bin/ergopti-hotstrings" "$@"\n`
		);
		fs.mkdirSync(path.join(nativeLibrary, 'bin'), { recursive: true });
		fs.writeFileSync(path.join(nativeLibrary, 'bin/ergopti-hotstrings'), '#!/bin/bash\nexit 0\n');
		const nativeFailures = [];
		const recorded = spawnSync(
			bashExecutable(),
			[path.join(nativeDriver, 'install/ownership.sh'), nativeDriver, nativeShared, nativeLibrary],
			{ encoding: 'utf8', env: nativeEnv, timeout: HANG_BOUND_MS }
		);
		if (recorded.status !== 0) nativeFailures.push(`payload receipt: ${recorded.stderr.trim()}`);
		if (recorded.status === 0) {
			const invalidSource = path.join(nativeRoot, 'invalid\nsource');
			fs.cpSync(nativeDriver, invalidSource, { recursive: true });
			const badChecksumBin = path.join(nativeRoot, 'bad-checksum-bin');
			fs.mkdirSync(badChecksumBin);
			fs.writeFileSync(
				path.join(badChecksumBin, 'sha256sum'),
				`#!/bin/bash\nprintf '%s\\n' "$ERGOPTI_TEST_CHECKSUM_RECEIPT"\n`,
				{ mode: 0o755 }
			);
			const previousReceipt = fs.readFileSync(nativeManifest);
			for (const checksum of ['', 'invalid-checksum', 'f'.repeat(63)]) {
				const refused = spawnSync(
					bashExecutable(),
					[
						path.join(nativeDriver, 'install/ownership.sh'),
						invalidSource,
						nativeShared,
						nativeLibrary
					],
					{
						encoding: 'utf8',
						timeout: HANG_BOUND_MS,
						env: {
							...nativeEnv,
							PATH: `${badChecksumBin}:${nativeEnv.PATH}`,
							ERGOPTI_TEST_CHECKSUM_RECEIPT: checksum
						}
					}
				);
				assert.notEqual(refused.status, 0, 'invalid checksum receipts must refuse publication');
				assert.match(
					refused.stderr,
					/^\[ownership\] code=invalid_checksum path=/,
					'the preboot failure is a structured developer diagnostic'
				);
				assert.equal(
					refused.stderr.split('\n').length,
					2,
					'native source path newlines cannot forge additional diagnostic records'
				);
				assert.deepEqual(
					fs.readFileSync(nativeManifest),
					previousReceipt,
					'checksum refusal preserves the previous ownership publication'
				);
			}
			// The receipt wire format cannot encode these payload-relative bytes.
			// Refusal remains a machine record: no translated UI is loaded here.
			for (const filename of ['line\nbreak', 'carriage\rreturn', 'tab\tname', 'literal\\name']) {
				const invalidFile = path.join(invalidSource, filename);
				const originalBytes = Buffer.from('unrepresentable payload canary\n');
				fs.writeFileSync(invalidFile, originalBytes);
				const refused = spawnSync(
					bashExecutable(),
					[
						path.join(nativeDriver, 'install/ownership.sh'),
						invalidSource,
						nativeShared,
						nativeLibrary
					],
					{ encoding: 'utf8', env: nativeEnv, timeout: HANG_BOUND_MS }
				);
				assert.equal(refused.error, undefined, 'the actual ownership helper must finish');
				assert.equal(refused.signal, null, 'filename refusal must complete without a signal');
				assert.equal(refused.status, 1, 'unrepresentable payload names must refuse publication');
				assert.equal(refused.stdout, '', 'refusal cannot expose a success result');
				const diagnosticPath = spawnSync(
					bashExecutable(),
					['-c', 'printf "%q" "$1"', 'ownership-path', invalidFile],
					{ encoding: 'utf8' }
				);
				assert.equal(diagnosticPath.status, 0, diagnosticPath.stderr);
				assert.equal(
					refused.stderr,
					`[ownership] code=invalid_receipt path=${diagnosticPath.stdout}\n`,
					'filename refusal identifies its machine category and quotes native bytes into one record'
				);
				assert.deepEqual(
					fs.readFileSync(nativeManifest),
					previousReceipt,
					'filename refusal preserves the previous publication'
				);
				assert.deepEqual(
					fs.readFileSync(invalidFile),
					originalBytes,
					'filename refusal preserves the source payload'
				);
				assert.deepEqual(
					fs.readdirSync(nativeLibrary).filter((name) => name.startsWith('.ergopti-owned-files.')),
					[],
					'failed receipt staging must not leave temporary publications'
				);
				fs.unlinkSync(invalidFile);
			}
		}

		// Independently author the receipt so a failed producer cannot hide the
		// consumer's native-path bug, then verify every actual producer below.
		let authored = '';
		function receiptFiles(directory, prefix) {
			for (const name of fs.readdirSync(directory)) {
				const file = path.join(directory, name);
				if (fs.statSync(file).isDirectory()) receiptFiles(file, `${prefix}${name}/`);
				else
					authored += `${createHash('sha256').update(fs.readFileSync(file)).digest('hex')}\t${prefix}${name}\n`;
			}
		}
		receiptFiles(nativeDriver, 'linux/');
		receiptFiles(nativeShared, '_shared/');
		for (const [file, relative] of [
			[nativeWrapper, '@wrapper'],
			[path.join(nativeLibrary, 'bin/ergopti-hotstrings'), 'bin/ergopti-hotstrings']
		]) {
			authored += `${createHash('sha256').update(fs.readFileSync(file)).digest('hex')}\t${relative}\n`;
		}
		if (recorded.status === 0) {
			const expectedPayload = authored
				.split('\n')
				.filter((row) => row && !row.endsWith('\t@wrapper'))
				.sort();
			assert.deepEqual(
				fs.readFileSync(nativeManifest, 'utf8').trim().split('\n').sort(),
				expectedPayload,
				'payload producer records exact relative names and independent content digests'
			);
		}
		fs.writeFileSync(nativeManifest, authored);
		// These entries deliberately have no @unit/@autostart rows. The owned
		// payload loop must not hide the optional startup-source admission.
		const startupAdmission = spawnSync(
			'/usr/bin/python3',
			[
				'-c',
				String.raw`
import ctypes, json, os, pathlib, signal, subprocess, sys, tempfile
assert ctypes.CDLL(None, use_errno=True).prctl(36, 1, 0, 0, 0) == 0
bash, script, prefix, config, manifest, wrapper = sys.argv[1:]
config, manifest, prefix = pathlib.Path(config), pathlib.Path(manifest), pathlib.Path(prefix)
original = manifest.read_bytes()
wrapper_bytes = pathlib.Path(wrapper).read_bytes()
payload = prefix / "lib/ergopti/linux/ergopti_hotstrings.lua"
payload_bytes = payload.read_bytes()
def identity(path):
    fact = path.lstat()
    return (fact.st_dev, fact.st_ino, fact.st_mode)
assert b'\t@unit\n' not in original and b'\t@autostart\n' not in original
results = []
def run_worker(action):
    worker = subprocess.Popen([bash, script, '--prefix', str(prefix), action], stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
    timed_out = False
    try:
        # It ends a refusal that hangs on a special file, and nothing else.
        try: stdout, stderr = worker.communicate(timeout=60)
        except subprocess.TimeoutExpired:
            timed_out = True
            os.killpg(worker.pid, signal.SIGKILL)
            stdout, stderr = worker.communicate()
    finally:
        if worker.poll() is None:
            os.killpg(worker.pid, signal.SIGKILL)
            worker.communicate()
        while True:
            try: os.waitpid(-worker.pid, 0)
            except ChildProcessError: break
    return stdout, stderr, timed_out, worker.returncode

for role, relative in [('unit', 'systemd/user/ergopti-hotstrings.service'), ('autostart', 'autostart/ergopti-hotstrings.desktop')]:
    entry = config / relative
    entry.parent.mkdir(parents=True, exist_ok=True)
    for mode in ['absent', 'unowned-regular', 'matching-regular', 'fifo', 'directory', 'file-link', 'dangling-link', 'parent-link']:
        foreign = pathlib.Path(tempfile.mkdtemp(prefix='uninstall-startup-', dir=str(config.parent)))
        canary = foreign / entry.name
        canary_bytes = ('[Service]\nExecStart=' + wrapper + ' --tray\n').encode()
        canary.write_bytes(canary_bytes)
        canary_identity = (canary.stat().st_dev, canary.stat().st_ino)
        if mode == 'unowned-regular': entry.write_bytes(b'foreign user startup bytes\n')
        elif mode == 'matching-regular': entry.write_bytes(canary_bytes)
        elif mode == 'fifo': os.mkfifo(entry, 0o600)
        elif mode == 'directory': entry.mkdir(); (entry / 'keep').write_bytes(b'foreign directory bytes\n')
        elif mode == 'file-link': entry.symlink_to(canary)
        elif mode == 'dangling-link': entry.symlink_to(foreign / 'missing')
        elif mode == 'parent-link': entry.parent.rmdir(); entry.parent.symlink_to(foreign, target_is_directory=True)
        source_identity = None if mode == 'absent' else identity(entry)
        parent_identity = identity(entry.parent)
        actions = ['--check', '--yes'] if mode in ['fifo', 'directory', 'file-link', 'dangling-link', 'parent-link'] else ['--check']
        for action in actions:
            stdout, stderr, timed_out, status = run_worker(action)
            assert manifest.read_bytes() == original and pathlib.Path(wrapper).read_bytes() == wrapper_bytes and payload.read_bytes() == payload_bytes, 'refusal must preserve ownership, launcher and runtime before deletion'
            assert identity(entry.parent) == parent_identity, 'foreign parent identity must survive'
            if source_identity is not None: assert identity(entry) == source_identity, 'special source identity must survive'
            results.append({'role': role, 'mode': mode, 'action': action, 'path': str(entry), 'timed_out': timed_out, 'status': status, 'stderr': stderr.decode()})
        assert manifest.read_bytes() == original and pathlib.Path(wrapper).exists(), 'preflight must preserve ownership and launcher'
        assert canary.read_bytes() == canary_bytes and (canary.stat().st_dev, canary.stat().st_ino) == canary_identity, 'foreign source bytes and identity must survive'
        if mode == 'directory': assert (entry / 'keep').read_bytes() == b'foreign directory bytes\n'
        if mode in ('unowned-regular', 'matching-regular'):
            assert entry.read_bytes() == (b'foreign user startup bytes\n' if mode == 'unowned-regular' else canary_bytes)
        if mode == 'directory': (entry / 'keep').unlink(); entry.rmdir()
        elif mode == 'parent-link': entry.parent.unlink(); entry.parent.mkdir()
        elif mode != 'absent': entry.unlink()
        canary.unlink(); foreign.rmdir()
print(json.dumps(results))
`,
				bashExecutable(),
				script,
				nativePrefix,
				nativeConfig,
				nativeManifest,
				nativeWrapper
			],
			{ encoding: 'utf8', env: nativeEnv, timeout: HANG_BOUND_MS }
		);
		assert.equal(startupAdmission.error, undefined, 'the native startup matrix must finish');
		assert.equal(startupAdmission.status, 0, startupAdmission.stderr);
		const startupCases = JSON.parse(startupAdmission.stdout);
		assert.equal(
			startupCases.length,
			26,
			'both startup roles must exercise preflight and actual removal refusal'
		);
		const startupFailures = [];
		for (const result of startupCases) {
			const special = ['fifo', 'directory', 'file-link', 'dangling-link', 'parent-link'].includes(
				result.mode
			);
			const expected =
				result.mode === 'absent' ||
				(result.mode === 'matching-regular' && result.role === 'autostart')
					? 0
					: 1;
			if (result.timed_out || result.status !== expected) startupFailures.push(result);
			if (special) {
				const quoted = spawnSync(
					bashExecutable(),
					['-c', 'printf "%q" "$1"', 'startup-path', result.path],
					{ encoding: 'utf8' }
				);
				assert.equal(quoted.status, 0, quoted.stderr);
				if (result.stderr !== `[uninstall] code=invalid-source path=${quoted.stdout}\n`)
					startupFailures.push(result);
			}
		}
		assert.deepEqual(
			startupFailures,
			[],
			'(uninstall-startup-admission) special sources must refuse finitely before grep while normal ownership policy remains intact'
		);
		const startup = spawnSync(
			bashExecutable(),
			[path.join(nativeLibrary, 'linux/install/start_at_login.sh'), 'enable'],
			{ encoding: 'utf8', env: nativeEnv, timeout: HANG_BOUND_MS }
		);
		if (startup.status !== 0) nativeFailures.push(`startup publication: ${startup.stderr.trim()}`);
		const startupDigest = createHash('sha256').update(fs.readFileSync(nativeDesktop)).digest('hex');
		if (
			!fs.readFileSync(nativeManifest, 'utf8').split('\n').includes(`${startupDigest}\t@autostart`)
		) {
			nativeFailures.push('startup receipt has an escaped digest');
		}
		// Feed an independently valid startup receipt to the remover too.
		fs.writeFileSync(nativeManifest, authored + `${startupDigest}\t@autostart\n`);
		const nativeRemoved = spawnSync(bashExecutable(), [script, '--prefix', nativePrefix, '--yes'], {
			encoding: 'utf8',
			env: nativeEnv,
			timeout: HANG_BOUND_MS
		});
		if (nativeRemoved.status !== 0)
			nativeFailures.push(`uninstall: ${nativeRemoved.stderr.trim()}`);
		if (
			fs.existsSync(nativeWrapper) ||
			fs.existsSync(nativeDesktop) ||
			fs.existsSync(path.join(nativeLibrary, 'linux/ergopti_hotstrings.lua'))
		) {
			nativeFailures.push('uninstall retained unchanged owned files');
		}
		assert.deepEqual(
			nativeFailures,
			[],
			'native-receipt-path: producers and remover preserve absolute path bytes'
		);
	}
	// A verified Arch package owns the same flat layout as DEB/RPM. Querying
	// ownership is read-only; only the isolated privilege port records removal.
	fs.writeFileSync(path.join(bare, 'dpkg-query'), '#!/bin/bash\nexit 1\n', { mode: 0o755 });
	fs.writeFileSync(
		path.join(bare, 'pacman'),
		[
			'#!/bin/bash',
			'flags="${1#-}"',
			'[ "$#" -eq 3 ] && [ "${#flags}" -eq 3 ] && [[ "$flags" != *[^Qoq]* ]] || exit 64',
			'[[ "$flags" == *Q* && "$flags" == *o* && "$flags" == *q* ]] || exit 64',
			'[ "$2" = -- ] && [ "$3" = "$ERGOPTI_TEST_PACKAGE_FILE" ] || exit 64',
			'printf "%s\n" "$ERGOPTI_TEST_PACKAGE_OWNER"',
			'exit "$ERGOPTI_TEST_QUERY_STATUS"',
			''
		].join('\n'),
		{ mode: 0o755 }
	);
	fs.writeFileSync(
		path.join(bare, 'pkexec'),
		[
			'#!/bin/bash',
			'printf "%s\n" "$@" > "$ERGOPTI_TEST_PACKAGE_LOG"',
			'exit "$ERGOPTI_TEST_PACKAGE_STATUS"',
			''
		].join('\n'),
		{ mode: 0o755 }
	);
	const ownerProbe = spawnSync(
		bashExecutable(),
		[path.join(bare, 'pacman'), '-Qoq', '--', path.join(packaged, 'uninstall.sh')],
		{
			encoding: 'utf8',
			env: {
				ERGOPTI_TEST_PACKAGE_OWNER: nativePackageOwner,
				ERGOPTI_TEST_QUERY_STATUS: nativeQueryStatus,
				ERGOPTI_TEST_PACKAGE_FILE: path.join(packaged, 'uninstall.sh')
			}
		}
	);
	assert.equal(
		ownerProbe.status,
		0,
		'the independent owner port must accept the actual query protocol'
	);
	assert.equal(ownerProbe.stdout, `${SLUG}\n`);
	const archPreflight = packagedRun('--check');
	assert.equal(archPreflight.status, 0, `verified-pacman-owner: ${archPreflight.stderr}`);
	assert.ok(!fs.existsSync(nativeActionLog), 'owner preflight never acquires removal authority');
	if (process.platform === 'linux') {
		// Keep the real kernel child unreaped, rather than simulating /proc.
		// Each helper group and owner is retired even when a regression times out.
		const ownerWait = spawnSync(
			'/usr/bin/python3',
			[
				'-c',
				String.raw`
import json, os, signal, subprocess, sys
results = []
for mode in ('zombie', 'live', 'reused'):
    ready_read, ready_write = os.pipe()
    owner = os.fork()
    if owner == 0:
        os.close(ready_read)
        os.write(ready_write, b'1')
        os.close(ready_write)
        if mode == 'zombie':
            os._exit(0)
        signal.pause()
        os._exit(0)
    os.close(ready_write)
    os.read(ready_read, 1)
    os.close(ready_read)
    worker = None
    try:
        if mode == 'zombie':
            os.waitid(os.P_PID, owner, os.WEXITED | os.WNOWAIT)
        with open('/proc/%d/stat' % owner) as stat:
            fields = stat.read().rsplit(') ', 1)[1].split()
        if mode == 'zombie':
            assert fields[0] == 'Z', fields
        identity = int(fields[19]) + (1 if mode == 'reused' else 0)
        worker = subprocess.Popen(
            [sys.argv[1], sys.argv[2], '--wait-owner', '%d:%d' % (owner, identity), '--check'],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
        try:
            # Only the live owner is waited for in vain.
            stdout, stderr = worker.communicate(timeout=2 if mode == 'live' else 60)
            results.append({'mode': mode, 'status': worker.returncode, 'stderr': stderr.decode()})
        except subprocess.TimeoutExpired:
            results.append({'mode': mode, 'timed_out': True})
    finally:
        if worker is not None:
            if worker.poll() is None:
                os.killpg(worker.pid, signal.SIGKILL)
            worker.communicate()
        if mode != 'zombie':
            os.kill(owner, signal.SIGKILL)
        os.waitpid(owner, 0)
print(json.dumps(results))
assert results[0].get('status') == 0, 'an exited zombie cannot retain uninstall ownership'
assert results[1].get('timed_out'), 'a live exact owner must retain uninstall ownership'
assert results[2].get('status') == 0, 'a reused PID cannot retain a previous owner identity'
`,
				bashExecutable(),
				path.join(packaged, 'uninstall.sh')
			],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: {
					...process.env,
					HOME: home,
					PATH: bare,
					ERGOPTI_TEST_PACKAGE_OWNER: nativePackageOwner,
					ERGOPTI_TEST_QUERY_STATUS: nativeQueryStatus,
					ERGOPTI_TEST_PACKAGE_FILE: path.join(packaged, 'uninstall.sh')
				}
			}
		);
		assert.equal(ownerWait.status, 0, `native-owner-wait: ${ownerWait.stdout}${ownerWait.stderr}`);
	}
	const nativeStartup = path.join(home, '.config/autostart', `${SLUG}.desktop`);
	fs.mkdirSync(path.dirname(nativeStartup), { recursive: true });
	const ownedStartup = `[Desktop Entry]\nType=Application\nName=${DISPLAY}\nExec=/bin/bash "/usr/bin/${SLUG}" --session-start --tray\nTerminal=false\nHidden=false\nX-Ergopti-Startup=true\n`;
	fs.writeFileSync(nativeStartup, ownedStartup);
	nativeQueryStatus = '23';
	assert.notEqual(
		packagedRun('--yes').status,
		0,
		'a failed query cannot claim ownership through partial stdout'
	);
	assert.ok(!fs.existsSync(nativeActionLog), 'unacknowledged query output cannot reach pkexec');
	nativeQueryStatus = '0';

	nativePackageOwner = 'another-package';
	assert.notEqual(packagedRun('--yes').status, 0, 'foreign package ownership blocks removal');
	assert.ok(!fs.existsSync(nativeActionLog), 'a foreign owner cannot reach pkexec');
	assert.equal(
		fs.readFileSync(nativeStartup, 'utf8'),
		ownedStartup,
		'foreign package ownership preserves startup'
	);
	nativePackageOwner = SLUG;
	nativeActionStatus = '75';
	assert.equal(packagedRun('--yes').status, 75, 'package-manager failure is preserved');
	assert.equal(
		fs.readFileSync(nativeStartup, 'utf8'),
		ownedStartup,
		'refused removal preserves startup'
	);
	assert.deepEqual(
		fs.readFileSync(nativeActionLog, 'utf8').trimEnd().split('\n'),
		['/usr/bin/pacman', '-R', '--noconfirm', SLUG],
		'only the verified package is delegated to its manager'
	);
	nativeActionStatus = '0';
	assert.equal(packagedRun('--yes').status, 0, 'the verified Arch owner can finish removal');
	assert.ok(
		!fs.existsSync(nativeStartup),
		'confirmed package removal retires its own user startup entry'
	);
	const customizedNativeStartup = `${ownedStartup}# personal startup setting\n[Desktop Action Example]\nExec=/other/application\n`;
	fs.writeFileSync(nativeStartup, customizedNativeStartup);
	assert.equal(packagedRun('--yes').status, 0);
	assert.equal(
		fs.readFileSync(nativeStartup, 'utf8'),
		customizedNativeStartup,
		'package removal preserves a customized owned entry'
	);
	fs.writeFileSync(nativeStartup, '[Desktop Entry]\nExec=/other/application\n');
	assert.equal(packagedRun('--yes').status, 0);
	assert.equal(
		fs.readFileSync(nativeStartup, 'utf8'),
		'[Desktop Entry]\nExec=/other/application\n',
		'package removal preserves a foreign user startup command'
	);
	assert.ok(
		fs.existsSync(path.join(packaged, 'uninstall.sh')),
		'the helper never deletes package files itself'
	);
	if (process.platform === 'linux') {
		// (uninstall-erase-data) The erase-everything choice runs only after a
		// removal that succeeded, erases only real folders named after the
		// application, never follows a link out of them, clears the stored
		// secrets, and reports every folder it refused instead of emptying it.
		const eraseRoot = path.join(home, 'erase data');
		const owned = path.join(eraseRoot, FOLDER);
		const former = path.join(eraseRoot, 'former', 'ergopti');
		const foreign = path.join(eraseRoot, 'Documents');
		const outside = path.join(eraseRoot, 'outside');
		const linked = path.join(eraseRoot, 'linked', FOLDER);
		const absent = path.join(eraseRoot, 'absent', FOLDER);
		for (const folder of [owned, former, foreign, outside, path.dirname(linked)])
			fs.mkdirSync(folder, { recursive: true });
		for (const folder of [owned, former, foreign, outside])
			fs.writeFileSync(path.join(folder, 'data.txt'), 'personal');
		fs.symlinkSync(outside, path.join(owned, 'inner-link'));
		fs.symlinkSync(outside, linked);
		const secretLog = path.join(sandbox, 'secret-tool.log');
		fs.writeFileSync(
			path.join(bare, 'secret-tool'),
			`#!/bin/bash\nprintf '%s ' "$@" >> ${JSON.stringify(secretLog)}\n`,
			{ mode: 0o755 }
		);
		const erase = [
			'--erase-names',
			`${FOLDER}:ergopti`,
			'--erase-secrets',
			'application',
			FORMER_STEM,
			'--erase-incomplete',
			'Left: {1}',
			...[owned, former, foreign, linked, absent].flatMap((folder) => ['--erase-data', folder])
		];
		nativeActionStatus = '75';
		assert.equal(packagedRun('--yes', ...erase).status, 75, 'a refused removal erases nothing');
		assert.ok(fs.existsSync(path.join(owned, 'data.txt')), 'the data survives a refused removal');
		assert.ok(!fs.existsSync(secretLog), 'the secrets survive a refused removal');
		nativeActionStatus = '0';
		assert.equal(
			packagedRun('--yes', ...erase.slice(2)).status,
			64,
			'erasing without the application folder names is refused'
		);
		const erased = packagedRun('--yes', '--gui', 'Title', 'Body', 'Install {1} first', ...erase);
		assert.equal(erased.status, 1, 'refused folders make the erasure incomplete: ' + erased.stderr);
		assert.ok(!fs.existsSync(owned) && !fs.existsSync(former), 'the owned folders are erased');
		assert.equal(
			fs.readFileSync(path.join(outside, 'data.txt'), 'utf8'),
			'personal',
			'no link is followed'
		);
		assert.equal(
			fs.readFileSync(path.join(foreign, 'data.txt'), 'utf8'),
			'personal',
			'a foreign name is kept'
		);
		assert.equal(
			fs.readFileSync(secretLog, 'utf8'),
			`clear application ${FORMER_STEM} `,
			'the secrets are cleared'
		);
		assert.ok(
			fs.readFileSync(dialogLog, 'utf8').includes(`--text=Left: ${foreign}\n${linked}|`),
			'the dialog names exactly the folders left behind'
		);
		fs.unlinkSync(path.join(bare, 'secret-tool'));
		fs.writeFileSync(nativeStartup, ownedStartup);
	}
	// A partial RPM owner name is not an acknowledged ownership query.
	fs.writeFileSync(path.join(bare, 'pacman'), '#!/bin/bash\nexit 1\n', { mode: 0o755 });
	fs.writeFileSync(
		path.join(bare, 'rpm'),
		[
			'#!/bin/bash',
			'[ "$#" -eq 4 ] && [ "$1" = -qf ] && [ "$2" = --qf ] && [ "$3" = "%{NAME}" ] && [ "$4" = "$ERGOPTI_TEST_PACKAGE_FILE" ] || exit 64',
			'printf "%s" "$ERGOPTI_TEST_PACKAGE_OWNER"',
			'exit "$ERGOPTI_TEST_QUERY_STATUS"',
			''
		].join('\n'),
		{ mode: 0o755 }
	);
	fs.unlinkSync(nativeActionLog);
	fs.writeFileSync(nativeStartup, ownedStartup);
	nativeQueryStatus = '23';
	assert.notEqual(
		packagedRun('--check').status,
		0,
		'failed-rpm-owner-query: partial package-name stdout is not ownership'
	);
	assert.notEqual(packagedRun('--yes').status, 0);
	assert.ok(!fs.existsSync(nativeActionLog), 'a failed RPM query cannot acquire removal authority');
	assert.equal(fs.readFileSync(nativeStartup, 'utf8'), ownedStartup);
	nativeQueryStatus = '0';
	nativePackageOwner = 'another-package';
	assert.notEqual(packagedRun('--yes').status, 0, 'foreign RPM ownership blocks removal');
	assert.ok(!fs.existsSync(nativeActionLog));
	nativePackageOwner = SLUG;
	assert.equal(packagedRun('--check').status, 0, 'a successful exact RPM owner is admitted');
	assert.ok(!fs.existsSync(nativeActionLog), 'RPM preflight is read-only');
	nativeActionStatus = '75';
	assert.equal(packagedRun('--yes').status, 75, 'RPM removal failure is preserved');
	assert.equal(fs.readFileSync(nativeStartup, 'utf8'), ownedStartup);
	assert.deepEqual(fs.readFileSync(nativeActionLog, 'utf8').trimEnd().split('\n'), [
		'/usr/bin/rpm',
		'-e',
		SLUG
	]);
	nativeActionStatus = '0';
	assert.equal(packagedRun('--yes').status, 0);
	assert.ok(!fs.existsSync(nativeStartup), 'confirmed RPM removal retires its own startup entry');
	assert.ok(fs.existsSync(path.join(packaged, 'uninstall.sh')), 'RPM alone owns its package files');
} finally {
	fs.rmSync(sandbox, { recursive: true, force: true });
}

const reportSuccess = () =>
	console.log('[OK] Linux uninstaller removes only the validated standalone installation.');

if (process.platform === 'linux') {
	const transaction = spawnSync(
		pythonExecutable(),
		[repoPaths.abs('tools.test', 'linux_uninstall_transaction_test.py'), ROOT],
		{ encoding: 'utf8', timeout: HANG_BOUND_MS }
	);
	const diagnostics = [transaction.stdout, transaction.stderr]
		.filter((value) => typeof value === 'string')
		.join('');
	// Complete diagnostic forwarding before an assertion can terminate Node.
	process.stdout.write(diagnostics, (error) => {
		assert.ifError(error);
		assert.equal(
			transaction.error,
			undefined,
			'the native uninstall transaction fixture must finish'
		);
		assert.equal(transaction.signal, null, 'the native fixture must finish without a signal');
		assert.equal(transaction.status, 0, diagnostics);
		// Every declared case runs: the count comes from the fixture's own test methods.
		const declared = (
			fs
				.readFileSync(repoPaths.abs('tools.test', 'linux_uninstall_transaction_test.py'), 'utf8')
				.match(/^\s+def test_\w+\(/gm) || []
		).length;
		assert.ok(declared >= 13, 'the native transaction fixture declares its cases');
		assert.match(
			diagnostics,
			new RegExp(`Ran ${declared} tests in `),
			'every native transaction case must execute'
		);
		assert.doesNotMatch(diagnostics, /\bskipped=/, 'no native transaction case is skipped');
		assert.match(diagnostics, /\nOK\s*$/, 'the native transaction fixture must pass');
		assert.doesNotMatch(diagnostics, /\bskipped\b/i, 'native transaction cases cannot be skipped');
		reportSuccess();
	});
} else {
	reportSuccess();
}
