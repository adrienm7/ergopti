// tools/test/test-mutation-answer_page-frame.cjs

/**
 * ==============================================================================
 * MODULE: Answer Page Frame
 * DESCRIPTION:
 * Drives a window of views through AnswerPage.wire: which view is on screen,
 * what the answer block shows and when it is written again, the folded filters,
 * and the search over the measures with its keyboard.
 *
 * FEATURES & RATIONALE:
 * 1. A small DOM with a real selector matcher: an unknown or empty selector
 *    throws as a browser would, instead of answering for the script.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');
const { withMutant } = require('./support/mutant-sandbox.cjs');

const SOURCES = ['answer_drawing.js', 'answer_page.js'].map((file) =>
	fs.readFileSync(path.join(repoPaths.abs('lab.ui'), file), 'utf8')
);

// ===== Minimal DOM =====

const COMPOUND = /^([a-z0-9]+)?((?:\.[\w-]+|\[[\w-]+(?:\*?="[^"]*")?\]|:not\(\[hidden\]\))*)$/;

/** Whether one compound selector matches an element. */
function isA(node, compound) {
	const parsed = COMPOUND.exec(compound);
	if (!compound || !parsed) throw new Error(`invalid selector: '${compound}'`);
	if (parsed[1] && node.tag !== parsed[1]) return false;
	return (parsed[2].match(/\.[\w-]+|\[[^\]]*\]|:not\(\[hidden\]\)/g) || []).every((part) => {
		if (part[0] === '.') return node.classes().includes(part.slice(1));
		if (part[0] === ':') return !node.hidden;
		const [, name, operator, value] = /^\[([\w-]+)(?:(\*?=)"([^"]*)")?\]$/.exec(part);
		const own = node.read(name);
		if (own === undefined) return false;
		if (!operator) return true;
		return operator === '=' ? own === value : own.includes(value);
	});
}

/** Whether an element matches a selector list, with descendants and children. */
function matches(node, selector) {
	if (!selector.trim()) throw new Error('empty selector');
	return selector.split(',').some((complex) => {
		const tokens = complex
			.trim()
			.replace(/\s*>\s*/g, ' > ')
			.split(/\s+/);
		const climb = (at, index) => {
			if (!isA(at, tokens[index])) return false;
			if (index === 0) return true;
			if (tokens[index - 1] === '>')
				return Boolean(at.parentElement) && climb(at.parentElement, index - 2);
			for (let up = at.parentElement; up; up = up.parentElement)
				if (climb(up, index - 1)) return true;
			return false;
		};
		return climb(node, tokens.length - 1);
	});
}

