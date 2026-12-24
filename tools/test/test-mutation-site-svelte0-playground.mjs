// tools/test/test-mutation-site-svelte0-playground.mjs

/**
 * ==============================================================================
 * MODULE: Site Playground Component Mutation Tests
 * DESCRIPTION:
 * Drives the live part of the playground in Chromium over a fake emulator,
 * engine and drawing package that log what they are asked: the field, the
 * board's layers and keys, the counters, the latches and the timer.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../mutation/modules/svelte-site/index.mjs';

const COMPONENT = 'lib/islands/playground/Playground.svelte';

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

/** Before the page's scripts: the flags a case needs, then the common globals. */
async function open(flags = {}, { layout = 'first', allowErrors = false } = {}) {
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

async function assembly() {
	const p = await open();
	await p.ready();
	const log = await p.log();
	// The catalogue is the real one; its labels are left out of what can be loaded.
	assert.deepEqual(
		log.filter(([name]) => name === 'abbreviations'),
		[['abbreviations', 'fr', true, 'playground: no file labels.json']]
	);
	assert.deepEqual(
		log.filter(([name]) => name === 'create'),
		[['create', 'first', '<?xml', ['hotstrings', 'taphold', 'repeat'], { index: 'the index', list: [] }]]
	);
	const layers = ['base', 'shift', 'option', 'shift_option'];
	assert.deepEqual(
		log.filter(([name]) => name === 'viewModel'),
		layers.map((single) => ['viewModel', 'first', 'site_geometry', { single }])
	);
	assert.deepEqual(log.find(([name]) => name === 'renderSvg'), ['renderSvg', { keyRole: 'img' }]);

	// The board is replaced by the four drawings, stripped of what a reader would hear.
	const board = await p.eval(() => {
		const board = document.getElementById('board');
		return {
			classes: board.className,
			boxes: [...board.children].map((box) => box.className),
			first: board.firstElementChild.innerHTML
		};
	});
	assert.equal(board.classes, 'layers');
	assert.deepEqual(board.boxes, ['layer is-shown', 'layer', 'layer', 'layer']);
	const keys = ['KeyA', 'KeyB', 'ShiftLeft', 'ShiftRight', 'AltLeft', 'AltRight']
		.map((code) => `<g data-code="${code}"></g>`)
		.join('');
	assert.equal(
		board.first,
		`<svg aria-hidden="true" focusable="false" data-model="first" data-layer="base">${keys}</svg>`
	);

	// The controls.
	assert.deepEqual(
		await p.page.locator('option').evaluateAll((all) => all.map((o) => [o.value, o.textContent])),
		[
			['first', 'First'],
			['second', 'Second'],
			['gone', 'Gone']
		]
	);
	assert.equal(await p.page.locator('select').inputValue(), 'first');
	assert.equal(await p.page.locator('fieldset').getAttribute('aria-label'), 'Options');
	assert.deepEqual(
		await p.page.locator('input').evaluateAll((all) =>
			all.map((input) => [input.checked, input.parentElement.textContent.trim()])
		),
		[
			[true, 'Abbr'],
			[true, 'Hold'],
			[true, 'Repeat']
		]
	);
	assert.equal(await p.eval(() => document.activeElement.tagName), 'TEXTAREA');
	assert.deepEqual(await p.figures(), ['0', '0']);
	assert.equal(await p.said(), '');

	// A later choice assembles again; the catalogue is read once.
	await p.page.selectOption('select', 'second');
	await p.page.waitForFunction(() => document.querySelector('#board svg').dataset.model === 'second');
	let next = await p.log();
	assert.equal(next.filter(([name]) => name === 'abbreviations').length, 0);
	assert.deepEqual(next.find(([name]) => name === 'create').slice(1, 2), ['second']);
	assert.deepEqual(next.find(([name]) => name === 'create')[4], { index: 'the index', list: [] });
	await p.page.locator('input').nth(1).uncheck();
	await p.page.waitForFunction(() => window.__log.some(([name]) => name === 'renderSvg'));
	next = await p.log();
	assert.deepEqual(next.find(([name]) => name === 'create')[3], ['hotstrings', 'repeat']);
	await p.page.locator('input').nth(0).uncheck();
	await p.page.waitForFunction(() => window.__log.some(([name]) => name === 'renderSvg'));
	next = await p.log();
	assert.deepEqual(next.find(([name]) => name === 'create').slice(3), [['repeat'], null]);
	assert.equal(await p.page.locator('#board > div').count(), 4);
}

async function typing() {
	const p = await open();
	await p.ready();
	await p.log();

	// An ordinary key: kept from the browser, counted, lowered, written.
	await p.queue([{ op: 'text', text: 'ab' }]);
	assert.equal(await p.key('keydown', 'KeyA', { at: 500 }), true);
	assert.deepEqual(await p.log(), [
		['keydown', { code: 'KeyA', shift: false, at: 500 }],
		['applyOps', { value: '', start: 0, end: 0 }]
	]);
	assert.deepEqual(await p.field(), ['ab', 2, 2]);
	assert.deepEqual(await p.figures(), ['1', '2']);
	assert.deepEqual(await p.down(), ['base:KeyA']);

	// A repeat is not counted; Shift moves the key to the layer shown.
	await p.key('keydown', 'KeyA', { at: 510, repeat: true, shiftKey: true });
	assert.deepEqual(await p.figures(), ['1', '2']);
	assert.deepEqual(await p.shown(), ['shift']);
	assert.deepEqual(await p.down(), ['shift:KeyA']);
	await p.log();

	// Its release: time never goes back, and no key stays lowered.
	await p.queue([]);
	assert.equal(await p.key('keyup', 'KeyA', { at: 300 }), true);
	assert.deepEqual(await p.log(), [['keyup', { code: 'KeyA', at: 510 }]]);
	assert.deepEqual(await p.shown(), ['base']);
	assert.deepEqual(await p.down(), []);
	// A key never seen going down is left to the browser.
	assert.equal(await p.key('keyup', 'KeyA', { at: 600 }), false);
	assert.equal(await p.key('keyup', 'KeyB', { at: 600 }), false);
	// A key the browser keeps.
	assert.equal(await p.key('keydown', 'Tab', { at: 600 }), false);
	assert.deepEqual(await p.log(), []);

	// The four layers.
	const layers = [
		[{ shiftKey: true }, 'shift'],
		[{ modifierAltGraph: true }, 'option'],
		[{ modifierAltGraph: true, shiftKey: true }, 'shift_option'],
		[{}, 'base']
	];
	for (const [modifiers, layer] of layers) {
		await p.key('keydown', 'KeyB', { at: 700, ...modifiers });
		assert.deepEqual(await p.shown(), [layer]);
		assert.deepEqual(await p.down(), [`${layer}:KeyB`]);
		await p.key('keyup', 'KeyB', { at: 710, ...modifiers });
		assert.deepEqual(await p.shown(), [layer]);
		assert.deepEqual(await p.down(), []);
	}
	await p.log();

	// The layer already shown is not toggled again.
	await p.eval(() => {
		window.__changes = [];
		new MutationObserver((all) => window.__changes.push(...all.map((m) => m.target.className))).observe(
			document.getElementById('board'),
			{ subtree: true, attributes: true, attributeFilter: ['class'], childList: true }
		);
	});
	await p.key('keydown', 'Digit1', { at: 720 });
	await p.key('keyup', 'Digit1', { at: 720 });
	assert.deepEqual(await p.eval(() => window.__changes), []);
	// A code with a quote in it finds no key and breaks nothing.
	await p.key('keydown', 'A"]', { at: 730 });
	await p.key('keyup', 'A"]', { at: 730 });
	await p.log();

	// No operation: the field is left as the reader put it.
	await p.eval(() => (document.querySelector('textarea').value = 'untouched'));
	await p.queue([]);
	await p.key('keydown', 'KeyB', { at: 800 });
	assert.deepEqual((await p.log()).map(([name]) => name), ['keydown']);
	assert.equal((await p.field())[0], 'untouched');

	// The reader's own edit becomes the text; the selection is the field's.
	await p.page.locator('textarea').fill('hello');
	assert.deepEqual(await p.log(), [['reset']]);
	await p.eval(() => document.querySelector('textarea').setSelectionRange(1, 3));
	const written = (await p.figures())[1];
	// Erasing writes nothing and takes nothing back.
	await p.queue([{ op: 'erase', count: 2 }]);
	await p.key('keydown', 'KeyB', { at: 810 });
	assert.deepEqual((await p.log())[1], ['applyOps', { value: 'hello', start: 1, end: 3 }]);
	assert.deepEqual(await p.field(), ['hel', 3, 3]);
	assert.equal((await p.figures())[1], written);

	// What a field cannot do is said.
	const said = [
		[{ op: 'shortcut', mods: ['ctrl', 'shift'], char: 'c' }, 'Shortcut ctrl + shift + c'],
		[{ op: 'shortcut', mods: ['cmd'], code: 'F5' }, 'Shortcut cmd + F5'],
		[{ op: 'action', action: 'next_tab_now' }, 'Action next tab now'],
		[{ op: 'layer', active: true }, 'Layer on'],
		[{ op: 'other' }, 'Layer on'],
		[{ op: 'layer', active: false }, ''],
		[{ op: 'caps', active: true }, 'CapsWord on'],
		[{ op: 'caps', active: false }, '']
	];
	for (const [op, words] of said) {
		await p.queue([op]);
		await p.key('keydown', 'KeyB', { at: 900 });
		assert.equal(await p.said(), words, JSON.stringify(op));
	}

	// Clear empties everything and gives the field back the focus.
	await p.queue([{ op: 'layer', active: true }, { op: 'text', text: 'xy' }]);
	await p.key('keydown', 'KeyA', { at: 910 });
	await p.log();
	await p.page.click('button');
	assert.deepEqual(await p.log(), [['reset']]);
	assert.deepEqual(await p.field(), ['', 0, 0]);
	assert.deepEqual(await p.figures(), ['0', '0']);
	assert.equal(await p.said(), '');
	assert.equal(await p.eval(() => document.activeElement.tagName), 'TEXTAREA');
	await p.queue([{ op: 'text', text: 'z' }]);
	await p.key('keydown', 'KeyA', { at: 920 });
	assert.deepEqual((await p.log())[1], ['applyOps', { value: '', start: 0, end: 0 }]);
}

async function touching() {
	const p = await open();
	await p.ready();
	await p.log();
	const key = (code) => `#board .is-shown [data-code="${code}"]`;
	const press = (at, shift, option, code) => [
		'keydown',
		{ code, key: '', repeat: false, caps: false, ctrl: false, alt: false, win: false, shift, option, at }
	];

	// Outside a key, nothing.
	assert.equal(await p.touch('#board'), false);
	assert.deepEqual(await p.log(), []);

	// A first touched key types with no modifier at all.
	await p.touch(key('KeyB'));
	assert.deepEqual((await p.log())[0], press(0, false, false, 'KeyB'));
	await p.page.click('button');
	await p.log();

	// The modifiers latch and show their layer, without typing.
	const latches = [
		['ShiftLeft', 'shift'],
		['ShiftRight', 'base'],
		['AltLeft', 'option'],
		['ShiftRight', 'shift_option'],
		['AltRight', 'shift']
	];
	for (const [code, layer] of latches) {
		assert.equal(await p.touch(key(code)), true);
		assert.deepEqual(await p.shown(), [layer], code);
	}
	assert.deepEqual(await p.log(), []);
	assert.deepEqual(await p.figures(), ['0', '0']);

	// The next key takes the latches, which then fall.
	await p.eval(() => (window.__now = 40));
	await p.queue([{ op: 'text', text: 'A' }], [{ op: 'text', text: 'b' }]);
	assert.equal(await p.touch(key('KeyA')), true);
	const log = await p.log();
	assert.deepEqual(log[0], press(40, true, false, 'KeyA'));
	assert.deepEqual(log[2], ['keyup', { code: 'KeyA', at: 40 }]);
	assert.deepEqual(await p.field(), ['Ab', 2, 2]);
	assert.deepEqual(await p.figures(), ['1', '2']);
	assert.deepEqual(await p.shown(), ['base']);
	await p.touch(key('AltRight'));
	await p.eval(() => (window.__now = 10));
	await p.touch(key('KeyB'));
	assert.deepEqual((await p.log())[0], press(40, false, true, 'KeyB'));
	await p.eval(() => (window.__now = 70));
	await p.touch(key('KeyB'));
	const last = await p.log();
	assert.deepEqual(last[0], press(70, false, false, 'KeyB'));
	assert.deepEqual(await p.figures(), ['3', '2']);

	// The timer ticks the emulator and writes what it answers.
	assert.deepEqual(await p.eval(() => window.__timers.map(({ ms }) => ms)), [20]);
	await p.eval(() => {
		window.__now = 90;
		window.__tickOps.push([{ op: 'text', text: 'T' }]);
		window.__timers[0].run();
	});
	assert.deepEqual(await p.eval(() => window.__ticks), [90]);
	assert.deepEqual(await p.field(), ['AbT', 3, 3]);

	// Unmounted, the timer is stopped and the board is no longer heard.
	await p.log();
	await p.view.unmount();
	assert.deepEqual(await p.eval(() => window.__cleared), [1]);
	assert.equal(await p.touch(key('KeyA')), false);
	assert.deepEqual(await p.log(), []);
}

async function beforeItIsReady() {
	const p = await open({ __holdAbbreviations: true });
	await p.page.waitForFunction(() => window.__release);
	await p.log();
	// Every way in is quiet while there is no emulator.
	assert.equal(await p.key('keydown', 'KeyA'), false);
	assert.equal(await p.key('keyup', 'KeyA'), false);
	assert.equal(await p.touch('#board [data-code]'), false);
	assert.equal(await p.touch('#board'), false);
	await p.page.locator('textarea').fill('early');
	await p.eval(() => window.__timers[0].run());
	await p.page.click('button');
	assert.equal((await p.field())[0], '');
	assert.deepEqual(await p.log(), []);

	// A choice made meanwhile wins over the answer that comes late.
	await p.page.locator('input').nth(0).uncheck();
	await p.ready();
	await p.log();
	await p.eval(async () => {
		window.__release();
		await new Promise((done) => setTimeout(done, 50));
	});
	assert.deepEqual(await p.log(), []);
}

async function failures() {
	const cases = [
		[{}, { layout: 'gone' }, /playground: no file no\/such\.keylayout/],
		[{ __refuse: true }, {}, /refused to create/]
	];
	for (const [flags, options, message] of cases) {
		const p = await open(flags, { ...options, allowErrors: true });
		await p.page.waitForFunction(() => document.querySelector('[role=status]')?.textContent);
		assert.equal(await p.said(), 'Failed');
		assert.equal(p.view.errors.length, 1);
		assert.match(p.view.errors[0].message, message);
	}
	// The same failure of a later choice.
	const p = await open({}, { allowErrors: true });
	await p.ready();
	assert.equal(await p.said(), '');
	await p.page.selectOption('select', 'gone');
	await p.page.waitForFunction(() => document.querySelector('[role=status]').textContent);
	assert.equal(await p.said(), 'Failed');
	assert.match(p.view.errors[0].message, /playground: no file no\/such\.keylayout/);
}

await run('site playground component', async () => {
	await assembly();
	await typing();
	await touching();
	await beforeItIsReady();
	await failures();
});
