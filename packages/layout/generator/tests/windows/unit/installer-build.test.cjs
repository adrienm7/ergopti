// packages/layout/generator/tests/windows/unit/installer-build.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Installer Build Tests
 * DESCRIPTION:
 * Runs buildStub, buildInstaller and the makensis probes against a fake
 * makensis placed alone on PATH, which records its arguments, its folder and
 * the files it sees: no real NSIS is needed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { after, afterEach, describe, test } = require('node:test');
const Installer = require('../../../src/windows/kbd-dll/installer.cjs');
const { baseModel } = require('../../common/unit/lib/model-fixtures.cjs');
const { makensisSandbox } = require('../../common/unit/lib/installer-makensis.cjs');

const SKIP =
	process.platform === 'win32' &&
	'the fake makensis is a shebang script, which Windows does not run as « makensis »';
const ARGS = ['-V2', '-INPUTCHARSET', 'UTF8'];
const DLLS = Object.fromEntries(
	['x86', 'wow64', 'x64', 'arm64'].map((arch) => [arch, Buffer.from(`image ${arch}`)])
);
const MISSING = { name: 'Error', message: 'kbd_installer_tool: spawnSync makensis ENOENT' };
const VERSION_FAILED = {
	name: 'Error',
	message: 'kbd_installer_tool: makensis -VERSION failed'
};
const BUILDS = [
	['stub', 'kbd-stub-', () => Installer.buildStub()],
	['installer', 'kbd-installer-', () => Installer.buildInstaller(baseModel(), DLLS)]
];

const sandbox = makensisSandbox();
const { fake, noTool, calls, buildCall } = sandbox;
after(sandbox.dispose);

describe('makensis probes', { skip: SKIP }, () => {
	afterEach(sandbox.restorePath);

	test('makensis is available when -VERSION succeeds', () => {
		fake();
		assert.equal(Installer.makensisAvailable(), true);
		assert.deepEqual(
			calls().map((call) => call.argv),
			[['-VERSION']]
		);
		fake({ versionStatus: 1 });
		assert.equal(Installer.makensisAvailable(), false);
		noTool();
		assert.equal(Installer.makensisAvailable(), false);
	});

	test('the makensis release is what -VERSION prints, trimmed', () => {
		fake({ version: '  v3.09-1\n\n' });
		assert.equal(Installer.makensisVersion(), 'v3.09-1');
		assert.deepEqual(
			calls().map((call) => call.argv),
			[['-VERSION']]
		);
	});

	test('a makensis that is missing or fails -VERSION is named', () => {
		noTool();
		assert.throws(() => Installer.makensisVersion(), MISSING);
		fake({ versionStatus: 2 });
		assert.throws(() => Installer.makensisVersion(), VERSION_FAILED);
	});
});

describe('the generic stub build', { skip: SKIP }, () => {
	afterEach(sandbox.restorePath);

	test('the stub is built from its script alone with the pinned release', () => {
		fake();
		const built = Installer.buildStub();
		const call = buildCall('kbd-stub-');
		assert.deepEqual(call.argv, [...ARGS, 'stub.nsi']);
		assert.deepEqual(Object.keys(call.files), ['stub.nsi']);
		assert.equal(call.files['stub.nsi'], built.script);
		assert.equal(built.script, Installer.emitStubNsis());
		assert.equal(built.file, 'ergopti-layout-setup.exe');
		assert.deepEqual(built.bytes, Buffer.from('STUB'));
	});

	test('another makensis release is refused before anything is built', () => {
		fake({ version: 'v3.09-1\n' });
		assert.throws(() => Installer.buildStub(), {
			name: 'Error',
			message:
				'kbd_installer_version: makensis v3.09-1 builds other bytes than the pinned v3.10-2; ' +
				'build the stub with that release, or move the pin (installer.cjs ' +
				'STUB_MAKENSIS_VERSION) and regenerate with npm run codegen:kbd-setup-stub:js'
		});
		assert.equal(calls().length, 1);
	});

	test('the stub build names a missing makensis', () => {
		noTool();
		assert.throws(() => Installer.buildStub(), MISSING);
		// Gone between the release check and the build.
		fake({ vanish: true });
		assert.throws(() => Installer.buildStub(), MISSING);
	});
});

describe('a layout installer build', { skip: SKIP }, () => {
	afterEach(sandbox.restorePath);

	test('a layout installer is built from its script and its four images', () => {
		fake();
		const built = Installer.buildInstaller(baseModel(), DLLS);
		const call = buildCall('kbd-installer-');
		assert.deepEqual(call.argv, [...ARGS, 'installer.nsi']);
		assert.deepEqual(call.files, {
			'installer.nsi': built.script,
			'x86/ergopti.dll': 'image x86',
			'wow64/ergopti.dll': 'image wow64',
			'x64/ergopti.dll': 'image x64',
			'arm64/ergopti.dll': 'image arm64'
		});
		assert.ok(built.script.includes('\nOutFile "ergopti-setup.exe"\n'));
		assert.equal(built.file, 'ergopti-setup.exe');
		assert.deepEqual(built.bytes, Buffer.from('SETUP'));
	});

	test('a missing image is refused by its architecture before makensis runs', () => {
		for (const arch of ['x86', 'wow64', 'x64', 'arm64']) {
			fake();
			const dlls = { ...DLLS };
			delete dlls[arch];
			assert.throws(() => Installer.buildInstaller(baseModel(), dlls), {
				name: 'Error',
				message: `kbd_installer_image: ${arch}`
			});
			assert.deepEqual(calls(), []);
		}
	});

	test('the installer build names a missing makensis', () => {
		noTool();
		assert.throws(() => Installer.buildInstaller(baseModel(), DLLS), MISSING);
	});
});

describe('a failing makensis', { skip: SKIP }, () => {
	afterEach(sandbox.restorePath);

	for (const [name, prefix, build] of BUILDS) {
		test(`a failed ${name} build reports both outputs and removes its folder`, () => {
			fake({ status: 1, stdout: '\n line 4\n', stderr: 'bad script\n\n' });
			assert.throws(build, {
				name: 'Error',
				message: 'kbd_installer_build: line 4\nbad script'
			});
			buildCall(prefix);
		});

		test(`a failed ${name} build keeps the last 2000 characters`, () => {
			fake({
				status: 1,
				stdout: `HEAD${'a'.repeat(1500)}\n`,
				stderr: `${'b'.repeat(1000)} TAIL\n\n`
			});
			// The newline, 1000 b and « TAIL » are 1006 characters, leaving 994 a.
			assert.throws(build, {
				message: `kbd_installer_build: ${'a'.repeat(994)}\n${'b'.repeat(1000)} TAIL`
			});
		});

		// A temporary folder cleaned away meanwhile must not hide what makensis said.
		test(`a failed ${name} build whose folder is gone still reports makensis`, () => {
			fake({ status: 1, stderr: 'disk gone', outputs: {}, removeFolder: true });
			assert.throws(build, { message: 'kbd_installer_build: disk gone' });
		});

		test(`the ${name} build with no output file throws and removes its folder`, () => {
			fake({ outputs: {} });
			assert.throws(build, { code: 'ENOENT' });
			buildCall(prefix);
		});
	}
});
