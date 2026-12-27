// tools/test/test-mutation-small-dialogs-keep-awake-view.cjs

/**
 * ==============================================================================
 * MODULE: Anti-Sleep Library Display And Host Tests
 * DESCRIPTION:
 * What the library draws for the presets and the targets of the document, what
 * the status line says after each answer of the host, and how a document that
 * cannot be drawn is refused without losing the shown one.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fx = require('./support/small-dialogs-keep-awake.cjs');

const P = fx.PREFIX;

/** A picture of an element: tag, what a user or style sheet sees, children. */
function picture(el) {
	if (el.tagName === '#TEXT') return el.textContent;
	const facts = {};
	for (const name of ['className', 'type', 'min', 'max', 'step', 'value', 'alt', 'src'])
		if (el[name] !== undefined && el[name] !== '') facts[name] = el[name];
	if (el.type === 'checkbox') facts.checked = el.checked;
	return [el.tagName, facts, el.children.length ? el.children.map(picture) : el.textContent];
}

test('the page says ready, and the host fills the static texts and the window title', () => {
	const page = fx.open(null);
	assert.deepEqual(page.messages, [{ action: 'ready' }]);
	const heading = page.document.statics.find(
		(el) => el.getAttribute('data-i18n') === P + 'heading'
	);
	const nav = page.document.statics.find((el) => el.getAttribute('data-i18n-aria-label') !== null);
	const unknown = page.document.statics.find((el) => el.getAttribute('data-i18n') === P + 'new');
	unknown.textContent = 'kept';
	page.context.initData({ strings: fx.STRINGS, doc: fx.makeDoc() });
	assert.equal(heading.textContent, '<heading>');
	assert.equal(nav.getAttribute('aria-label'), '<toolbar>');
	assert.equal(page.document.title, '<window_title>');
	assert.equal(unknown.textContent, 'kept', 'a key without a string keeps the page text');
	const title = page.document.statics.find((el) => el.tagName === 'TITLE');
	assert.equal(title.textContent, '', 'the title is set on the document, not in its element');
	assert.equal(page.regions, 1, 'the named regions are told once the names are there');
});

test('a page sent no strings names things by their key', () => {
	const page = fx.open({ strings: undefined });
	assert.equal(fx.presetButtons(page)[0].textContent, 'First — ' + P + 'active');
});

test('the list shows every preset, marks the one in use and the one being edited', () => {
	const page = fx.open();
	const seen = () =>
		fx
			.presetButtons(page)
			.map((b) => [b.type, b.className, b.textContent, b.getAttribute('aria-pressed')]);
	assert.deepEqual(seen(), [
		['button', 'preset', 'First — in use', 'true'],
		['button', 'preset', '<heading>', 'false']
	]);
	fx.select(page, 1);
	assert.deepEqual(
		seen().map((row) => row[3]),
		['false', 'true']
	);
});

test('the lists hold one item per entry and nothing else', () => {
	const doc = fx.makeDoc();
	doc.presets[1].images = [{ id: 'img_1', file: 'a.png' }];
	const page = fx.open({ doc });
	fx.select(page, 1);
	assert.equal(page.el('images-empty').hidden, true, 'one picture is not an empty list');
	for (const id of ['preset-list', 'images', 'texts']) {
		const list = page.el(id);
		assert.ok(
			list.children.every((item) => item.tagName === 'LI'),
			id
		);
		assert.equal(list.textContent, list.children.map((item) => item.textContent).join(''), id);
	}
	assert.equal(page.el('preset-list').children[0].children[0].tagName, 'BUTTON');
});

test('the editor shows the selected preset, its switches and the applications of this system', () => {
	const page = fx.open();
	assert.equal(page.el('editor').hidden, false);
	assert.equal(page.el('editor-heading').textContent, 'First');
	assert.equal(page.el('input-name').value, 'First');
	assert.equal(page.el('btn-activate').disabled, true, 'already in use');
	assert.equal(page.el('switch-keep-awake').checked, true);
	assert.equal(page.el('switch-auto-click').checked, false);
	assert.equal(page.el('input-apps').value, 'one\ntwo');
	fx.select(page, 1);
	assert.equal(page.el('editor-heading').textContent, '<heading>');
	assert.equal(page.el('btn-activate').disabled, false);
	assert.equal(page.el('switch-keep-awake').checked, false);
	assert.equal(page.el('switch-auto-click').checked, true);
	assert.equal(page.el('input-apps').value, '');
});

