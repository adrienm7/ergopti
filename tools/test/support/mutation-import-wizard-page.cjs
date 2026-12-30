// tools/test/support/mutation-import-wizard-page.cjs

/**
 * ==============================================================================
 * MODULE: Import Wizard Page
 * DESCRIPTION:
 * Loads the import dialog as the personal hotstring editor does on Windows,
 * macOS and Linux (the editor's own script tags, in its order, with the real
 * import library and the English texts) behind a fake editor port that records
 * every write, and drives it as a user does.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');
const Loader = require('../../lib/hotstrings/hotstring-import.cjs');
const { requireScripts } = require('./declared_scripts.cjs');
const APP = require('../../lib/product/products.cjs').name('app', 'display');
const { makeDocument, outline } = require('./mutation-import-wizard-dom.cjs');

const UI = shared('ui');
const EN = JSON.parse(
	fs.readFileSync(shared('core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
);

/** The dialog's scripts, in the order the editor's page declares them. */
function wizardScripts() {
	const html = fs.readFileSync(path.join(UI, 'hotstring_editor', 'index.html'), 'utf8');
	const found = [...html.matchAll(/<script src="\.\.\/(hotstring_import\/wizard[^"]*)"/g)];
	assert.ok(found.length > 1, 'the editor page declares the dialog scripts');
	const scripts = found.map((match) => match[1]);
	requireScripts([...Loader.scripts(), ...scripts], ['plan/names.js', 'wizard/page.js']);
	return scripts;
}

/** A text of the English locale as the editor resolves it. */
function english(key) {
	return Object.hasOwn(EN, key) ? EN[key].split('{@app}').join(APP) : null;
}

/** A text of the English locale with its values filled in. */
function text(key, values) {
	let result = english(key);
	assert.notEqual(result, null, `no locale key ${key}`);
	for (const [name, value] of Object.entries(values || {}))
		result = result.split(`{${name}}`).join(String(value));
	return result;
}

/** A value without the prototypes of the page's realm. */
const plain = (value) => JSON.parse(JSON.stringify(value));

/** The editor's side of the dialog: its model, its modal stack and what it was asked. */
function makePort(doc, options, record) {
	const data = plain(options.data || { sections: [] });
	const openers = new Map();
	return {
		data: () => data,
		replace(next) {
			data.sections = next.sections;
			record.saves.push(plain(next.sections));
		},
		compare: options.compare || ((a, b) => a.trigger.localeCompare(b.trigger)),
		openModal(id) {
			openers.set(id, doc.activeElement);
			const modal = doc.getElementById(id);
			modal.classList.add('on');
			const first = modal.querySelector('button');
			if (first) first.focus();
		},
		closeModal(id) {
			doc.getElementById(id).classList.remove('on');
			record.closed.push(id);
			openers.get(id).focus();
		},
		t: english,
		platform: () => options.platform || 'linux',
		importDetected: () => options.detected || [],
		pickFiles() {
			if (!options.hostPicks) return false;
			record.hostPicks++;
			return true;
		},
		hostPicksFiles: () => options.hostPicks === true
	};
}

/**
 * Loads the editor's import dialog, closed.
 * @param {Object} [options] - { data, platform, detected, hostPicks, clipboard, missingKeys }.
 * @returns {Object} The page: its document, what it wrote and the gestures of a user.
 */
function loadPage(options = {}) {
	const doc = makeDocument();
	const record = { saves: [], closed: [], hostPicks: 0 };
	const port = makePort(doc, options, record);
	const clipboard = [];
	const navigator = {
		clipboard:
			options.clipboard === false
				? undefined
				: { writeText: async (value) => clipboard.push(value) }
	};
	const context = vm.createContext({
		TextDecoder,
		TextEncoder,
		atob,
		btoa,
		console,
		document: doc,
		navigator,
		HotstringEditorPort: port
	});
	context.window = context;
	for (const relative of [...Loader.scripts(), ...wizardScripts()])
		vm.runInContext(fs.readFileSync(path.join(UI, relative), 'utf8'), context, {
			filename: relative
		});
	const opener = doc.createElement('button');
	opener.setAttribute('id', 'import-btn');
	doc.body.append(opener);
	return makeDriver({ doc, context, port, record, clipboard, opener });
}

/** The gestures and the readings of a loaded page. */
function makeDriver(page) {
	const { doc, context } = page;
	const wizard = vm.runInContext('HotstringImportWizard', context);
	const $ = (id) => doc.getElementById(id);
	const all = (selector, root) => (root || doc.body).querySelectorAll(selector);
	const buttons = (label, root) =>
		all('button', root).filter((button) => button.textContent === label);
	/** Presses the one button of a label, as a user would. */
	const press = async (label, root) => {
		const found = buttons(label, root);
		assert.equal(found.length, 1, `one button labeled ${label}`);
		await found[0].click();
	};
	/** Picks files in one of the two inputs. */
	const pick = async (id, files) => {
		const input = $(id);
		input.files = files;
		input.value = files.length ? 'C:\\fakepath' : '';
		await input.dispatch('change');
	};
	return Object.assign(page, {
		wizard,
		$,
		all,
		buttons,
		press,
		pick,
		open() {
			page.opener.focus();
			wizard.open();
		},
		/** Chooses a value in a list or types in a field. */
		async choose(id, value) {
			$(id).value = value;
			await $(id).dispatch('change');
		},
		async paste(content) {
			$('import-paste-text').value = content;
			await press(text('import.paste_read'));
		},
		async files(...list) {
			await pick('import-files', list);
		},
		status: () => $('import-status').textContent,
		/** The titles of the groups on screen. */
		titles: () => all('h3', $('import-groups')).map((heading) => heading.textContent),
		/** Each row of the tables, as the texts of its cells (a list shows its choice). */
		rows: (root) =>
			all('tr', root || $('import-groups'))
				.filter((row) => row.parentNode.tagName === 'TBODY')
				.map((row) =>
					row.childNodes.map((cell) => {
						const list = cell.querySelector('select');
						return list ? list.value : cell.textContent;
					})
				),
		outline: (element) => outline(element)
	});
}

/** A file as a picker or a drop hands it. */
function file(name, content, relative) {
	const bytes = Buffer.from(content);
	return {
		name,
		webkitRelativePath: relative || '',
		arrayBuffer: async () => Uint8Array.from(bytes).buffer
	};
}

/**
 * Runs a check file. The exit code stays failed until the last check returns: a
 * promise the page never settles would otherwise end the process in success.
 * @param {string} passed - The line printed once every check passed.
 * @param {() => Promise<void>} checks - The checks.
 */
function run(passed, checks) {
	process.exitCode = 1;
	checks().then(
		() => {
			process.exitCode = 0;
			console.log(passed);
		},
		(error) => console.error(error)
	);
}

module.exports = { loadPage, file, text, plain, run };
