// packages/features/emulator/tests/web/integration/demo_page.js

/**
 * ==============================================================================
 * MODULE: Emulator Demo Page Support
 * DESCRIPTION:
 * Opens the demo page as its server does, without a browser: the page's own
 * markup gives the labels, the choices and the ticked boxes, the aliases are the
 * server's, and the classic scripts run for their globals.
 *
 * FEATURES & RATIONALE:
 * 1. The page's module runs word for word; only the file lookups a bundler
 *    writes (import.meta.glob, ?url, ?raw) are answered here.
 * 2. The clock and the timer are the test's, so a tap lasts what the test says.
 * ==============================================================================
 */

import fs from 'node:fs';
import { registerHooks, stripTypeScriptTypes } from 'node:module';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath, pathToFileURL } from 'node:url';
import demoServer from '../../../vite.config.js';

const { alias } = demoServer.resolve;
const PAGE = path.join(demoServer.root, 'index.html');
const SCRIPT = pathToFileURL(path.join(demoServer.root, 'demo.js')).href;
const asModule = (source) => ({ format: 'module', source, shortCircuit: true });

/** The file an import of the page names through one of the server's aliases. */
function aliased(specifier) {
	const name = Object.keys(alias).find(
		(key) => specifier === key || specifier.startsWith(`${key}/`)
	);
	return name && alias[name] + specifier.slice(name.length);
}

/** Every file as it is on the disk. */
const AS_SHIPPED = { has: () => true, edit: (_file, content) => content };

/** What import.meta.glob answers: a loader for each file of the pattern. */
const glob =
	({ has, edit }) =>
	(pattern, options) => {
		const found = fs.globSync(aliased(pattern));
		if (found.length === 0) throw new Error(`no file for ${pattern}`);
		const raw = options.query === '?raw';
		const read = (file) => {
			const text = fs.readFileSync(file, 'utf8');
			return edit(file, raw ? text : JSON.parse(text));
		};
		return Object.fromEntries(found.filter(has).map((file) => [file, async () => read(file)]));
	};

registerHooks({
	resolve(specifier, context, next) {
		const file = aliased(specifier);
		if (file) return { url: pathToFileURL(file).href.replace('%3F', '?'), shortCircuit: true };
		// The package's modules name each other as compiled (.js); these are their sources.
		const source = /^\.\/.*\.js$/.test(specifier) && context.parentURL?.endsWith('.ts');
		return next(source ? specifier.replace(/\.js$/, '.ts') : specifier, context);
	},
	load(url, context, next) {
		if (url.endsWith('?url')) return asModule(`export default ${JSON.stringify(url)};`);
		if (url.endsWith('.json') && !context.importAttributes?.type)
			return asModule(`export default ${fs.readFileSync(fileURLToPath(url), 'utf8')};`);
		// Compiled as the server does: Node alone refuses a few words of the language.
		if (url.endsWith('.ts'))
			return asModule(
				stripTypeScriptTypes(fs.readFileSync(fileURLToPath(url), 'utf8'), { mode: 'transform' })
			);
		if (!url.startsWith(`${SCRIPT}?`)) return next(url, context);
		const text = fs.readFileSync(fileURLToPath(url), 'utf8');
		return asModule(`import.meta.glob = (...given) => globalThis.__demoGlob(...given);\n${text}`);
	}
});

/** An element of the page: what the demo writes in it, and the handlers it puts on it. */
function element(facts = {}) {
	const handlers = {};
	const children = [];
	return {
		textContent: '',
		hidden: false,
		dataset: {},
		children,
		append: (...nodes) => children.push(...nodes),
		prepend: (...nodes) => children.unshift(...nodes),
		replaceChildren: () => children.splice(0),
		addEventListener: (type, run) => (handlers[type] = run),
		fire: (type, event = {}) => handlers[type](event),
		focus() {
			this.focused = true;
		},
		...facts
	};
}

