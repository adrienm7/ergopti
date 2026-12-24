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
const { mount, read, dom } = require('../lib/comparer-mount.cjs');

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

async function main() {
	const page = await mount();
	const { $, choose, press, settle } = page;
	const document = page.document;
	const E = read('LAYOUT_ANALYSIS');
	const INFO = window.LAYOUT_ANALYSIS_INFO;
	const FORMATS = window.LAYOUT_FORMATS;
	const HOST = window.LAYOUT_ANALYSIS_HOST;
	let runs = 0;
	page.comparer.onResults(() => runs++);
	const saved = () => page.saved();
	const undoName = () => $('la-undo').getAttribute('aria-label');
	const send = async (target, type, more) => {
		const sent = new dom.Event(type, { bubbles: true, cancelable: true, ...(more || {}) });
		(typeof target === 'string' ? $(target) : target).dispatchEvent(sent);
		await settle();
		return sent;
	};

	// ====== Add a layout: paste ======
	const paste = $('la-paste');
	const detected = $('la-paste-detected');
	const add = $('la-paste-add');
	const report = $('la-import-report');
	assert.equal($('la-import').accept, FORMATS.EXTENSIONS.map((ext) => `.${ext}`).join(','));
	const checkDetected = (text, yes, no, disabled) => {
		assert.equal(detected.textContent, text);
		assert.equal(detected.classList.contains('la-detected-yes'), yes);
		assert.equal(detected.classList.contains('la-detected-no'), no);
		assert.equal(add.disabled, disabled);
	};
	checkDetected('', false, false, true);
	assert.equal(report.hidden, true);
	await choose(paste, 'hello');
	checkDetected(
		'Format not recognised yet: paste a whole layout file, a cyanophage link or three rows of characters.',
		false,
		true,
		true
	);
	await choose(paste, THREE_ROWS);
	checkDetected('✓ Recognised format: rows of characters', true, false, false);
	await choose(paste, '  \n ');
	checkDetected('', false, false, true);

	// A refused text stays in its field; the report says why.
	const damaged = '{"keys": ';
	await choose(paste, damaged);
	assert.equal(add.disabled, false);
	const wordsOf = (run) => {
		try {
			run();
		} catch (error) {
			const message = FORMATS.refusalMessage(error);
			return INFO.t(message.key, message.values);
		}
		throw new Error('the reader accepts it');
	};
	const tools = { analysis: E };
	const failedWords = wordsOf(() => FORMATS.readText(damaged, tools));
	await press(add);
	assert.equal(report.textContent, failedWords);
	assert.equal(report.hidden, false);
	assert.equal(report.className, 'la-import-report la-error');
	assert.equal(paste.value, damaged);

	const imported = () => saved().imported;
	const ids = () => imported().map((layout) => layout.id);
	await choose(paste, THREE_ROWS);
	runs = 0;
	await press(add);
	assert.equal(paste.value, '');
	checkDetected('', false, false, true);
	assert.equal(report.textContent, 'pasted added (rows of characters).');
	assert.equal(report.className, 'la-import-report la-ok');
	assert.equal(report.hidden, false);
	assert.deepEqual(ids(), ['user_pasted']);
	assert.equal(imported()[0].origin, 'user');
	assert.equal(imported()[0].source, 'rows of characters');
	assert.ok(saved().selected.includes('user_pasted'));
	assert.equal(runs, 1);
	assert.equal(undoName(), 'Undo: import pasted');
	assert.ok($('la-layout-list').querySelector('[data-layout="user_pasted"]'));

	// Its losses are listed: eight at most, then an ellipsis.
	const wide = (extra) => `qwertyuiop-=${'[]{}()<>!?'.slice(0, extra)}\nasdfghjkl;\nzxcvbnm,./`;
	for (const [count, id] of [
		[8, 'user_pasted_2'],
		[9, 'user_pasted_3']
	]) {
		const result = FORMATS.readText(wide(count), tools);
		assert.equal(result.unmapped.length, count);
		const words = result.unmapped.slice(0, 8).map((entry) => {
			const loss = FORMATS.lossMessage(entry);
			return INFO.t(loss.key, loss.values);
		});
		await choose(paste, wide(count));
		await press(add);
		assert.equal(
			report.textContent,
			INFO.t('layout_analysis.layouts.import_partial', {
				name: 'pasted',
				format: 'rows of characters',
				count,
				list: `${words.join(', ')}${count > 8 ? '…' : ''}`
			})
		);
		assert.match(report.textContent, new RegExp(`; ${count}.item`));
		assert.equal(ids().at(-1), id);
	}

	// ====== Add a layout: files ======
	const file = (name, text) => ({
		name,
		arrayBuffer: async () => new TextEncoder().encode(text).buffer
	});
	const picker = $('la-import');
	const pick = async (chosen) => {
		picker.files = chosen ? [chosen] : [];
		picker.value = 'C:\\fakepath';
		await send(picker, 'change');
		assert.equal(picker.value, '');
	};
	const toml = FORMATS.toKalamineToml(
		E.layoutFromRows(FORMATS.readText(THREE_ROWS, tools).layout)
	).text;
	for (const [name, text, shown] of [
		['board.klc', KLC, 'Tiny board'],
		['mini.keylayout', KEYLAYOUT, 'Mini'],
		['rows.toml', toml, 'pasted']
	]) {
		const count = imported().length;
		await pick(file(name, text));
		assert.equal(report.className, 'la-import-report la-ok', report.textContent);
		assert.ok(report.textContent.startsWith(`${shown} added (`), report.textContent);
		assert.equal(imported().length, count + 1);
		assert.equal(imported().at(-1).source, name);
	}
	const count = imported().length;
	const lastWords = report.textContent;
	await pick(null);
	assert.equal(report.textContent, lastWords);
	await pick({ name: 'gone.klc', arrayBuffer: () => Promise.reject(new Error('disk gone')) });
	assert.equal(report.textContent, 'This file could not be read as a layout (disk gone).');
	assert.equal(report.className, 'la-import-report la-error');
	assert.equal(imported().length, count);

	// ====== Add a layout: drag and drop ======
	const dropCard = $('la-side-layouts');
	const lit = () => $('la-drop').classList.contains('la-drop-active');
	const transfer = (types, more) => ({
		types,
		files: [],
		getData: () => '',
		...(more || {})
	});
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
	report.textContent = 'untouched';
	await send(dropCard, 'drop', { dataTransfer: transfer(['text/plain']) });
	assert.equal(report.textContent, 'untouched');

	// ====== The host's layout store ======
	const stored = [];
	HOST.store = { save: async (layout) => stored.push(layout.id) };
	const local = ids();
	await choose(paste, THREE_ROWS);
	await press(add);
	assert.equal(stored.length, 1);
	assert.deepEqual(ids(), local, 'kept by the host, not by this browser');
	assert.ok(saved().selected.includes(stored[0]));
	assert.ok($('la-layout-list').querySelector(`[data-layout="${stored[0]}"]`));
	HOST.store = { save: () => Promise.reject(Object.assign(new Error('full'), { code: 'FULL' })) };
	await choose(paste, THREE_ROWS);
	await press(add);
	assert.equal(report.textContent, 'This file could not be read as a layout (FULL).');
	assert.equal(report.className, 'la-import-report la-error');
	delete HOST.store;
	page.restoreConsole();
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