class Node {
	constructor(document, tag, attributes = {}, children = []) {
		this.document = document;
		this.tag = tag;
		this.attributes = {};
		this.dataset = {};
		this.children = [];
		this.listeners = {};
		this.parentElement = null;
		this.hidden = false;
		this.title = '';
		this.text = '';
		this.writes = 0;
		for (const [name, value] of Object.entries(attributes)) {
			if (name === 'text') this.text = value;
			else if (name === 'hidden') this.hidden = value;
			else this.setAttribute(name, value);
		}
		for (const child of children) this.appendChild(child);
	}
	setAttribute(name, value) {
		this.attributes[name] = String(value);
		if (name === 'title') this.title = String(value);
		if (name === 'class') this.className = String(value);
		if (name.startsWith('data-')) {
			const key = name.slice(5).replace(/-(\w)/g, (_, letter) => letter.toUpperCase());
			this.dataset[key] = String(value);
		}
	}
	getAttribute(name) {
		return name in this.attributes ? this.attributes[name] : null;
	}
	removeAttribute(name) {
		delete this.attributes[name];
	}
	read(name) {
		if (name === 'id') return this.id;
		return this.attributes[name];
	}
	get id() {
		return this.attributes.id || '';
	}
	classes() {
		return (this.className || '').split(/\s+/).filter(Boolean);
	}
	get classList() {
		const node = this;
		return {
			contains: (name) => node.classes().includes(name),
			toggle(name, on) {
				const set = new Set(node.classes());
				if (on) set.add(name);
				else set.delete(name);
				node.className = [...set].join(' ');
			}
		};
	}
	get textContent() {
		return this.text + this.children.map((child) => child.textContent).join('');
	}
	set textContent(value) {
		this.text = String(value);
		this.children.forEach((child) => (child.parentElement = null));
		this.children = [];
		this.writes++;
	}
	set innerHTML(markup) {
		this.markup = markup;
		this.textContent = '';
		if (markup.includes('<details')) this.appendChild(new Node(this.document, 'details'));
	}
	/** A details element reflects its open state as an attribute. */
	get open() {
		return 'open' in this.attributes;
	}
	set open(value) {
		if (value) this.attributes.open = '';
		else delete this.attributes.open;
	}
	appendChild(child) {
		child.parentElement = this;
		this.children.push(child);
		return child;
	}
	get lastElementChild() {
		return this.children[this.children.length - 1];
	}
	remove() {
		this.parentElement.children = this.parentElement.children.filter((child) => child !== this);
		this.parentElement = null;
	}
	cloneNode(deep) {
		assert.equal(deep, true, 'the words of a measure are in its children');
		const copy = new Node(this.document, this.tag);
		copy.text = this.text;
		for (const child of this.children) copy.appendChild(child.cloneNode(true));
		return copy;
	}
	descendants() {
		return this.children.flatMap((child) => [child, ...child.descendants()]);
	}
	querySelectorAll(selector) {
		return this.descendants().filter((node) => matches(node, selector));
	}
	querySelector(selector) {
		return this.querySelectorAll(selector)[0] || null;
	}
	closest(selector) {
		for (let at = this; at; at = at.parentElement) if (matches(at, selector)) return at;
		return null;
	}
	contains(other) {
		return other === this || this.descendants().includes(other);
	}
	addEventListener(type, listener) {
		(this.listeners[type] = this.listeners[type] || []).push(listener);
	}
	/** Runs the listeners from this element up to the document; returns the event. */
	emit(type, more = {}) {
		const event = {
			target: this,
			prevented: false,
			stopped: false,
			preventDefault() {
				this.prevented = true;
			},
			stopPropagation() {
				this.stopped = true;
			},
			...more
		};
		for (let at = this; at && !event.stopped; at = at.parentElement)
			(at.listeners[type] || []).forEach((listener) => listener(event));
		if (!event.stopped)
			(this.document.listeners[type] || []).forEach((listener) => listener(event));
		return event;
	}
	click() {
		this.emit('click');
	}
	focus() {
		this.document.activeElement = this;
	}
	scrollIntoView(options) {
		this.scrolled = options;
	}
}

// ===== Page =====

/**
 * A window with four views in two tabs.
 * @param {object} [options] `skip` lists parts left out; `wire` overrides wire()'s options.
 */