/** A list of choices, which holds the first one until another is picked. */
const choices = () =>
	element({
		options: [],
		value: '',
		add(option) {
			this.options.push(option);
			if (this.options.length === 1 || option.selected) this.value = option.value;
		}
	});

const field = () =>
	element({
		value: '',
		setSelectionRange(start, end) {
			Object.assign(this, { selectionStart: start, selectionEnd: end });
		}
	});

/** The elements the page's markup names, and its document. */
function pageOf(loadScript) {
	const markup = fs.readFileSync(PAGE, 'utf8');
	const labelled = [...markup.matchAll(/data-label="([a-z_]+)"/g)].map(([, id]) =>
		element({ dataset: { label: id } })
	);
	const form = element({ elements: {}, hidden: true });
	for (const [, name, ticked] of markup.matchAll(/type="checkbox" name="([a-z_]+)"( checked)?/g))
		form.elements[name] = { name, checked: Boolean(ticked), box: true };
	for (const [, name] of markup.matchAll(/<select name="([a-z_]+)"/g))
		form.elements[name] = choices();
	form.elements.caps_word = element();
	const parts = {
		'.emu-status': labelled.find(({ dataset }) => dataset.label === 'loading'),
		'.emu-controls': form,
		'.emu-field textarea': field(),
		'.emu-sample': element(),
		'.emu-metrics dl': element(),
		'.emu-events ol': element()
	};
	const document = {
		querySelector: (selector) => parts[selector],
		querySelectorAll: () => labelled,
		createElement: () => element(),
		head: { append: loadScript }
	};
	return { document, form, labelled, parts };
}

/** What a form sends: a choice's value, a box only when it is ticked. */
class FormValues {
	constructor(form) {
		this.form = form;
	}

	get(name) {
		const control = this.form.elements[name];
		if (control.box) return control.checked ? 'on' : null;
		return control.value;
	}
}

const PAGE_GLOBALS = {
	FormData: FormValues,
	Option: class {
		constructor(text, value, _default, selected = false) {
			Object.assign(this, { text, value, selected });
		}
	}
};

let visits = 0;
/** The classic scripts already run: every visit here shares one global scope. */
const ran = new Set();

/**
 * Opens the page and waits until it is ready, or says why it is not.
 * @param {import('node:test').TestContext} t
 * @param {{broken?: boolean, files?: {has?: (file: string) => boolean,
 *   edit?: (file: string, content: any) => any}}} [options] `broken`: its classic scripts do
 *   not load. `files`: the data files it finds, and what it reads in them.
 */
export async function openDemo(t, { broken = false, files: changed = {} } = {}) {
	const files = { ...AS_SHIPPED, ...changed };
	const stops = broken || files.has !== AS_SHIPPED.has || files.edit !== AS_SHIPPED.edit;
	const clock = { now: 1000 };
	let tick = null;
	const page = pageOf((script) => {
		if (broken) return script.onerror();
		if (!ran.has(script.src))
			vm.runInThisContext(fs.readFileSync(fileURLToPath(script.src), 'utf8'));
		ran.add(script.src);
		return script.onload();
	});
	t.mock.method(performance, 'now', () => clock.now);
	const settled = new Promise((resolve) => {
		Object.assign(globalThis, PAGE_GLOBALS, { document: page.document, __demoGlob: glob(files) });
		t.mock.method(globalThis, 'setInterval', (run) => {
			tick = run;
			resolve(null);
		});
		if (!stops) return;
		// The page rethrows what stopped it, for the browser's console.
		const others = process.listeners('unhandledRejection');
		process.removeAllListeners('unhandledRejection');
		process.once('unhandledRejection', (error) => {
			others.forEach((listener) => process.on('unhandledRejection', listener));
			resolve(error);
		});
	});
	await import(`${SCRIPT}?visit=${++visits}`);
	const error = await settled;
	return { ...page, clock, error, tick: () => tick() };
}
