// tools/test/svelte-site/support/site-static-page.cjs

/**
 * ==============================================================================
 * MODULE: Site Static Page
 * DESCRIPTION:
 * Runs one of the site's plain page scripts in a vm context with a strict
 * stand-in page.
 *
 * FEATURES & RATIONALE:
 * 1. A selector the test did not declare throws, so a script that asks for
 *    anything else fails instead of receiving an empty answer.
 * 2. The script is the file the site serves; only the `import(` keyword is
 *    routed to the test, which vm cannot do without an experimental flag.
 * 3. The pages load these files as modules, so they run in strict mode here.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { withMutant } = require('../../support/mutant-sandbox.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');

const SCRIPTS = repoPaths.abs('site.assets', 'js');

/** One element of the stand-in page. */
class Element {
	constructor(tagName = 'DIV', properties = {}) {
		this.tagName = tagName.toUpperCase();
		this.dataset = {};
		this.attributes = {};
		this.children = [];
		this.parentNode = null;
		this.listeners = [];
		this.queries = new Map();
		this.text = '';
		Object.assign(this, properties);
	}

	/** Declare what a selector answers. */
	on(selector, ...found) {
		this.queries.set(selector, found);
		return this;
	}

	querySelectorAll(selector) {
		if (!this.queries.has(selector)) throw new Error(`Unexpected selector: ${selector}`);
		return this.queries.get(selector);
	}

	querySelector(selector) {
		return this.querySelectorAll(selector)[0] ?? null;
	}

	get textContent() {
		if (this.children.length === 0) return this.text;
		return this.children
			.map((child) => (typeof child === 'string' ? child : child.textContent))
			.join('');
	}

	set textContent(value) {
		this.children = [];
		this.text = String(value);
	}

	append(...nodes) {
		for (const node of nodes) {
			if (typeof node !== 'string') node.parentNode = this;
			this.children.push(node);
		}
	}

	replaceChildren(...nodes) {
		this.children = [];
		this.text = '';
		this.append(...nodes);
	}

	appendChild(node) {
		this.append(node);
		return node;
	}

	replaceWith(node) {
		const siblings = this.parentNode.children;
		siblings[siblings.indexOf(this)] = node;
		node.parentNode = this.parentNode;
		this.parentNode = null;
	}

	remove() {
		if (!this.parentNode) return;
		this.parentNode.children.splice(this.parentNode.children.indexOf(this), 1);
		this.parentNode = null;
	}

	setAttribute(name, value) {
		this.attributes[name] = String(value);
	}

	addEventListener(type, listener, options) {
		this.listeners.push({ type, listener, options });
	}

	/** Deliver an event; returns what the listeners returned, so async ones can be awaited. */
	emit(type, event = {}) {
		const heard = this.listeners.filter((entry) => entry.type === type);
		return Promise.all(
			heard.map((entry) => {
				if (entry.options?.once) this.listeners.splice(this.listeners.indexOf(entry), 1);
				return entry.listener(event);
			})
		);
	}
}

/** A value of the vm's realm as one of this realm, for deepStrictEqual. */
const plain = (value) => JSON.parse(JSON.stringify(value));

/** Let every pending promise chain run. */
async function settle() {
	for (let turn = 0; turn < 5; turn++) await new Promise((resolve) => setImmediate(resolve));
}

/**
 * Run a page script.
 * @param {string} name File name in the site's folder of page scripts.
 * @param {object} globals The globals the page gives the script.
 * @returns {{sandbox: object, done: Promise<void>, window: Element, errors: unknown[][]}}
 */
function run(name, globals = {}) {
	const file = path.join(SCRIPTS, name);
	const source = fs.readFileSync(file, 'utf8').replace(/\bimport\(/g, '__import(');
	const window = new Element('WINDOW');
	const errors = [];
	const sandbox = withMutant({
		URL,
		URLSearchParams,
		addEventListener: (...args) => window.addEventListener(...args),
		console: { error: (...args) => errors.push(args) },
		...globals
	});
	sandbox.window ??= sandbox;
	vm.createContext(sandbox);
	const done = vm.runInContext(`(async () => { 'use strict';${source}\n})()`, sandbox, {
		filename: file
	});
	return { sandbox, done, window, errors };
}

/**
 * Run a test body, failing on an unhandled rejection or a body that never ends.
 * @param {() => Promise<void>} body The test.
 */
function check(body) {
	let finished = false;
	process.on('unhandledRejection', (error) => {
		console.error(error);
		process.exit(1);
	});
	process.on('exit', (code) => {
		if (!finished && code === 0) {
			console.error('[ERROR] The test never reached its end.');
			process.exitCode = 1;
		}
	});
	body().then(
		() => {
			finished = true;
			console.log('[OK] passed');
		},
		(error) => {
			console.error(error);
			process.exit(1);
		}
	);
}

module.exports = { Element, plain, settle, run, check };
