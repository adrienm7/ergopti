// tools/test/test-hotstring-editor-trigger-sort.cjs

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor Trigger Sort
 * DESCRIPTION:
 * The personal hotstring editor sorts a category's entries after an edit and a
 * bulk move (compareTriggers in _shared/ui/hotstring_editor/script.js). It
 * compared raw code units, so « été » sorted after « zèbre » and « œuvre »
 * after every plain letter. It now sorts as French reads, the order the
 * shipped catalogue keeps through tools/format_toml.py: an accented letter
 * with its base letter, a ligature as its two letters, and a fixed order
 * between two keys that differ only by an accent.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const SCRIPT = path.resolve(
	__dirname,
	'../../apps/ergoptia/src/_shared/ui/hotstring_editor/entry_form.js'
);

const source = fs.readFileSync(SCRIPT, 'utf8');
const start = source.indexOf('const TRIGGER_COLLATOR');
const end = source.indexOf('function saveEntry(');
assert.ok(start > 0 && end > start, 'the editor script keeps its collator before saveEntry');
const sortSource = source.slice(start, end);
assert.ok(sortSource.includes('function compareTriggers('), 'the slice holds compareTriggers');

const context = vm.createContext({ Intl });
vm.runInContext(`${sortSource}\nthis.compareTriggers = compareTriggers;`, context, {
	filename: SCRIPT
});
const sorted = (triggers) =>
	triggers
		.map((trigger) => ({ trigger }))
		.sort(context.compareTriggers)
		.map((entry) => entry.trigger);

// The original bug: an accented first letter sorted after « z ».
assert.deepStrictEqual(sorted(['zèbre', 'été', 'abeille']), ['abeille', 'été', 'zèbre']);
// An accented letter sorts with its base letter inside a word too.
assert.deepStrictEqual(sorted(['fête', 'fez', 'fete', 'feu']), ['fete', 'fête', 'feu', 'fez']);
// A ligature reads as its two letters.
assert.deepStrictEqual(sorted(['cœur', 'col', 'coeur', 'cobra']), [
	'cobra',
	'coeur',
	'cœur',
	'col'
]);
// Keys equal under the collation keep one fixed order whatever the input order.
assert.deepStrictEqual(sorted(['é', 'e']), ['e', 'é']);
assert.deepStrictEqual(sorted(['e', 'é']), ['e', 'é']);
// Punctuation and the magic key still do not decide the order.
assert.deepStrictEqual(sorted(['éco★', 'eco★', 'b★', 'z★']), ['b★', 'eco★', 'éco★', 'z★']);

console.log('[OK] the personal hotstring editor sorts triggers in French collation.');
