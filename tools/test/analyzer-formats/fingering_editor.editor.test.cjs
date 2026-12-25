// tools/test/analyzer-formats/fingering_editor.editor.test.cjs

/**
 * ==============================================================================
 * MODULE: Fingering Editor Behaviour Tests
 * DESCRIPTION:
 * What a reader gets from the editor fingering_editor.js mounts: its labelled
 * controls, the key map with each key's finger and home key, the finger, home
 * and base changes, refusals, reset with undo, export and import.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { page, tick, DATA, ENGINE, EN } = require('./fingering_editor.page.cjs');

const word = (id) => EN[`layout_analysis.fingering.${id}`];
const finger = (id) => EN[`layout_analysis.finger.${id}`];
const position = (row, column) =>
	EN['layout_analysis.heat.position'].replace('{row}', row).replace('{column}', column);
const otherFinger = (id, key) =>
	word('invalid').replace(
		'{reason}',
		EN['layout_analysis.error.home_key_other_finger']
			.replace('{finger}', finger(id))
			.replace('{key}', key)
	);
const homes = (editor) =>
	editor
		.view()
		.keys.filter((key) => key.classes.includes('la-fingering-home'))
		.map((key) => key.source)
		.sort();

// ===============================
// ======= 1/ The editor =========
// ===============================

function labelledControls() {
	const p = page();
	const e = p.editor();
	const title = e.head.children[0];
	assert.equal(e.head.className, 'la-heading');
	assert.equal(title.localName, 'h2');
	assert.equal(title.textContent, word('title'));
	assert.equal(title.id, 'la-fingering-title');
	assert.equal(e.head.children[1].dataset.info, 'fingering', 'its « i »');
	assert.equal(e.help.textContent, word('help'));
	assert.equal(e.help.className, 'la-muted');
	// Each list is inside its visible label.
	assert.equal(e.baseLabel.localName, 'label');
	assert.equal(
		e.baseLabel.textContent,
		`${word('base')}${word('base_standard')}${word('base_angle')}`
	);
	assert.equal(e.baseSelect.localName, 'select');
	assert.deepEqual(
		e.baseSelect.children.map((o) => [o.value, o.textContent]),
		[
			['standard', word('base_standard')],
			['angle', word('base_angle')]
		]
	);
	assert.equal(e.baseSelect.value, 'standard');
	assert.equal(e.baseLabel.hidden, false);
	assert.equal(e.fingerLabel.localName, 'label');
	assert.equal(e.fingerLabel.childNodes[0].textContent, `${word('finger')} `);
	assert.equal(e.fingerSelect.localName, 'select');
	assert.equal(e.homeButton.textContent, word('set_home'));
	assert.equal(e.reset.textContent, word('reset'));
	assert.equal(e.exportButton.textContent, word('export'));
	assert.equal(e.importLabel.localName, 'label');
	assert.equal(e.importLabel.className, 'la-file');
	assert.equal(e.importLabel.children[0].textContent, word('import'));
	assert.equal(e.importLabel.children[0].className, 'la-file-button');
	assert.equal(e.importInput.type, 'file');
	assert.equal(e.importInput.accept, '.json');
	for (const button of [e.homeButton, e.reset, e.exportButton]) assert.equal(button.type, 'button');
	assert.equal(e.status.getAttribute('role'), 'status');
	assert.equal(e.status.textContent, '');
	assert.equal(e.undoLine.textContent, '');
	// The classes the stylesheets lay the editor out with.
	assert.equal(e.baseLabel.className, 'la-fingering-row');
	assert.equal(e.mapBox.className, 'la-fingering-scroll');
	assert.equal(e.mapBox.firstElementChild.className, 'la-heatmap la-fingering-map');
	assert.equal(e.keyLine.className, 'la-fingering-row la-fingering-key-line');
	assert.equal(e.reset.parentNode.className, 'la-row la-fingering-actions');
	assert.equal(e.status.className, 'la-muted');
	// The board scrolls in a focusable named box.
	assert.equal(e.mapBox.localName, 'section');
	assert.equal(e.mapBox.tabIndex, 0);
	assert.equal(e.mapBox.getAttribute('aria-label'), word('title'));
	assert.equal(e.keyLine.hidden, true, 'no key picked yet');
}

// ===============================
// ======= 2/ The key map ========
// ===============================

function keyMap() {
	const p = page();
	const e = p.editor();
	const state = e.board().state();
	assert.equal(state.options.name, word('title'));
	assert.equal(state.model.name, word('title'));
	assert.equal(state.options.single, 'base');
	assert.equal(state.focusKey, undefined);
	assert.equal(e.key('KeyQ').name, `lp — ${finger('lp')}, ${position(2, 1)}`);
	assert.equal(e.key('KeyF').name, `li — ${finger('li')}, ${position(3, 5)}`);
	assert.equal(e.key('Digit6').name, `ri — ${finger('ri')}, ${position(1, 7)}`);
	assert.equal(e.key('AltRight').name, `rt — ${finger('rt')}, ${position(5, 2)}`);
	assert.equal(e.key('KeyQ').legends[0].text, 'lp', 'each key shows its finger');
	assert.equal(e.key('KeyQ').legends[0].kind, 'text');
	assert.equal(e.key('KeyQ').finger, 'pinky', 'and is coloured by it');
	assert.deepEqual(e.key('KeyT').classes, [], 'no mark on a key that is no home');
	assert.equal(e.key('Space').w, 1, 'the space bar leaves room for the modifiers');
	assert.deepEqual(homes(e), [...new Set(Object.values(DATA.model.home_keys))].sort());
	assert.equal(e.key('KeyF').name.startsWith('li'), true);
	assert.ok(
		e.view().keys.every((key) => !key.active),
		'nothing pressed'
	);
	e.press('KeyT');
	assert.equal(e.board().state().focusKey, 'KeyT');
	assert.deepEqual(
		e
			.view()
			.keys.filter((key) => key.active)
			.map((key) => key.source),
		['KeyT']
	);
}

function everyBoard() {
	// Every board: rows count from the top, whatever its column stagger, and
	// a key another one stands for is not named.
	const p = page();
	let keyboard = 'iso';
	const e = p.editor({ keyboard: () => keyboard });
	for (keyboard of Object.keys(DATA.model.keyboards)) {
		e.api.draw();
		const keys = e.view().keys;
		const rows = [...new Set(keys.map((key) => key.y))].sort((a, b) => a - b);
		assert.ok(keys.length > 30, keyboard);
		const top = keys.find((key) => key.y === rows[0]);
		const bottom = keys.find((key) => key.y === rows[rows.length - 1]);
		assert.ok(top.name.includes(', row 1, '), `${keyboard} ${top.name}`);
		// Staggered columns put one row at several heights, half a key apart at most.
		const heights = [...new Set(ENGINE.keyboard(keyboard).y)].sort((a, b) => a - b);
		let count = 0;
		let highest = Number.NEGATIVE_INFINITY;
		for (const y of heights)
			if (y - highest > 0.5) {
				count += 1;
				highest = y;
			}
		assert.ok(bottom.name.includes(`, row ${count}, `), `${keyboard} ${bottom.name}`);
		assert.equal(e.baseLabel.hidden, Boolean(DATA.model.keyboards[keyboard].board), keyboard);
	}
	// A key the new board lacks is no longer the focused one.
	keyboard = 'iso';
	e.api.draw();
	e.press('IntlBackslash');
	keyboard = 'ansi';
	e.api.draw();
	assert.equal(e.board().state().focusKey, undefined);
}

// ===============================
// ======= 3/ Editing ============
// ===============================

function editing() {
	const p = page();
	const F = p.FINGERING;
	const edits = [];
	const changed = [];
	F.onEdit((edit) => edits.push(edit));
	F.onChange((keyboard) => changed.push(keyboard));
	const e = p.editor();
	e.press('KeyT');
	assert.equal(e.keyLine.hidden, false);
	assert.equal(e.keyName.textContent, 'KeyT');
	assert.deepEqual(
		e.fingerSelect.children.map((o) => [o.value, o.textContent]),
		DATA.model.fingers.map((id) => [id, finger(id)])
	);
	assert.equal(e.fingerSelect.value, 'li');
	assert.equal(e.homeButton.disabled, false);

	e.choose(e.fingerSelect, 'ri');
	assert.deepEqual(F.current('iso'), {
		id: 'custom',
		name: '',
		base: undefined,
		fingers: { KeyT: 'ri' },
		home: {}
	});
	assert.deepEqual(changed, ['iso']);
	assert.equal(edits.length, 1);
	assert.equal(edits[0].before, null);
	assert.deepEqual(edits[0].after.profiles.iso.fingers, { KeyT: 'ri' });
	assert.equal(e.key('KeyT').legends[0].text, 'ri', 'the map follows');
	assert.equal(e.fingerSelect.value, 'ri');
	assert.equal(e.status.textContent, word('custom'));
	assert.equal(e.status.className, 'la-muted');
	assert.equal(p.kept().profiles.iso.fingers.KeyT, 'ri');

	// The same choice again changes nothing for the undo history.
	e.choose(e.fingerSelect, 'ri');
	assert.equal(edits.length, 1);

	e.homeButton.click();
	assert.deepEqual(F.current('iso').home, { ri: 'KeyT' });
	assert.equal(e.homeButton.disabled, true);
	assert.ok(homes(e).includes('KeyT'));
	assert.ok(!homes(e).includes('KeyJ'));
	assert.equal(edits.length, 2);
	assert.deepEqual(edits[1].before, edits[0].after);
	e.press('KeyJ');
	assert.equal(e.homeButton.disabled, false);

	// A change the keyboard refuses is said, and nothing of it is kept.
	e.press('KeyF');
	assert.equal(e.homeButton.disabled, true, 'already the home key');
	const before = F.snapshot();
	e.choose(e.fingerSelect, 'lp');
	assert.equal(e.status.textContent, otherFinger('li', 'KeyF'));
	assert.equal(e.status.className, 'la-error');
	assert.deepEqual(F.snapshot(), before);
	assert.equal(edits.length, 2);
	e.press('KeyG');
	assert.equal(e.status.textContent, otherFinger('li', 'KeyF'), 'a redraw keeps the reason');
	e.choose(e.baseSelect, 'angle');
	assert.equal(e.status.className, 'la-muted', 'a change that passes clears it');
	assert.equal(e.status.textContent, word('custom'));
	assert.equal(F.current('iso').base, 'angle');
	assert.equal(e.baseSelect.value, 'angle');
	assert.deepEqual(F.current('iso').fingers, { KeyT: 'ri' }, 'the rest stays');
	assert.equal(e.key('KeyZ').legends[0].text, DATA.model.fingerings.angle.KeyZ);
}

function namedKeyboard() {
	// The editor works on the page's keyboard only.
	const p = page();
	const e = p.editor({ keyboard: () => 'ansi' });
	e.press('KeyT');
	e.choose(e.fingerSelect, 'ri');
	assert.equal(p.FINGERING.current('iso'), null);
	assert.equal(p.FINGERING.current('ansi').fingers.KeyT, 'ri');
	const plain = p.editor({});
	assert.equal(plain.status.textContent, '', 'no keyboard named: the ISO board');
}

function languageChange() {
	// The page's new language is drawn.
	const p = page();
	const e = p.editor();
	p.window._i18n_strings['layout_analysis.fingering.title'] = 'Doigté';
	p.document.dispatchEvent({ type: 'i18n:applied' });
	assert.equal(e.head.children[0].textContent, 'Doigté');
}

// ===============================
// ======= 4/ Reset ==============
// ===============================

function resetAndUndo() {
	const p = page();
	const F = p.FINGERING;
	let keyboard = 'iso';
	const e = p.editor({ keyboard: () => keyboard });
	e.reset.click();
	assert.equal(e.undoLine.textContent, '', 'nothing to restore');
	e.press('KeyT');
	e.choose(e.fingerSelect, 'ri');
	e.reset.click();
	assert.equal(F.current('iso'), null);
	assert.equal(p.kept(), null, 'the reset is kept too');
	assert.equal(e.status.textContent, '');
	assert.ok(
		e.undoLine.textContent.startsWith(
			EN['layout_analysis.undo.restored'].replace('{name}', word('title'))
		)
	);
	// A second reset has nothing to put back.
	e.reset.click();
	assert.equal(e.undoLine.textContent, '');

	e.choose(e.fingerSelect, 'ri');
	e.reset.click();
	keyboard = 'ansi';
	e.undo();
	assert.equal(F.current('iso').fingers.KeyT, 'ri', 'the board that was reset');
	assert.equal(F.current('ansi'), null);
	assert.equal(p.document.activeElement, e.reset);
	assert.equal(p.kept().profiles.iso.fingers.KeyT, 'ri');
}

// ===============================
// ======= 5/ Files ==============
// ===============================

async function exportAndImport() {
	const p = page();
	let keyboard = 'ansi';
	const e = p.editor({ keyboard: () => keyboard });
	const links = [];
	p.document.body.addEventListener('click', (event) => {
		if (event.target.localName === 'a')
			links.push({
				href: event.target.href,
				download: event.target.download,
				inPage: event.target.isConnected
			});
	});
	const exported = async () => {
		e.exportButton.click();
		const { blob } = p.downloads[p.downloads.length - 1];
		assert.equal(blob.type, 'application/json');
		return blob.text();
	};
	assert.equal(await exported(), '{\n\t"id": "custom",\n\t"fingers": {},\n\t"home": {}\n}');
	assert.deepEqual(links, [
		{ href: 'blob:1', download: 'ergopti-fingering-ansi.json', inPage: true }
	]);
	assert.equal(p.document.querySelectorAll('a').length, 0, 'the link goes');
	e.press('KeyT');
	e.choose(e.fingerSelect, 'ri');
	keyboard = 'iso';
	e.api.draw();
	assert.equal(await exported(), '{\n\t"id": "custom",\n\t"fingers": {},\n\t"home": {}\n}');
	keyboard = 'ansi';
	assert.deepEqual(JSON.parse(await exported()).fingers, { KeyT: 'ri' });

	// Import: the file becomes this keyboard's profile.
	const load = async (files) => {
		e.importInput.files = files;
		e.importInput.value = 'C:\\file.json';
		e.importInput.fire('change');
		await tick();
		assert.equal(e.importInput.value, '', 'the same file can be picked again');
	};
	const file = (text) => [{ text: () => Promise.resolve(text) }];
	await load(file(JSON.stringify({ fingers: { KeyY: 'li' } })));
	assert.deepEqual(p.FINGERING.current('ansi').fingers, { KeyY: 'li' });
	assert.deepEqual(p.kept().profiles.ansi.fingers, { KeyY: 'li' }, 'an import is kept');
	assert.equal(e.status.textContent, word('custom'));
	const before = p.FINGERING.snapshot();
	await load([]);
	await load(null);
	assert.equal(e.status.textContent, word('custom'));
	await load(file('not json'));
	assert.equal(
		e.status.textContent,
		word('invalid').replace('{reason}', EN['layout_analysis.error.not_json'])
	);
	assert.equal(e.status.className, 'la-error');
	await load(file(JSON.stringify({ fingers: { KeyY: 'toe' } })));
	assert.equal(
		e.status.textContent,
		word('invalid').replace(
			'{reason}',
			EN['layout_analysis.error.fingering_unknown_finger'].replace('{finger}', 'toe')
		)
	);
	assert.deepEqual(p.FINGERING.snapshot(), before, 'a refused file changes nothing');
}

function withoutDocument() {
	// A script gate without a document loads the API.
	const { load } = require('./load.cjs');
	const F = load('fingering_editor.js', 'LAYOUT_ANALYSIS_FINGERING', {
		window: {
			LAYOUT_ANALYSIS: ENGINE,
			LAYOUT_ANALYSIS_DATA: DATA,
			LAYOUT_ANALYSIS_INFO: { t: (key) => key }
		}
	});
	assert.equal(F.current('iso'), null);
}

module.exports = async () => {
	labelledControls();
	keyMap();
	everyBoard();
	editing();
	namedKeyboard();
	languageChange();
	resetAndUndo();
	await exportAndImport();
	withoutDocument();
};
