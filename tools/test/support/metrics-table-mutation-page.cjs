// tools/test/support/metrics-table-mutation-page.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Table Fixture
 * DESCRIPTION:
 * The real typing page with the few DOM ports its n-gram table and heatmaps
 * need: the tab buttons of the page's own markup, animation frames that can be
 * canceled, rows appended under the table and elements that record the
 * listeners added to them.
 * ==============================================================================
 */

'use strict';

const vm = require('node:vm');
const { loadMetricsTypingPage } = require('./metrics-apps-page.cjs');

/** A node that keeps its attributes, classes and listeners. */
function listeningNode(extra = {}) {
	const attributes = new Map();
	const listeners = new Map();
	const classes = new Set();
	return {
		attributes,
		listeners,
		classes,
		style: {},
		dataset: {},
		focused: 0,
		classList: {
			add: (name) => classes.add(name),
			remove: (name) => classes.delete(name),
			contains: (name) => classes.has(name),
			toggle(name, on) {
				const wanted = on === undefined ? !classes.has(name) : Boolean(on);
				classes[wanted ? 'add' : 'delete'](name);
				return wanted;
			}
		},
		setAttribute: (name, value) => attributes.set(name, String(value)),
		getAttribute: (name) => (attributes.has(name) ? attributes.get(name) : null),
		addEventListener(name, callback) {
			if (!listeners.has(name)) listeners.set(name, []);
			listeners.get(name).push(callback);
		},
		emit(name, event) {
			for (const callback of listeners.get(name) || []) callback(event);
		},
		focus() {
			this.focused++;
		},
		...extra
	};
}

/** The tab buttons the page declares, in their order. */
function tabButtons(html) {
	return [...html.matchAll(/<button\b[^>]*\bdata-tab="(\w+)"[^>]*>/g)].map((match) => {
		const id = /\bid="([^"]+)"/.exec(match[0])?.[1] ?? '';
		const node = listeningNode({ id, tabIndex: -1 });
		node.setAttribute('data-tab', match[1]);
		node.dataset.tab = match[1];
		return node;
	});
}

/** The text of a piece of markup, its spaces made plain. */
function textOf(html) {
	return html
		.replace(/<br\s*\/?>/g, ' ')
		.replace(/<[^>]+>/g, '')
		.replace(/&nbsp;/g, ' ')
		.replace(/\s+/g, ' ')
		.trim();
}

/** The rows of the table's markup, cell by cell. */
function parseRows(html) {
	return [...html.matchAll(/<tr([^>]*)>([\s\S]*?)<\/tr>/g)].map((row) => {
		const cells = [...row[2].matchAll(/<td([^>]*)>([\s\S]*?)<\/td>/g)];
		const sequence = cells[0]?.[2] ?? '';
		const keyHtml = sequence
			.replace(/[\s\S]*?<span class="row-divider"><\/span>/, '')
			.replace(/<\/div>\s*$/, '')
			.trim();
		const text = (index) => (cells[index] ? textOf(cells[index][2]) : '');
		return {
			html: row[0],
			index: Number(/aria-rowindex="(\d+)"/.exec(row[1])?.[1]),
			number: Number(/<span class="row-num">(\d+)<\/span>/.exec(sequence)?.[1]),
			keyHtml,
			key: textOf(keyHtml),
			count: text(1),
			rep: text(2),
			km: text(3),
			freq: text(4),
			avg: text(5),
			wpm: text(6),
			acc: text(7),
			cells: cells.map((cell) => cell[2])
		};
	});
}

/** Gives the page the browser ports the table and the heatmaps need. */
function addPorts(page, os) {
	const { context, elements } = page;
	const frames = new Map();
	let frame = 0;
	context.requestAnimationFrame = (callback) => {
		frames.set(++frame, callback);
		return frame;
	};
	context.cancelAnimationFrame = (id) => frames.delete(id);
	context.CSS = { escape: (value) => value };
	context.driver_meta = { os };
	// The page fixture's classes ignore toggle's second argument; a browser's do not.
	for (const element of elements.values()) {
		const list = element.classList;
		if (!list.contains) continue;
		list.toggle = (name, on = !list.contains(name)) => {
			list[on ? 'add' : 'remove'](name);
			return on;
		};
	}
	const tabs = tabButtons(page.html);
	const tablist = listeningNode();
	const queryAll = context.document.querySelectorAll;
	context.document.querySelectorAll = (selector) =>
		selector === '.tabs .tab-btn' ? tabs : queryAll.call(context.document, selector);
	context.document.querySelector = (selector) =>
		selector === '.tabs-group[role="tablist"]' ? tablist : null;
	return { frames, tabs, tablist };
}

/**
 * Loads the typing page with its table ports.
 * @param {string} [os] The recording OS the data comes from: mac, win or linux.
 */
function loadTablePage(os = 'mac') {
	const page = loadMetricsTypingPage();
	const { context, elements } = page;
	const { frames, tabs, tablist } = addPorts(page, os);

	const node = (id) => {
		if (!elements.has(id)) elements.set(id, context.document.createElement('div'));
		return elements.get(id);
	};
	const body = node('metrics_table_body');
	body.appended = 0;
	body.insertAdjacentHTML = (where, html) => {
		if (where !== 'beforeend') throw new Error(`rows added at ${where}`);
		body.appended++;
		body.html = body.innerHTML + html;
	};

	const run = (code) => vm.runInContext(code, context);
	/** Runs the animation frames asked for, as the browser does before painting. */
	const paint = () => {
		while (frames.size) {
			const pending = [...frames.values()];
			frames.clear();
			for (const callback of pending) callback(0);
		}
	};
	/** Gives the page a projection: the slots not named are empty. */
	const setData = (data) => {
		context.__data = JSON.parse(JSON.stringify(data));
		run(`app_state.data = Object.assign(Object.fromEntries(
			['c','bg','tg','qg','pg','hx','hp','w','sc','sc_bg','w_bg','kc','kc_physical']
				.map((slot) => [slot, {}])), __data);`);
	};
	/** Draws the table of one tab from the current data. */
	const show = (tab) => {
		run(`app_state.current_tab = ${JSON.stringify(tab)}; render_current_tab();`);
		paint();
	};
	const rows = () => parseRows(body.innerHTML);
	const rowOf = (key) => rows().find((row) => row.key === key);
	const sortBy = (column) => {
		run(`handle_sort(${JSON.stringify(column)})`);
		paint();
	};
	const search = (text) => {
		node('search_input').value = text;
		run('handle_search()');
		paint();
	};
	const text = (id) => textOf(node(id).innerHTML);
	return {
		...page,
		tabs,
		tablist,
		body,
		node,
		run,
		paint,
		frames,
		setData,
		show,
		rows,
		rowOf,
		sortBy,
		search,
		text
	};
}

/** An n-gram entry: its count and, when given, its other counters. */
function entry(count, more = {}) {
	return {
		count,
		time: 0,
		errors: 0,
		accuracy_errors: 0,
		synth_hs: 0,
		synth_llm: 0,
		synth_other: 0,
		...more
	};
}

module.exports = { loadTablePage, entry, listeningNode };
