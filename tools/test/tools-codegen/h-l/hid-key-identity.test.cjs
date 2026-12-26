// tools/test/tools-codegen/h-l/hid-key-identity.test.cjs

/**
 * ==============================================================================
 * MODULE: HID Key Identity Codegen Behaviour
 * DESCRIPTION:
 * The Lua table from HID usage to macOS keycode: which keys and aliases it
 * holds, per-form keycodes, escaping and ordering, and every refusal of an
 * inconsistent source. A copy of the generator runs on fixture registries in a
 * temporary tree.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const test = require('node:test');
const { makeTree } = require('../helpers/script-tree-glossary.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-hid-key-identity-hs.cjs`;
const DATA = `${repoPath('{ergoptia.shared}')}/layouts/data/keycodes`;
const OUT = `${repoPath('{ergoptia.macos}')}/_generated/hid_key_identity.lua`;
const tree = makeTree([SCRIPT]);
test.after(() => tree.remove());

const key = (hs, extra = {}) => ({ kind: 'key', hs, ...extra });
const sources = () => ({
	registry: {
		forms: ['ansi', 'iso'],
		keys: {
			KeyB: key(11),
			KeyA: key(0),
			Backquote: key(50, { macos_iso: { hs: 10 } }),
			Same: key(7, { macos_iso: { hs: 7 } }),
			Other: key(8, { macos_iso: { label: 'x' } }),
			'Qu"o\\te': key(39),
			Henkan: key(null),
			Fn: { kind: 'modifier_only', hs: 63 },
			VolumeUp: key(72)
		}
	},
	hid: {
		keys: {
			KeyB: { page: 7, usage: 5 },
			KeyA: { page: 7, usage: 4, aliases: [{ page: 7, usage: 200 }] },
			Backquote: { page: 7, usage: 53 },
			Same: { page: 7, usage: 1 },
			Other: { page: 7, usage: 255 },
			'Qu"o\\te': { page: 7, usage: 52 },
			Henkan: { page: 7, usage: 138 },
			VolumeUp: { page: 12, usage: 0xffff }
		},
		unregistered: { F13: { page: 7, usage: 104, hs: 105 } }
	}
});

function generate(mutate) {
	const data = sources();
	if (mutate) mutate(data);
	tree.write(`${DATA}/physical_keys.json`, data.registry);
	tree.write(`${DATA}/hid_usages.json`, data.hid);
	return tree.run(SCRIPT);
}

test('the table holds pages and usages in numeric order with their keycodes', () => {
	const run = generate();
	assert.equal(run.status, 0, run.stderr);
	const text = tree.read(OUT);
	assert.equal(
		text.slice(text.indexOf('return {')),
		[
			'return {',
			'\tforms = { "ansi", "iso" },',
			'\tpages = {',
			'\t\t[7] = {',
			'\t\t\t[1] = { code = "Same", kc = 7 },',
			'\t\t\t[4] = { code = "KeyA", kc = 0 },',
			'\t\t\t[5] = { code = "KeyB", kc = 11 },',
			'\t\t\t[52] = { code = "Qu\\"o\\\\te", kc = 39 },',
			'\t\t\t[53] = { code = "Backquote", ansi = 50, iso = 10 },',
			'\t\t\t[104] = { code = "F13", kc = 105 },',
			'\t\t\t[200] = { code = "KeyA", kc = 0 },',
			'\t\t\t[255] = { code = "Other", kc = 8 },',
			'\t\t},',
			'\t\t[12] = {',
			'\t\t\t[65535] = { code = "VolumeUp", kc = 72 },',
			'\t\t},',
			'\t},',
			'}',
			''
		].join('\n')
	);
	assert.ok(text.startsWith('--- _generated/hid_key_identity.lua\n'));
	assert.ok(run.stdout.includes(`wrote ${OUT}`));
	assert.ok(run.stdout.includes('[OK] 9 HID usage(s) across 2 page(s) generated.'));
});

const REFUSALS = [
	[
		'a usage for an unknown key',
		(d) => (d.hid.keys.Nope = { page: 7, usage: 9 }),
		'hid_usages.json names Nope, not a registry key.'
	],
	[
		'a usage for a non-key record',
		(d) => (d.hid.keys.Fn = { page: 7, usage: 9 }),
		'hid_usages.json names Fn, not a registry key.'
	],
	[
		'an unregistered key the registry knows',
		(d) => (d.hid.unregistered.KeyA = { page: 7, usage: 9, hs: 1 }),
		'KeyA is a registry key'
	],
	['no forms', (d) => delete d.registry.forms, 'the registry declares no forms.'],
	['empty forms', (d) => (d.registry.forms = []), 'the registry declares no forms.'],
	['forms that are no list', (d) => (d.registry.forms = 'ansi'), 'declares no forms'],
	['a key without usage', (d) => delete d.hid.keys.KeyB, 'KeyB has no HID usage'],
	['a key without keycode nor usage', (d) => delete d.hid.keys.Henkan, 'Henkan has no HID usage'],
	[
		'a page that is not a key page',
		(d) => (d.hid.keys.KeyB.page = 1),
		'KeyB: usage page 1 is not a key page.'
	],
	['usage zero', (d) => (d.hid.keys.KeyB.usage = 0), 'KeyB: usage 0 is outside page 7.'],
	['usage past a byte', (d) => (d.hid.keys.KeyB.usage = 256), 'usage 256 is outside page 7.'],
	[
		'usage past sixteen bits',
		(d) => (d.hid.keys.VolumeUp.usage = 0x10000),
		'usage 65536 is outside page 12.'
	],
	['a fractional usage', (d) => (d.hid.keys.KeyB.usage = 1.5), 'usage 1.5 is outside page 7.'],
	[
		'a negative keycode',
		(d) => (d.registry.keys.KeyB.hs = -1),
		'KeyB: keycode -1 is not a macOS keycode.'
	],
	[
		'a keycode that is text',
		(d) => (d.registry.keys.Backquote.macos_iso.hs = '10'),
		'Backquote: keycode 10 is not a macOS keycode.'
	],
	[
		'two keys sharing a usage',
		(d) => (d.hid.keys.KeyB.usage = 4),
		'KeyA and KeyB share usage 7:4.'
	],
	[
		'an alias sharing a usage',
		(d) => (d.hid.keys.KeyA.aliases = [{ page: 7, usage: 5 }]),
		'share usage 7:5.'
	],
	[
		'a malformed alias',
		(d) => (d.hid.keys.KeyA.aliases = [7]),
		'KeyA has no HID usage in hid_usages.json.'
	],
	[
		'an empty table',
		(d) => {
			d.registry.keys = {};
			d.hid = {};
		},
		'the registry yields no HID usage — refusing an empty table.'
	]
];

for (const [name, mutate, message] of REFUSALS) {
	test(`refuses ${name} and writes nothing new`, () => {
		tree.write(OUT, 'previous');
		const run = generate(mutate);
		assert.equal(run.status, 1);
		assert.ok(run.stderr.startsWith('[ERROR] '), run.stderr);
		assert.ok(run.stderr.includes(message), run.stderr);
		assert.equal(tree.read(OUT), 'previous');
	});
}
