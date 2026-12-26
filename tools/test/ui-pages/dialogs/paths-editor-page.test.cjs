// tools/test/ui-pages/dialogs/paths-editor-page.test.cjs

/**
 * ==============================================================================
 * MODULE: Folder Editor Behaviour
 * DESCRIPTION:
 * Pins what the folder editor shows for both folders and every message it
 * posts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPathsEditor } = require('../support/mutation-paths-editor-page.cjs');

const DATA = {
	configDir: '/c/mine/',
	defaultConfigDir: '/c/def/',
	logsDir: '/l/mine/',
	defaultLogsDir: '/l/def/',
	strings: {
		'paths_editor.tag_default': 'Default',
		'paths_editor.tag_modified': 'Modified',
		'paths_editor.heading': 'Folders',
		'menu.paths.window_title': 'Title'
	}
};

/** The page with its two fields at hand. */
function open(missing) {
	const page = loadPathsEditor(missing);
	// page_locale.js, of another test, gives the page this one.
	page.context.window.tellNamedRegions = () => {};
	const el = (id) => page.byId.get(id);
	const field = (name) => {
		const input = el(`input-${name}-dir`);
		const tag = el(`tag-${name}-dir`);
		return [input.value, input.classList.contains('is-default'), tag.textContent, tag.className];
	};
	const posted = () => {
		page.flush();
		return page.messages.splice(0);
	};
	const click = (id) => {
		el(id).click();
		return posted();
	};
	const type = (name, value) => {
		const input = el(`input-${name}-dir`);
		input.value = value;
		input.dispatch('input');
	};
	return { ...page, el, field, posted, click, type, init: (data) => page.context.initData(data) };
}

const isDefault = (value) => [value, true, 'Default', 'tag-default'];
const isModified = (value) => [value, false, 'Modified', 'tag-modified'];

// ===== Before the folders arrive =====
{
	const page = open();
	assert.deepEqual(page.messages, [], 'ready waits for its timer');
	assert.deepEqual(page.posted(), [{ action: 'ready' }]);
	assert.deepEqual(page.click('btn-save'), [{ action: 'save', configDir: '', logsDir: '' }]);
	assert.deepEqual(page.click('btn-reset'), []);
	page.type('config', '/early');
	assert.equal(page.el('tag-config-dir').textContent, '');
	assert.equal(page.click('btn-save')[0].configDir, '/early');
}

// ===== The folders =====
{
	const page = open();
	page.posted();
	page.init(DATA);
	assert.deepEqual(page.field('config'), isModified('/c/mine/'));
	assert.deepEqual(page.field('logs'), isModified('/l/mine/'));
	assert.equal(page.el('default-config-dir').textContent, '/c/def/');
	assert.equal(page.el('default-logs-dir').textContent, '/l/def/');
	const marked = page.document.querySelectorAll('[data-i18n]');
	const of = (key) => marked.find((el) => el.getAttribute('data-i18n') === key);
	assert.equal(page.document.title, 'Title');
	assert.equal(marked.find((el) => el.tagName === 'TITLE').textContent, '');
	assert.equal(of('paths_editor.heading').textContent, 'Folders');
	assert.equal(of('paths_editor.subtitle').textContent, '');
	assert.equal(page.context._t('paths_editor.heading'), 'Folders');
	assert.equal(page.context._t('missing'), 'missing');

	page.init({ configDir: '/again', logsDir: '/again' });
	assert.deepEqual(page.field('config'), isModified('/c/mine/'), 'only the first delivery counts');

	page.type('config', '/c/def/');
	assert.deepEqual(page.field('config'), isDefault('/c/def/'));
	page.type('logs', '/typed');
	assert.deepEqual(page.field('logs'), isModified('/typed'));
	assert.deepEqual(page.click('btn-save'), [
		{ action: 'save', configDir: '/c/def/', logsDir: '/typed' }
	]);

	// The native picker's answer.
	page.context.applyBrowseResult('/picked/logs/', 'logs');
	page.context.applyBrowseResult('/picked/config/');
	assert.deepEqual(page.field('logs'), isModified('/picked/logs/'));
	assert.deepEqual(page.field('config'), isModified('/picked/config/'));
	page.context.applyBrowseResult('/c/def/', 'anything');
	for (const nothing of ['', null, undefined]) page.context.applyBrowseResult(nothing, 'logs');
	assert.deepEqual(page.field('config'), isDefault('/c/def/'));
	assert.deepEqual(page.field('logs'), isModified('/picked/logs/'));
	assert.deepEqual(page.click('btn-save'), [
		{ action: 'save', configDir: '/c/def/', logsDir: '/picked/logs/' }
	]);

	page.type('config', '/x');
	page.click('btn-reset');
	assert.deepEqual(page.field('config'), isDefault('/c/def/'));
	assert.deepEqual(page.field('logs'), isDefault('/l/def/'));
	assert.deepEqual(page.click('btn-save'), [
		{ action: 'save', configDir: '/c/def/', logsDir: '/l/def/' }
	]);

	assert.deepEqual(page.click('btn-cancel'), [{ action: 'cancel' }]);
	assert.deepEqual(page.click('btn-browse'), [{ action: 'browse', target: 'config' }]);
	assert.deepEqual(page.click('btn-browse-logs'), [{ action: 'browse', target: 'logs' }]);
	for (const id of ['btn-save', 'btn-cancel', 'btn-browse']) {
		page.el(id).click();
		assert.deepEqual(page.messages, [], id + ' posts after the click returns');
		page.posted();
	}
}

// ===== Incomplete payloads =====
{
	// No folder yet: the default is shown. No strings: the keys are.
	const page = open();
	page.init({ defaultConfigDir: '/c/def/', defaultLogsDir: '/l/def/' });
	assert.deepEqual(page.field('config'), [
		'/c/def/',
		true,
		'paths_editor.tag_default',
		'tag-default'
	]);
	assert.equal(page.el('input-logs-dir').value, '/l/def/');
}
{
	const page = open();
	page.posted();
	page.init({});
	for (const name of ['config', 'logs']) {
		assert.equal(page.el(`input-${name}-dir`).value, '');
		assert.equal(page.el(`default-${name}-dir`).textContent, '');
	}
	page.click('btn-reset');
	assert.deepEqual(page.click('btn-save'), [{ action: 'save', configDir: '', logsDir: '' }]);
}

{
	// A translation the locale lacks leaves the title as it was.
	const page = open();
	page.init({ strings: {} });
	assert.equal(page.document.title, '');
}

// ===== A page without some elements =====
for (const missing of ['input-config-dir', 'tag-config-dir', 'default-config-dir']) {
	const page = open([missing]);
	page.posted();
	page.init(DATA);
	assert.equal(page.el('input-logs-dir').value, '/l/mine/', missing);
	assert.equal(page.click('btn-save')[0].configDir, '/c/mine/', missing);
	if (missing !== 'input-config-dir')
		assert.equal(page.el('input-config-dir').value, '/c/mine/', missing);
	if (missing === 'tag-config-dir')
		assert.equal(page.el('input-config-dir').classList.contains('is-default'), false);
	if (missing === 'input-config-dir')
		assert.equal(page.el('tag-config-dir').textContent, 'Default', 'left as translated');
}

console.log('paths editor page: all checks passed');
