'use strict';
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { rel } = require('#paths');
const pipeline = require('./ci-pipeline.cjs');
const root = path.resolve(__dirname, '../..');
const PACKAGER = path.join(root, 'tools/build/build-linux-flatpak.sh');
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-flatpak-preflight-'));
try {
	const build = path.join(scratch, 'build');
	const staging = path.join(build, 'flatpak');
	fs.mkdirSync(staging, { recursive: true });
	const sentinel = path.join(staging, 'sentinel');
	fs.writeFileSync(sentinel, 'previous state\n');
	const missing = path.join(scratch, 'missing.sh');
	fs.writeFileSync(
		missing,
		'command() { if [ "$1" = -v ] && [ "$2" = "$MISSING_PROGRAM" ]; then return 1; fi; if [ "$1" = -v ] && { [ "$2" = flatpak ] || [ "$2" = flatpak-builder ] || [ "$2" = bsdunzip ]; }; then return 0; fi; builtin command "$@"; }\n'
	);
	for (const program of ['flatpak-builder', 'flatpak', 'bsdunzip']) {
		const env = {
			...process.env,
			BASH_ENV: missing,
			MISSING_PROGRAM: program,
			ERGOPTI_LINUX_BUILD_DIR: build
		};
		const launch = (args) =>
			spawnSync(bashExecutable(), [PACKAGER, ...args], {
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env
			});
		const refused = launch([]);
		assert.equal(refused.status, 69, refused.stderr);
		assert.match(refused.stderr, new RegExp(program));
		assert.equal(fs.readFileSync(sentinel, 'utf8'), 'previous state\n');
		const stagingOnly = launch(['--skip-flatpak']);
		assert.notEqual(stagingOnly.status, 69);
		assert.match(stagingOnly.stdout, /Driver bundle not found/);
	}
	// flatpak-builder extracts the zip sources with bsdunzip, which its Ubuntu
	// package does not pull in: the CI toolchain must install it explicitly.
	const toolchain = pipeline.file(rel('github.workflows', 'ci-linux.yml'));
	assert.match(
		toolchain,
		/ubuntu_apt\.py" -y flatpak flatpak-builder [^\n]*\blibarchive-tools\b/,
		'the Flatpak toolchain installs bsdunzip (libarchive-tools)'
	);
	// The CI payload check must find the files the packager writes: stage the
	// manifest (with the command the packager declares) and the wrapper under the
	// packager's own names, then run the real step, which a stale product name in
	// its list would fail.
	{
		const packager = fs.readFileSync(PACKAGER, 'utf8');
		const manifestName = /^MANIFEST_FILE="\$FLATPAK_DIR\/([^"/]+)"$/m.exec(packager);
		const commandName = /^command: (\S+)$/m.exec(packager);
		const wrapperName = /^cat > "\$PAYLOAD_DIR\/bin\/([^"/]+)"/m.exec(packager);
		assert.ok(
			manifestName && commandName && wrapperName,
			'the packager still names its manifest, command and wrapper'
		);
		assert.equal(commandName[1], wrapperName[1], 'the manifest launches the wrapper it ships');
		const payloadStep = pipeline.findStep(
			'The staged payload carries the driver and the shared data tree'
		);
		const stepScript = pipeline.runOf(payloadStep.body).join('\n');
		const flatpakDir = path.join(scratch, 'payload-root', 'build', 'linux', 'flatpak');
		const stage = (parts, text) => {
			fs.mkdirSync(path.dirname(path.join(flatpakDir, ...parts)), { recursive: true });
			fs.writeFileSync(path.join(flatpakDir, ...parts), text);
		};
		stage([manifestName[1]], `command: ${commandName[1]}\n`);
		stage(['payload', 'bin', wrapperName[1]], '');
		for (const m of stepScript.matchAll(/build\/linux\/flatpak\/payload\/(lib\/[^\s";\\]+)/g))
			stage(['payload', ...m[1].split('/')], '');
		const checked = spawnSync(bashExecutable(), ['-c', stepScript], {
			cwd: path.join(scratch, 'payload-root'),
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		});
		assert.equal(checked.status, 0, `${checked.stdout}${checked.stderr}`);
	}
	// Replay the real publication tail with a producer that fails after writing.
	const script = fs.readFileSync(PACKAGER, 'utf8');
	const start = script.indexOf('echo "Building the Flatpak..."');
	const end = script.indexOf('\nbundle_size=', start);
	assert.ok(start >= 0 && end > start);
	const artifact = path.join(build, 'existing.flatpak');
	fs.writeFileSync(artifact, 'previous bundle\n');
	const publication = spawnSync(
		bashExecutable(),
		[
			'-c',
			`set -euo pipefail\nflatpak-builder() { :; }\nflatpak() { printf 'partial' > "$3"; return 42; }\n${script.slice(start, end)}`
		],
		{
			encoding: 'utf8',
			timeout: HANG_BOUND_MS,
			env: {
				...process.env,
				BUILD_DIR: build,
				REPO_DIR: path.join(build, 'repo'),
				BUILDER_DIR: path.join(build, 'builder'),
				FLATPAK_STATE_DIR: path.join(build, 'state'),
				MANIFEST_FILE: path.join(build, 'manifest'),
				FLATPAK_FILE: artifact,
				APP_ID: 'fr.ergopti.Ergoptia',
				BRANCH: 'stable'
			}
		}
	);
	assert.notEqual(publication.status, 0, 'producer refusal must fail');
	assert.equal(
		fs.readFileSync(artifact, 'utf8'),
		'previous bundle\n',
		'failed packaging preserves the prior artifact'
	);
	assert.deepEqual(fs.readdirSync(build).sort(), ['existing.flatpak', 'flatpak']);
	const success = spawnSync(
		bashExecutable(),
		[
			'-c',
			`set -euo pipefail\nflatpak-builder() { :; }\nflatpak() { printf 'new bundle' > "$3"; }\n${script.slice(start, end)}`
		],
		{
			encoding: 'utf8',
			timeout: HANG_BOUND_MS,
			env: {
				...process.env,
				BUILD_DIR: build,
				REPO_DIR: path.join(build, 'repo'),
				BUILDER_DIR: path.join(build, 'builder'),
				FLATPAK_STATE_DIR: path.join(build, 'state'),
				MANIFEST_FILE: path.join(build, 'manifest'),
				FLATPAK_FILE: artifact,
				APP_ID: 'fr.ergopti.Ergoptia',
				BRANCH: 'stable'
			}
		}
	);
	assert.equal(success.status, 0, success.stderr);
	assert.equal(fs.readFileSync(artifact, 'utf8'), 'new bundle');
	assert.deepEqual(fs.readdirSync(build).sort(), ['existing.flatpak', 'flatpak']);

	// The sources come first, asked again only after a network failure; then the build is offline.
	const RESET =
		'Failed to download sources: module owned-openssl: Send failure: Connection reset by peer';
	const CHECKSUM =
		'Failed to download sources: module owned-zstd: Wrong sha256 checksum for zstd.tar.gz, expected 8c, was 11';
	for (const [label, failures, message, status, downloads] of [
		['no failure', 0, RESET, 0, 1],
		['one dropped connection', 1, RESET, 0, 2],
		['a lasting network failure', 99, RESET, 1, 4],
		['a wrong checksum', 1, CHECKSUM, 1, 1],
		['a checksum refused after a dropped connection', 1, `${RESET}\n${CHECKSUM}`, 1, 1],
		['a failure nobody named', 1, 'Failed to download sources: no space left', 1, 1]
	]) {
		const calls = path.join(scratch, 'calls');
		fs.writeFileSync(calls, '');
		const run = spawnSync(
			bashExecutable(),
			[
				'-c',
				`set -euo pipefail
sleep() { :; }
flatpak() { printf 'bundle' > "$3"; }
flatpak-builder() {
	printf '%s\n' "$*" >> "$CALLS"
	[[ "$*" == *--download-only* ]] || return 0
	[ "$(grep -c -- --download-only "$CALLS")" -gt "$FAILURES" ] && return 0
	printf '%s\n' "$MESSAGE" >&2
	return 1
}
${script.slice(start, end)}`
			],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: {
					...process.env,
					CALLS: calls,
					FAILURES: String(failures),
					MESSAGE: message,
					BUILD_DIR: build,
					REPO_DIR: path.join(build, 'repo'),
					BUILDER_DIR: path.join(build, 'builder'),
					FLATPAK_STATE_DIR: path.join(build, 'state'),
					MANIFEST_FILE: path.join(build, 'manifest'),
					FLATPAK_FILE: artifact,
					APP_ID: 'fr.ergopti.Ergoptia',
					BRANCH: 'stable'
				}
			}
		);
		assert.equal(run.status, status, `${label}: ${run.stderr}`);
		const asked = fs.readFileSync(calls, 'utf8').trim().split('\n');
		const built = asked.filter((line) => !line.includes('--download-only'));
		assert.equal(asked.length - built.length, downloads, `${label}: downloads`);
		assert.equal(built.length, status === 0 ? 1 : 0, `${label}: builds`);
		for (const line of built) assert.match(line, /--disable-download\b/, label);
	}

	console.log('Flatpak build checks its producer before staging.');
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}
