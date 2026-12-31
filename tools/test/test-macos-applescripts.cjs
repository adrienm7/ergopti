// tools/test/test-macos-applescripts.cjs

/**
 * ==============================================================================
 * MODULE: Compiled AppleScript Origin Gate
 * DESCRIPTION:
 * Proves that the compiled AppleScript of a bundled macOS app comes from its
 * source: none is committed, the macOS build compiles and verifies each one
 * before it signs the bundle, the developer app runner compiles them in the
 * clone, and compile-macos-applescripts.py refuses every way a
 * stale one could ship. osacompile and osadecompile are stand-ins here.
 *
 * WHY:
 * The Encryptor's committed main.scpt was older than main.applescript: the
 * source had stopped passing the password as an openssl argument, the shipped
 * script had not, and no check compared them (2026-12-24).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { rel, abs, REPO_ROOT } = require('../lib/repo-paths.cjs');
const { matching } = require('../lib/path_pattern.cjs');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const TOOL = abs('tools.build', 'macos/compile-macos-applescripts.py');
const APPS = rel('ergoptia.macos', 'apps');

// 1. No compiled script is committed, and no source hands openssl a password on its command line.
const listing = spawnSync('git', ['-C', REPO_ROOT, 'ls-files', '-z', '*.scpt', '*.applescript'], {
	maxBuffer: 64 * 1024 * 1024,
	encoding: 'utf8'
});
assert.equal(listing.status, 0, listing.stderr);
const tracked = listing.stdout.split('\0').filter(Boolean);
assert.deepEqual(
	tracked.filter((file) => file.endsWith('.scpt')),
	[],
	'a compiled AppleScript is committed: only its source belongs in the repository'
);
const sources = tracked.filter(
	(file) => file.startsWith(`${APPS}/`) && /\/main\.applescript$/.test(file)
);
assert.ok(sources.length > 0, 'no droplet source is left to check');
for (const file of sources)
	assert.doesNotMatch(
		readSpelled(path.join(REPO_ROOT, file)).replace(/^\s*--.*$/gm, ''),
		/-pass pass:/,
		`${file} passes a password as a process argument`
	);

// The developer runner compiles inside the mounted copy: Git ignores the result
// there, and only there. A module mount skips an ignored file without a word, so
// a compiled script beside its real source has to stay visible.
for (const [folder, ignored] of [
	[APPS, true],
	[rel('packages', 'features/apps/src/macos'), false]
]) {
	const script = sources
		.find((file) => file.startsWith(`${APPS}/`))
		.replace(APPS, folder)
		.replace(/\.applescript$/, '.scpt');
	const probe = spawnSync('git', ['-C', REPO_ROOT, 'check-ignore', '-q', '--no-index', script]);
	assert.equal(probe.status, ignored ? 0 : 1, `${script}: ignored must be ${ignored}`);
}

// 2. The build compiles, then verifies, the staged scripts before it signs the bundle.
const build = readSpelled(abs('tools.build', 'macos/build_macos_app.sh'));
const assemble = build.slice(
	build.indexOf('assemble_app() {'),
	build.indexOf('\n}\n', build.indexOf('assemble_app() {'))
);
const staged = assemble.indexOf('macos-bundle-payload.cjs" stage');
const compiled = assemble.search(
	matching`for action in compile verify; do\n\t\tpython3 "\$REPO_ROOT/{tools.build}/macos/compile-macos-applescripts\.py" "\$action" "\$app_root/macos" \\\n\t\t\t\|\| fail `
);
assert.ok(
	staged > 0 && compiled > staged,
	'assemble_app compiles and verifies the scripts it staged'
);
const main = build.slice(build.lastIndexOf('\nmain() {'));
assert.ok(
	main.indexOf('assemble_app "$launcher_bin"') < main.indexOf('\tcodesign_app\n'),
	'the scripts are compiled before the bundle is sealed'
);
assert.match(
	readSpelled(abs('tools', 'dev/run-app/run-macos-dev-app.sh')),
	/compile-macos-applescripts\.py" compile "\$DRIVER_ROOT\//,
	'the developer app runs the droplets of the clone, which need compiling there'
);

// 3. The tool itself, over stand-ins that respell the source as osadecompile does.
if (process.platform !== 'win32') {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-applescripts-'));
	try {
		const bin = path.join(work, 'bin');
		fs.mkdirSync(bin);
		const shim = (name, body) =>
			fs.writeFileSync(path.join(bin, name), `#!/bin/sh\n${body}\n`, { mode: 0o755 });
		shim(
			'osacompile',
			'[ -z "$FAIL" ] || exit 3\n[ "$1" = -o ] && [ ! -e "$2" ] || exit 64\n{ echo COMPILED; cat "$3"; } > "$2"'
		);
		shim(
			'osadecompile',
			'head -1 "$1" | grep -qx COMPILED || exit 1\ntail -n +2 "$1" | sed -e "s/^ */\t/" -e "s/thru/through/" | tr "\\n" "\\r"'
		);
		const apps = path.join(work, 'apps');
		const scripts = path.join(apps, 'A droplet.app', 'Contents', 'Resources', 'Scripts');
		fs.mkdirSync(scripts, { recursive: true });
		const source = path.join(scripts, 'main.applescript');
		const script = path.join(scripts, 'main.scpt');
		const run = (action, env = {}) => {
			const result = spawnSync(pythonExecutable(), [TOOL, action, apps], {
				encoding: 'utf8',
				env: { ...process.env, PATH: `${bin}:${process.env.PATH}`, ...env }
			});
			return { status: result.status, output: result.stdout };
		};
		const refuses = (result, reason) => {
			assert.equal(result.status, 1, result.output);
			assert.ok(result.output.endsWith(`main.scpt:${reason}\n`), result.output);
		};
		fs.writeFileSync(source, 'on run\n  return text 1 thru 2 of "new"\nend run\n');
		refuses(run('verify'), 'not_compiled');
		fs.writeFileSync(script, 'COMPILED\non run\n  return text 1 thru 2 of "old"\nend run\n');
		refuses(run('verify'), 'differs_from_source');
		refuses(run('compile', { FAIL: '1' }), 'osacompile_exit_3');
		assert.match(fs.readFileSync(script, 'utf8'), /"old"/, 'a refused source replaces nothing');
		assert.equal(run('compile').status, 0);
		assert.match(fs.readFileSync(script, 'utf8'), /"new"/, 'the stale script is replaced');
		assert.equal(run('verify').status, 0, 'the decompiler respelling the source is no difference');
		assert.deepEqual(fs.readdirSync(scripts).sort(), ['main.applescript', 'main.scpt']);
		fs.chmodSync(scripts, 0o555);
		assert.equal(run('verify').status, 0, 'verify writes nothing into a sealed app');
		fs.chmodSync(scripts, 0o755);
		fs.rmSync(source);
		refuses(run('verify'), 'compiled_without_source');
		refuses(run('compile'), 'compiled_without_source');
		fs.rmSync(script);
		assert.equal(run('compile').status, 1, 'a folder without any script proves nothing');
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

console.log(
	`[OK] AppleScripts: ${sources.length} droplet source(s), compiled and verified by the macOS build, none committed.`
);
