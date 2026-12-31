// tools/test/test-managed-python-release.cjs

/** Independent native bootstrap pin, drift and shell-admission controls. */
'use strict';

const { REPO_ROOT: root, expand: repoPath } = require('#paths');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { spawnSync } = require('node:child_process');
const { bashExecutable, bashPath } = require('../lib/host/git-bash.cjs');
const {
	SOURCE,
	IDENTIFIERS,
	SHELL_OUTPUT,
	METADATA_OUTPUT,
	LUA_LOCATOR_OUTPUT,
	render,
	generate
} = require('../codegen/network/codegen-managed-python-release.cjs');
const { mountFiles } = require('../build/mounts/build-module-mounts.cjs');
const { up } = require('./lib/path_spellings.cjs');

/** Where the app ships the generated selection script. */
const SHELL_MOUNT = mountFiles().find((file) => file.source === SHELL_OUTPUT).mount;

const data = JSON.parse(fs.readFileSync(path.join(root, SOURCE), 'utf8'));
const identifiers = JSON.parse(fs.readFileSync(path.join(root, IDENTIFIERS), 'utf8'));
// The projection expands the host from the generated shell identifiers.
const shellURL = (value) =>
	value.replace(`https://${identifiers.hosts.github}/`, 'https://${ERGOPTI_HOST_GITHUB}/');
const key = 'cpython-3.11.18-darwin-aarch64-none';
const url =
	'https://github.com/astral-sh/python-build-standalone/releases/download/20261215/cpython-3.11.18%2B20261215-aarch64-apple-darwin-install_only_stripped.tar.gz';
const digest = '4532afc17efb9c01267f8ff8e691b5cbd7479e5dfa77c8987043c8d6124af2c8';
const intelKey = 'cpython-3.11.18-darwin-x86_64-none';
const intelURL =
	'https://github.com/astral-sh/python-build-standalone/releases/download/20261215/cpython-3.11.18%2B20261215-x86_64-apple-darwin-install_only_stripped.tar.gz';
const intelDigest = '56b1ed9e7e9a6b70e827026058a0fdba5bbaab843df22d0da376a05a99feea15';
assert.equal(data.uv_release, '0.13.17');
assert.equal(
	data.source.sha256,
	'1938af2abff3209664973c568757ac5c8be0d20edac54acbd8438cb19a52fd85'
);
assert.equal(data.source.bytes, 3978648);
assert.deepEqual(Object.keys(data.downloads), [key, intelKey]);
assert.equal(data.downloads[key].url, url);
assert.equal(data.downloads[key].sha256, digest);
assert.equal(data.downloads[intelKey].url, intelURL);
assert.equal(data.downloads[intelKey].sha256, intelDigest);
assert.equal(data.downloads[intelKey].arch.family, 'x86_64');
const output = render(data, identifiers);
assert.equal(identifiers.hosts.github, 'github.com');
assert.ok(
	output[SHELL_OUTPUT].includes(
		`\n. "$(dirname "\${BASH_SOURCE[0]}")/${up(3)}common/core/text/_generated/identifiers.sh" || return 78\n`
	),
	'the projection sources the shared host before it names a download'
);
assert.doesNotMatch(output[SHELL_OUTPUT], /https:\/\/github\.com/, 'no typed GitHub host');
assert.ok(output[SHELL_OUTPUT].includes(`MANAGED_PYTHON_URL="${shellURL(url)}"\n`));
assert.ok(output[SHELL_OUTPUT].includes(`MANAGED_PYTHON_SHA256="${digest}"\n`));
assert.ok(
	output[SHELL_OUTPUT].includes(
		'MANAGED_PYTHON_CACHE_BASENAME="4532afc17-cpython-3.11.18-20261215-aarch64-apple-darwin-install_only_stripped.tar.gz"\n'
	)
);
assert.ok(
	output[SHELL_OUTPUT].includes('MANAGED_PYTHON_REQUEST="cpython-3.11.18-macos-aarch64-none"\n')
);
assert.ok(output[SHELL_OUTPUT].includes(`MANAGED_PYTHON_URL="${shellURL(intelURL)}"\n`));
assert.ok(output[SHELL_OUTPUT].includes(`MANAGED_PYTHON_SHA256="${intelDigest}"\n`));
assert.ok(
	output[SHELL_OUTPUT].includes(
		'MANAGED_PYTHON_CACHE_BASENAME="56b1ed9e7-cpython-3.11.18-20261215-x86_64-apple-darwin-install_only_stripped.tar.gz"\n'
	)
);
assert.ok(
	output[SHELL_OUTPUT].includes('MANAGED_PYTHON_REQUEST="cpython-3.11.18-macos-x86_64-none"\n')
);
assert.deepEqual(JSON.parse(output[METADATA_OUTPUT]), data.downloads);
assert.equal(
	LUA_LOCATOR_OUTPUT,
	repoPath('{ergoptia.shared}/core/lifecycle/_generated/managed_python_locator.lua')
);
assert.match(
	output[LUA_LOCATOR_OUTPUT],
	/arm64 = "cpython-3\.11\.18-macos-aarch64-none\/bin\/python3\.11",/
);
assert.match(
	output[LUA_LOCATOR_OUTPUT],
	/x86_64 = "cpython-3\.11\.18-macos-x86_64-none\/bin\/python3\.11",/
);
assert.ok(
	Buffer.byteLength(output[LUA_LOCATOR_OUTPUT]) < 1024,
	'the UI locator has bounded reviewed shape'
);
assert.doesNotMatch(
	output[LUA_LOCATOR_OUTPUT].replace(/^---[^\n]*$/gm, ''),
	/https?:|[.]json|[.]read|io[.]open/,
	'locator data cannot perform runtime IO'
);

