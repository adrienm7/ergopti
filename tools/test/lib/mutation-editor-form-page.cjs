// tools/test/lib/mutation-editor-form-page.cjs

/**
 * ==============================================================================
 * MODULE: Editor Entry Form Harness
 * DESCRIPTION:
 * Runs the real entry_form.js of the personal hotstrings editor over the ids of
 * its index.html. The collaborators of script.js (the fields' writers, the
 * dialogs, the store) are recorders, so a test states what the form asked of
 * them. Timers are held until the test runs them.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');
const { miniPage } = require('./mini-page.cjs');

const read = (...parts) => fs.readFileSync(shared('ui', ...parts), 'utf8');
const plain = (value) => (value === undefined ? value : JSON.parse(JSON.stringify(value)));

const EDITABLE = ['e-trig', 'e-out'];

/** A clock the test advances itself. */
function fakeTimers(sandbox) {
	const pending = new Map();
	let next = 0;
	sandbox.setTimeout = (callback, delay) => {
		pending.set(++next, { callback, delay });
		return next;
	};
	sandbox.clearTimeout = (id) => pending.delete(id);
	return {
		delays: () => [...pending.values()].map((timer) => timer.delay),
		run() {
			const due = [...pending.values()];
			pending.clear();
			due.forEach((timer) => timer.callback());
		}
	};
}

/** The fields of the page, blank as index.html draws them. */
function fields(sandbox) {
	const nodes = {};
	const real = sandbox.document.getElementById;
	const { found } = sandbox.page;
	sandbox.document.getElementById = (id) => {
		if (!nodes[id]) {
			const html = sandbox.page.html;
			if (!html.includes(`id="${id}"`)) return real(id);
			const node = sandbox.document.createElement('div');
			Object.assign(node, {
				value: '',
				checked: false,
				isContentEditable: EDITABLE.includes(id)
			});
			node.id = id;
			nodes[id] = found[id] = node;
		}
		return nodes[id];
	};
}

/** The recorders script.js would provide. `log` keeps the calls in order. */
function collaborators(sandbox, world, log) {
	const note =
		(name) =>
		(...args) =>
			log.push([name, ...args.map((a) => (a && a.name && a.listeners ? '#' + a.name : plain(a)))]);
	Object.assign(sandbox, {
		_t: (key) => (world.translated ? 'T:' + key : ''),
		setTrigContent(el, text) {
			el.value = text;
			note('setTrig')(el, text);
		},
		setEditorContent(el, text, template) {
			el.value = text;
			note('setEditor')(el, text, template);
		},
		serializeTrigEditor: (el) => el.value,
		serializeEditor: (el, template) => {
			note('serialize')(el, template);
			return el.value;
		},
		isTemplateMode: () => world.template,
		parsePrio: (text) => (text === '' ? null : Number(text)),
		actionValueOf: (entry) => (entry.action ? 'a:' + entry.action : ''),
		selectActionValue: (value) => {
			sandbox.document.getElementById('e-action').value = value;
		},
		applyActionFields: (entry) => {
			const value = sandbox.document.getElementById('e-action').value;
			if (value) entry.action = value.slice(2);
		},
		updateActionFields: note('updateActionFields'),
		clearEntryErrors: note('clearEntryErrors'),
		updateHints: note('updateHints'),
		updateCbDescs: note('updateCbDescs'),
		checkPh: note('checkPh'),
		refreshTemplateState: note('refreshTemplateState'),
		TRIGGER_INSIGHT: { showVerdict: note('showVerdict') },
		TEST_ZONE: { reset: note('testZoneReset') },
		resultsForm: () => ({
			fill: note('resultsFill'),
			read(entry) {
				Object.assign(entry, plain(world.results));
				note('resultsRead')();
			},
			count: () => world.resultCount,
			check: () => world.resultsOk
		})
	});
}

/**
 * Opens the form.
 * @param {object} [seed] - Values of `world`, the state the stubs answer from.
 * @returns {object} The page: its context, fields, log, timers and world.
 */
function openForm(seed = {}) {
	const html = read('hotstring_editor', 'index.html');
	const page = miniPage(html);
	const { sandbox, found } = page;
	sandbox.page = { found, html };
	const world = {
		translated: true,
		template: false,
		results: {},
		resultCount: 0,
		resultsOk: true,
		...seed
	};
	const log = [];
	const timers = fakeTimers(sandbox);
	fields(sandbox);
	collaborators(sandbox, world, log);
	vm.createContext(sandbox);
	vm.runInContext(read('dom_utils.js'), sandbox);
	vm.runInContext(read('hotstring_editor', 'entry_form.js'), sandbox);
	const el = (id) => sandbox.document.getElementById(id);
	const calls = (name) => log.filter((call) => call[0] === name).map((call) => call.slice(1));
	return { sandbox, found, el, log, calls, timers, world };
}

module.exports = { openForm, plain, read };
