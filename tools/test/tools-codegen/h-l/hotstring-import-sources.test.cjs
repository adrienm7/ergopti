// tools/test/tools-codegen/h-l/hotstring-import-sources.test.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Sources Codegen Behaviour
 * DESCRIPTION:
 * The import readers load three committed scripts. The generator has no export,
 * so each test runs it in a throwaway tree on a fixture catalogue, evaluates the
 * scripts it wrote, and breaks one catalogue rule at a time.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { REPO, sandbox } = require('../helpers/script-tree-lua.cjs');
const products = require('../../../lib/product/products.cjs');

const SCRIPT = 'hotstrings/codegen-hotstring-import-sources.cjs';
const SHARED = repoPath('{ergoptia.shared}');
const SOURCE = `${repoPath('{hotstrings.catalog}')}/common/import_sources.json`;
const OUT = `${SHARED}/ui/_generated`;
const SOURCES_JS = `${OUT}/hotstring_import_sources.js`;
const REMAP_JS = `${OUT}/remap_import_catalog.js`;
const WORDS_JS = `${OUT}/hotstring_import_words.js`;

const catalogue = () => ({
	version: 1,
	advice: { languages: ['fr', 'en'], common_word_min_zipf10: 50, extra: 'kept' },
	sources: [
		{ id: 'own_1', name: '{@app}', kind: 'hotstrings', extensions: ['.toml'] },
		{
			id: 'other',
			name: 'Other </tool>',
			kind: 'shortcuts',
			extensions: ['.json'],
			same_file_as: 'own_1',
			locations: {
				windows: [{ base: 'appdata', segments: ['Tool', 'conf*'] }],
				macos: [{ base: 'home', segments: ['Tool', '*'] }],
				linux: [{ base: 'home', segments: ['only'] }]
			}
		}
	]
});

const TAP_HOLD = `
[[tap_hold.catalog.keys]]
id = "capslock"
[[tap_hold.catalog.keys]]
id = "tab"
[tap_hold.hold_picker]
modifiers = ["ctrl"]
layers = ["nav"]
`;
const ACTIONS = `
[sg_actions.zoom]
label = "z"
[sg_actions._meta]
label = "hidden"
[sg_actions.copy]
label = "c"
`;
const DICTIONARIES = {
	fr: '@other\n90\tignored\n@frequent\n50\tLe  la\n49\ttoorare\n\n@rare\n80\tnever\n',
	en: '80\tbefore\n@frequent  \n70\tThe le\n'
};

function run(t, { source = catalogue(), tapHold = TAP_HOLD, actions = ACTIONS, words } = {}) {
	const dictionaries = words || DICTIONARIES;
	const box = sandbox(t, [SCRIPT], {
		[SOURCE]: JSON.stringify(source),
		[`${SHARED}/ui/vendor/smol-toml.js`]: fs.readFileSync(
			path.join(REPO, SHARED, 'ui/vendor/smol-toml.js')
		),
		[`${SHARED}/tap_hold/data/defaults.toml`]: tapHold,
		[`${SHARED}/shortcuts/data/actions/actions.toml`]: actions,
		[`${SHARED}/dictionary/data/dictionaries/fr.txt`]: dictionaries.fr,
		[`${SHARED}/dictionary/data/dictionaries/en.txt`]: dictionaries.en,
		[`${SHARED}/hotstrings/data/magic_key.json`]: '{"marker":"★"}',
		[`${OUT}/.keep`]: ''
	});
	return { box, result: box.run(SCRIPT) };
}

/** Evaluates a generated classic script and returns one of its constants. */
const constant = (box, file, name) =>
	JSON.parse(vm.runInNewContext(`${box.read(file)}\nJSON.stringify(${name})`, {}));

// ===================================
// ===================================
// ======= 1/ Generated scripts ======
// ===================================
// ===================================

test('the catalogue script carries every row, with the app under its own name', (t) => {
	const { box, result } = run(t);
	assert.equal(result.status, 0, result.stderr);
	assert.match(result.stdout, /^\[OK\]/);
	const expected = catalogue();
	expected.sources[0].name = products.name('app', 'display');
	assert.deepEqual(constant(box, SOURCES_JS, 'HOTSTRING_IMPORT_SOURCES'), expected);
	assert.equal(
		box.read(SOURCES_JS).split('\n')[0],
		'// _shared/ui/_generated/hotstring_import_sources.js'
	);
});

