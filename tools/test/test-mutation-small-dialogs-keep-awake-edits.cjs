// tools/test/test-mutation-small-dialogs-keep-awake-edits.cjs

/**
 * ==============================================================================
 * MODULE: Anti-Sleep Library Editing Tests
 * DESCRIPTION:
 * What each control of the library posts to its host: create, duplicate,
 * delete, rename, make active, export, import, the targets and their settings,
 * the switches, the allowed applications and closing. A refused or canceled
 * action posts nothing.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fx = require('./support/small-dialogs-keep-awake.cjs');

const { edit, posted } = fx;

/** The open page with its ready message consumed. */
function ready(data) {
	const page = fx.open(data);
	page.messages.length = 0;
	return page;
}

/** Ticks or types in a control and tells the page. */
function change(el, fields) {
	Object.assign(el, fields);
	el.fire('change');
}

const click = (page, id) => page.el(id).click();

test('a new preset is posted empty, on, and selected once the host sends it back', () => {
	const page = ready();
	fx.rig(page, [0.123456789]);
	click(page, 'btn-new');
	const [message] = posted(page);
	const [preset] = message.args;
	assert.match(preset.id, /^preset_[0-9a-z]{6}$/);
	assert.deepEqual(message, {
		action: 'edit',
		op: 'add',
		args: [
			{
				id: preset.id,
				name: '<new_name>',
				keep_awake: true,
				auto_click: false,
				allowed_apps: { macos: [], windows: [], linux: [] },
				images: [],
				texts: []
			}
		]
	});
	const doc = fx.makeDoc();
	doc.presets.push(preset);
	page.context.onDoc({ doc, ok: true });
	assert.equal(page.el('editor-heading').textContent, '<new_name>');
});

test('a new id never repeats one of the document', () => {
	const probe = ready();
	fx.rig(probe, [0.123456789]);
	click(probe, 'btn-new');
	const taken = probe.messages[0].args[0].id;
	const doc = fx.makeDoc();
	doc.presets[0].id = taken;
	const page = ready({ doc });
	fx.rig(page, [0.123456789, 0.987654321]);
	click(page, 'btn-new');
	const fresh = posted(page)[0].args[0].id;
	assert.notEqual(fresh, taken);
	assert.match(fresh, /^preset_[0-9a-z]{6}$/);
});

test('duplicate posts the source, a new id and the copy name, then selects the copy', () => {
	const page = ready();
	fx.select(page, 1);
	fx.rig(page, [0.5]);
	click(page, 'btn-duplicate');
	const [message] = posted(page);
	const [source, id, name] = message.args;
	assert.deepEqual([message.op, source, name], ['duplicate', 'two', 'copy of <heading>']);
	assert.match(id, /^preset_/);
	const doc = fx.makeDoc();
	doc.presets.push({ id, name, allowed_apps: {}, images: [], texts: [] });
	page.context.onDoc({ doc });
	assert.equal(page.el('editor-heading').textContent, 'copy of <heading>');
});

test('delete asks by name, removes on yes only and falls back to the preset in use', () => {
	const page = ready();
	fx.select(page, 1);
	page.accept = false;
	click(page, 'btn-delete');
	assert.deepEqual(page.confirms, ['delete <heading>? {2}']);
	assert.deepEqual(posted(page), []);
	page.accept = true;
	click(page, 'btn-delete');
	assert.deepEqual(posted(page), [edit('remove', 'two')]);
	page.context.onDoc({ doc: fx.makeDoc() });
	assert.equal(page.el('editor-heading').textContent, 'First');
});

test('without any preset, duplicate, delete, export and add text do nothing', () => {
	const page = ready({ doc: { active: '', presets: [] } });
	page.el('input-variants').value = 'Yes';
	for (const id of ['btn-duplicate', 'btn-delete', 'btn-export', 'btn-add-text']) click(page, id);
	assert.deepEqual(posted(page), []);
	assert.deepEqual(page.confirms, []);
});

test('before the data lands, delete and duplicate ask and post nothing', () => {
	const page = ready(null);
	click(page, 'btn-duplicate');
	click(page, 'btn-delete');
	assert.deepEqual(posted(page), []);
	assert.deepEqual(page.confirms, []);
});

test('the default distance is one, and a second text takes the next free number', () => {
	const doc = fx.makeDoc();
	doc.presets[0].texts = [{ id: 'text_1', variants: [], max_distance: 1 }];
	const page = ready({ doc });
	page.el('input-variants').value = 'Ok';
	click(page, 'btn-add-text');
	assert.deepEqual(posted(page)[0].args[2], {
		id: 'text_2',
		variants: ['Ok'],
		max_distance: 1,
		enabled: true
	});
});