function page(options = {}) {
	const skip = options.skip || [];
	const document = { listeners: {}, activeElement: null };
	const el = (tag, attributes, children) => new Node(document, tag, attributes, children);
	const part = (name, node) => (skip.includes(name) ? el('span') : node);

	const toggle = el('button', { class: 'page-filters-toggle', 'aria-expanded': 'false' });
	const input = part('input', el('input'));
	input.value = '';
	const list = part('list', el('ul', { hidden: true }));
	const status = part('status', el('output'));
	const field = el('div', { class: 'page-search' }, [input, list, status]);
	const outside = el('p');

	const tabs = ['speed', 'errors'].map((tab, i) =>
		el('button', { 'data-view': i ? 'mistakes' : 'speed', 'data-tab-of': tab, text: tab })
	);
	const stepOf = (name, label) => el('button', { 'data-view': name, text: label });
	const speedSteps = el('div', { 'data-steps-of': 'speed' }, [
		stepOf('speed', 'Speed step'),
		stepOf('rhythm', 'Rhythm step')
	]);
	const errorSteps = el('div', { 'data-steps-of': 'errors' }, [stepOf('mistakes', 'Error step')]);
	const nav = el('nav', { class: 'page-steps' }, [speedSteps, errorSteps]);

	const figure = el('p', { class: 'answer-figure' }, [el('strong'), el('span')]);
	const block = el('section', { class: 'answer' }, [
		el('h2', { class: 'answer-title' }),
		el('p', { class: 'answer-note' }),
		figure,
		el('div', { class: 'answer-drawing' })
	]);
	block.clientWidth = 648;
	block.spacing = 'normal';

	const view = (id, tab, hue, hidden, children = []) =>
		el('div', { id, 'data-tab': tab, class: `view ${hue}`, hidden }, children);
	const views = {
		old: view('view_old', 'speed', 'subject-green', true),
		speed: view('view_speed', 'speed', 'subject-blue', false),
		rhythm: view('view_rhythm', 'speed', 'subject-orange', true),
		mistakes: view('left_view_mistakes', 'errors', 'subject-red', true)
	};
	const main = el('main', {}, Object.values(views));
	main.scrollTop = 50;

	const root = el('body', {}, [
		toggle,
		field,
		part('nav', nav),
		...(skip.includes('tabs') ? [] : tabs),
		part('block', block),
		skip.includes('views') ? el('main') : main,
		outside
	]);
	document.querySelectorAll = (selector) => root.querySelectorAll(selector);
	document.querySelector = (selector) => root.querySelector(selector);
	document.createElement = (tag) => el(tag);
	document.addEventListener = (type, listener) =>
		(document.listeners[type] = document.listeners[type] || []).push(listener);

	const window = { listeners: {}, addEventListener: null };
	window.addEventListener = (type, listener) => (window.listeners[type] = listener);
	const context = vm.createContext(
		withMutant({
			document,
			window,
			getComputedStyle: (node) => ({ letterSpacing: node.spacing })
		})
	);
	for (const source of SOURCES) vm.runInContext(source, context);
	return {
		context,
		document,
		window,
		root,
		el,
		toggle,
		field,
		input,
		list,
		status,
		outside,
		tabs,
		nav,
		block,
		figure,
		views,
		main,
		title: block.querySelector('.answer-title'),
		note: block.querySelector('.answer-note'),
		drawing: block.querySelector('.answer-drawing'),
		step: (name) => nav.querySelector(`button[data-view="${name}"]`),
		/** Wires the page; every call of the callbacks is kept. */
		wire(more = {}) {
			const calls = { answer: [], shown: [] };
			const answers = { current: (name) => ({ title: `About ${name}` }) };
			const frame = context.AnswerPage.wire({
				answer(name, size) {
					calls.answer.push([name, { ...size }]);
					return answers.current(name, size);
				},
				onShow: (name) => calls.shown.push([name, this.title.textContent]),
				found: (count) => `${count} found`,
				...more
			});
			return { frame, calls, answers };
		}
	};
}

const current = (node) => node.getAttribute('aria-current');

// ===== Refused pages =====

assert.throws(
	() => page({ skip: ['views'] }).wire(),
	/^Error: answer_page\.js: the page has no view$/
);
assert.throws(
	() => page({ skip: ['nav', 'tabs'] }).wire(),
	/^Error: answer_page\.js: the page has no view$/
);
{
	const p = page();
	p.root.appendChild(p.el('button', { 'data-view': 'nowhere' }));
	assert.throws(() => p.wire(), /^Error: answer_page\.js: no view nowhere$/);
}
assert.throws(
	() => page({ skip: ['block'] }).wire(),
	/^Error: answer_page\.js: the page has no answer block$/
);

// ===== Views =====

