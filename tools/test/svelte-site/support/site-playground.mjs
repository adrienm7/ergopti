// tools/test/svelte-site/support/site-playground.mjs

/**
 * ==============================================================================
 * MODULE: Site Playground Test Fixture
 * DESCRIPTION:
 * Mounts the live part of the playground in Chromium over a fake emulator,
 * engine and drawing package that log what they are asked, or renders its markup.
 * ==============================================================================
 */

import { openSite } from '../../../mutation/modules/svelte-site/index.mjs';

const WORDS = {
	options: 'Options',
	layout: 'Layout',
	field: 'Field',
	leave: 'Leave',
	keys: 'keys',
	written: 'written',
	clear: 'Clear',
	hotstrings: 'Abbr',
	taphold: 'Hold',
	repeat: 'Repeat',
	shortcut: 'Shortcut',
	action: 'Action',
	layer: 'Layer on',
	capsword: 'CapsWord on',
	failed: 'Failed'
};

const ENGINE = `
export const FEATURES = ['hotstrings', 'taphold', 'repeat'];
export const browserKeeps = (event) => event.code === 'Tab';
export async function loadAbbreviations(language, read) {
	const index = await read('index.json');
	let labels = 'read';
	try {
		await read('labels.json');
	} catch (error) {
		labels = error.message;
	}
	window.__log.push(['abbreviations', language, Array.isArray(index.families), labels]);
	if (window.__holdAbbreviations) await new Promise((done) => (window.__release = done));
	return { index: 'the index', list: [] };
}
export function createPlayground({ entry, text, features, hotstrings }) {
	window.__log.push(['create', entry.id, text.slice(0, 5), [...features], hotstrings ?? null]);
	if (window.__refuse) throw new Error('refused to create');
	const answer = (name) => (event) => {
		window.__log.push([name, event]);
		return window.__ops.shift() ?? [];
	};
	return {
		emulator: {
			keydown: answer('keydown'),
			keyup: answer('keyup'),
			tick: (at) => {
				window.__ticks.push(at);
				return window.__tickOps.shift() ?? [];
			},
			reset: () => window.__log.push(['reset'])
		},
		model: { id: entry.id }
	};
}`;

const EMULATOR = `
export const OPS = { TEXT: 'text', SHORTCUT: 'shortcut', ACTION: 'action', LAYER: 'layer', CAPS_WORD: 'caps' };
export function applyOps(state, ops) {
	window.__log.push(['applyOps', state]);
	let { value, start, end } = state;
	const rest = [];
	for (const op of ops) {
		if (op.op === 'text') {
			value = value.slice(0, start) + op.text + value.slice(end);
			start = end = start + op.text.length;
		} else if (op.op === 'erase') {
			value = value.slice(0, -op.count);
			start = end = value.length;
		} else rest.push(op);
	}
	return { state: { value, start, end }, rest };
}
export const fromKeyboardEvent = (event) => ({ code: event.code, shift: event.shiftKey });`;

const KEYVIZ = `
export const getGeometry = (id) => ({ geometry: id });
export function buildViewModel(model, geometry, options) {
	window.__log.push(['viewModel', model.id, geometry.geometry, options]);
	return { model, layer: options.single };
}
export function renderSvg(view, options) {
	window.__log.push(['renderSvg', options]);
	const key = (code) => '<g data-code="' + code + '" tabindex="0" role="img" aria-label="k"></g>';
	return '<svg data-model="' + view.model.id + '" data-layer="' + view.layer + '" role="img" aria-hidden="false">' +
		['KeyA', 'KeyB', 'ShiftLeft', 'ShiftRight', 'AltLeft', 'AltRight'].map(key).join('') + '</svg>';
}`;

