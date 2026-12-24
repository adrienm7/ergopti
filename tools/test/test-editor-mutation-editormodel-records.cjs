// tools/test/test-editor-mutation-editormodel-records.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Model Record Tests
 * DESCRIPTION:
 * Edits small documents through the package's own editor_model.js and checks
 * the key properties, remaps, shortcuts, tap-holds, settings and Windows records.
 *
 * FEATURES & RATIONALE:
 * 1. Whole documents are compared: a leftover empty table or a lost neighbour
 *    is a wrong result, not only a wrong cell.
 * 2. Every edit goes through `edit`, which also proves that the document given
 *    and the caller's own arrays are left as they were (undo keeps them).
 * 3. The package source, not a mount: {tools.test}/lib/layout-editor-package.cjs
 *    says why a mutation run needs it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { M, letter, source, edit, refused } = require('./lib/editor-mutation-editormodel.cjs');
const { createSuite } = require('./lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor model record tests');

// ================================================
// ================================================
// ======= 1/ Keys, remap, shortcuts, holds =======
// ================================================
// ================================================

test('the properties of a key are set and cleared', () => {
	const one = edit('setKeyProperties', source(), 'KeyA', { name: 'First', caps_lock: 'shift' });
	assert.deepEqual(one, source({ keys: { KeyA: { name: 'First', caps_lock: 'shift' } } }));
	const two = edit('setKeyProperties', one, 'KeyB', { name: 'Second' });
	assert.deepEqual(two.keys, { ...one.keys, KeyB: { name: 'Second' } });
	assert.deepEqual(edit('setKeyProperties', two, 'KeyB', null), one);
	assert.deepEqual(edit('setKeyProperties', two, 'KeyB', {}), one);
	assert.deepEqual(edit('setKeyProperties', one, 'KeyA', null), source());
	assert.deepEqual(edit('setKeyProperties', source(), 'KeyA', null), source());
});

test('a shortcut key joins the other properties of its key and leaves alone', () => {
	const named = source({ keys: { KeyA: { name: 'First' } } });
	const both = edit('setShortcutKey', named, 'KeyA', 'KeyC');
	assert.deepEqual(both, source({ keys: { KeyA: { name: 'First', shortcut_key: 'KeyC' } } }));
	assert.deepEqual(edit('setShortcutKey', both, 'KeyA', null), named);
	const alone = edit('setShortcutKey', source(), 'KeyA', 'KeyC');
	assert.deepEqual(alone, source({ keys: { KeyA: { shortcut_key: 'KeyC' } } }));
	assert.deepEqual(edit('setShortcutKey', alone, 'KeyA', null), source());
});

test('a remap is set, disabled and cleared', () => {
	const one = edit('setRemap', source(), 'Home', 'End');
	assert.deepEqual(one, source({ remap: { Home: 'End' } }));
	const two = edit('setRemap', one, 'Insert', '');
	assert.deepEqual(two, source({ remap: { Home: 'End', Insert: '' } }));
	assert.deepEqual(edit('setRemap', two, 'Insert', null), one);
	assert.deepEqual(edit('setRemap', one, 'Home', null), source());
	assert.deepEqual(edit('setRemap', source(), 'Home', null), source());
});

test('a shortcut is one chord whatever the order of its modifiers', () => {
	const send = (key, modifiers, send_key) => ({
		key,
		modifiers,
		send_key,
		send_modifiers: ['shift', 'alt']
	});
	const first = send('KeyA', ['shift', 'control'], 'KeyB');
	const other = send('KeyC', ['shift', 'control'], 'KeyB');
	const third = send('KeyA', ['shift'], 'KeyB');
	const one = edit('setShortcut', source(), first);
	assert.deepEqual(one, source({ shortcuts: [first] }), 'the order given is kept');
	const all = edit('setShortcut', edit('setShortcut', one, other), third);
	assert.deepEqual(all, source({ shortcuts: [first, other, third] }));
	const replaced = send('KeyA', ['control', 'shift'], 'KeyZ');
	assert.deepEqual(
		edit('setShortcut', all, replaced),
		source({ shortcuts: [other, third, replaced] })
	);
	assert.deepEqual(
		edit('removeShortcut', all, 'KeyA', ['control', 'shift']),
		source({ shortcuts: [other, third] })
	);
	assert.deepEqual(edit('removeShortcut', one, 'KeyA', ['shift', 'control']), source());
	assert.deepEqual(edit('removeShortcut', source(), 'KeyA', []), source());
});

// Modifiers whose names, run together, read the same: « a » + « bc » and « ab » + « c ».
const ALIKE = ['a', 'ab', 'bc', 'c'].map((id, index) => ({
	id,
	mode: 'held',
	keys: [`F${index + 1}`]
}));

test('two chords of other modifiers stay two shortcuts and two NLS functions', () => {
	let doc = source({ modifiers: ALIKE });
	for (const modifiers of [
		['a', 'bc'],
		['ab', 'c']
	]) {
		doc = edit('setShortcut', doc, {
			key: 'KeyA',
			modifiers,
			send_key: 'KeyB',
			send_modifiers: []
		});
		doc = edit('setNls', doc, { key: 'KeyA', modifiers, function: 'kana_lock' });
	}
	assert.equal(doc.shortcuts.length, 2);
	assert.equal(doc.windows.nls.length, 2);
});

