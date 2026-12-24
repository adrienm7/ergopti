// tools/test/analyzer-comparer/settings-add.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer « Add A Layout » Card
 * DESCRIPTION:
 * Adds layouts to the mounted Comparer from a pasted text, a chosen file and a
 * drop on the card, and checks what the report says, what is kept and where.
 *
 * FEATURES & RATIONALE:
 * 1. One page for every case: a mount is the slow part.
 * 2. Refusals and losses are worded by the readers' own public messages.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { open } = require('./settings-helpers.cjs');

const THREE_ROWS = 'qwertyuiop\nasdfghjkl;\nzxcvbnm,./';
const KLC =
	'KBD\ttiny "Tiny board"\n\nSHIFTSTATE\n\n0\n1\n\nLAYOUT\n\n' +
	'10\tQ\t0\tq\tQ\n11\tW\t0\tw\tW\n12\tE\t0\te\tE\n\nENDKBD\n';
const KEYLAYOUT =
	'<?xml version="1.0" encoding="UTF-8"?>\n<keyboard group="126" id="-1" name="Mini">\n' +
	'<layouts><layout first="0" last="0" modifiers="m" mapSet="s"/></layouts>\n' +
	'<modifierMap id="m" defaultIndex="0"><keyMapSelect mapIndex="0"><modifier keys=""/>' +
	'</keyMapSelect><keyMapSelect mapIndex="1"><modifier keys="anyShift"/></keyMapSelect>' +
	'</modifierMap>\n<keyMapSet id="s"><keyMap index="0"><key code="0" output="a"/>' +
	'<key code="1" output="s"/></keyMap><keyMap index="1"><key code="0" output="A"/>' +
	'<key code="1" output="S"/></keyMap></keyMapSet>\n</keyboard>\n';

// The page under test, set once by main().
let $, choose, press, send, document, E, INFO, HOST, saved, runs, resetRuns, undoName;

const paste = () => $('la-paste');
const add = () => $('la-paste-add');
const report = () => $('la-import-report');
const imported = () => saved().imported;
const ids = () => imported().map((layout) => layout.id);
const tools = () => ({ analysis: E });
const file = (name, text) => ({
	name,
	arrayBuffer: async () => new TextEncoder().encode(text).buffer
});
const lit = () => $('la-drop').classList.contains('la-drop-active');
const transfer = (types, more) => ({ types, files: [], getData: () => '', ...(more || {}) });

/** The line under the field and whether « Add » can be pressed. */
const checkDetected = (text, yes, no, disabled) => {
	assert.equal($('la-paste-detected').textContent, text);
	assert.equal($('la-paste-detected').classList.contains('la-detected-yes'), yes);
	assert.equal($('la-paste-detected').classList.contains('la-detected-no'), no);
	assert.equal(add().disabled, disabled);
};

/** The paste field says which format its text is in. */
async function detection() {
	const FORMATS = window.LAYOUT_FORMATS;
	// ====== Add a layout: paste ======
	assert.equal($('la-import').accept, FORMATS.EXTENSIONS.map((ext) => `.${ext}`).join(','));
	checkDetected('', false, false, true);
	assert.equal(report().hidden, true);
	await choose(paste(), 'hello');
	checkDetected(
		'Format not recognised yet: paste a whole layout file, a cyanophage link or three rows of characters.',
		false,
		true,
		true
	);
	await choose(paste(), THREE_ROWS);
	checkDetected('✓ Recognised format: rows of characters', true, false, false);
	await choose(paste(), '  \n ');
	checkDetected('', false, false, true);
}

/** A refused text stays in its field, the report says why. */
async function refusedText() {
	const FORMATS = window.LAYOUT_FORMATS;
	// A refused text stays in its field; the report says why.
	const damaged = '{"keys": ';
	await choose(paste(), damaged);
	assert.equal(add().disabled, false);
	const wordsOf = (run) => {
		try {
			run();
		} catch (error) {
			const message = FORMATS.refusalMessage(error);
			return INFO.t(message.key, message.values);
		}
		throw new Error('the reader accepts it');
	};
	const failedWords = wordsOf(() => FORMATS.readText(damaged, tools()));
	await press(add());
	assert.equal(report().textContent, failedWords);
	assert.equal(report().hidden, false);
	assert.equal(report().className, 'la-import-report la-error');
	assert.equal(paste().value, damaged);
}

