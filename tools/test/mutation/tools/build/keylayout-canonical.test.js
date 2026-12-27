// tools/test/mutation/tools/build/keylayout-canonical.test.js

/**
 * ==============================================================================
 * MODULE: Keylayout Canonical Command Tests
 * DESCRIPTION:
 * The command line of keylayout_canonical.lua (layout code generators): each
 * refusal exits 2 with a message and prints nothing, and a good layout prints
 * what the shared reader reads.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { rel } = require('../../../../lib/repo-paths.cjs');
const { REPO, runLua } = require('./lib/lua-script.cjs');
const { tmpTree } = require('./lib/tmp-tree.cjs');

const SCRIPT = path.join(REPO, rel('tools.codegen', 'layouts/keylayout_canonical.lua'));
const SHARED = path.join(REPO, rel('ergoptia.shared'));
const USAGE = 'usage: lua keylayout_canonical.lua <_shared dir> <file.keylayout>\n';

const LAYOUT = `<?xml version="1.0" encoding="UTF-8"?>
<keyboard group="126" id="-1" name="Tiny &amp; é">
	<layouts><layout first="0" last="0" mapSet="set" modifiers="mods"/></layouts>
	<modifierMap id="mods" defaultIndex="0">
		<keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect>
		<keyMapSelect mapIndex="1"><modifier keys="anyShift caps?"/></keyMapSelect>
	</modifierMap>
	<keyMapSet id="set">
		<keyMap index="0"><key code="0" output="a"/><key code="1" action="dead"/></keyMap>
		<keyMap index="1"><key code="0" output="&#x0041;"/></keyMap>
	</keyMapSet>
	<actions><action id="dead"><when state="none" next="circumflex"/></action></actions>
	<terminators><when state="circumflex" output="^"/></terminators>
</keyboard>
`;

test('a missing argument prints the usage and exits 2', () => {
	for (const args of [[], [SHARED]]) {
		const { status, stdout, stderr } = runLua([SCRIPT, ...args]);
		assert.deepEqual({ status, stdout, stderr }, { status: 2, stdout: '', stderr: USAGE });
	}
});

test('a file that cannot be read is named with the reason', (t) => {
	const missing = path.join(tmpTree(t, 'keylayout-'), 'absent.keylayout');
	const { status, stdout, stderr } = runLua([SCRIPT, SHARED, missing]);
	assert.deepEqual({ status, stdout }, { status: 2, stdout: '' }, stderr);
	assert.ok(stderr.startsWith(`cannot read ${missing}: `), stderr);
	assert.match(stderr, /(?:No such file|not find).*\n$/);
});

test('the shared modules are found in the given folder, as files or as folders', (t) => {
	const root = tmpTree(t, 'keylayout-', {
		'shared/core/text/engine/json/init.lua': 'return { encode = function(v) return v end }',
		'shared/layouts/engine/composer/keylayout/init.lua':
			'return { parse = function(text) return "read " .. text end }',
		'a.keylayout': 'this layout'
	});
	const { status, stdout, stderr } = runLua(
		[SCRIPT, path.join(root, 'shared'), path.join(root, 'a.keylayout')],
		root
	);
	assert.deepEqual(
		{ status, stdout, stderr },
		{ status: 0, stdout: 'read this layout', stderr: '' }
	);
});

test('a refused layout is named with the message of the shared reader', (t) => {
	const root = tmpTree(t, 'keylayout-', { 'bad.keylayout': '<keyboard name="x"></keyboard>' });
	const file = path.join(root, 'bad.keylayout');
	const { status, stdout, stderr } = runLua([SCRIPT, SHARED, file]);
	assert.deepEqual(
		{ status, stdout, stderr },
		{ status: 2, stdout: '', stderr: `${file}: no <layout first="0"> element\n` }
	);
});

test('a good layout prints the canonical JSON of the shared reader', (t) => {
	const root = tmpTree(t, 'keylayout-', { 'tiny.keylayout': LAYOUT });
	const { status, stdout, stderr } = runLua(
		[SCRIPT, path.relative(root, SHARED), 'tiny.keylayout'],
		root
	);
	assert.equal(status, 0, stderr);
	assert.equal(stderr, '');
	const parsed = JSON.parse(stdout);
	assert.equal(parsed.schema, 1);
	assert.equal(parsed.name, 'Tiny & é');
	assert.equal(parsed.map_set, 'set');
	assert.deepEqual(parsed.selects[1], {
		index: 1,
		modifiers: [{ required: ['shift'], optional: ['caps'] }]
	});
	assert.deepEqual(parsed.key_map_sets[0].key_maps[0].keys, [
		{ code: 0, output: 'a' },
		{ code: 1, action: 'dead' }
	]);
	assert.equal(parsed.key_map_sets[0].key_maps[1].keys[0].output, 'A');
	assert.deepEqual(parsed.terminators, [{ state: 'circumflex', output: '^' }]);
});
