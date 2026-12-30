// tools/test/tools-codegen/h-l/kbd-setup-stub.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Installer Stub Codegen Behaviour
 * DESCRIPTION:
 * Runs a copy of codegen-kbd-setup-stub-js.cjs against a fake installer
 * builder: the installer must be written byte for byte beside a script that
 * describes exactly those bytes, and a missing makensis or a defaults path
 * naming another file must stop the run with nothing written.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { matching } = require('../../../lib/path_pattern.cjs');
const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const vm = require('node:vm');
const { withSandbox } = require('../helpers/script-tree-apps.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-kbd-setup-stub-js.cjs`;
const DEFAULTS = `${repoPath('{ergoptia.shared}')}/layouts/data/defaults.json`;
const DIR = `${repoPath('{editor}')}/_generated/layout_editor`;
const META = `${DIR}/kbd_setup_stub.js`;
const EXE = `${DIR}/Stub_Setup.exe`;
// Bytes that are not text, so an encoding step would change them.
const BYTES = Buffer.from([0x4d, 0x5a, 0x00, 0xff, 0x0a, 0x0d, 0x80]);

/** A tree whose installer builder returns BYTES, or reports no makensis. */
function tree({ available = true, defaults } = {}) {
	return {
		copy: [
			SCRIPT,
			`${repoPath('{tools.lib}')}/paths.cjs`,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			'manifest/paths.json'
		],
		files: {
			[`${repoPath('{tools.lib}')}/layouts/generator.cjs`]: `'use strict';
module.exports = { windowsBuild: (name) => {
	if (name !== 'installer.cjs') throw new Error('unexpected module ' + name);
	return {
		STUB_FILE: 'Stub_Setup.exe',
		STUB_MAKENSIS_VERSION: '9.99',
		makensisAvailable: () => ${available},
		buildStub: () => ({ bytes: Buffer.from(${JSON.stringify([...BYTES])}) })
	};
} };`,
			[DEFAULTS]: JSON.stringify(
				defaults === undefined
					? { studio: { setup_stub_file: 'layouts/_generated/x/Stub_Setup.exe' } }
					: defaults
			)
		}
	};
}

/** The object the metadata script defines. */
function stubOf(source) {
	const context = vm.createContext({});
	vm.runInContext(source, context);
	return JSON.parse(vm.runInContext('JSON.stringify(LayoutKbdSetupStub)', context));
}

test('the installer is written as it was built, beside a script describing those bytes', () => {
	withSandbox(tree(), (box) => {
		const result = box.run(SCRIPT);
		assert.equal(result.status, 0, result.stderr);
		assert.deepEqual(box.bytes(EXE), BYTES);
		const source = box.read(META);
		assert.deepEqual(stubOf(source), {
			file: 'Stub_Setup.exe',
			path: 'layouts/_generated/x/Stub_Setup.exe',
			sha256: crypto.createHash('sha256').update(BYTES).digest('hex'),
			size: 7
		});
		assert.ok(source.startsWith(`// ${META}\n\n`), source);
		assert.ok(source.includes('built by makensis 9.99\n'));
		assert.ok(source.includes('// Run: npm run codegen:kbd-setup-stub:js\n'));
		assert.ok(source.endsWith('\tsize: 7\n};\n'));
		assert.ok(!source.includes('\r'));
		// No encoded executable travels in the text.
		assert.ok(!source.includes(BYTES.toString('base64')));
		assert.ok(
			result.stdout.includes(`wrote ${box.path(EXE)} and ${box.path(META)}`),
			result.stdout
		);
	});
});

test('the exported helpers name the paths the run writes', () => {
	withSandbox(tree(), (box) => {
		const codegen = require(box.path(SCRIPT));
		assert.equal(codegen.META_PATH, box.path(META));
		assert.equal(codegen.stubPath(), box.path(EXE));
		assert.equal(codegen.stubRelativePath(), 'layouts/_generated/x/Stub_Setup.exe');
		const built = codegen.buildFiles();
		assert.deepEqual(built.bytes, BYTES);
		assert.equal(built.metadata, codegen.metadataSource(BYTES));
		assert.equal(stubOf(codegen.metadataSource(Buffer.alloc(0))).size, 0);
		assert.ok(!box.exists(META), 'requiring and building write nothing');
	});
});

test('without makensis nothing is written', () => {
	withSandbox(tree({ available: false }), (box) => {
		const result = box.run(SCRIPT);
		assert.notEqual(result.status, 0);
		assert.match(
			result.stderr,
			matching`makensis is required \({tools.ci}/runner/ubuntu_apt\.py nsis\)`
		);
		assert.ok(!box.exists(EXE) && !box.exists(META));
	});
});

test('layout defaults naming another file than makensis writes are refused', () => {
	for (const defaults of [
		{},
		{ studio: {} },
		{ studio: { setup_stub_file: 7 } },
		{ studio: { setup_stub_file: 'layouts/Other.exe' } },
		{ studio: { setup_stub_file: 'layouts/Stub_Setup.exe/x' } },
		{ studio: { setup_stub_file: 'layouts/My_Stub_Setup.exe' } }
	])
		withSandbox(tree({ defaults }), (box) => {
			const result = box.run(SCRIPT);
			assert.notEqual(result.status, 0, JSON.stringify(defaults));
			assert.match(
				result.stderr,
				/studio\.setup_stub_file must end with Stub_Setup\.exe/,
				JSON.stringify(defaults)
			);
			assert.ok(!box.exists(EXE) && !box.exists(META));
		});
});
