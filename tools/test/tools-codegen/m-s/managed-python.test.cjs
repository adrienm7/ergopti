// tools/test/tools-codegen/m-s/managed-python.test.cjs

/**
 * ==============================================================================
 * MODULE: Managed Python Release Codegen Behaviour Tests
 * DESCRIPTION:
 * A fixture release is bent one field at a time to prove each refusal, then the
 * generated shell and Lua projections are executed for both architectures.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const { bashExecutable } = require('../../../lib/host/git-bash.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');
const { REPO, withTree, runScript, read, put } = require('../helpers/script-tree.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/network/codegen-managed-python-release.cjs`;
const codegen = require(path.join(REPO, SCRIPT));
const UV_SHELL = `${repoPath('{ergoptia.macos}')}/ai/engine/uv-release.sh`;
const HOST = 'git.example-host.test';
const identifiers = { hosts: { github: HOST } };
const HASH = { aarch64: 'a1'.repeat(32), x86_64: 'b2'.repeat(32) };

// ==========================================
// ==========================================
// ======= 1/ Fixtures =====================
// ==========================================
// ==========================================

/** A valid release whose URLs and keys follow from its values. */
function release({ uv = '1.22.333', patch = 4, build = '20260102', host = HOST } = {}) {
	const downloads = {};
	for (const family of ['x86_64', 'aarch64']) {
		downloads[`cpython-3.11.${patch}-darwin-${family}-none`] = {
			name: 'cpython',
			arch: { family, variant: null },
			os: 'darwin',
			libc: 'none',
			major: 3,
			minor: 11,
			patch,
			prerelease: '',
			url: `https://${host}/astral-sh/python-build-standalone/releases/download/${build}/cpython-3.11.${patch}%2B${build}-${family}-apple-darwin-install_only_stripped.tar.gz`,
			sha256: HASH[family],
			variant: null,
			build
		};
	}
	return {
		schema_version: 1,
		uv_release: uv,
		source: {
			url: `https://raw.githubusercontent.com/astral-sh/uv/${uv}/crates/uv-python-managed/download-metadata.json`,
			sha256: 'c3'.repeat(32),
			bytes: 10
		},
		downloads
	};
}

/** A valid release with one change applied; `entry` is the x86_64 download. */
function bent(change, options) {
	const data = release(options);
	const key = Object.keys(data.downloads)[0];
	change(data, data.downloads[key], key);
	return data;
}

const rekey = (data, from, to) => {
	data.downloads[to] = data.downloads[from];
	delete data.downloads[from];
};

// ==========================================
// ==========================================
// ======= 2/ Validation ===================
// ==========================================
// ==========================================

const OBJECT = 'Managed Python metadata requires an object.';
const FIELD = 'Managed Python metadata has an unknown or missing field.';
const SCHEMA = 'Managed Python metadata schema or uv release refused.';
const SOURCE = 'Managed Python upstream metadata identity refused.';
const PLATFORMS = 'Managed Python platform selection is unavailable.';
const ARCH = 'Managed Python native architecture is unavailable or duplicated.';
const IDENTITY = 'Managed Python native platform identity refused.';
const ARCHIVE = 'Managed Python archive identity refused.';
const RELEASES = 'Managed Python native architectures require the same interpreter release.';
const HOSTS = 'Managed Python generation requires the shared GitHub host.';

const refuses = (data, ids, message) => {
	assert.throws(
		() => codegen.validate(data, ids),
		(error) => error instanceof TypeError && error.message === message
	);
};

test('a valid release selects both architectures, arm first', () => {
	const data = release();
	const selections = codegen.validate(data, identifiers);
	assert.deepEqual(
		selections.map((s) => [s.nativeArchitecture, s.key, s.version, s.hostPath]),
		['aarch64', 'x86_64'].map((family) => [
			family === 'aarch64' ? 'arm64' : 'x86_64',
			`cpython-3.11.4-darwin-${family}-none`,
			'3.11.4',
			data.downloads[`cpython-3.11.4-darwin-${family}-none`].url.slice(`https://${HOST}`.length)
		])
	);
	assert.doesNotThrow(() => codegen.validate(release({ patch: 0 }), identifiers));
});