test('the remap catalogue lists keys, holds and public actions in sorted order', (t) => {
	const { box } = run(t);
	assert.deepEqual(constant(box, REMAP_JS, 'REMAP_IMPORT_CATALOG'), {
		keys: ['capslock', 'tab'],
		modifiers: ['ctrl'],
		layers: ['nav'],
		actions: ['copy', 'zoom']
	});
});

test('common words come from the frequent sections at or above the threshold', (t) => {
	const { box } = run(t);
	assert.deepEqual(constant(box, WORDS_JS, 'HOTSTRING_IMPORT_WORDS'), {
		settings: {
			magic_key: '★',
			languages: ['fr', 'en'],
			common_word_min_zipf10: 50,
			extra: 'kept'
		},
		words: ['la', 'le', 'the']
	});
});

// ===================================
// ===================================
// ======= 2/ Refusals ===============
// ===================================
// ===================================

const refused = (t, options, reason, label) => {
	const { box, result } = run(t, options);
	assert.notEqual(result.status, 0, label);
	assert.match(result.stderr, reason, label);
	return box;
};

test('a catalogue row the readers could not use stops the build before writing', (t) => {
	const row = (edit) => {
		const source = catalogue();
		edit(source.sources[1], source);
		return source;
	};
	const location = (segments, base = 'home') =>
		row((r) => (r.locations = { linux: [{ base, segments }] }));
	const star = /other has a \* outside the end of a last segment/;
	const shape = /other has a location without base or segments/;
	const table = [
		[row((r, s) => (s.version = 2)), /version 1 expected/],
		[row((r) => delete r.id), /bad id undefined/],
		[row((r) => (r.id = 'Other')), /bad id Other/],
		[row((r) => (r.id = 'a-b')), /bad id a-b/],
		[row((r) => (r.id = 'own_1')), /own_1 is listed twice/],
		[row((r) => delete r.name), /other has no name/],
		[row((r) => (r.name = '')), /other has no name/],
		[row((r) => (r.name = 3)), /other has no name/],
		[row((r) => (r.kind = 'macros')), /other has kind macros/],
		[row((r) => delete r.extensions), /other lists no extension/],
		[row((r) => (r.extensions = [])), /other lists no extension/],
		[row((r) => (r.extensions = '.json')), /other lists no extension/],
		[row((r) => (r.same_file_as = 'absent')), /other shares a file with no reader/],
		[row((r) => (r.same_file_as = 'other')), /other shares a file with no reader/],
		[row((r) => (r.locations = { ios: [] })), /other names OS ios/],
		[location(['a'], 4), shape],
		[location('a'), shape],
		[location([]), shape],
		[location(['conf*']), star],
		[location(['dir*', 'a']), star],
		[location(['dir', '*a']), star],
		[location(['dir', 'a**']), star],
		[location(['d*', 'a*']), star]
	];
	for (const [source, reason] of table) {
		const box = refused(t, { source }, reason, String(reason));
		assert.equal(box.exists(SOURCES_JS), false);
	}
});

test('an empty remap list or an empty word list stops the build', (t) => {
	const empty = [
		[{ tapHold: TAP_HOLD.replace('["ctrl"]', '[]') }, /remap catalogue: modifiers is empty/],
		[{ tapHold: TAP_HOLD.replace('["nav"]', '"nav"') }, /remap catalogue: layers is empty/],
		[
			{
				tapHold:
					'[tap_hold.catalog]\nkeys = []\n[tap_hold.hold_picker]\nmodifiers=["a"]\nlayers=["b"]\n'
			},
			/remap catalogue: keys is empty/
		],
		[{ actions: '[sg_actions._meta]\n' }, /remap catalogue: actions is empty/],
		[{ words: { fr: '@frequent\n10\trare\n', en: '90\tloose\n' } }, /no common word read/]
	];
	for (const [options, reason] of empty) refused(t, options, reason, String(reason));
});