assert.ok(Object.values(output).every((contents) => !contents.includes('\r')));
// A valid later patch selection must own locator data; no runtime version guess.
const later = structuredClone(data);
for (const [family, oldKey] of [
	['aarch64', key],
	['x86_64', intelKey]
]) {
	const entry = later.downloads[oldKey];
	delete later.downloads[oldKey];
	entry.patch = 19;
	entry.url = entry.url.replace('3.11.18', '3.11.19');
	later.downloads[`cpython-3.11.19-darwin-${family}-none`] = entry;
}
const laterLocator = render(later, identifiers)[LUA_LOCATOR_OUTPUT];
assert.match(laterLocator, /cpython-3\.11\.19-macos-aarch64-none\/bin\/python3\.11/);
assert.match(laterLocator, /cpython-3\.11\.19-macos-x86_64-none\/bin\/python3\.11/);
assert.doesNotMatch(laterLocator, /3\.11\.18/);

for (const mutate of [
	(value) => {
		value.schema_version = true;
	},
	(value) => {
		value.source.bytes = '3978648';
	},
	(value) => {
		value.uv_release = '0.13.17"; echo private';
	},
	(value) => {
		value.source.url += '?unqualified';
	},
	(value) => {
		value.downloads[key].url += '?other';
	},
	(value) => {
		value.downloads[key].arch.family = 'x86_64';
	},
	(value) => {
		value.downloads[key].sha256 = digest.toUpperCase();
	},
	(value) => {
		value.downloads[key].patch = true;
	},
	(value) => {
		value.downloads.other = structuredClone(value.downloads[key]);
	},
	(value) => {
		value.downloads[key].unknown = 1;
	},
	(value) => {
		delete value.downloads[intelKey];
	},
	(value) => {
		delete value.downloads[key];
	},
	(value) => {
		value.downloads[intelKey].arch.variant = 'v3';
	},
	(value) => {
		value.downloads[intelKey].url = url;
	},
	(value) => {
		value.downloads[intelKey].sha256 = intelDigest.toUpperCase();
	},
	(value) => {
		const moved = value.downloads[intelKey];
		moved.build = '20261216';
		moved.url = moved.url.replaceAll('20261215', '20261216');
	}
]) {
	const candidate = structuredClone(data);
	mutate(candidate);
	assert.throws(() => render(candidate, identifiers));
}
// A download on another host than the shared GitHub one is refused, and so is a
// generation without the shared host.
assert.throws(() => render(data, { hosts: { github: 'example.org' } }), /archive identity/);
assert.throws(() => render(data, {}), /shared GitHub host/);

// Windows forbids these filename characters; POSIX must preserve them as data.
const nativePrefixes =
	process.platform === 'win32'
		? ['ordinary']
		: ['ordinary', 'literal\\backslash', 'literal\nlinefeed'];
