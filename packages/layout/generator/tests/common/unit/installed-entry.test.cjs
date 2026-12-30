// packages/layout/generator/tests/common/unit/installed-entry.test.cjs

/**
 * ==============================================================================
 * MODULE: Generator Installed Entry Tests
 * DESCRIPTION:
 * The entry npm users load, laid out as the packer does: a KLC file becomes the
 * four DLLs, a DLL is read back, and a layout goes through a source and back
 * with the physical keys the packer puts beside it.
 *
 * ROOT CAUSE ENCODED:
 * The repository uses another entry, so a function this one binds to the wrong
 * module, or a data file it looks for in the wrong place, breaks for users only.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { createRequire } = require('node:module');
const os = require('node:os');
const path = require('node:path');
const { after, test } = require('node:test');
const { klcLines, text } = require('./lib/klc-fixtures.cjs');

const PACKAGE = path.dirname(require.resolve('../../../package.json'));
const MARKER = path.join('manifest', 'paths.json');
const { exports: published, include } = require('../../../package.json').publishConfig;

/** The repository's places, through the resolver its root names. */
function repositoryPaths() {
	let root = PACKAGE;
	while (!fs.existsSync(path.join(root, MARKER))) root = path.dirname(root);
	return createRequire(path.join(root, 'package.json'))('#paths');
}

const installed = fs.mkdtempSync(path.join(os.tmpdir(), 'installed-generator-'));
after(() => fs.rmSync(installed, { recursive: true, force: true }));
fs.cpSync(path.join(PACKAGE, 'src'), path.join(installed, 'src'), { recursive: true });
for (const [target, owned] of Object.entries(include)) {
	const [, id, rest] = /^\{([^}]+)\}\/(.+)$/.exec(owned);
	fs.mkdirSync(path.dirname(path.join(installed, target)), { recursive: true });
	fs.copyFileSync(repositoryPaths().abs(id, ...rest.split('/')), path.join(installed, target));
}
const generator = require(path.join(installed, published['.'].default));
const layout = () => generator.readKlc(text(klcLines({ layout: ['10\tQ\t1\ta\tA'] })));

test('a KLC file becomes a DLL for each kind of process, read back as the same layout', () => {
	const dlls = generator.buildDlls(layout());
	assert.deepEqual(Object.keys(dlls), ['x86', 'wow64', 'x64', 'arm64']);
	for (const [kind, dll] of Object.entries(dlls)) {
		assert.equal(Buffer.from(dll.slice(0, 2)).toString('latin1'), 'MZ', kind);
		// A DLL also holds the keys a KLC file leaves to Windows: Tab, the keypad.
		const read = generator.readDll(dll).keys;
		assert.deepEqual(
			read.filter(({ vk }) => vk === 0x51),
			layout().keys.filter(({ vk }) => vk === 0x51),
			kind
		);
		assert.ok(
			read.some(({ vk }) => vk === 0x51),
			kind
		);
	}
	assert.notDeepEqual(dlls.x64, dlls.arm64);
	assert.throws(() => generator.readDll(new Uint8Array(64)));
	assert.throws(() => generator.readKlc('not a layout'));
});

test('a layout is checked, never corrected', () => {
	const good = layout();
	assert.equal(generator.checkLayout(good), good);
	assert.throws(() => generator.checkLayout({ ...good, keys: 'none' }));
});

test('a layout goes through a source and back with the keys the package holds', () => {
	const source = generator.toSource(layout(), { id: 'mine', name: 'Mine' });
	assert.deepEqual(source.layout, { id: 'mine', name: 'Mine' });
	assert.deepEqual(source.layers[0].keys.KeyQ, { text: 'a' });
	const { layout: back, omitted } = generator.fromSource(source);
	assert.deepEqual(omitted, []);
	assert.deepEqual(back.keys, layout().keys);
});
