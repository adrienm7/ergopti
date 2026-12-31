// tools/test/test-macos-published-update-probes.cjs

/**
 * ==============================================================================
 * MODULE: Published macOS Update Probes
 * DESCRIPTION:
 * A release picked in the Versions window is moved in by the swap script of the
 * version already installed, which looks for the new application's boot reporter
 * where its own release kept it. After two folder moves the new application no
 * longer had it there: it was opened unchecked, and the copy of the previous one
 * refused the next pick (found on 2026-12-23).
 *
 * FEATURES & RATIONALE:
 * 1. The published scripts run for real, frozen from their tags, over a bundle
 *    the real build step prepared; only the macOS tools they call are doubles.
 * 2. Each script is also run over a bundle without the step, so the check fails
 *    when the step does nothing.
 * 3. The current script must find a published path too, or the next folder move
 *    breaks the updates from this version in the same way.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { appPath } = require('../lib/paths.cjs');
const { bashExecutable, bashPath } = require('../lib/host/git-bash.cjs');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');

const LABEL = 'published macOS swap scripts';
const STEP = repoPaths.abs('tools.build', 'macos/release/add-macos-published-update-probes.sh');
const BUILD = repoPaths.abs('tools.build', 'macos/build_macos_app.sh');
const PUBLISHED = path.join(__dirname, 'fixtures/macos-published-swap');
const REPORTER = 'updater/engine/boot_ready.lua';
const RENAME_PORT = appPath('macos', 'tests/support/updater/release_rename_physical_port.py');
// No process has this id: the installed app has already quit.
const QUIT_PID = '999999999';
const RESTORED = 9;

if (process.platform === 'win32') {
	reportNotExecuted(LABEL, 'the scripts run under a POSIX shell');
	process.exit(0);
}

const quote = (value) => `'${value.replaceAll("'", "'\\''")}'`;
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-published-swap-'));

/** Writes an executable shell double. */
function tool(file, body) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, `#!/bin/sh\n${body}\n`, { mode: 0o755 });
	return file;
}

/**
 * One installation folder driven by one published script.
 * @param {string} release Tag of the frozen script.
 * @param {number} successor Process id the new application reports, 0 for none.
 */
function installation(release, successor) {
	const root = fs.mkdtempSync(path.join(scratch, 'case-'));
	const frozen = fs.readFileSync(path.join(PUBLISHED, `${release}.sh.frozen`), 'utf8');
	const executable = /launcher="\$app\/Contents\/MacOS\/(\w+)"/.exec(frozen)[1];
	const app = path.join(root, `${executable}.app`);
	const opened = path.join(root, 'opened');
	const bundle = (folder, name) => {
		fs.rmSync(folder, { recursive: true, force: true });
		tool(
			path.join(folder, 'Contents/MacOS', executable),
			`exec python3 -B ${quote(RENAME_PORT)} "$@"`
		);
		fs.mkdirSync(path.join(folder, 'Contents/Resources'));
		fs.writeFileSync(path.join(folder, 'name'), name);
	};
	bundle(app, 'installed');
	const report = successor ? `echo ${successor} > "\${2#ERGOPTI_UPDATER_BOOT_READY=}"` : ':';
	const open = tool(
		path.join(root, 'open'),
		`if [ "$1" = --env ]; then echo checked >> ${quote(opened)}; ${report}; else echo opened >> ${quote(opened)}; fi`
	);
	// BSD stat prints the device number with -f '%d'; the host's own is asked here.
	const stat = tool(
		path.join(root, 'stat'),
		'for file; do :; done\nexec python3 -c \'import os, sys; print(os.stat(sys.argv[1]).st_dev)\' "$file"'
	);
	const ps = tool(path.join(root, 'ps'), 'exit 0');
	const script = frozen
		.replaceAll('/usr/bin/open', quote(open))
		.replaceAll('/usr/bin/stat', quote(stat))
		.replaceAll('/bin/ps ', `${quote(ps)} `)
		// A few ticks are enough to see that nothing reports.
		.replace('[ "$ready_ticks" -gt 600 ]', '[ "$ready_ticks" -gt 3 ]');
	assert.notEqual(script, frozen);
	const name = (folder) => {
		const file = path.join(folder, 'name');
		return fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : null;
	};
	return {
		/** Moves one release in; prepare() completes its Contents/Resources. */
		pick(label, prepare) {
			const staged = path.join(root, 'stage', path.basename(app));
			bundle(staged, label);
			prepare(path.join(staged, 'Contents/Resources'));
			fs.rmSync(opened, { force: true });
			const run = spawnSync(
				'/bin/sh',
				[
					'-c',
					`exec 3>/dev/null; . "$0"`,
					path.join(root, 'swap.sh'),
					QUIT_PID,
					app,
					staged,
					`${app}.previous`
				],
				{ encoding: 'utf8' }
			);
			return {
				status: run.status,
				output: run.stdout + run.stderr,
				app: name(app),
				previous: name(`${app}.previous`),
				opened: fs.existsSync(opened) ? fs.readFileSync(opened, 'utf8').trim().split('\n') : []
			};
		},
		write: () => fs.writeFileSync(path.join(root, 'swap.sh'), script)
	};
}