{
	const p = page();
	p.tabs[1].setAttribute('aria-current', 'page');
	const { frame, calls } = p.wire();
	assert.equal(frame.current(), 'speed', 'the first view that is not hidden');
	assert.equal(calls.answer.length, 0, 'wiring asks nothing');
	assert.equal(current(p.tabs[0]), 'page');
	assert.equal(current(p.tabs[1]), null, 'the other tab is unmarked');
	assert.equal(current(p.step('speed')), 'page');
	assert.equal(current(p.step('rhythm')), null);
	assert.equal(p.nav.children[0].hidden, false);
	assert.equal(p.nav.children[1].hidden, true);
	assert.equal(p.block.className, 'answer subject-blue');

	p.step('mistakes').click();
	assert.equal(frame.current(), 'mistakes');
	assert.deepEqual(
		Object.values(p.views).map((view) => view.hidden),
		[true, true, true, false]
	);
	assert.equal(current(p.tabs[1]), 'page');
	assert.equal(current(p.tabs[0]), null);
	assert.equal(current(p.step('speed')), null);
	assert.equal(current(p.step('mistakes')), 'page');
	assert.equal(p.nav.children[0].hidden, true);
	assert.equal(p.nav.children[1].hidden, false);
	assert.equal(p.block.className, 'answer subject-red');
	assert.equal(p.title.textContent, 'About mistakes');
	assert.deepEqual(calls.shown, [['mistakes', 'About mistakes']], 'told once on screen');
	assert.equal(p.main.scrollTop, 0);

	frame.show('rhythm');
	assert.equal(current(p.tabs[0]), 'page', 'a tab leads to every step of its own');
	assert.equal(current(p.step('rhythm')), 'page');
	assert.throws(() => frame.show('gone'), /^Error: answer_page\.js: no view gone$/);
	assert.equal(frame.current(), 'rhythm');
}
{
	// No onShow, a view outside any scroller, and a page given as the root.
	const p = page();
	Object.defineProperty(p.views.rhythm, 'parentElement', { get: () => null, set() {} });
	const elsewhere = p.context.document.querySelectorAll;
	p.document.querySelectorAll = () => assert.fail('the given root is searched');
	const { frame } = p.wire({ root: p.root, onShow: undefined });
	frame.show('rhythm');
	assert.equal(p.title.textContent, 'About rhythm');
	p.document.querySelectorAll = elsewhere;
}

// ===== Answer block =====

{
	const p = page();
	const { frame, calls, answers } = p.wire();
	const size = () => calls.answer[calls.answer.length - 1][1];

	p.block.clientWidth = 48;
	frame.refresh();
	assert.equal(calls.answer.length, 0, 'a block without width is not written');
	p.block.clientWidth = 49;
	frame.refresh();
	assert.deepEqual(calls.answer, [['speed', { width: 1, height: 180, letters: 1 }]]);
	p.block.clientWidth = 567;
	frame.refresh();
	assert.equal(size().width, 519);
	assert.equal(p.block.className, 'answer subject-blue is-narrow');
	p.block.clientWidth = 567.6;
	frame.refresh();
	assert.equal(size().width, 520);
	assert.equal(p.block.className, 'answer subject-blue');

	p.block.spacing = '0.75px';
	frame.refresh();
	assert.equal(size().letters, 1.1);
	p.block.spacing = 'normal';
	frame.show('rhythm');
	assert.equal(size().letters, 1.45, 'the large block has larger letters');

	// Resizing the window writes again.
	const asked = calls.answer.length;
	p.window.listeners.resize();
	assert.equal(calls.answer.length, asked + 1);

	// What is written, and only when it changed.
	const answer = { title: 'ab', note: 'c', figure: '12', unit: 'wpm' };
	const sizes = [];
	answer.draw = (given) => {
		sizes.push(given.width);
		return '<svg></svg><details></details>';
	};
	answers.current = () => ({ ...answer });
	const writes = () => p.drawing.writes;
	let before = writes();
	frame.refresh();
	assert.equal(writes(), before + 1);
	assert.equal(sizes[0], 520);
	assert.equal(p.title.textContent, 'ab');
	assert.equal(p.note.textContent, 'c');
	assert.equal(p.figure.hidden, false);
	assert.equal(p.figure.children[0].textContent, '12');
	assert.equal(p.figure.children[1].textContent, 'wpm');
	assert.equal(p.drawing.markup, '<svg></svg><details></details>');
	frame.refresh();
	assert.equal(writes(), before + 1, 'the same words are not written twice');

	for (const change of [
		{ title: 'a', note: 'bc' },
		{ note: 'other' },
		{ figure: '13' },
		{ unit: 'cpm' },
		{ draw: () => '<svg></svg><details></details><i></i>' },
		{ title: 'new' }
	]) {
		Object.assign(answer, change);
		before = writes();
		frame.refresh();
		assert.equal(writes(), before + 1, Object.keys(change).join());
	}

	// An open table of values stays open, a closed one closed.
	const table = () => p.drawing.querySelector('details');
	answer.title = 'closed';
	frame.refresh();
	assert.equal(table().open, false);
	table().open = true;
	answer.title = 'still';
	frame.refresh();
	assert.equal(table().open, true);
	delete answer.draw;
	frame.refresh();
	assert.equal(table(), null);
	assert.equal(p.drawing.markup, '', 'an answer without a drawing clears it');

	answers.current = () => ({ title: 'bare' });
	frame.refresh();
	assert.equal(p.note.textContent, '');
	assert.equal(p.figure.hidden, true);
	assert.equal(p.figure.children[0].textContent, '');
	assert.equal(p.figure.children[1].textContent, '');
	answers.current = () => null;
	frame.refresh();
	assert.equal(p.title.textContent, 'bare', 'no answer leaves the block');
}

