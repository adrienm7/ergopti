// tools/test/tools-codegen/h-l/keycode-data.test.cjs

/**
 * ==============================================================================
 * MODULE: Keycode Data JS Codegen Behaviour Tests
 * DESCRIPTION:
 * A copy of the generator runs over fixture JSON: the globals the typing
 * dashboard receives, and every refusal of a malformed source.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-keycode-data-js.cjs`;
const DATA = `${repoPath('{ergoptia.shared}')}/layouts/data/keycodes`;
const OUTPUT = `${repoPath('{metrics}')}/_generated/web/metrics_typing/keycode_data.js`;

const KEYS = [
	{ kc: 0, finger: 'left_pinky', home: true, hand: 'left', azerty: 'q' },
	{ kc: 12, finger: 'left_ring', home: false },
	{ kc: 7, finger: 'right_index' }
];
const MEDIA_IDS = [
	'media.play_pause',
	'media.next_track',
	'media.previous_track',
	'media.brightness_up',
	'media.brightness_down'
];
const media = () => ({
	schema_version: 1,
	keys: MEDIA_IDS.map((id) => ({ id, label_key: 'sg_actions.some_label', extra: 'dropped' }))
});

function generate(t, azerty = { keys: KEYS }, mediaKeys = media()) {
	const tree = makeTree(t, [SCRIPT]);
	tree.write(`${DATA}/azerty.json`, JSON.stringify(azerty));
	tree.write(`${DATA}/metrics_media_keys.json`, JSON.stringify(mediaKeys));
	return { tree, run: tree.run(SCRIPT) };
}

const EXPECTED = [
	'// common/ui/metrics_typing/_generated/keycode_data.js',
	'',
	'// ==========================================',
	'// AUTO-GENERATED — do not edit manually',
	`// Source: ${DATA}/azerty.json`,
	'// Run: npm run codegen:keycode-data:js',
	'// ==========================================',
	'',
	'// Single source of truth for keycode -> finger / home assignments (DC-1).',
	'// Loaded via a <script> tag placed before state.js, which reads this global.',
	'const KEYCODE_DATA = [',
	"\t{ kc: 0, finger: 'left_pinky', home: true },",
	"\t{ kc: 12, finger: 'left_ring' },",
	"\t{ kc: 7, finger: 'right_index' },",
	'];',
	'',
	`// Semantic media labels from ${DATA}/metrics_media_keys.json; no keyboard positions.`,
	'const METRICS_MEDIA_KEYS = Object.freeze([',
	...MEDIA_IDS.map((id) => `\tObject.freeze({"id":"${id}","label_key":"sg_actions.some_label"}),`),
	']);'
].join('\n');

test('writes only kc, finger and home, then the five frozen media labels', (t) => {
	const { tree, run } = generate(t);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(tree.read(OUTPUT), EXPECTED);
	assert.equal(
		run.stdout,
		'codegen:keycode-data:js — generating keycode data JS adapter…\n' +
			`  Written: ${OUTPUT} (3 key(s))\n` +
			'codegen:keycode-data:js — done.\n'
	);
});

test('a classic script reading the file finds both tables', (t) => {
	const { tree } = generate(t);
	const context = vm.createContext({});
	vm.runInContext(tree.read(OUTPUT), context);
	assert.equal(vm.runInContext('KEYCODE_DATA.length', context), 3);
	assert.equal(vm.runInContext('Object.isFrozen(METRICS_MEDIA_KEYS)', context), true);
	assert.equal(vm.runInContext('METRICS_MEDIA_KEYS.every(Object.isFrozen)', context), true);
});

test('line ends in the output are bare LF', (t) => {
	const { tree } = generate(t, { keys: [{ kc: 1, finger: 'a\r\nb\r\nc\rd' }] });
	assert.ok(tree.read(OUTPUT).includes("\t{ kc: 1, finger: 'a\nb\nc\nd' },\n"));
	assert.ok(!tree.read(OUTPUT).includes('\r'));
});

/** Runs a refused input and checks nothing was written. */
function refuses(t, message, azerty, mediaKeys) {
	const { tree, run } = generate(t, azerty, mediaKeys);
	assert.equal(run.status, 1);
	assert.ok(run.stderr.includes(message), run.stderr);
	assert.ok(!tree.exists(OUTPUT));
}

for (const azerty of [{}, { keys: [] }, { keys: {} }, { keys: 'abc' }])
	test(`refuses azerty.json ${JSON.stringify(azerty)}`, (t) => {
		refuses(
			t,
			`${DATA}/azerty.json must decode to an object with a non-empty "keys" array`,
			azerty
		);
	});

for (const bad of [
	{ finger: 'x' },
	{ kc: '1', finger: 'x' },
	{ kc: 1 },
	{ kc: 1, finger: '' },
	{ kc: 1, finger: 2 }
])
	test(`refuses the key entry ${JSON.stringify(bad)}`, (t) => {
		refuses(
			t,
			`has a "keys" entry missing a numeric "kc" or non-empty "finger": ${JSON.stringify(bad)}`,
			{ keys: [KEYS[0], bad] }
		);
	});

const changed = (mutate) => {
	const data = media();
	mutate(data);
	return data;
};

for (const [title, data] of [
	['another schema version', changed((d) => (d.schema_version = 2))],
	['no key list', changed((d) => delete d.keys)],
	['a key list that is not a list', changed((d) => (d.keys = 'abcde'))],
	['four records', changed((d) => d.keys.pop())],
	['six records', changed((d) => d.keys.push(d.keys[0]))]
])
	test(`refuses media labels with ${title}`, (t) => {
		refuses(
			t,
			`${DATA}/metrics_media_keys.json must contain the reviewed five media records`,
			undefined,
			data
		);
	});

for (const [title, mutate] of [
	['an unreviewed id', (d) => (d.keys[4].id = 'media.mute')],
	['a repeated id', (d) => (d.keys[4].id = d.keys[0].id)],
	['a label that is not text', (d) => (d.keys[4].label_key = ['sg_actions.ab'])],
	['a label outside sg_actions', (d) => (d.keys[4].label_key = 'other.ab')],
	['a label with a prefix', (d) => (d.keys[4].label_key = 'x.sg_actions.ab')],
	['a label with a suffix', (d) => (d.keys[4].label_key = "sg_actions.ab'")],
	['a one-letter label', (d) => (d.keys[4].label_key = 'sg_actions.a')],
	['a label without the dot', (d) => (d.keys[4].label_key = 'sg_actionsXab')]
])
	test(`refuses a media record with ${title}`, (t) => {
		refuses(
			t,
			`${DATA}/metrics_media_keys.json has an invalid or duplicate media label record`,
			undefined,
			changed(mutate)
		);
	});
