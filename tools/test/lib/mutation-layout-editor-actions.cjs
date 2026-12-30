// tools/test/lib/mutation-layout-editor-actions.cjs

/**
 * ==============================================================================
 * MODULE: Gestures on the Layout Editor Page
 * DESCRIPTION:
 * What a test does to and reads from a booted editor page. The API is listed in
 * the header of mutation-layout-editor-page.cjs.
 * ==============================================================================
 */

'use strict';

const dom = require('./comparer-dom.cjs');

const FOCUSABLE = 'button, input, select, textarea, a, summary, [tabindex]';
// Real turns with nothing pending before the page counts as quiet.
const QUIET_TURNS = 4;
const SETTLE_LIMIT = 20000;

const turn = () => new Promise((resolve) => setImmediate(resolve));

/** The physical code of a key name, for a press that names none. */
function codeOf(key) {
	if (key === ' ') return 'Space';
	if (/^[a-z]$/i.test(key)) return `Key${key.toUpperCase()}`;
	return /^[0-9]$/.test(key) ? `Digit${key}` : key;
}

// ============================
// ======= 1/ Reading =========
// ============================

function addReading(page) {
	const { document } = page;
	page.$ = (selector) =>
		typeof selector === 'string' ? document.querySelector(selector) : selector;
	page.$$ = (selector) => Array.from(document.querySelectorAll(selector));
	page.get = (selector) => {
		const found = page.$(selector);
		if (!found) throw new Error(`layout editor page: nothing matches ${selector}`);
		return found;
	};
	page.text = (selector) => page.get(selector).textContent;
	Object.defineProperty(page, 'active', { get: () => document.activeElement });
	page.doc = () => JSON.parse(JSON.stringify(page.editor.current()));
	page.source = () => {
		page.window.__doc = page.editor.current();
		return page.run('LayoutSourceIO.serialize(__doc)');
	};
	page.run = (code) => require('node:vm').runInContext(code, page.window);
	page.t = (key, values) => page.window.LAYOUT_ANALYSIS_INFO.t(key, values);
	page.message = () => {
		const node = page.$('#le-message');
		if (!node) return null;
		return { kind: node.getAttribute('class').replace('le-message ', ''), text: node.textContent };
	};
	page.question = () => {
		const node = page.$('#le-confirm-text');
		return node ? node.textContent : null;
	};
	page.tabs = () =>
		page.$$('.le-layout-tab').map((tab) => ({
			name: tab.textContent,
			current: tab.getAttribute('aria-current') === 'true'
		}));
	page.key = (code) => {
		const holder = page.get(`#le-board [data-code="${code}"]`);
		return holder.matches('button') ? holder : holder.querySelector('button') || holder;
	};
	page.keyText = (code) => page.get(`#le-board [data-code="${code}"]`).textContent;
	page.stored = () => {
		const database = page.env.database.databases.get('ergopti-studio');
		return (database && database.stores.get('workspace').get('editor')) ?? null;
	};
	Object.defineProperty(page, 'downloads', {
		get: () =>
			document.downloads.map(({ name, href }) => {
				const blob = page.env.blobs[Number(href.slice('blob:test/'.length)) - 1];
				return {
					name,
					blob,
					text: () => blob.text(),
					bytes: async () => new Uint8Array(await blob.arrayBuffer())
				};
			})
	});
}

// ============================
// ======= 2/ Gestures ========
// ============================

/** The control a user can reach, or the reason they cannot. */
function reachable(page, selector) {
	const element = page.get(selector);
	const name = typeof selector === 'string' ? selector : `<${element.localName}>`;
	if (!element.rendered) throw new Error(`layout editor page: ${name} is not shown`);
	const dialog = element.closest('dialog');
	if (dialog && !dialog.hasAttribute('open'))
		throw new Error(`layout editor page: ${name} is in a closed dialog`);
	if (element.disabled) throw new Error(`layout editor page: ${name} is disabled`);
	return element;
}

