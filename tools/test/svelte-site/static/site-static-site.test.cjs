// tools/test/svelte-site/static/site-static-site.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Preferences Script Test
 * DESCRIPTION:
 * Behavior of the page script site.js: theme, reading settings, former anchors and
 * the entrance motion it asks for.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { settle, check } = require('../support/site-static-page.cjs');
const { OWNER, page } = require('../support/site-frame-page.cjs');

const QUERY = '(prefers-reduced-motion: reduce)';

/** The theme kept, shown in the footer and on the page. */
async function showsTheKeptTheme() {
	// The kept theme is shown in the footer and on the page.
	for (const [kept, choice, onRoot] of [
		['dark', 'dark', 'dark'],
		['light', 'light', 'light'],
		['auto', 'auto', undefined],
		['unknown', 'auto', undefined],
		[null, 'auto', undefined]
	]) {
		const made = page();
		made.root.dataset.theme = 'stale';
		made.keep(kept);
		await made.window.emit('storage', { key: 'ergopti-theme' });
		assert.equal(made.radios.find((radio) => radio.checked).value, choice);
		assert.equal(made.root.dataset.theme, onRoot, `kept ${kept}`);
	}
	const refused = page({ refuse: true });
	await refused.script.done;
	await refused.themes.emit('change', { target: { value: 'dark' } });
	assert.equal(refused.root.dataset.theme, 'dark');
	await refused.window.emit('storage', { key: 'ergopti-theme' });
	assert.equal(refused.root.dataset.theme, undefined);
}

/** What is applied and loaded as the page opens. */
async function appliesAtLoad() {
	// At load, the kept theme is applied.
	const opened = page({ kept: 'dark' });
	assert.equal(opened.root.dataset.theme, 'dark');
	await opened.themes.emit('change', { target: { value: 'light' } });
	assert.equal(opened.root.dataset.theme, 'light');
	assert.deepEqual(opened.stored, [['ergopti-theme', 'light']]);
	await opened.themes.emit('change', { target: { value: 'auto' } });
	assert.equal(opened.root.dataset.theme, undefined);

	// Kept reading settings load their owner at once; none, or other attributes, do not.
	await settle();
	assert.equal(opened.scripts.length, 0);
	const other = page({ attributes: ['lang', 'x-data-a11y-'] });
	await settle();
	assert.equal(other.scripts.length, 0);
	const settled = page({ attributes: ['lang', 'data-a11y-size'] });
	await settle();
	assert.equal(settled.scripts.length, 1);
	assert.equal(settled.scripts[0].tagName, 'SCRIPT');
	assert.equal(settled.scripts[0].src, OWNER);
}

/** The settings dialog and its owner. */
async function editsTheSettings() {
	// Opening the settings fills the form; the owner loads once.
	const filled = page({ settings: { contrast: 'high', links: 'other', size: 'large' } });
	await filled.button.emit('click');
	assert.equal(filled.dialog.opened, 1);
	assert.equal(filled.status.textContent, '');
	assert.equal(filled.elements[0].value, 'keep me');
	assert.equal(filled.elements[1].checked, true);
	assert.equal(filled.elements[1].value, 'high');
	assert.equal(filled.elements[2].checked, false);
	assert.equal(filled.elements[3].value, 'large');
	assert.equal(filled.elements[4].value, 'serif');
	await filled.button.emit('click');
	assert.equal(filled.scripts.length, 1);

	// A change keeps the form's values, a reset keeps none.
	filled.status.textContent = 'old';
	await filled.form.emit('change');
	await settle();
	assert.deepEqual(filled.saved, [{ size: 'large' }]);
	assert.equal(filled.status.textContent, '');
	await filled.form.emit('reset');
	await settle();
	assert.deepEqual(filled.saved, [{ size: 'large' }, {}]);
	const unkept = page({ saves: false });
	await unkept.form.emit('change');
	await settle();
	assert.equal(unkept.status.textContent, 'refused');

	// An owner that does not load is said.
	const missing = page({ load: false });
	await missing.button.emit('click');
	assert.equal(missing.dialog.opened, 1);
	assert.equal(missing.status.textContent, 'missing');
	assert.equal(missing.script.errors.length, 1);
	assert.equal(missing.script.errors[0][0].message, `The reading settings did not load: ${OWNER}`);
}

/** Anchors of the former page. */
async function leavesForFormerAnchors() {
	// Former anchors leave for the former page, without asking for more.
	const gone = page({ hash: '#old%20part', attributes: ['data-a11y-size'], kept: 'dark' });
	await settle();
	assert.deepEqual(gone.replaced, ['/former/#old%20part']);
	assert.equal(gone.scripts.length, 0);
	assert.equal(gone.root.dataset.theme, undefined);
	assert.equal(gone.scheduled.length, 0);
	for (const [options, why] of [
		[{ hash: '#old%20part', ids: ['old part'] }, 'the anchor is here'],
		[{ hash: '#x', former: '' }, 'no former page'],
		[{ hash: '' }, 'no anchor'],
		[{ hash: '#%' }, 'no readable anchor']
	]) {
		const stays = page({ ...options, kept: 'dark' });
		await stays.script.done;
		assert.deepEqual(stays.replaced, [], why);
		assert.equal(stays.root.dataset.theme, 'dark', why);
		assert.equal(stays.scheduled.length, 1, why);
	}
	// Only an unreadable anchor is forgiven.
	const broken = page({
		hash: {
			slice() {
				throw new TypeError('broken address');
			}
		}
	});
	await assert.rejects(broken.script.done, /broken address/);
}

