// tools/test/ui-pages/dialogs/personal-info-editor-page.test.cjs

/**
 * ==============================================================================
 * MODULE: Personal Information Editor Behaviour
 * DESCRIPTION:
 * Pins the form the editor builds from the host's fields, the values it sends
 * back and every message it posts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPersonalInfoEditor } = require('../support/mutation-personal-info-editor-page.cjs');
const { picture } = require('../support/mutation-layout-manager-page.cjs');

const FIELDS = [
	{ key: 'name', label: 'Name', value: 'Ann', hint: '(full)' },
	{ key: 'address', label: 'Address', value: 'one\r\ntwo' },
	{ key: 'note', label: 'Note', value: 'a\rb' },
	{ key: 'multi', label: 'Multi', value: 'a\nb' },
	{ key: 'age', label: 'Age', value: 42 }
];

/** The page with its rows at hand. */
function open(globals) {
	const page = loadPersonalInfoEditor(globals);
	const rows = page.byId.get('rows');
	const inputs = () => rows.children.map((row) => row.children[1]);
	const save = () => {
		page.byId.get('btn-save').click();
		return page.messages.splice(0);
	};
	return { ...page, rows, inputs, save };
}

// ===== The form =====
{
	const page = open();
	const stale = page.document.createElement('p');
	page.rows.appendChild(stale);
	page.context.initData({ fields: FIELDS });
	const row = (key, label, lines) => [
		'p',
		{ class: 'row' },
		[
			['label', {}, label],
			['textarea', { rows: lines, name: key, autocomplete: 'off', id: 'field-' + key }, '']
		]
	];
	assert.deepEqual(page.rows.children.map(picture), [
		row('name', 'Name (full)', '1'),
		row('address', 'Address', '3'),
		row('note', 'Note', '3'),
		row('multi', 'Multi', '3'),
		row('age', 'Age', '1')
	]);
	assert.deepEqual(
		page.rows.children.map((r) => r.children[0].htmlFor),
		FIELDS.map((f) => 'field-' + f.key)
	);
	assert.deepEqual(
		page.inputs().map((input) => input.value),
		['Ann', 'one\ntwo', 'a\nb', 'a\nb', '']
	);
	assert.equal(page.document.activeElement, page.inputs()[0], 'the first field takes the focus');

	// Untouched values keep their source bytes; edited ones are what is shown.
	assert.deepEqual(page.save(), [
		{
			action: 'save',
			values: { name: 'Ann', address: 'one\r\ntwo', note: 'a\rb', multi: 'a\nb', age: '' }
		}
	]);
	page.inputs()[0].value = 'Bob';
	page.inputs()[1].value = 'one\nthree';
	assert.deepEqual(page.save()[0].values, {
		name: 'Bob',
		address: 'one\nthree',
		note: 'a\rb',
		multi: 'a\nb',
		age: ''
	});

	// A second delivery translates but never rebuilds what the user edits.
	page.context.initData({ fields: [{ key: 'other', label: 'Other' }] });
	assert.equal(page.rows.children.length, 5);
	assert.equal(page.inputs()[0].value, 'Bob');
}

// A field the form did not build is read as it stands.
{
	const page = open();
	const own = page.document.createElement('input');
	own.setAttribute('name', 'extra');
	own.value = 'typed';
	page.rows.appendChild(own);
	assert.deepEqual(page.save(), [{ action: 'save', values: { extra: 'typed' } }]);
}

// ===== Deliveries without fields =====
{
	const page = open();
	for (const data of [undefined, null, {}, { fields: 'x' }, { fields: { length: 0 } }])
		page.context.initData(data);
	page.context.initData({ fields: [] });
	assert.equal(page.rows.children.length, 0);
	assert.equal(page.rows.textContent, '');
	assert.equal(page.document.activeElement, page.document.body);
}
{
	// The strings may come before the fields.
	const page = open();
	page.context.initData({ strings: {} });
	page.context.initData({ fields: [FIELDS[0]] });
	assert.equal(page.rows.children.length, 1);
}

// ===== Framed on the website =====
{
	const page = open({ top: {} });
	page.context.initData({ fields: FIELDS });
	assert.equal(page.document.activeElement, page.document.body);
}

// ===== Strings =====
{
	const page = open();
	const marked = page.document.querySelectorAll('[data-i18n]');
	const of = (key) => marked.find((el) => el.getAttribute('data-i18n') === key);
	const title = marked.find((el) => el.tagName === 'TITLE');
	const cancel = of('common.cancel');
	cancel.textContent = 'kept';
	page.context.initData({
		strings: { 'editor.personal_info.window_title': 'Title', 'common.save': 'Keep', empty: '' }
	});
	assert.equal(page.document.title, 'Title');
	assert.equal(title.textContent, '');
	assert.equal(page.byId.get('info-title').textContent, 'Title');
	assert.equal(of('common.save').textContent, 'Keep');
	assert.equal(cancel.textContent, 'kept');
	assert.equal(page.context._t('common.save'), 'Keep');
	assert.equal(page.context._t('missing'), 'missing');
}

// ===== Posts =====
{
	const page = open();
	assert.deepEqual(page.messages, []);
	page.document.dispatch('DOMContentLoaded');
	assert.deepEqual(page.messages.splice(0), [{ action: 'ready' }]);
	page.byId.get('btn-cancel').click();
	assert.deepEqual(page.messages.splice(0), [{ action: 'cancel' }]);
	page.document.dispatch('keydown', { key: 'Enter' });
	assert.deepEqual(page.messages, []);
	page.document.dispatch('keydown', { key: 'Escape' });
	assert.deepEqual(page.messages.splice(0), [{ action: 'cancel' }]);
	assert.deepEqual(page.save(), [{ action: 'save', values: {} }]);
}

console.log('personal info editor page: all checks passed');