/** Runs the real build step over a bundle's resources. */
function addProbes(resources) {
	const step = spawnSync(
		bashExecutable(),
		[bashPath(STEP), bashPath(resources), bashPath(appPath('macos'))],
		{ encoding: 'utf8' }
	);
	assert.equal(step.status, 0, step.stderr);
}

const successor = spawn('sleep', ['120'], { stdio: 'ignore' });
try {
	const releases = fs
		.readdirSync(PUBLISHED)
		.filter((file) => file.endsWith('.sh.frozen'))
		.map((file) => file.slice(0, -'.sh.frozen'.length));
	assert.ok(releases.length >= 3, 'the frozen scripts of the published releases are missing');
	for (const release of releases) {
		const healthy = installation(release, successor.pid);
		healthy.write();
		for (const label of ['first', 'second']) {
			const result = healthy.pick(label, addProbes);
			assert.equal(result.status, 0, `${release}, ${label} pick: ${result.output}`);
			assert.equal(result.app, label);
			assert.deepEqual(result.opened, ['checked'], `${release} must check the start`);
			assert.equal(result.previous, null, `${release} must retire the superseded app`);
		}
		const silent = installation(release, 0);
		silent.write();
		const refused = silent.pick('silent', addProbes);
		assert.equal(refused.status, RESTORED, `${release}: ${refused.output}`);
		assert.equal(refused.app, 'installed', `${release} must put the previous app back`);

		const bare = installation(release, successor.pid);
		bare.write();
		const unchecked = bare.pick('bare', () => {});
		assert.deepEqual(unchecked.opened, ['opened'], 'without the step nothing is checked');
		assert.equal(unchecked.previous, 'installed');
		assert.notEqual(bare.pick('next', () => {}).status, 0, 'and the next pick is refused');
	}
} finally {
	successor.kill();
	fs.rmSync(scratch, { recursive: true, force: true });
}

// The step runs in the build, after the payload is staged and before the seal.
{
	const build = fs.readFileSync(BUILD, 'utf8');
	const staged = build.indexOf('macos-bundle-payload.cjs" stage');
	const added = build.indexOf(path.basename(STEP));
	assert.ok(staged > 0 && added > staged, 'the build must add the probes to the staged payload');
	const assembled = build.lastIndexOf('\n\tassemble_app ');
	assert.ok(assembled > 0 && build.lastIndexOf('\n\tcodesign_app') > assembled, 'before the seal');
}

// The script this version installs looks where every later build keeps a probe.
{
	const installer = fs.readFileSync(
		appPath('macos', 'updater/engine/release_installer.lua'),
		'utf8'
	);
	assert.match(
		installer,
		/published="\$app\/Contents\/Resources\/' \.\. require\("core\.text\.engine\.repo_paths"\)\.published_macos \.\. '"'/,
		'the current swap script must look below the published folder'
	);
	const [, folder] = /^\tpublished_macos = "([^"]+)",$/m.exec(
		fs.readFileSync(appPath('common', 'core/text/engine/repo_paths.lua'), 'utf8')
	);
	const wanted = [...installer.matchAll(/\[ ! -f "\$published\/([^"]+)" \]/g)];
	assert.ok(wanted.length > 0, 'the current swap script must look for a published file');
	const resources = fs.mkdtempSync(path.join(os.tmpdir(), 'macos-published-probes-'));
	try {
		addProbes(resources);
		const reporter = fs.readFileSync(appPath('macos', REPORTER), 'utf8');
		for (const [, file] of wanted)
			assert.equal(fs.readFileSync(path.join(resources, folder, file), 'utf8'), reporter, file);
	} finally {
		fs.rmSync(resources, { recursive: true, force: true });
	}
}

console.log(`[OK] ${LABEL}: health check, return to the previous app and a second pick.`);