test('the shared GitHub host must be a plain lower-case host name', () => {
	for (const host of [undefined, 3, '', 'Git.example', 'git.example/x', 'x$(id)', ' git.example'])
		refuses(release(), { hosts: { github: host } }, HOSTS);
	refuses(release(), {}, HOSTS);
	refuses(release(), { hosts: null }, HOSTS);
	refuses(release(), undefined, HOSTS);
});

const CASES = [
	[OBJECT, 'no object', () => null],
	[OBJECT, 'an array', () => []],
	[OBJECT, 'a string', () => 'release'],
	[FIELD, 'an extra field', (d) => (d.extra = 1)],
	[FIELD, 'a missing field', (d) => delete d.source],
	[FIELD, 'a renamed field', (d) => ((d.sauce = d.source), delete d.source)],
	[SCHEMA, 'another schema', (d) => (d.schema_version = 2)],
	[SCHEMA, 'a numeric uv release', (d) => (d.uv_release = 1)],
	[SCHEMA, 'a listed uv release', (d) => (d.uv_release = ['1.22.333'])],
	[FIELD, 'an extra source field', (d) => (d.source.more = 1)],
	[SOURCE, 'another source url', (d) => (d.source.url += '?x')],
	[SOURCE, 'a short source digest', (d) => (d.source.sha256 = 'c'.repeat(63))],
	[SOURCE, 'a long source digest', (d) => (d.source.sha256 = 'c'.repeat(65))],
	[SOURCE, 'a prefixed source digest', (d) => (d.source.sha256 = 'z' + 'c'.repeat(64))],
	[SOURCE, 'a listed source digest', (d) => (d.source.sha256 = ['c'.repeat(64)])],
	[SOURCE, 'fractional bytes', (d) => (d.source.bytes = 1.5)],
	[SOURCE, 'zero bytes', (d) => (d.source.bytes = 0)],
	[SOURCE, 'negative bytes', (d) => (d.source.bytes = -4)],
	[PLATFORMS, 'no downloads', (d) => (d.downloads = null)],
	[PLATFORMS, 'one platform', (d, e, key) => delete d.downloads[key]],
	[PLATFORMS, 'three platforms', (d, e) => (d.downloads.third = e)],
	[ARCH, 'one architecture twice', (d, e) => (e.arch.family = 'aarch64')],
	[ARCH, 'an unknown architecture', (d, e) => (e.arch.family = 'riscv')],
	[ARCH, 'a download without architecture', (d, e) => delete e.arch],
	[ARCH, 'an empty download', (d, e, key) => (d.downloads[key] = null)],
	[FIELD, 'an extra download field', (d, e) => (e.size = 1)],
	[FIELD, 'an extra arch field', (d, e) => (e.arch.bits = 64)],
	[IDENTITY, 'another interpreter', (d, e) => (e.name = 'pypy')],
	[IDENTITY, 'an arch variant', (d, e) => (e.arch.variant = 'v2')],
	[IDENTITY, 'another system', (d, e) => (e.os = 'linux')],
	[IDENTITY, 'another libc', (d, e) => (e.libc = 'musl')],
	[IDENTITY, 'a build variant', (d, e) => (e.variant = 'freethreaded')],
	[IDENTITY, 'a prerelease', (d, e) => (e.prerelease = 'rc1')],
	[IDENTITY, 'another major', (d, e) => (e.major = 4)],
	[IDENTITY, 'another minor', (d, e) => (e.minor = 12)],
	[IDENTITY, 'a fractional patch', (d, e) => (e.patch = 1.5)],
	[IDENTITY, 'a negative patch', (d, e) => (e.patch = -1)],
	[IDENTITY, 'a numeric build', (d, e) => (e.build = 20260102)],
	[IDENTITY, 'a short build', (d, e) => (e.build = '2026010')],
	[IDENTITY, 'a long build', (d, e) => (e.build = '202601020')],
	[IDENTITY, 'a prefixed build', (d, e) => (e.build = 'x20260102')],
	[IDENTITY, 'a listed build', (d, e) => (e.build = ['20260102'])],
	[IDENTITY, 'a short digest', (d, e) => (e.sha256 = 'a'.repeat(63))],
	[IDENTITY, 'a long digest', (d, e) => (e.sha256 = 'a'.repeat(65))],
	[IDENTITY, 'a prefixed digest', (d, e) => (e.sha256 = 'z' + 'a'.repeat(64))],
	[IDENTITY, 'a listed digest', (d, e) => (e.sha256 = ['a'.repeat(64)])],
	[ARCHIVE, 'a mislabelled key', (d, e, key) => rekey(d, key, 'cpython-other')],
	[ARCHIVE, 'another archive url', (d, e) => (e.url = e.url.replace('stripped', 'full'))],
	[ARCHIVE, 'another archive host', (d, e) => (e.url = e.url.replace(HOST, 'evil.test'))]
];