// ===== Filters =====

{
	const p = page();
	p.wire();
	p.toggle.click();
	assert.equal(p.toggle.getAttribute('aria-expanded'), 'true');
	p.toggle.click();
	assert.equal(p.toggle.getAttribute('aria-expanded'), 'false');
}

// ===== Search =====

for (const missing of ['input', 'list', 'status'])
	assert.throws(
		() => page({ skip: [missing] }).wire({ measures: 'h3' }),
		/^Error: answer_page\.js: the page has no search$/,
		missing
	);
{
	// Without measures the page has no search, whatever its markup.
	const p = page({ skip: ['list'] });
	p.wire();
	assert.equal(p.input.listeners.input, undefined);
}

/** A wired page whose views hold measures, and the means to type in its search. */
function searchable() {
	const p = page();
	const { el } = p;
	const measure = (view, attributes, children = []) =>
		p.views[view].appendChild(el('h3', attributes, children));
	const speed = measure('speed', { text: '  Vitesse \n  élevée ' }, [
		el('button', { text: 'info' })
	]);
	measure('speed', { text: 'Vitesse élevée' });
	const helped = el('div', { title: 'Keys per minute' });
	p.views.speed.appendChild(helped);
	helped.appendChild(el('h3', { text: 'Cadence' }));
	helped.appendChild(el('h3'));
	const again = measure('rhythm', { text: 'Vitesse élevée' });
	p.views.mistakes.appendChild(el('h3', { text: 'Orphan' }));
	const wired = p.wire({ measures: 'h3' });
	const type = (value) => {
		p.input.value = value;
		p.input.emit('input');
		return p.list.children.map((item) => item.children[0].textContent);
	};
	return { ...p, ...wired, type, speed, again };
}