test('the applications follow the system the host names, and linux without one', () => {
	assert.equal(fx.open({ os: 'macos' }).el('input-apps').value, 'Mac app');
	assert.equal(fx.open({ os: undefined }).el('input-apps').value, 'one\ntwo');
});

test('switches only tick on a true value', () => {
	const doc = fx.makeDoc();
	doc.presets[0].keep_awake = 1;
	doc.presets[0].auto_click = 'yes';
	const page = fx.open({ doc });
	assert.equal(page.el('switch-keep-awake').checked, false);
	assert.equal(page.el('switch-auto-click').checked, false);
});

test('the image targets are drawn with their thumbnail, switch, threshold and removal', () => {
	const page = fx.open({ thumbnails: { 'a.png': 'QUJD' } });
	assert.equal(page.el('images-empty').hidden, false);
	assert.equal(page.el('texts-empty').hidden, false);
	fx.select(page, 1);
	assert.equal(page.el('images-empty').hidden, true);
	assert.equal(page.el('texts-empty').hidden, true);
	const threshold = (value) => [
		'LABEL',
		{ className: 'number' },
		['<threshold> ', ['INPUT', { type: 'number', min: '0.5', max: '1', step: '0.01', value }, '']]
	];
	const enabled = (checked) => [
		'LABEL',
		{ className: 'check' },
		[['INPUT', { type: 'checkbox', checked }, ''], ' <enabled>']
	];
	const remove = ['BUTTON', { type: 'button' }, '<remove>'];
	assert.deepEqual(page.el('images').children.map(picture), [
		[
			'LI',
			{ className: 'target' },
			[
				['IMG', { alt: 'picture img_1', src: 'data:image/png;base64,QUJD' }, ''],
				enabled(true),
				threshold('0.8'),
				remove
			]
		],
		[
			'LI',
			{ className: 'target' },
			[['IMG', { alt: 'picture img_2' }, ''], enabled(false), threshold('0.92'), remove]
		]
	]);
	assert.deepEqual(page.el('texts').children.map(picture), [
		[
			'LI',
			{ className: 'target' },
			[
				['P', { className: 'variants' }, 'Yes · Oui'],
				enabled(false),
				[
					'LABEL',
					{ className: 'number' },
					[
						'<max_distance> ',
						['INPUT', { type: 'number', min: '0', max: '3', step: '1', value: '2' }, '']
					]
				],
				remove
			]
		]
	]);
	fx.select(page, 0);
	assert.equal(page.el('images').children.length, 0);
	assert.equal(page.el('texts').children.length, 0);
});

test('the threshold bounds the host sends replace the defaults one by one', () => {
	const page = fx.open({ defaults: { threshold: 0.7, threshold_min: 0.2 } });
	fx.select(page, 1);
	const input = page.el('images').children[1].children[2].children[1];
	assert.deepEqual([input.value, input.min, input.max], ['0.7', '0.2', '1']);
});

test('without the preset in use, the first one is edited; deleting is refused on the last', () => {
	const doc = fx.makeDoc();
	doc.active = '';
	const page = fx.open({ doc });
	assert.equal(page.el('editor-heading').textContent, 'First');
	assert.equal(page.el('btn-delete').disabled, false);
	page.context.onDoc({ doc: { active: '', presets: [doc.presets[1]] } });
	assert.equal(page.el('editor-heading').textContent, '<heading>');
	assert.equal(page.el('btn-delete').disabled, true);
});

test('an empty document hides the editor and posts nothing more', () => {
	const page = fx.open({ doc: { active: '', presets: [] } });
	assert.equal(page.el('editor').hidden, true);
	assert.equal(page.el('btn-delete').disabled, true);
	assert.equal(page.el('preset-list').children.length, 0);
});

test('a later document keeps the edited preset and the thumbnails unless new ones come', () => {
	const page = fx.open({ thumbnails: { 'a.png': 'QUJD' } });
	fx.select(page, 1);
	const src = () => page.el('images').children[0].children[0].src;
	page.context.onDoc({ doc: fx.makeDoc() });
	assert.equal(page.el('editor-heading').textContent, '<heading>');
	assert.equal(src(), 'data:image/png;base64,QUJD');
	page.context.onDoc({ doc: fx.makeDoc(), thumbnails: { 'a.png': 'WFla' } });
	assert.equal(src(), 'data:image/png;base64,WFla');
});