/** The entrance motion. */
async function asksForEntrances() {
	// The entrances are asked for once idle, unless less motion is wanted.
	const moving = page();
	assert.deepEqual(moving.queries, [QUERY]);
	assert.deepEqual(
		moving.scheduled.map(([how]) => how),
		['idle']
	);
	assert.equal(moving.imports.length, 0);
	await moving.scheduled[0][1]();
	assert.deepEqual(moving.imports, ['./motion.js']);
	const older = page({ idle: false });
	assert.deepEqual(
		older.scheduled.map(([how]) => how),
		['timeout']
	);
	assert.equal(page({ still: true }).scheduled.length, 0);
	assert.equal(page({ motion: 'reduce' }).scheduled.length, 0);
}

/** Changes made elsewhere, and a page brought back. */
async function followsOtherTabs() {
	// Another tab's change: the theme is shown, anything else loads the settings.
	const tab = page();
	tab.keep('dark');
	await tab.window.emit('storage', { key: 'ergopti-theme' });
	await settle();
	assert.equal(tab.root.dataset.theme, 'dark');
	assert.equal(tab.scripts.length, 0);
	await tab.window.emit('storage', { key: 'another-tool' });
	await settle();
	assert.equal(tab.scripts.length, 0, 'a tool keeps things of its own');
	await tab.window.emit('storage', { key: 'ergopti-a11y' });
	await settle();
	assert.equal(tab.scripts.length, 1);
	// No key says that everything went: both are read again.
	const cleared = page({ kept: 'dark' });
	cleared.keep(null);
	await cleared.window.emit('storage', { key: null });
	await settle();
	assert.equal(cleared.root.dataset.theme, undefined);
	assert.equal(cleared.scripts.length, 1);

	// A page brought back by Back is read again.
	const back = page({ settings: { size: 'large' } });
	back.keep('light');
	await back.window.emit('pageshow', { persisted: false });
	assert.equal(back.root.dataset.theme, undefined);
	assert.equal(back.scripts.length, 0);
	await back.window.emit('pageshow', { persisted: true });
	assert.equal(back.root.dataset.theme, 'light');
	assert.deepEqual(back.applied, [{ size: 'large' }]);
}

/** A choice the browser refused to keep holds while other things are stored. */
async function keepsARefusedChoice() {
	const refused = page({ refuse: true });
	await refused.themes.emit('change', { target: { value: 'dark' } });
	await refused.window.emit('storage', { key: 'another-tool' });
	await settle();
	assert.equal(refused.root.dataset.theme, 'dark');

	// A setting that cannot be kept because its owner is missing is said.
	const missing = page({ load: false });
	await missing.form.emit('change');
	await settle();
	assert.equal(missing.status.textContent, 'missing');
}

/** The language list closes as the visitor leaves it. */
async function closesTheLanguageList() {
	const made = page();
	const open = () => (made.languages.open = true);
	open();
	await made.document.emit('pointerdown', { target: made.inside });
	assert.equal(made.languages.open, true);
	await made.document.emit('pointerdown', { target: {} });
	assert.equal(made.languages.open, false);
	open();
	await made.languages.emit('focusout', { relatedTarget: made.inside });
	await made.languages.emit('focusout', { relatedTarget: null });
	assert.equal(made.languages.open, true);
	await made.languages.emit('focusout', { relatedTarget: {} });
	assert.equal(made.languages.open, false);
	open();
	await made.languages.emit('keydown', { key: 'Enter' });
	assert.equal(made.languages.open, true);
	await made.languages.emit('keydown', { key: 'Escape' });
	assert.equal(made.languages.open, false);
	assert.equal(made.summary.focused, 1);
	await made.languages.emit('keydown', { key: 'Escape' });
	assert.equal(made.summary.focused, 1, 'a closed list takes nothing');
}

/** A page brought back whose settings do not load says so. */
async function saysAFailedReturn() {
	const back = page({ load: false });
	await back.window.emit('pageshow', { persisted: true });
	await settle();
	assert.equal(back.status.textContent, 'missing');
}

check(async () => {
	await keepsARefusedChoice();
	await closesTheLanguageList();
	await saysAFailedReturn();
	await showsTheKeptTheme();
	await appliesAtLoad();
	await editsTheSettings();
	await leavesForFormerAnchors();
	await asksForEntrances();
	await followsOtherTabs();
});
