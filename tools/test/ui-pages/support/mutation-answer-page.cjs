// tools/test/ui-pages/support/mutation-answer-page.cjs

/**
 * ==============================================================================
 * MODULE: Answer Page Test Window
 * DESCRIPTION:
 * A small DOM with a real selector matcher and a window of views wired by
 * AnswerPage: an unknown or empty selector throws as a browser would.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const SOURCES = ['answer_drawing.js', 'answer_page.js'].map((file) =>
	fs.readFileSync(path.join(shared('ui'), file), 'utf8')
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

/** The document and its four views in two tabs; `skip` lists parts left out. */
function buildDom(options) {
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
	block.clientWidth = 748;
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
	return {
		document,
		el,
		root,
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
		main
	};
}

/**
 * A window with four views in two tabs.
 * @param {object} [options] `skip` lists parts left out; `wire` overrides wire()'s options.
 */
function page(options = {}) {
	const parts = buildDom(options);
	const { document, nav, block } = parts;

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
		...parts,
		context,
		window,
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

module.exports = { current, page };