test('a tap-hold is one per key', () => {
	const entry = (key, more) => ({
		key,
		tap: letter(' '),
		hold_modifier: 'shift',
		threshold_ms: 200,
		...more
	});
	const one = edit('setTapHold', source(), entry('Space'));
	assert.deepEqual(one, source({ tap_holds: [entry('Space')] }));
	const two = edit('setTapHold', one, entry('Enter'));
	assert.deepEqual(two, source({ tap_holds: [entry('Space'), entry('Enter')] }));
	assert.deepEqual(
		edit('setTapHold', two, entry('Space', { threshold_ms: 90 })),
		source({ tap_holds: [entry('Enter'), entry('Space', { threshold_ms: 90 })] })
	);
	assert.deepEqual(edit('removeTapHold', two, 'Enter'), one);
	assert.deepEqual(edit('removeTapHold', one, 'Space'), source());
	assert.deepEqual(edit('removeTapHold', source(), 'Space'), source());
});

test('the layout fields are set, an empty one removed, the name never', () => {
	const doc = edit('setLayout', source(), {
		name: 'Other',
		author: 'Someone',
		description: 'Text'
	});
	assert.deepEqual(doc.layout, {
		id: 'mine',
		name: 'Other',
		author: 'Someone',
		description: 'Text'
	});
	assert.deepEqual(edit('setLayout', doc, { author: '' }).layout, {
		id: 'mine',
		name: 'Other',
		description: 'Text'
	});
	refused(() => M.setLayout(doc, { name: '' }), 'source_invalid', 'layout.name');
	// The empty name is refused as a value, after the id before it, not as a missing field.
	const badId = source({ layout: { id: 'Bad Id', name: 'Mine' } });
	refused(() => M.setLayout(badId, { name: '' }), 'source_invalid', 'layout.id');
});

test('the keyboard and the export settings are set and cleared', () => {
	const jis = edit('setKeyboard', source(), 'jis');
	assert.deepEqual(jis, source({ physical: { base: 'iso', keyboard: 'jis' } }));
	assert.deepEqual(edit('setKeyboard', jis, ''), source());
	const one = edit('setExport', source(), 'linux', { name: 'mine' });
	assert.deepEqual(one, source({ exports: { linux: { name: 'mine' } } }));
	const two = edit('setExport', one, 'macos', { format: 'bundle' });
	assert.deepEqual(
		two,
		source({ exports: { linux: { name: 'mine' }, macos: { format: 'bundle' } } })
	);
	assert.deepEqual(edit('setExport', two, 'macos', null), one);
	assert.deepEqual(edit('setExport', one, 'linux', null), source());
	assert.deepEqual(edit('setExport', source(), 'linux', null), source());
});

test('the Windows flags are replaced, the other Windows records kept', () => {
	const flags = edit('setWindowsFlags', source(), ['kllf_altgr', 'kllf_lrm_rlm']);
	assert.deepEqual(flags, source({ windows: { flags: ['kllf_altgr', 'kllf_lrm_rlm'] } }));
	assert.deepEqual(edit('setWindowsFlags', flags, []), source());
	assert.deepEqual(edit('setWindowsFlags', source(), []), source());
	const kana = source({ windows: { kana_key: 'AltRight' } });
	const both = edit('setWindowsFlags', kana, ['kllf_altgr']);
	assert.deepEqual(both.windows, { kana_key: 'AltRight', flags: ['kllf_altgr'] });
	assert.deepEqual(edit('setWindowsFlags', both, []), kana);
});

test('an NLS function is one per chord', () => {
	const nls = (key, modifiers, name = 'kana_lock') => ({ key, modifiers, function: name });
	const first = nls('KeyA', ['shift', 'control']);
	const one = edit('setNls', source(), first);
	assert.deepEqual(one, source({ windows: { nls: [first] } }), 'the order given is kept');
	const two = edit('setNls', one, nls('KeyB', ['shift', 'control']));
	const three = edit('setNls', two, nls('KeyA', ['shift']));
	assert.deepEqual(three.windows.nls, [
		first,
		nls('KeyB', ['shift', 'control']),
		nls('KeyA', ['shift'])
	]);
	assert.deepEqual(edit('setNls', two, nls('KeyA', ['control', 'shift'], 'null')).windows.nls, [
		nls('KeyB', ['shift', 'control']),
		nls('KeyA', ['control', 'shift'], 'null')
	]);
	assert.deepEqual(edit('removeNls', two, 'KeyB', ['shift', 'control']), one);
	assert.deepEqual(edit('removeNls', one, 'KeyA', ['control', 'shift']), source());
	const flagged = edit('setWindowsFlags', one, ['kllf_altgr']);
	const flags = source({ windows: { flags: ['kllf_altgr'] } });
	assert.deepEqual(edit('removeNls', flagged, 'KeyA', ['shift', 'control']), flags);
	assert.deepEqual(edit('removeNls', flags, 'KeyA', []), flags, 'nothing to remove');
	assert.deepEqual(edit('setNls', flags, first).windows, { flags: ['kllf_altgr'], nls: [first] });
});

run();