for (const [message, name, change] of CASES) {
	test(`${name} is refused`, () => {
		const probe = release();
		const key = Object.keys(probe.downloads)[0];
		const replaced = change(probe, probe.downloads[key], key);
		// The first three cases replace the whole document.
		const whole = change.length === 0;
		refuses(whole ? replaced : probe, identifiers, message);
	});
}

test('a uv release that is not three numbers is refused even when its URL agrees', () => {
	for (const uv of ['1.2', 'v1.2.3', '1.2.3-rc1', '1.2.x', 'a1.2.3'])
		refuses(release({ uv }), identifiers, SCHEMA);
});

test('the two architectures must ship one interpreter and one build', () => {
	for (const options of [{ patch: 5 }, { build: '20260203' }]) {
		const data = release();
		const other = release(options);
		const x86 = (d) => Object.keys(d.downloads).find((key) => key.includes('x86_64'));
		delete data.downloads[x86(data)];
		data.downloads[x86(other)] = other.downloads[x86(other)];
		refuses(data, identifiers, RELEASES);
	}
});

// ==========================================
// ==========================================
// ======= 3/ Projections ==================
// ==========================================
// ==========================================

test('the shell selection exports the download of the native architecture', () => {
	const data = release();
	const script = codegen.render(data, identifiers)[codegen.SHELL_OUTPUT];
	withTree({}, (root) => {
		put(root, 'a/b/c/release.sh', script);
		put(root, 'common/core/text/_generated/identifiers.sh', `ERGOPTI_HOST_GITHUB='${HOST}'\n`);
		const probe = (arch) =>
			spawnSync(
				bashExecutable(),
				[
					'-c',
					'. "$1" || exit $?; printf "%s\\n" "$MANAGED_PYTHON_UV_RELEASE" "$MANAGED_PYTHON_REQUEST" ' +
						'"$MANAGED_PYTHON_URL" "$MANAGED_PYTHON_SHA256" "$MANAGED_PYTHON_CACHE_BASENAME" ' +
						'"$MANAGED_PYTHON_DOWNLOADS_BASENAME"',
					'probe',
					path.join(root, 'a/b/c/release.sh')
				],
				{ encoding: 'utf8', env: { ...process.env, ERGOPTI_NATIVE_ARCH: arch } }
			);
		for (const [arch, family] of [
			['arm64', 'aarch64'],
			['x86_64', 'x86_64']
		]) {
			const run = probe(arch);
			assert.equal(run.status, 0, run.stderr);
			assert.deepEqual(run.stdout.split('\n'), [
				'1.22.333',
				`cpython-3.11.4-macos-${family}-none`,
				data.downloads[`cpython-3.11.4-darwin-${family}-none`].url,
				HASH[family],
				`${HASH[family].slice(0, 9)}-cpython-3.11.4-20260102-${family}-apple-darwin-install_only_stripped.tar.gz`,
				'managed-python-downloads.json',
				''
			]);
		}
		assert.equal(probe('ppc64').status, 78, 'an unsupported architecture is refused');
		fs.rmSync(path.join(root, 'common'), { recursive: true });
		assert.equal(probe('arm64').status, 78, 'missing identifiers are refused');
	});
});

test('the Lua locator names the interpreter of each architecture', () => {
	const lua = codegen.render(release(), identifiers)[codegen.LUA_LOCATOR_OUTPUT];
	withTree({ files: { 'locator.lua': lua } }, (root) => {
		put(root, 'dump.lua', 'local t = dofile(arg[1]); print(t.arm64); print(t.x86_64)');
		assert.equal(
			execFileSync('lua', [path.join(root, 'dump.lua'), path.join(root, 'locator.lua')], {
				encoding: 'utf8'
			}),
			'cpython-3.11.4-macos-aarch64-none/bin/python3.11\ncpython-3.11.4-macos-x86_64-none/bin/python3.11\n'
		);
	});
});