function addGestures(page) {
	const { document } = page;
	const fire = (selector, type, init) => {
		const event = new dom.Event(type, { bubbles: true, cancelable: true, ...init });
		page.get(selector).dispatchEvent(event);
		return event;
	};
	page.fire = fire;
	// The file inputs the page opens: hidden ones too, which only it can click.
	document.addEventListener(
		'click',
		(event) => {
			if (event.target.localName === 'input' && event.target.type === 'file')
				page.pickers.push(event.target);
		},
		true
	);
	page.click = (selector, init) => {
		const element = reachable(page, selector);
		if (element.matches(FOCUSABLE)) element.focus();
		element.click(init);
		return element;
	};
	page.dblclick = (selector) => fire(reachable(page, selector), 'dblclick');
	const changed = (element, change) => {
		fire(element, 'input');
		if (change !== false) fire(element, 'change');
		return element;
	};
	page.type = (selector, value, how) => {
		const element = reachable(page, selector);
		element.focus();
		element.value = value;
		return changed(element, how && how.change);
	};
	page.choose = (selector, value) => {
		const element = reachable(page, selector);
		if (!element.options.some((option) => option.value === String(value)))
			throw new Error(`layout editor page: no option ${value} in ${selector}`);
		element.focus();
		element.value = value;
		return changed(element);
	};
	page.check = (selector, on) => {
		const element = reachable(page, selector);
		if (element.checked !== on) page.click(element);
		return element;
	};
	page.press = (selector, key, mods = {}) => {
		const target = selector === null ? document.activeElement : page.get(selector);
		const held = {
			ctrlKey: Boolean(mods.ctrl),
			shiftKey: Boolean(mods.shift),
			altKey: Boolean(mods.alt),
			metaKey: Boolean(mods.meta)
		};
		const states = { Control: held.ctrlKey, Shift: held.shiftKey, Alt: held.altKey };
		const init = {
			key,
			code: mods.code || codeOf(key),
			repeat: Boolean(mods.repeat),
			getModifierState: (name) => Boolean(states[name] || (mods.states || {})[name]),
			...held
		};
		const down = fire(target, 'keydown', init);
		fire(target, 'keyup', init);
		return down;
	};
	page.answer = (yes) => page.click(yes ? '#le-confirm-yes' : '#le-confirm-no');
}

// ============================
// ======= 3/ Time ============
// ============================

function addTime(page) {
	const { env } = page;
	const quiet = async () => {
		let idle = 0;
		for (let turns = 0; idle < QUIET_TURNS; turns++) {
			if (turns > SETTLE_LIMIT) throw new Error('layout editor page: it never settles');
			await turn();
			idle = env.pending ? 0 : idle + 1;
		}
	};
	const runUntil = async (until) => {
		for (let runs = 0; ; runs++) {
			if (runs > SETTLE_LIMIT) throw new Error('layout editor page: its timers never end');
			await quiet();
			const timer = env.clock.nextDue(until());
			if (!timer) return;
			env.clock.run(timer);
		}
	};
	page.settle = () => runUntil(() => env.clock.now);
	page.advance = async (ms) => {
		const end = env.clock.now + ms;
		await runUntil(() => end);
		env.clock.now = end;
	};
	page.until = async (done) => {
		for (let turns = 0; turns < SETTLE_LIMIT; turns++) {
			if (done()) return;
			await new Promise((resolve) => setTimeout(resolve, 1));
			await page.settle();
		}
		throw new Error(`layout editor page: never ${done}`);
	};
}

// ================================
// ======= 4/ Editor flows ========
// ================================

/** A picked or dropped file: its bytes are read without waiting on the disk. */
function fileOf({ name, content }) {
	const bytes = typeof content === 'string' ? new TextEncoder().encode(content) : content;
	return {
		name,
		size: bytes.length,
		type: '',
		arrayBuffer: async () => new Uint8Array(bytes).buffer,
		text: async () => new TextDecoder().decode(bytes)
	};
}

function addFlows(page) {
	page.chooseFiles = async (selector, files) => {
		const input = selector === null ? page.pickers[page.pickers.length - 1] : page.get(selector);
		if (!input) throw new Error('layout editor page: it opened no file picker');
		input.files = files.map(fileOf);
		page.fire(input, 'change');
		await page.settle();
	};
	page.openFile = async (name, content) => {
		page.click('#le-open');
		await page.chooseFiles('#le-open-file', [{ name, content }]);
	};
	page.drop = async (dropped) => {
		const text = typeof dropped === 'string';
		page.fire('#layout-editor', 'drop', {
			dataTransfer: {
				types: [text ? 'text/plain' : 'Files'],
				files: text ? [] : dropped.map(fileOf),
				getData: (type) => (text && type === 'text/plain' ? dropped : '')
			}
		});
		await page.settle();
	};
	page.paste = async (text) => {
		page.click('#le-tabs-paste');
		page.type('#le-paste-text', text);
		page.click('#le-paste-open');
		await page.settle();
	};
	page.startFrom = async (id) => {
		if (!page.$('#le-start')) page.click('#le-new');
		await page.settle();
		const button = page.$(`[data-start="${id}"]`);
		if (button) page.click(button);
		else {
			const option = page
				.get('#le-start-layout')
				.options.find((entry) => entry.value === id || entry.value.endsWith(`:${id}`));
			if (!option) throw new Error(`layout editor page: « Start from » lists no ${id}`);
			page.choose('#le-start-layout', option.value);
			page.click('#le-start-library-go');
		}
		await page.settle();
	};
	page.selectKey = async (code) => {
		page.click(page.key(code));
		await page.settle();
	};
	page.openTool = async (id) => {
		page.click(`#le-tool-tab-${id}`);
		await page.settle();
	};
}

/**
 * Gives a page its reading and driving methods.
 * @param {object} page - The page being booted (document, window, env).
 */
function addActions(page) {
	addReading(page);
	addGestures(page);
	addTime(page);
	addFlows(page);
}

module.exports = { addActions };