for (const prefix of nativePrefixes) {
	const temporary = fs.mkdtempSync(
		path.join(os.tmpdir(), `ergopti-managed-python-projection-${prefix}-`)
	);
	try {
		for (const relative of [
			SOURCE,
			IDENTIFIERS,
			repoPath('{ergoptia.shared}/core/text/_generated/identifiers.sh'),
			repoPath('{ergoptia.macos}/ai/engine/uv-release.sh')
		]) {
			const target = path.join(temporary, relative);
			fs.mkdirSync(path.dirname(target), { recursive: true });
			fs.copyFileSync(path.join(root, relative), target);
		}
		assert.throws(() => generate(temporary, { check: true }), /projection drift/);
		assert.equal(generate(temporary).length, 3);
		assert.equal(generate(temporary, { check: true }).length, 3);

		const luaLocator = path.join(temporary, LUA_LOCATOR_OUTPUT);
		const literalLocator = fs.readFileSync(luaLocator, 'utf8');
		fs.appendFileSync(luaLocator, '\n-- Independent locator drift witness.\n');
		const locatorDrift = fs.readFileSync(luaLocator);
		assert.throws(() => generate(temporary, { check: true }), /projection drift/);
		assert.ok(
			fs.readFileSync(luaLocator).equals(locatorDrift),
			'check mode preserves edited locator data'
		);
		generate(temporary);
		assert.equal(fs.readFileSync(luaLocator, 'utf8'), literalLocator);
		// The script sources its siblings by relative path, so it runs from the
		// mount the app ships (manifest/paths.json mounts), copied as the
		// generator copies it; the drift checks below edit the generated file.
		const generatedShell = path.join(temporary, SHELL_OUTPUT);
		const shell = path.join(temporary, SHELL_MOUNT);
		fs.mkdirSync(path.dirname(shell), { recursive: true });
		fs.copyFileSync(generatedShell, shell);
		const parser = spawnSync(bashExecutable(), ['-n', bashPath(shell)], {
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		});
		assert.equal(parser.error, undefined);
		assert.equal(parser.status, 0, parser.stderr);
		for (const [nativeArchitecture, expected] of [
			[
				'arm64',
				[
					'cpython-3.11.18-macos-aarch64-none',
					url,
					digest,
					'4532afc17-cpython-3.11.18-20261215-aarch64-apple-darwin-install_only_stripped.tar.gz'
				]
			],
			[
				'x86_64',
				[
					'cpython-3.11.18-macos-x86_64-none',
					intelURL,
					intelDigest,
					'56b1ed9e7-cpython-3.11.18-20261215-x86_64-apple-darwin-install_only_stripped.tar.gz'
				]
			]
		]) {
			const selected = spawnSync(
				bashExecutable(),
				[
					'-c',
					'source "$1" || exit $?; printf "%s\\n" "$MANAGED_PYTHON_REQUEST" "$MANAGED_PYTHON_URL" "$MANAGED_PYTHON_SHA256" "$MANAGED_PYTHON_CACHE_BASENAME" "$MANAGED_PYTHON_UV_RELEASE" "$MANAGED_PYTHON_DOWNLOADS_BASENAME"',
					'ergopti-native-python-selection',
					bashPath(shell)
				],
				{
					encoding: 'utf8',
					timeout: HANG_BOUND_MS,
					env: { ...process.env, ERGOPTI_NATIVE_ARCH: nativeArchitecture }
				}
			);
			assert.equal(selected.error, undefined);
			assert.equal(selected.status, 0, selected.stderr);
			assert.deepEqual(selected.stdout.trimEnd().split('\n'), [
				...expected,
				'0.13.17',
				'managed-python-downloads.json'
			]);
		}
		for (const unsupported of ['i386', 'aarch64', 'arm64; echo unqualified']) {
			const refused = spawnSync(
				bashExecutable(),
				[
					'-c',
					'source "$1" || exit $?; echo unqualified',
					'ergopti-native-python-refusal',
					bashPath(shell)
				],
				{
					encoding: 'utf8',
					timeout: HANG_BOUND_MS,
					env: { ...process.env, ERGOPTI_NATIVE_ARCH: unsupported }
				}
			);
			assert.equal(refused.error, undefined);
			assert.equal(refused.status, 78);
			assert.equal(refused.stdout, '');
		}
		// Without the shared identifiers the selection stops instead of naming a hostless URL.
		const shellIdentifiers = path.join(
			temporary,
			repoPath('{ergoptia.shared}/core/text/_generated/identifiers.sh')
		);
		const identifierBytes = fs.readFileSync(shellIdentifiers);
		fs.unlinkSync(shellIdentifiers);
		const hostless = spawnSync(
			bashExecutable(),
			[
				'-c',
				'source "$1" || exit $?; echo unqualified',
				'ergopti-native-python-hostless',
				bashPath(shell)
			],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: { ...process.env, ERGOPTI_NATIVE_ARCH: 'arm64' }
			}
		);
		assert.equal(hostless.error, undefined);
		assert.equal(hostless.status, 78, hostless.stderr);
		assert.equal(hostless.stdout, '');
		fs.writeFileSync(shellIdentifiers, identifierBytes);
		fs.appendFileSync(generatedShell, '\n# Independent drift witness.\n');
		const drifted = fs.readFileSync(generatedShell);
		assert.throws(() => generate(temporary, { check: true }), /projection drift/);
		assert.ok(
			fs.readFileSync(generatedShell).equals(drifted),
			'check mode preserves the edited projection'
		);
		generate(temporary);
		const uv = path.join(temporary, repoPath('{ergoptia.macos}/ai/engine/uv-release.sh'));
		fs.writeFileSync(uv, 'UV_RELEASE_VERSION="0.12.20"\n');
		assert.throws(() => generate(temporary), /installed uv release/);
	} finally {
		fs.rmSync(temporary, { recursive: true, force: true });
	}
}
generate(root, { check: true });
console.log(
	'PASS managed Python arm64/Intel pins, sixteen refusal vectors, actual native-architecture shell selections, literal path bytes (managed-python-path-bytes) and nonmutating drift checks. Native archive extraction/execution remains separate.'
);
