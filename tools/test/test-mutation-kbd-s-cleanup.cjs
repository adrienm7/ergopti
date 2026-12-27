// tools/test/test-mutation-kbd-s-cleanup.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout Build Cleanup Tests
 * DESCRIPTION:
 * A DLL or installer build whose scratch folder is already gone still reports
 * its own failure rather than the cleanup's.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { test } = require('node:test');
const { windowsBuild } = require('../lib/layouts/generator.cjs');
const { loadWithTools } = require('./lib/mutation-kbd-emit-spawn.cjs');
const { minimalModel } = require('./lib/mutation-kbd-emit-model.cjs');

/** A tool stand-in that empties the machine's temporary folder, then fails. */
const vanishing = (version) => (tool, args, options) => {
	if (args[0] === '-VERSION') return { status: 0, stdout: `${version}\n`, stderr: '' };
	fs.rmSync(options.cwd, { recursive: true, force: true });
	return { status: 1, stdout: 'refused', stderr: '' };
};

test('a DLL build whose folder vanished reports the tool that failed', () => {
	const { module } = loadWithTools('build.cjs', vanishing(''));
	assert.throws(() => module.buildDlls(minimalModel()), /kbd_dll_tool_failed/);
});

test('an installer build whose folder vanished reports makensis', () => {
	const version = windowsBuild('installer.cjs').STUB_MAKENSIS_VERSION;
	const { module } = loadWithTools('installer.cjs', vanishing(version));
	const images = Object.fromEntries(
		['x86', 'wow64', 'x64', 'arm64'].map((arch) => [arch, Buffer.from(arch)])
	);
	assert.throws(() => module.buildInstaller(minimalModel(), images), /kbd_installer_build/);
	assert.throws(() => module.buildStub(), /kbd_installer_build/);
});
