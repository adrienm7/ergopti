// tools/test/test-linux-package-version.cjs

/**
 * MODULE: Linux Package Version Identity Regression
 * Builds real DEB archives and runs the RPM/Flatpak staging owners using the
 * release stamp the daemon reads. Native dpkg ordering and refused metadata
 * ensure an unrelated web version or malformed stamp cannot report success.
 */
'use strict';

const { REPO_ROOT: ROOT, expand: repoPath, abs: repoAbs } = require('#paths');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const products = require('../lib/product/products.cjs');

// The system package is named after the application (manifest/products.json).
const PKG = products.name('app', 'slug');
const { spawnSync } = require('node:child_process');
const { createHash } = require('node:crypto');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { stageAppDir } = require('./lib/linux-private-runtime-fixture.cjs');

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-version-'));
// The test owns its build directory: packaging tests that run at the same time never share one folder.
const BUILD = path.join(scratch, 'build');
const shared = path.join(BUILD, '_shared');
const writer = repoAbs('tools.build', 'release/write_build_stamp.sh');
const projector = repoAbs('tools.build', 'linux/linux-package-version.cjs');
const sourcePackage = path.join(ROOT, 'package.json');
const env = { ...process.env, DPKG_DEB_COMPRESSOR_TYPE: 'none', ERGOPTI_LINUX_BUILD_DIR: BUILD };
delete env.ERGOPTI_BUILD_VERSION;
let refused = 0;
let archives = 0;
let rpmInstallReplays = 0;
let rpmRootRefusals = 0;