const LAYOUTS = `
export const CATALOGUE = [
	{ id: 'first', name: 'First', geometry: 'iso', file: 'ergopti/ergopti.keylayout' },
	{ id: 'wide', name: 'Wide', geometry: 'ansi', file: 'bepo/bepo.keylayout' },
	{ id: 'second', name: 'Second', file: 'bepo/bepo.keylayout' },
	{ id: 'gone', name: 'Gone', geometry: 'iso', file: 'no/such.keylayout' }
];`;

const FAKES = {
	'lib/islands/playground/engine.js': ENGINE,
	'@ergopti/emulator': EMULATOR,
	'@ergopti/keyviz': KEYVIZ,
	'@ergopti/layouts': LAYOUTS,
	'lib/keyboard/siteGeometry.js': { SITE_GEOMETRY: 'site_geometry' }
};

const WRAPPER = {
	source:
		`<script>import Playground from '#lib/islands/playground/Playground.svelte';\n` +
		`let { words, layout, language } = $props();\n` +
		`const board = document.getElementById('board');</script>\n` +
		`<Playground {words} {board} {layout} {language} />`
};

/** The page's own globals: the log, the queued operations, a clock and a timer of the test. */
function fakes() {
	window.__log = [];
	window.__ops = [];
	window.__ticks = [];
	window.__tickOps = [];
	window.__timers = [];
	window.__cleared = [];
	window.__now = 0;
	performance.now = () => window.__now;
	window.setInterval = (run, ms) => window.__timers.push({ run, ms });
	window.clearInterval = (id) => window.__cleared.push(id);
}

/** The markup of the live part before any script runs in the page. */
export function renderPlayground(layout) {
	return openSite({ stubs: FAKES }).render('lib/islands/playground/Playground.svelte', {
		words: WORDS,
		layout,
		language: 'fr'
	});
}

/** Before the page's scripts: the flags a case needs, then the common globals. */
export async function openPlayground(flags = {}, { layout = 'first', allowErrors = false } = {}) {
	const site = openSite({ stubs: FAKES });
	const source = `(${fakes})(); Object.assign(window, ${JSON.stringify(flags)});`;
	const view = await site.mount(
		WRAPPER,
		{ words: WORDS, layout, language: 'fr' },
		{
			html: '<div id="board"><span data-code="ShiftLeft">old</span></div>',
			init: source,
			allowErrors
		}
	);
	const page = view.page;
	const eval_ = (run, arg) => page.evaluate(run, arg);
	return {
		view,
		page,
		eval: eval_,
		/** The log since the last call. */
		log: () => eval_(() => window.__log.splice(0)),
		queue: (...answers) => eval_((list) => window.__ops.push(...list), answers),
		ready: () => page.waitForFunction(() => document.querySelector('#board .is-shown')),
		/** A key event of the field; true when the component kept it from the browser. */
		key: (type, code, { at = 0, ...init } = {}) =>
			eval_(
				([type, code, at, init]) => {
					const event = new KeyboardEvent(type, { code, bubbles: true, cancelable: true, ...init });
					Object.defineProperty(event, 'timeStamp', { value: at });
					document.querySelector('textarea').dispatchEvent(event);
					return event.defaultPrevented;
				},
				[type, code, at, init]
			),
		touch: (selector) =>
			eval_((selector) => {
				const event = new PointerEvent('pointerdown', { bubbles: true, cancelable: true });
				document.querySelector(selector).dispatchEvent(event);
				return event.defaultPrevented;
			}, selector),
		figures: () => page.locator('.figures strong').allTextContents(),
		said: () => page.locator('[role=status]').textContent(),
		field: () =>
			eval_(() => {
				const field = document.querySelector('textarea');
				return [field.value, field.selectionStart, field.selectionEnd];
			}),
		shown: () =>
			eval_(() =>
				[...document.querySelectorAll('#board .is-shown svg')].map((svg) => svg.dataset.layer)
			),
		down: () =>
			eval_(() =>
				[...document.querySelectorAll('#board .is-down')].map(
					(key) => `${key.closest('svg').dataset.layer}:${key.dataset.code}`
				)
			)
	};
}
