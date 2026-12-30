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
const { Element, plain, settle, run, check } = require('../support/site-static-page.cjs');

const OWNER = '/lib/a11y_prefs.js';
const QUERY = '(prefers-reduced-motion: reduce)';

/** The theme's radio group: ticking one box unchecks the others. */
function themeChoice() {
	let ticked = null;
	const radios = ['auto', 'light', 'dark'].map((value) => ({
		value,
		get checked() {
			return ticked === value;
		},
		set checked(on) {
			if (on) ticked = value;
			else if (ticked === value) ticked = null;
		}
	}));
	const themes = new Element('fieldset', { dataset: { theme: 'ergopti-theme' } });
	themes.querySelector = (selector) => {
		if (selector === 'input') return radios[0];
		const value = /^\[value="(.*)"\]$/.exec(selector);
		assert.ok(value, `Unexpected selector: ${selector}`);
		return radios.find((radio) => radio.value === value[1]) ?? null;
	};
	return { radios, themes };
}

/** The form of the reading settings and its status line. */
function settingsForm() {
	const elements = [
		{ name: '', type: 'submit', value: 'keep me' },
		{ name: 'contrast', type: 'checkbox', value: 'high', checked: false },
		{ name: 'links', type: 'checkbox', value: 'underline', checked: true },
		{
			name: 'size',
			type: 'select-one',
			value: '',
			options: [{ value: 'normal' }, { value: 'large' }]
		},
		{
			name: 'font',
			type: 'select-one',
			value: '',
			options: [{ value: 'serif' }, { value: 'sans' }]
		}
	];
	const form = new Element('form', { elements });
	const status = new Element('p', { text: 'before' });
	return { elements, form, status };
}

/** The browser's store of the theme, which `refuse` closes. */
function themeStorage(kept, refuse) {
	const stored = [];
	let theme = kept;
	const localStorage = {
		getItem: (key) => {
			if (refuse) throw new Error('refused');
			assert.equal(key, 'ergopti-theme');
			return theme;
		},
		setItem: (key, value) => {
			if (refuse) throw new Error('refused');
			stored.push([key, value]);
		}
	};
	return { stored, localStorage, keep: (value) => (theme = value) };
}

/** The settings dialog, which counts its openings. */
function settingsDialog(former, form, status) {
	const dataset = {
		owner: OWNER,
		prefix: 'data-a11y-',
		storage: 'ergopti-a11y',
		refused: 'refused',
		missing: 'missing'
	};
	if (former) dataset.former = former;
	const dialog = new Element('dialog', { dataset, opened: 0 })
		.on('form', form)
		.on('[role=status]', status);
	dialog.showModal = () => dialog.opened++;
	return dialog;
}

/** The settings' form, their dialog and the button that opens it. */
function settingsControls(former) {
	const { elements, form, status } = settingsForm();
	const dialog = settingsDialog(former, form, status);
	return { elements, form, status, dialog, button: new Element('button') };
}

/** The head, whose appended script gives the page the owner of the settings. */
function settingsOwner(window, { settings, saves, load }) {
	const scripts = [];
	const saved = [];
	const applied = [];
	const head = new Element('head');
	const prefs = {
		read: () => settings,
		save: (value) => {
			saved.push(plain(value));
			return saves;
		},
		apply: (value) => applied.push(value)
	};
	head.append = (script) => {
		scripts.push(script);
		setImmediate(() => {
			if (!load) return script.onerror();
			window.ErgoptiA11yPrefs = prefs;
			script.onload();
		});
	};
	return { head, scripts, saved, applied };
}

/** The FormData of the settings form, which holds one chosen value. */
const formDataOf = (form) =>
	class {
		constructor(target) {
			assert.equal(target, form);
			return [['size', 'large']][Symbol.iterator]();
		}
	};

/** The footer's language list, which counts the focus its summary takes back. */
function languageList() {
	const summary = new Element('summary', { focused: 0 });
	summary.focus = () => summary.focused++;
	const languages = new Element('details', { open: false });
	const inside = {};
	languages.contains = (node) => node === inside || node === summary;
	languages.on('summary', summary);
	return { languages, summary, inside };
}

/** The header's search and the dialog it opens. */
function searchControls() {
	const field = new Element('input', { focused: 0 });
	field.focus = () => field.focused++;
	const said = new Element('p');
	const close = new Element('button');
	const finder = new Element('dialog', { open: false, opened: 0 })
		.on('input', field)
		.on('[role=status]', said)
		.on('search', new Element('search', { dataset: { failed: 'no search' } }))
		.on('.search-close', close);
	finder.showModal = () => {
		finder.open = true;
		finder.opened++;
	};
	finder.close = () => (finder.open = false);
	return { link: new Element('a'), finder, field, said, close };
}