{
	const p = searchable();
	const BOTH = ['Vitesse élevéeSpeed step', 'Vitesse élevéeRhythm step'];
	assert.deepEqual(p.type('  VITESSE  Elevee '), BOTH, 'once per view, without case or accent');
	assert.equal(p.status.textContent, '2 found');
	assert.equal(p.list.hidden, false);
	const first = p.list.children[0];
	assert.equal(first.tag, 'li');
	assert.equal(first.children[0].tag, 'button');
	assert.equal(first.children[0].type, 'button');
	assert.equal(first.children[0].children[0].tag, 'small');
	assert.equal(p.speed.children.length, 1, 'the page keeps its own buttons');

	assert.deepEqual(p.type('vitesse cadence'), [], 'every word is asked');
	assert.equal(p.status.textContent, '0 found');
	assert.equal(p.list.hidden, true);
	assert.deepEqual(p.type('info'), [], 'a button is not part of a measure');
	assert.deepEqual(p.type('minute'), ['CadenceSpeed step'], 'its help is searched');
	assert.deepEqual(p.type('cadencekeys'), [], 'text and help stay apart');
	assert.deepEqual(p.type('stryker'), []);
	assert.deepEqual(p.type('orphan'), ['Orphan'.concat('Error step')]);
	assert.deepEqual(p.type(''), []);
	assert.equal(p.status.textContent, '');
	assert.deepEqual(p.type('   '), []);
	assert.equal(p.status.textContent, '');
	assert.equal(p.list.hidden, true);

	// A view no step leads to names no place.
	p.step('mistakes').remove();
	assert.deepEqual(p.type('orphan'), ['Orphan']);
}
{
	const p = searchable();
	for (let i = 0; i < 15; i++) p.views.rhythm.appendChild(p.el('h3', { text: `Many ${i}` }));
	assert.equal(p.type('many').length, 12, 'twelve results at most');
	assert.equal(p.status.textContent, '12 found');
}
{
	// Choosing a result leads to its measure and closes the search.
	const p = searchable();
	p.type('vitesse');
	p.list.children[1].children[0].click();
	assert.equal(p.frame.current(), 'rhythm');
	assert.equal(p.list.hidden, true);
	assert.equal(p.list.children.length, 0);
	assert.equal(p.status.textContent, '');
	assert.equal(p.input.value, '');
	assert.equal(p.again.tabIndex, -1);
	assert.equal(p.document.activeElement, p.again);
	assert.equal(p.again.scrolled.block, 'center');
}
{
	// The keyboard of the search.
	const p = searchable();
	const press = (key) => p.document.activeElement.emit('keydown', { key });
	p.input.focus();
	p.type('vitesse');
	const [one, two] = p.list.children.map((item) => item.children[0]);

	assert.equal(press('a').prevented, false);
	assert.equal(p.document.activeElement, p.input);
	assert.equal(press('ArrowUp').prevented, false, 'nothing is above the input');
	assert.equal(p.document.activeElement, p.input);
	assert.equal(press('ArrowDown').prevented, true);
	assert.equal(p.document.activeElement, one);
	assert.equal(press('a').prevented, false);
	assert.equal(p.document.activeElement, one);
	assert.equal(press('Enter').prevented, false, 'a result handles its own Enter');
	assert.equal(p.frame.current(), 'speed');
	assert.equal(press('ArrowDown').prevented, true);
	assert.equal(p.document.activeElement, two);
	assert.equal(press('ArrowDown').prevented, false, 'nothing is below the last');
	assert.equal(p.document.activeElement, two);
	assert.equal(press('ArrowUp').prevented, true);
	assert.equal(p.document.activeElement, one);
	assert.equal(press('ArrowUp').prevented, true);
	assert.equal(p.document.activeElement, p.input);

	two.focus();
	const escape = press('Escape');
	assert.equal(escape.stopped, true);
	assert.equal(p.list.hidden, true);
	assert.equal(p.list.children.length, 0);
	assert.equal(p.status.textContent, '');
	assert.equal(p.input.value, '');
	assert.equal(p.document.activeElement, p.input);
	p.input.value = 'kept';
	assert.equal(press('Escape').stopped, false, 'a closed search lets Escape through');
	assert.equal(p.input.value, 'kept');

	const nothing = press('Enter');
	assert.equal(nothing.prevented, true);
	assert.equal(p.frame.current(), 'speed');
	p.type('vitesse');
	p.views.speed.hidden = true;
	assert.equal(press('Enter').prevented, true);
	assert.equal(p.calls.shown.length, 1, 'Enter takes the first result');
	assert.equal(p.views.speed.hidden, false);

	// A click outside closes the search, one inside does not.
	p.type('vitesse');
	p.status.click();
	assert.equal(p.list.hidden, false);
	p.outside.click();
	assert.equal(p.list.hidden, true);
	assert.equal(p.list.children.length, 0);
	assert.equal(p.status.textContent, '');
}

console.log('[OK] answer page frame');