/** An accepted text is added, kept and ticked. */
async function pastedText() {
	await choose(paste(), THREE_ROWS);
	resetRuns();
	await press(add());
	assert.equal(paste().value, '');
	checkDetected('', false, false, true);
	assert.equal(report().textContent, 'pasted added (rows of characters).');
	assert.equal(report().className, 'la-import-report la-ok');
	assert.equal(report().hidden, false);
	assert.deepEqual(ids(), ['user_pasted']);
	assert.equal(imported()[0].origin, 'user');
	assert.equal(imported()[0].source, 'rows of characters');
	assert.ok(saved().selected.includes('user_pasted'));
	assert.equal(runs(), 1);
	assert.equal(undoName(), 'Undo: import pasted');
	assert.ok($('la-layout-list').querySelector('[data-layout="user_pasted"]'));
}

/** What could not be read is listed, eight items at most. */
async function listedLosses() {
	const FORMATS = window.LAYOUT_FORMATS;
	// Its losses are listed: eight at most, then an ellipsis.
	const wide = (extra) => `qwertyuiop-=${'[]{}()<>!?'.slice(0, extra)}\nasdfghjkl;\nzxcvbnm,./`;
	for (const [count, id] of [
		[8, 'user_pasted_2'],
		[9, 'user_pasted_3']
	]) {
		const result = FORMATS.readText(wide(count), tools());
		assert.equal(result.unmapped.length, count);
		const words = result.unmapped.slice(0, 8).map((entry) => {
			const loss = FORMATS.lossMessage(entry);
			return INFO.t(loss.key, loss.values);
		});
		await choose(paste(), wide(count));
		await press(add());
		assert.equal(
			report().textContent,
			INFO.t('layout_analysis.layouts.import_partial', {
				name: 'pasted',
				format: 'rows of characters',
				count,
				list: `${words.join(', ')}${count > 8 ? '…' : ''}`
			})
		);
		assert.match(report().textContent, new RegExp(`; ${count}.item`));
		assert.equal(ids().at(-1), id);
	}
}

/** A chosen file is read by the reader its name calls for. */
async function chosenFiles() {
	const FORMATS = window.LAYOUT_FORMATS;
	// ====== Add a layout: files ======
	const picker = $('la-import');
	const pick = async (chosen) => {
		picker.files = chosen ? [chosen] : [];
		picker.value = 'C:\\fakepath';
		await send(picker, 'change');
		assert.equal(picker.value, '');
	};
	const toml = FORMATS.toKalamineToml(
		E.layoutFromRows(FORMATS.readText(THREE_ROWS, tools()).layout)
	).text;
	for (const [name, text, shown] of [
		['board.klc', KLC, 'Tiny board'],
		['mini.keylayout', KEYLAYOUT, 'Mini'],
		['rows.toml', toml, 'pasted']
	]) {
		const count = imported().length;
		await pick(file(name, text));
		assert.equal(report().className, 'la-import-report la-ok', report().textContent);
		assert.ok(report().textContent.startsWith(`${shown} added (`), report().textContent);
		assert.equal(imported().length, count + 1);
		assert.equal(imported().at(-1).source, name);
	}
	const total = imported().length;
	const lastWords = report().textContent;
	await pick(null);
	assert.equal(report().textContent, lastWords);
	await pick({ name: 'gone.klc', arrayBuffer: () => Promise.reject(new Error('disk gone')) });
	assert.equal(report().textContent, 'This file could not be read as a layout (disk gone).');
	assert.equal(report().className, 'la-import-report la-error');
	assert.equal(imported().length, total);
}