/** A page with site.js run on it. */
function page({
	kept = null,
	refuse = false,
	attributes = [],
	hash = '',
	former = '/former/',
	ids = [],
	still = false,
	motion,
	idle = true,
	saves = true,
	settings = {},
	load = true,
	searching = false,
	missing = false
} = {}) {
	const root = new Element('html', { getAttributeNames: () => attributes });
	if (motion !== undefined) root.dataset.a11yMotion = motion;
	const { radios, themes } = themeChoice();
	const { elements, form, status, dialog, button } = settingsControls(former);
	const { languages, summary, inside } = languageList();
	const search = searchControls();
	const window = {};
	const { head, scripts, saved, applied } = settingsOwner(window, { settings, saves, load });
	const document = new Element('document', {
		documentElement: root,
		head,
		createElement: (tag) => new Element(tag),
		getElementById: (id) => (ids.includes(id) ? {} : null)
	})
		.on('.themes', themes)
		.on('.settings', dialog)
		.on('.settings-button', button)
		.on('.search-button', search.link)
		.on('.search-dialog', ...(searching ? [] : [search.finder]))
		.on('.language', languages);
	const { stored, localStorage, keep } = themeStorage(kept, refuse);
	const replaced = [];
	const location = { hash, replace: (url) => replaced.push(url) };
	const scheduled = [];
	const imports = [];
	const queries = [];
	if (idle) window.requestIdleCallback = (task) => scheduled.push(['idle', task]);
	const script = run('site.js', {
		window,
		document,
		localStorage,
		location,
		FormData: formDataOf(form),
		setTimeout: (task) => scheduled.push(['timeout', task]),
		matchMedia: (query) => {
			queries.push(query);
			return { matches: still };
		},
		__import: async (url) => {
			imports.push(url);
			if (missing) throw new Error('blocked');
		}
	});
	const selected = () => radios.filter((radio) => radio.checked).map((radio) => radio.value);
	return {
		root,
		search,
		document,
		languages,
		summary,
		inside,
		radios,
		themes,
		elements,
		form,
		status,
		dialog,
		button,
		scripts,
		saved,
		applied,
		stored,
		replaced,
		scheduled,
		imports,
		queries,
		selected,
		script,
		window: script.window,
		keep
	};
}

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

/** An event that notes whether its own effect was kept from the browser. */
const event = (values) => {
	const made = { ...values, defaultPrevented: false };
	made.preventDefault = () => (made.defaultPrevented = true);
	return made;
};

/** The search opens from its button and its keys, and closes in every way. */
async function opensTheSearch() {
	const made = page({ still: true });
	const { link, finder, field, close } = made.search;
	assert.equal(link.attributes['aria-haspopup'], 'dialog');
	assert.equal(link.attributes['aria-keyshortcuts'], 'Control+K Meta+K');
	assert.deepEqual(made.imports, [], 'nothing is loaded before it opens');
	const click = event({});
	await link.emit('click', click);
	assert.deepEqual([click.defaultPrevented, finder.opened, field.focused], [true, 1, 1]);
	assert.deepEqual(made.imports, ['./search.js']);
	await close.emit('click');
	assert.equal(finder.open, false);
	for (const held of ['ctrlKey', 'metaKey', 'shiftKey']) {
		const elsewhere = event({ [held]: true });
		await link.emit('click', elsewhere);
		assert.deepEqual([elsewhere.defaultPrevented, finder.open], [false, false], held);
	}

	const NONE = { ctrlKey: false, metaKey: false, altKey: false, shiftKey: false };
	const press = async (values) => {
		const pressed = event({ ...NONE, ...values });
		await made.document.emit('keydown', pressed);
		return [pressed.defaultPrevented, finder.open];
	};
	for (const values of [{ ctrlKey: true }, { metaKey: true }]) {
		assert.deepEqual(await press({ key: 'K', ...values }), [true, true]);
		assert.deepEqual(await press({ key: 'k', ...values }), [true, true], 'once open, it stays');
		const typed = event({ key: 'a' });
		await finder.emit('keydown', typed);
		assert.deepEqual([typed.defaultPrevented, finder.open], [false, true]);
		const escape = event({ key: 'Escape' });
		await finder.emit('keydown', escape);
		assert.deepEqual([escape.defaultPrevented, finder.open], [true, false]);
	}
	for (const values of [
		{ key: 'k' },
		{ key: 'j', ctrlKey: true },
		{ key: 'k', ctrlKey: true, metaKey: true },
		{ key: 'k', ctrlKey: true, altKey: true },
		{ key: 'k', ctrlKey: true, shiftKey: true }
	])
		assert.deepEqual(await press(values), [false, false], JSON.stringify(values));
	made.dialog.open = true;
	assert.deepEqual(
		await press({ key: 'k', ctrlKey: true }),
		[false, false],
		'one dialog at a time'
	);
	made.dialog.open = false;
	const taken = { ...event({ ...NONE, key: 'k', ctrlKey: true }), defaultPrevented: true };
	await made.document.emit('keydown', taken);
	assert.equal(finder.open, false, 'a tool of the page keeps its key');
}

/** The search page has no dialog; a script that does not come is said. */
async function saysAMissingSearch() {
	const itself = page({ searching: true });
	assert.equal(itself.search.link.attributes['aria-haspopup'], undefined);
	assert.equal(itself.search.link.listeners.length, 0);
	const lost = page({ still: true, missing: true });
	await lost.search.link.emit('click', event({}));
	await settle();
	assert.equal(lost.search.said.textContent, 'no search');
	assert.equal(lost.script.errors[0][1].message, 'blocked');
}

check(async () => {
	await opensTheSearch();
	await saysAMissingSearch();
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