test('the other buttons post the selected preset', () => {
	const page = ready();
	fx.select(page, 1);
	click(page, 'btn-export');
	click(page, 'btn-import');
	click(page, 'btn-activate');
	click(page, 'btn-add-button');
	click(page, 'btn-import-image');
	click(page, 'btn-close');
	assert.deepEqual(posted(page), [
		{ action: 'export', preset: 'two' },
		{ action: 'import' },
		edit('set_active', 'two'),
		{ action: 'add_image', preset: 'two', source: 'capture' },
		{ action: 'add_image', preset: 'two', source: 'import' },
		{ action: 'close' }
	]);
});

test('rename posts the trimmed name, never an empty one', () => {
	const page = ready();
	page.el('input-name').value = '   ';
	click(page, 'btn-rename');
	assert.deepEqual(posted(page), []);
	page.el('input-name').value = '  Work  ';
	click(page, 'btn-rename');
	assert.deepEqual(posted(page), [edit('rename', 'one', 'Work')]);
});

test('the switches and the allowed applications post their new value', () => {
	const page = ready();
	change(page.el('switch-keep-awake'), { checked: false });
	change(page.el('switch-auto-click'), { checked: true });
	change(page.el('input-apps'), { value: ' first \n\n  second\t\n' });
	assert.deepEqual(posted(page), [
		edit('set_switch', 'one', 'keep_awake', false),
		edit('set_switch', 'one', 'auto_click', true),
		edit('set_apps', 'one', 'linux', ['first', 'second'])
	]);
});

test('a target switch and number post the whole target with its change', () => {
	const page = ready();
	fx.select(page, 1);
	const [image] = page.el('images').children;
	const [, enabled, number, remove] = image.children;
	change(enabled.children[0], { checked: false });
	change(number.children[1], { value: '0.6' });
	change(number.children[1], { value: 'abc' });
	remove.click();
	const base = { id: 'img_1', file: 'a.png', enabled: true, threshold: 0.8 };
	assert.deepEqual(posted(page), [
		edit('put_target', 'two', 'images', { ...base, enabled: false }),
		edit('put_target', 'two', 'images', { ...base, threshold: 0.6 }),
		edit('remove_target', 'two', 'img_1')
	]);
});

test('a text switch, distance and removal post the text target, the distance rounded', () => {
	const page = ready();
	fx.select(page, 1);
	const [text] = page.el('texts').children;
	const [, enabled, number, remove] = text.children;
	change(enabled.children[0], { checked: true });
	change(number.children[1], { value: '1.6' });
	remove.click();
	const base = { id: 'text_1', variants: ['Yes', 'Oui'], enabled: false, max_distance: 2 };
	assert.deepEqual(posted(page), [
		edit('put_target', 'two', 'texts', { ...base, enabled: true }),
		edit('put_target', 'two', 'texts', { ...base, max_distance: 2 }),
		edit('remove_target', 'two', 'text_1')
	]);
});

test('add text posts the trimmed variants with the first free id and empties the field', () => {
	const page = ready({ defaults: { text_max_distance: 2 } });
	page.el('input-variants').value = ' Yes | | Oui |';
	click(page, 'btn-add-text');
	assert.deepEqual(posted(page), [
		edit('put_target', 'one', 'texts', {
			id: 'text_1',
			variants: ['Yes', 'Oui'],
			max_distance: 2,
			enabled: true
		})
	]);
	assert.equal(page.el('input-variants').value, '');
	const doc = fx.makeDoc();
	doc.presets[0].texts = [{ id: 'text_1', variants: [], max_distance: 1 }];
	doc.presets[0].images = [{ id: 'text_2', file: 'x' }];
	page.context.onDoc({ doc });
	page.el('input-variants').value = 'Ok';
	click(page, 'btn-add-text');
	assert.equal(posted(page)[0].args[2].id, 'text_3');
});

test('an empty add text posts nothing and sends the keyboard back to the field', () => {
	const page = ready();
	page.el('input-variants').value = ' | ';
	click(page, 'btn-add-text');
	assert.deepEqual(posted(page), []);
	assert.equal(page.document.activeElement, page.el('input-variants'));
	assert.equal(page.el('input-variants').value, ' | ');
});

test('Escape closes, but not during a composition nor for another key', () => {
	const page = ready();
	for (const fields of [
		{ key: 'Escape', isComposing: true },
		{ key: 'Escape', keyCode: 229 },
		{ key: 'a' }
	])
		page.document.fire('keydown', fields);
	assert.deepEqual(posted(page), []);
	page.document.fire('keydown', { key: 'Escape' });
	assert.deepEqual(posted(page), [{ action: 'close' }]);
});
