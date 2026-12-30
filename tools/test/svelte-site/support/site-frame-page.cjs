// tools/test/svelte-site/support/site-frame-page.cjs

/**
 * ==============================================================================
 * MODULE: Site Frame Page
 * DESCRIPTION:
 * A stand-in page with site.js run on it: the theme, the reading settings, the
 * language list and the search that every page has.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, plain, run } = require('./site-static-page.cjs');

const OWNER = '/lib/a11y_prefs.js';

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

/** The document, with the parts of the frame that site.js asks for. */
function frameDocument(parts) {
	const { root, head, ids, themes, dialog, button, languages, search, searching } = parts;
	return new Element('document', {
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
}

/** Run site.js in a browser that notes what it asks for. */
function runFrame({ window, document, localStorage, form, hash, idle, still, missing }) {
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
	return { script, replaced, scheduled, imports, queries };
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
	const document = frameDocument({
		root,
		head,
		ids,
		themes,
		dialog,
		button,
		languages,
		search,
		searching
	});
	const { stored, localStorage, keep } = themeStorage(kept, refuse);
	const { script, ...noted } = runFrame({
		window,
		document,
		localStorage,
		form,
		hash,
		idle,
		still,
		missing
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
		...noted,
		selected,
		script,
		window: script.window,
		keep
	};
}

module.exports = { OWNER, page };