test('the download metadata projection is the reviewed downloads', () => {
	const data = release();
	const text = codegen.render(data, identifiers)[codegen.METADATA_OUTPUT];
	assert.equal(text, JSON.stringify(data.downloads, null, '\t') + '\n');
});

test('rendering validates first', () => {
	assert.throws(() => codegen.render({}, identifiers), { message: FIELD });
});

// ==========================================
// ==========================================
// ======= 4/ Generation ===================
// ==========================================
// ==========================================

const OUTPUTS = [codegen.LUA_LOCATOR_OUTPUT, codegen.SHELL_OUTPUT, codegen.METADATA_OUTPUT];
const files = (uvShell = '#!/bin/bash\nUV_RELEASE_VERSION="1.22.333"\n') => ({
	[codegen.SOURCE]: JSON.stringify(release()),
	[codegen.IDENTIFIERS]: JSON.stringify(identifiers),
	[UV_SHELL]: uvShell
});

test('generate writes the three projections, then --check accepts them and only them', () => {
	withTree({ files: files() }, (root) => {
		assert.throws(() => codegen.generate(root, { check: true }), {
			message: `Managed Python projection drift: ${codegen.LUA_LOCATOR_OUTPUT}.`
		});
		assert.ok(!fs.existsSync(path.join(root, codegen.SHELL_OUTPUT)), 'a check writes nothing');
		assert.deepEqual(codegen.generate(root), OUTPUTS);
		const expected = codegen.render(release(), identifiers);
		for (const rel of OUTPUTS) assert.equal(read(root, rel), expected[rel], rel);
		assert.deepEqual(codegen.generate(root, { check: true }), OUTPUTS);
		put(root, codegen.METADATA_OUTPUT, expected[codegen.METADATA_OUTPUT] + ' ');
		assert.throws(() => codegen.generate(root, { check: true }), {
			message: `Managed Python projection drift: ${codegen.METADATA_OUTPUT}.`
		});
		assert.equal(read(root, codegen.METADATA_OUTPUT), expected[codegen.METADATA_OUTPUT] + ' ');
	});
});

for (const [name, shell] of [
	['another uv release', 'UV_RELEASE_VERSION="1.22.334"\n'],
	['no uv release', 'echo\n'],
	['a commented uv release', '# UV_RELEASE_VERSION="1.22.333"\n'],
	['a trailing command after it', 'UV_RELEASE_VERSION="1.22.333" x\n']
]) {
	test(`an installed uv with ${name} stops the generation`, () => {
		withTree({ files: files(shell) }, (root) => {
			assert.throws(() => codegen.generate(root), {
				message: 'Managed Python metadata does not belong to the installed uv release.'
			});
			for (const rel of OUTPUTS) assert.ok(!fs.existsSync(path.join(root, rel)), rel);
		});
	});
}

test('generate refuses a relative root or a non-boolean check', () => {
	for (const call of [
		() => codegen.generate('relative'),
		() => codegen.generate(REPO, { check: 'yes' })
	])
		assert.throws(call, { message: 'Managed Python generator options refused.' });
});

test('the command line generates, checks and refuses unknown arguments', () => {
	withTree({ copy: [SCRIPT], files: files() }, (root) => {
		for (const args of [['--force'], ['--check', '--check']]) {
			const bad = runScript(root, SCRIPT, args);
			assert.equal(bad.status, 1);
			assert.equal(
				bad.stderr,
				`Usage: node ${repoPath('{tools.codegen}')}/network/codegen-managed-python-release.cjs [--check]\n`
			);
			assert.equal(bad.stdout, '');
		}
		const stale = runScript(root, SCRIPT, ['--check']);
		assert.equal(stale.status, 1);
		assert.match(stale.stderr, /projection drift/);
		assert.ok(!fs.existsSync(path.join(root, codegen.SHELL_OUTPUT)));
		for (const args of [[], ['--check']]) {
			const ok = runScript(root, SCRIPT, args);
			assert.equal(ok.status, 0, ok.stderr);
			assert.equal(ok.stdout, 'Managed Python release projections are current.\n');
		}
	});
});

test('the shipped metadata matches the committed projections', () => {
	assert.equal(codegen.generate(REPO, { check: true }).length, 3);
});