/** The card lights up only under something it can read. */
async function dragOver() {
	// ====== Add a layout: drag and drop ======
	const dropCard = $('la-side-layouts');
	for (const data of [undefined, transfer(undefined), transfer(['text/html'])]) {
		const over = await send(dropCard, 'dragover', { dataTransfer: data });
		assert.equal(over.defaultPrevented, false);
		assert.equal(lit(), false);
	}
	for (const type of ['Files', 'text/plain', 'text/uri-list']) {
		const data = transfer(['text/html', type]);
		const over = await send(dropCard, 'dragover', { dataTransfer: data });
		assert.equal(over.defaultPrevented, true, type);
		assert.equal(data.dropEffect, 'copy');
		assert.equal(lit(), true);
		await send(dropCard, 'dragleave', { relatedTarget: $('la-drop') });
		assert.equal(lit(), true, 'still over the card');
		await send(dropCard, 'dragleave', { relatedTarget: document.body });
		assert.equal(lit(), false);
	}
}

/** Dropped files, else a dropped text, are added. */
async function dropped() {
	const dropCard = $('la-side-layouts');
	const count = imported().length;
	$('la-drop').classList.add('la-drop-active');
	const ignored = await send(dropCard, 'drop', {
		dataTransfer: transfer(['text/html'], { getData: () => THREE_ROWS })
	});
	assert.equal(ignored.defaultPrevented, false);
	assert.equal(imported().length, count);
	const dropped = await send(dropCard, 'drop', {
		dataTransfer: transfer(['Files'], {
			files: [file('one.klc', KLC), file('two.keylayout', KEYLAYOUT)],
			getData: () => THREE_ROWS
		})
	});
	assert.equal(dropped.defaultPrevented, true);
	assert.equal(lit(), false);
	assert.deepEqual(
		imported()
			.slice(count)
			.map((layout) => layout.source),
		['one.klc', 'two.keylayout']
	);
	for (const [kind, text] of [
		['text/plain', THREE_ROWS],
		['text/uri-list', THREE_ROWS]
	]) {
		const total = imported().length;
		await send(dropCard, 'drop', {
			dataTransfer: transfer([kind], {
				files: undefined,
				getData: (asked) => (asked === kind ? text : '')
			})
		});
		assert.equal(imported().length, total + 1, kind);
		assert.equal(imported().at(-1).source, 'rows of characters');
	}
	report().textContent = 'untouched';
	await send(dropCard, 'drop', { dataTransfer: transfer(['text/plain']) });
	assert.equal(report().textContent, 'untouched');
}

/** A host store keeps the layout in place of this browser. */
async function hostStore() {
	// ====== The host's layout store ======
	const stored = [];
	HOST.store = { save: async (layout) => stored.push(layout.id) };
	const local = ids();
	await choose(paste(), THREE_ROWS);
	await press(add());
	assert.equal(stored.length, 1);
	assert.deepEqual(ids(), local, 'kept by the host, not by this browser');
	assert.ok(saved().selected.includes(stored[0]));
	assert.ok($('la-layout-list').querySelector(`[data-layout="${stored[0]}"]`));
	HOST.store = { save: () => Promise.reject(Object.assign(new Error('full'), { code: 'FULL' })) };
	const listed = () => [...$('la-layout-list').querySelectorAll('input')].length;
	const [count, ticked] = [listed(), saved().selected];
	await choose(paste(), THREE_ROWS);
	await press(add());
	assert.equal(report().textContent, 'This file could not be read as a layout (FULL).');
	assert.equal(report().className, 'la-import-report la-error');
	assert.deepEqual(saved().selected, ticked);
	delete HOST.store;
	// The next layout added draws the list again: the refused one is not in it.
	await choose(paste(), THREE_ROWS);
	await press(add());
	assert.equal(listed(), count + 1, 'a layout the host did not keep is not listed');
}

async function main() {
	const opened = await open();
	({ $, choose, press, send, document, E, INFO, HOST, saved, runs, resetRuns, undoName } = opened);
	await detection();
	await refusedText();
	await pastedText();
	await listedLosses();
	await chosenFiles();
	await dragOver();
	await dropped();
	await hostStore();
	opened.restoreConsole();
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