function run(file, args, versionEnv = env) {
	return spawnSync(file, args, {
		cwd: ROOT,
		env: versionEnv,
		encoding: 'utf8',
		timeout: HANG_BOUND_MS,
		maxBuffer: 4 * 1024 * 1024
	});
}
function success(result) {
	assert.equal(result.status, 0, result.stderr || result.stdout || result.error?.message);
	return result;
}
function bash(file, args = [], versionEnv = env) {
	return success(run(bashExecutable(), [file, ...args], versionEnv));
}
function projected(format, directory, json = sourcePackage, versionEnv = env) {
	return run(process.execPath, [projector, format, directory, json], versionEnv);
}
function inventory(directory, relative = '') {
	const entries = [];
	for (const item of fs
		.readdirSync(path.join(directory, relative), { withFileTypes: true })
		.sort((left, right) => left.name.localeCompare(right.name))) {
		const name = relative ? `${relative}/${item.name}` : item.name;
		const filename = path.join(directory, name);
		if (item.isDirectory()) entries.push(['directory', name], ...inventory(directory, name));
		else if (item.isSymbolicLink()) entries.push(['symlink', name, fs.readlinkSync(filename)]);
		else {
			assert.ok(item.isFile(), `unexpected payload node: ${name}`);
			entries.push([
				'file',
				name,
				createHash('sha256').update(fs.readFileSync(filename)).digest('hex')
			]);
		}
	}
	return entries;
}
function refusal(label, directory, json = sourcePackage, versionEnv = env) {
	const result = projected('deb', directory, json, versionEnv);
	assert.notEqual(result.status, 0, label);
	assert.equal(result.stdout, '', `${label} must not publish metadata`);
	assert.match(result.stderr, /ERROR:/, `${label} must diagnose refusal`);
	refused++;
}
try {
	assert.equal(process.platform, 'linux', 'native DEB metadata requires Linux');
	bash(repoAbs('tools.build', 'linux/build-linux-driver.sh'), [], {
		...env,
		ERGOPTI_BUILD_VERSION: '1.0.3'
	});
	// The .deb and .rpm carry the AppImage's private runtime; version metadata
	// needs only its existence, not an oldest-LTS build.
	stageAppDir(BUILD);
	for (const [release, native] of [
		['1.0.3', '1.0.3'],
		['0.0.0-dev.9', '0.0.0~dev.9'],
		['0.0.0-dev.10', '0.0.0~dev.10'],
		['1.0.10-dev.170', '1.0.10~dev.170'],
		['', JSON.parse(fs.readFileSync(sourcePackage, 'utf8')).version]
	]) {
		const versionEnv = { ...env, ERGOPTI_BUILD_VERSION: release };
		bash(writer, ['write', shared], versionEnv);
		for (const format of ['deb', 'rpm', 'appimage', 'flatpak']) {
			const result = success(projected(format, shared, sourcePackage, versionEnv));
			assert.equal(
				result.stdout.trim(),
				format === 'deb' || format === 'rpm' ? native : release || native
			);
			assert.match(
				result.stderr,
				release ? /from copied release stamp/ : /from source-validation package/
			);
		}
		for (const [format, args] of [
			['deb', []],
			['rpm', ['--skip-rpm']],
			['flatpak', ['--skip-flatpak']]
		]) {
			const result = bash(
				path.join(ROOT, `${repoPath('{tools.build}')}/linux/build-linux-${format}.sh`),
				args,
				versionEnv
			);
			const expected = format === 'flatpak' ? release || native : native;
			assert.ok(
				result.stdout.includes(`Package: ${PKG} ${expected}${format === 'rpm' ? '-1' : ''} (`),
				result.stdout
			);
			if (format === 'deb') {
				const archive = path.join(BUILD, `${PKG}_${native}_amd64.deb`);
				const field = success(run('dpkg-deb', ['--field', archive, 'Version']));
				assert.equal(
					field.stdout.trim(),
					native,
					'actual DEB control metadata must identify its staged runtime'
				);
				fs.unlinkSync(archive);
				archives++;
			}
			if (format === 'rpm') {
				const spec = fs.readFileSync(path.join(BUILD, `rpm/SPECS/${PKG}.spec`), 'utf8');
				assert.equal(spec.match(/^Version:\s+(\S+)$/m)?.[1], native);
				const source = spec.match(/^Source0:\s+(\S+)$/m)?.[1];
				assert.ok(source, 'the actual recipe must declare its owned source archive');
				const archiveName = source.replaceAll('%{name}', PKG).replaceAll('%{version}', native);
				const sourceArchive = path.join(BUILD, 'rpm/SOURCES', archiveName);
				const relocated = path.join(scratch, `rpm-${archives}/BUILD/${PKG}-${native}-build`);
				fs.mkdirSync(relocated, { recursive: true });
				success(run('tar', ['-xzf', sourceArchive, '-C', relocated]));
				const extracted = path.join(relocated, `${PKG}-${native}/usr/lib/ergopti`);
				assert.deepEqual(
					inventory(path.join(relocated, `${PKG}-${native}`)),
					inventory(path.join(BUILD, `rpm/BUILD/${PKG}-${native}`)),
					'the declared RPM source archive must preserve the entire staged tree without checkout fallback'
				);
				assert.deepEqual(
					fs.readFileSync(path.join(extracted, 'bin/libergopti_archive_publication.so')),
					fs.readFileSync(path.join(BUILD, 'linux/bin/libergopti_archive_publication.so'))
				);
				assert.deepEqual(
					fs.readFileSync(path.join(extracted, '_shared/build_stamp.txt')),
					fs.readFileSync(path.join(shared, 'build_stamp.txt'))
				);
				assert.ok(fs.statSync(path.join(extracted, 'install/launch.sh')).isFile());
				const installBody = spec.match(/^%install\n([\s\S]+?)^%files$/m)?.[1];
				assert.ok(installBody?.trim(), 'the actual generated RPM install body must be nonempty');
				const installRoot = path.join(scratch, `installed-${archives} root '\n$literal`);
				const sibling = path.join(scratch, `installed-${archives}`);
				fs.mkdirSync(sibling);
				const canary = path.join(sibling, 'unrelated-sibling');
				fs.writeFileSync(canary, 'must survive RPM installation');
				const expanded = installBody.replaceAll('%{buildroot}', installRoot);
				assert.equal(
					expanded.includes('%{'),
					false,
					'unknown RPM install macros need an explicit replay owner'
				);
				const installed = spawnSync(bashExecutable(), ['-euc', expanded], {
					cwd: path.join(relocated, `${PKG}-${native}`),
					env: { ...env, RPM_BUILD_ROOT: installRoot },
					encoding: 'utf8',
					timeout: HANG_BOUND_MS,
					maxBuffer: 4 * 1024 * 1024
				});
				assert.equal(
					fs.readFileSync(canary, 'utf8'),
					'must survive RPM installation',
					'a space in the owned prefix must not delete an unrelated sibling'
				);
				success(installed);
				assert.deepEqual(
					inventory(installRoot),
					inventory(path.join(relocated, `${PKG}-${native}`)),
					'the real RPM install body must preserve every staged payload byte at a literal root'
				);
				rpmInstallReplays++;
				const installedInode = fs.statSync(installRoot).ino;
				for (const absent of [undefined, '']) {
					const invalidEnv = { ...env };
					delete invalidEnv.RPM_BUILD_ROOT;
					if (absent !== undefined) invalidEnv.RPM_BUILD_ROOT = absent;
					const missingRoot = spawnSync(bashExecutable(), ['-euc', expanded], {
						cwd: path.join(relocated, `${PKG}-${native}`),
						env: invalidEnv,
						encoding: 'utf8',
						timeout: HANG_BOUND_MS
					});
					assert.notEqual(missingRoot.status, 0, 'an absent canonical RPM root must refuse');
					assert.match(missingRoot.stderr, /RPM build root unavailable/);
					assert.equal(
						fs.statSync(installRoot).ino,
						installedInode,
						'missing roots must refuse before payload mutation'
					);
					rpmRootRefusals++;
				}
				assert.ok(
					fs.existsSync(
						path.join(BUILD, `rpm/BUILD/${PKG}-${native}/usr/lib/ergopti/_shared/build_stamp.txt`)
					)
				);
			}
			if (format === 'flatpak') assert.ok(result.stdout.includes(`${PKG}-${expected}.flatpak`));
		}
		console.log(`PASS package-version-native-and-staging-${release || 'source-validation'}`);
	}
	const nativeOrderPairs = [
		['0.0.0~dev.9', '0.0.0~dev.10'],
		['0.0.0~dev.10', '0.0.0'],
		['1.0.3', '1.0.4'],
		// The dev series moved from the 0.0.0 core to the next patch on 2026-11-08.
		['0.0.0~dev.169', '1.0.10~dev.170'],
		['1.0.9', '1.0.10~dev.170'],
		['1.0.10~dev.170', '1.0.10']
	];
	for (const [before, after] of nativeOrderPairs)
		success(run('dpkg', ['--compare-versions', before, 'lt', after]));
	assert.notEqual(
		run('dpkg', ['--compare-versions', '0.0.0-dev.10', 'lt', '0.0.0']).status,
		0,
		'negative ordering control must expose raw SemVer prerelease inversion'
	);
	const fixture = path.join(scratch, "shared '\n");
	fs.mkdirSync(fixture);
	const stampPath = path.join(fixture, 'build_stamp.txt');
	const jsonPath = path.join(scratch, "source '\n.json");
	const missingJson = path.join(scratch, 'missing.json');
	refusal('missing stamp', fixture);
	bash(writer, ['write', fixture], { ...env, ERGOPTI_BUILD_VERSION: '1.0.3' });
	const canonical = fs.readFileSync(stampPath, 'utf8');
	assert.equal(
		success(projected('deb', fixture, missingJson)).stdout,
		'1.0.3\n',
		'release metadata must not depend on unrelated source JSON'
	);
	for (const [label, mutated] of [
		['invalid commit', canonical.replace(/^commit=.+$/m, 'commit=bad')],
		['malformed release', canonical.replace('version=1.0.3', 'version=broken')],
		['duplicate release', canonical + 'version=1.0.3\n'],
		['unknown release channel', canonical.replace('version=1.0.3', 'version=1.0.3-beta.2')],
		['release build metadata', canonical.replace('version=1.0.3', 'version=1.0.3+local')]
	]) {
		fs.writeFileSync(stampPath, mutated);
		refusal(label, fixture);
	}
	fs.writeFileSync(stampPath, canonical);
	refusal('release expectation mismatch', fixture, sourcePackage, {
		...env,
		ERGOPTI_BUILD_VERSION: '1.0.4'
	});
	bash(writer, ['write', fixture]);
	for (const [label, json] of [
		['malformed JSON', '{'],
		['missing source version', '{}'],
		['nonstring source version', '{"version":3}'],
		['noncanonical source version', '{"version":"01.0.0"}'],
		['unknown source channel', '{"version":"1.0.3-unknown.1"}']
	]) {
		fs.writeFileSync(jsonPath, json);
		refusal(label, fixture, jsonPath);
	}
	refusal('missing source package', fixture, missingJson);
	fs.writeFileSync(jsonPath, '{"version":"3.0.0"}');
	assert.equal(
		success(projected('deb', fixture, jsonPath)).stdout,
		'3.0.0\n',
		'source paths with apostrophes/newlines must remain literal'
	);
	console.log(
		`PASS package-version-native archives=${archives} formats=4 refused=${refused} native-order-pairs=${nativeOrderPairs.length} rpm-install-replays=${rpmInstallReplays} rpm-root-refusals=${rpmRootRefusals}`
	);
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}