test('the answer of an edit is told: saved, refused with its sentence, or nothing', () => {
	const page = fx.open();
	page.context.onDoc({ doc: fx.makeDoc() });
	assert.deepEqual(fx.status(page), ['', false]);
	page.context.onDoc({ doc: fx.makeDoc(), ok: true });
	assert.deepEqual(fx.status(page), ['<saved>', false]);
	page.context.onDoc({ doc: fx.makeDoc(), ok: false, reason: 'duplicate' });
	assert.deepEqual(fx.status(page), ['refused: <reason.duplicate>', true]);
	assert.deepEqual(page.errors, []);
	page.context.onFailure({ reason: 'strange_code' });
	assert.deepEqual(fx.status(page), ['refused: <reason.other>', true]);
	assert.deepEqual(page.errors, ['keep-awake library refusal without a sentence: strange_code']);
});

test('the image capture tells success and failure, and says nothing when canceled', () => {
	const page = fx.open();
	page.context.onImage({ ok: true });
	assert.deepEqual(fx.status(page), ['<image_added>', false]);
	page.context.onImage({ ok: false, reason: 'cancelled' });
	assert.deepEqual(fx.status(page), ['<image_added>', false]);
	page.context.onImage({ ok: false, reason: 'duplicate' });
	assert.deepEqual(fx.status(page), ['<image_failed> refused: <reason.duplicate>', true]);
});

test('export and import tell their outcome, and an import selects the new preset', () => {
	const page = fx.open();
	page.context.onExported({ ok: true });
	assert.deepEqual(fx.status(page), ['<exported>', false]);
	page.context.onExported({ ok: false, reason: 'duplicate' });
	assert.deepEqual(fx.status(page), ['refused: <reason.duplicate>', true]);
	page.context.onImported({ ok: false, reason: 'duplicate' });
	assert.deepEqual(fx.status(page), ['<import_failed> refused: <reason.duplicate>', true]);
	page.context.onImported({ ok: true, id: 'two' });
	assert.deepEqual(fx.status(page), ['<imported>', false]);
	page.context.onDoc({ doc: fx.makeDoc() });
	assert.equal(page.el('editor-heading').textContent, '<heading>');
});

test('a document that cannot be drawn is refused and the shown one stays', () => {
	const broken = [
		[undefined, 'the host sent no document'],
		['text', 'the host sent no document'],
		[{ presets: {} }, 'the host sent presets that is not a list'],
		[{ presets: [{ id: 'x', images: {}, texts: [] }] }, 'x.images'],
		[{ presets: [{ id: 'x', images: [], texts: {} }] }, 'x.texts'],
		[
			{ presets: [{ id: 'x', images: [], texts: [], allowed_apps: { macos: {} } }] },
			'x.allowed_apps.macos'
		],
		[{ presets: [{ id: 'x', images: [], texts: [{ id: 't1', variants: {} }] }] }, 't1.variants']
	];
	for (const [doc, what] of broken) {
		const page = fx.open();
		assert.throws(
			() => page.context.onDoc({ doc }),
			(error) => error.message.includes(what),
			what
		);
		assert.deepEqual(fx.status(page), ['refused: <reason.other>', true], what);
		assert.ok(page.errors[0].includes(what), 'the code goes to the console: ' + what);
		assert.ok(!page.errors[0].includes('Error:'), 'the message alone, not the error object');
		assert.equal(page.el('editor-heading').textContent, 'First', what);
		assert.equal(fx.presetButtons(page).length, 2, what);
	}
});

test('a preset without allowed applications is drawn', () => {
	const doc = fx.makeDoc();
	delete doc.presets[1].allowed_apps.linux;
	doc.presets[1].allowed_apps = {};
	doc.presets[1].images = [];
	const page = fx.open({ doc });
	fx.select(page, 1);
	assert.equal(page.el('input-apps').value, '');
});

test('a host callback error that is not an Error is shown too', () => {
	const page = fx.open();
	const data = {
		get reason() {
			throw 'boom';
		}
	};
	assert.throws(
		() => page.context.onFailure(data),
		(error) => error === 'boom'
	);
	assert.deepEqual(fx.status(page), ['refused: <reason.other>', true]);
	assert.deepEqual(page.errors, ['keep-awake library refusal without a sentence: boom']);
});
