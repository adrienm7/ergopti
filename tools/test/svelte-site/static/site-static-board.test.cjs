// tools/test/svelte-site/static/site-static-board.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Layers Test
 * DESCRIPTION:
 * Behavior of the page script board.js on a stand-in figure: the list, the keys
 * of the drawing and the buttons under it, which all show the same layer.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, settle, run, check } = require('../support/site-static-page.cjs');
const { TreeElement } = require('../support/site-static-tree.cjs');

const el = (...args) => new TreeElement(...args);
const words = {
	layers: {
		base: { name: 'Alone', caption: 'is alone' },
		shift: { name: 'Shift', caption: 'is Shift' },
		option: { name: 'AltGr', caption: 'is AltGr' },
		'shift-option': { name: 'Both', caption: 'is both' }
	},
	dead: 'Dead {name}',
	after: { base: 'after {name}', shift: 'after {name} and Shift' },
	names: { grave: 'Grave' }
};

/** Each drawing: its layer, its dead key, where its keys lead and which are held. */
const DRAWINGS = {
	base: {
		layer: 'base',
		dead: null,
		moves: { shift: 'shift', option: 'option', grave: 'dead-grave-base', dot: 'dead-dot-base' },
		held: []
	},
	shift: {
		layer: 'shift',
		dead: null,
		moves: { shift: '', option: 'shift-option', grave: 'dead-grave-base' },
		held: ['shift']
	},
	option: {
		layer: 'option',
		dead: null,
		moves: { shift: 'shift-option', option: '' },
		held: ['option']
	},
	'shift-option': {
		layer: 'shift-option',
		dead: null,
		moves: { shift: 'option', option: 'shift' },
		held: ['shift', 'option']
	},
	'dead-grave-base': {
		layer: 'base',
		dead: 'grave',
		moves: { shift: 'dead-grave-shift', option: 'option', grave: '' },
		held: ['grave']
	},
	'dead-grave-shift': {
		layer: 'shift',
		dead: 'grave',
		moves: { shift: 'dead-grave-base', option: 'shift-option', grave: '' },
		held: ['grave', 'shift']
	},
	'dead-dot-base': { layer: 'base', dead: 'dot', sign: '˙', moves: { dot: '' }, held: ['dot'] }
};

/** The keys of every drawing: a letter, two Shifts, AltGr and two dead keys. */
function drawn(id) {
	const { held, ...said } = DRAWINGS[id];
	const key = (dataset, sign) => {
		const mark = 'deadState' in dataset ? 'keyviz-dead-open' : 'keyviz-pressed';
		const isHeld = held.includes(dataset.modifier ?? dataset.deadState);
		return el(
			'g',
			{ dataset, classes: `keyviz-key ${isHeld ? mark : ''}` },
			el('text', { classes: 'keyviz-legend', text: sign })
		);
	};
	return el(
		'svg',
		{ dataset: { board: JSON.stringify(said) } },
		key({}, 'a'),
		key({ modifier: 'shift' }, 'Shift'),
		key({ modifier: 'shift' }, 'Shift'),
		key({ modifier: 'option' }, 'AltGr'),
		key({ deadState: 'grave' }, '`'),
		key({ deadState: 'dot' }, '˙')
	);
}

const option = (value) => ({ value, text: `Layer ${value}`, dataset: { caption: `is ${value}` } });

/** The figure of a page: its drawings, the one to replace them, its list or its buttons. */
function pageFigure({ hasList, buttons, source }) {
	const drawings = [
		el('div', { dataset: { layer: 'base' }, offsetParent: {} }, drawn('base')),
		...(hasList
			? [el('div', { dataset: { layer: 'shift' }, offsetParent: null }, drawn('shift'))]
			: [])
	];
	const chosen = el('div', { classes: 'chosen', hidden: true });
	Object.defineProperty(chosen, 'innerHTML', {
		set: (id) => {
			chosen.children = [];
			chosen.append(drawn(id));
		}
	});
	const caption = el('p', { classes: 'chosen' });
	const list = el('select', {
		value: '',
		options: ['base', 'shift', 'option', 'dead-grave'].map(option)
	});
	const pressed = hasList
		? []
		: ['shift', 'option', 'grave'].map((press) =>
				el('button', { dataset: { press }, offsetParent: buttons === 'shown' ? {} : null })
			);
	const figure = el(
		'figure',
		{ classes: 'board', dataset: { label: 'Board', failed: 'No drawing' } },
		...drawings,
		chosen,
		...pressed,
		...(hasList ? [list] : []),
		caption
	);
	if (source) Object.assign(figure.dataset, { source: '/layers', words: JSON.stringify(words) });
	return { figure, drawings, chosen, caption, list, pressed };
}

/**
 * A figure over the drawings, and board.js run on it, its requests held for the test to answer.
 * @param {{list?: boolean, buttons?: 'shown'|'hidden', source?: boolean}} [given] A list of
 *   layers with a drawing for each width, or buttons; a figure without a source is a picture.
 */
function board({ list: hasList = false, buttons = 'hidden', source = true } = {}) {
	const { figure, drawings, chosen, caption, list, pressed } = pageFigure({
		hasList,
		buttons,
		source
	});
	const document = new Element('document', { activeElement: null })
		.on('.board', figure)
		.on('.board[data-source]', ...(source ? [figure] : []));
	TreeElement.prototype.focus = function () {
		document.activeElement = this;
	};
	const requests = [];
	const timers = [];
	let window;
	const page = run('board.js', {
		document,
		performance: { now: () => 0 },
		setTimeout: (task, delay) => timers.push({ task, delay }),
		removeEventListener: (type, listener) => {
			window.listeners = window.listeners.filter((entry) => entry.listener !== listener);
		},
		fetch: (url) => new Promise((resolve, reject) => requests.push({ url, resolve, reject }))
	});
	window = page.window;
	const answer = async (request, ok = true) => {
		const { url } = request;
		const text = async () => /\/layers\/(.*)\.svg$/.exec(url)[1];
		request.resolve({ ok, status: ok ? 200 : 404, url, text });
		await settle();
	};
	/** Answer what was asked, until nothing more is. */
	const answerAll = async () => {
		await settle();
		while (requests.some(({ done }) => !done))
			for (const request of requests.filter(({ done }) => !done)) {
				request.done = true;
				await answer(request);
			}
	};
	const box = () => (chosen.hidden ? drawings.find(({ offsetParent }) => offsetParent) : chosen);
	const keys = (action) =>
		box()
			.querySelectorAll('.keyviz-key')
			.filter(({ dataset }) => action === (dataset.modifier ?? dataset.deadState));
	// The script's answer is not awaited: it comes with the drawing the test holds back.
	const press = async (action, at = 0) => {
		keys(action)[at].dispatch('click');
		await answerAll();
	};
	const choose = async (value) => {
		list.value = value;
		list.emit('change');
		await settle();
	};
	const shown = () => JSON.parse(box().querySelector('svg').dataset.board);
	return {
		...{ figure, list, drawings, chosen, caption, buttons: pressed, document, window },
		...{ requests, timers, errors: page.errors, answer, answerAll, box, keys, press, choose, shown }
	};
}

/** A key goes down under a finger and stays seen for a tap, whatever it does. */
async function everyKeyGoesDown() {
	const { keys, window, timers, requests } = board();
	const [letter] = keys(undefined);
	await letter.children[0].dispatch('pointerdown');
	assert.ok(letter.classList.contains('is-down'), 'the key under its letter goes down');
	await window.emit('pointerup');
	assert.ok(letter.classList.contains('is-down'), 'a tap stays seen');
	assert.equal(timers.length, 1);
	assert.ok(timers[0].delay > 50);
	timers[0].task();
	assert.ok(!letter.classList.contains('is-down'));
	assert.deepEqual(
		window.listeners.filter(({ type }) => type.startsWith('pointer')),
		[],
		'nothing is left listening'
	);
	assert.equal(requests.length, 0, 'a key that types asks for no layer');
}

/** A figure that explains one layer stays a picture: a key that goes down would promise more. */
async function picturesStayStill() {
	const { box, window, requests } = board({ source: false });
	const keys = box().querySelectorAll('.keyviz-key');
	assert.ok(keys.length > 1);
	for (const key of keys) {
		await key.children[0].dispatch('pointerdown');
		await key.children[0].dispatch('click');
		assert.ok(!key.classList.contains('is-down'));
		assert.equal(key.getAttribute('tabindex'), null);
	}
	assert.deepEqual([requests, window.listeners], [[], []]);
}

/** Shift lights both Shifts and goes back; with AltGr it opens the third layer. */
async function modifiersStayOn() {
	const { press, shown, keys, caption, figure, chosen, requests, buttons } = board();
	const isHeld = (action) =>
		keys(action).map((key) => [
			key.classList.contains('keyviz-pressed'),
			key.getAttribute('aria-pressed')
		]);
	assert.deepEqual(isHeld('shift'), [
		[false, 'false'],
		[false, 'false']
	]);
	await press('shift', 1);
	assert.equal(shown().layer, 'shift');
	assert.deepEqual(isHeld('shift'), [
		[true, 'true'],
		[true, 'true']
	]);
	assert.equal(caption.textContent, 'is Shift');
	assert.equal(chosen.attributes['aria-label'], 'Board. Shift');
	assert.ok(figure.hasAttribute('data-drawn'));
	assert.deepEqual(
		buttons.map((button) => button.getAttribute('aria-pressed')),
		['true', 'false', 'false'],
		'the buttons say it too'
	);
	await press('option');
	assert.equal(shown().layer, 'shift-option');
	await press('shift');
	assert.equal(shown().layer, 'option');
	await press('option');
	assert.equal(shown().layer, 'base');
	assert.equal(chosen.hidden, true, 'the page’s own drawing is back');
	assert.ok(!figure.hasAttribute('data-drawn'));
	assert.equal(caption.textContent, 'is alone');
	await press('shift');
	const asked = requests.map(({ url }) => url);
	assert.equal(new Set(asked).size, asked.length, 'a layer is fetched once');
	await press(undefined);
	assert.equal(shown().layer, 'shift', 'a letter changes no layer');
}

/** A dead key shows what follows it, named by its name or by its sign. */
async function deadKeysOpen() {
	const { press, shown, keys, caption, chosen } = board();
	assert.equal(keys('grave')[0].getAttribute('aria-label'), 'Dead Grave');
	assert.equal(keys('dot')[0].getAttribute('aria-label'), 'Dead ˙');
	await press('grave');
	assert.deepEqual([shown().dead, caption.textContent], ['grave', 'after Grave']);
	assert.equal(keys('grave')[0].getAttribute('aria-pressed'), 'true');
	await press('shift');
	assert.equal(caption.textContent, 'after Grave and Shift');
	assert.equal(chosen.attributes['aria-label'], 'Board. Dead Grave + Shift');
	await press('grave');
	assert.equal(shown().dead, null);
	await press('dot');
	assert.equal(caption.textContent, 'after ˙');
	assert.equal(keys('shift')[0].hasAttribute('tabindex'), false, 'a key that leads nowhere');
}

/** Quick presses are followed one after another, each from the layer before it. */
async function quickPressesQueue() {
	const { keys, answerAll, shown } = board();
	keys('shift')[0].dispatch('click');
	keys('option')[0].dispatch('click');
	await answerAll();
	assert.equal(shown().layer, 'shift-option');
}

/** The keys that change the layer are buttons behind one tab stop. */
async function keyboardWalksTheKeys() {
	const { keys, box, document, answerAll, shown } = board();
	assert.equal(box().getAttribute('role'), 'toolbar');
	assert.equal(box().children[0].hasAttribute('aria-hidden'), false);
	assert.equal(keys(undefined)[0].getAttribute('aria-hidden'), 'true', 'a letter is drawn only');
	const stops = ['shift', 'option', 'grave', 'dot'].flatMap((action) => keys(action));
	assert.deepEqual(
		stops.map((key) => key.getAttribute('tabindex')),
		['0', '-1', '-1', '-1', '-1']
	);
	const [first, second] = stops;
	assert.equal(first.getAttribute('role'), 'button');
	document.activeElement = first;
	const sent = await first.dispatch('keydown', { key: 'ArrowRight' });
	assert.ok(sent.prevented);
	assert.equal(document.activeElement, second);
	assert.deepEqual(
		[first, second].map((key) => key.getAttribute('tabindex')),
		['-1', '0']
	);
	await first.dispatch('keydown', { key: 'ArrowLeft' });
	assert.equal(document.activeElement, stops.at(-1), 'round the ends');
	const passed = await first.dispatch('keydown', { key: 'Tab' });
	assert.equal(passed.prevented, undefined, 'Tab leaves the drawing');

	document.activeElement = second;
	second.dispatch('keydown', { key: ' ', repeat: true });
	second.dispatch('keydown', { key: ' ' });
	await answerAll();
	assert.equal(shown().layer, 'shift', 'held down, a key presses once');
	assert.equal(document.activeElement, keys('shift')[1], 'the focus stays on the same key');
}

/** Under buttons larger than the keys, the drawing is a picture a finger can still touch. */
async function phonesHaveButtons() {
	const { box, keys, buttons, answerAll, shown, press, figure, requests } = board({
		buttons: 'shown'
	});
	assert.equal(box().getAttribute('role'), 'img');
	assert.equal(box().children[0].getAttribute('aria-hidden'), 'true');
	assert.ok(keys('shift').every((key) => !key.hasAttribute('tabindex')));
	await figure.dispatch('pointerenter');
	const near = requests.length;
	assert.equal(near, 4, 'the layers one press away come before the press');
	await answerAll();
	buttons[2].dispatch('click');
	await answerAll();
	assert.equal(shown().dead, 'grave');
	assert.equal(buttons[2].getAttribute('aria-pressed'), 'true');
	await press('grave');
	assert.equal(shown().dead, null, 'a touch of the drawn key does the same');
}

/** The list follows the width until a layer is chosen, then the keys as well. */
async function listAndKeysAgree() {
	const { list, drawings, window, choose, answer, requests, press, shown, caption, chosen } = board(
		{
			list: true
		}
	);
	assert.equal(list.value, 'base', 'the list says what the stylesheet shows');
	const show = (at) => drawings.forEach((box, i) => (box.offsetParent = i === at ? {} : null));
	show(1);
	await window.emit('resize');
	assert.equal(list.value, 'shift');
	show(0);
	await window.emit('resize');
	assert.equal(list.value, 'base');

	await choose('option');
	assert.equal(requests[0].url, '/layers/option.svg');
	await answer(requests[0]);
	assert.equal(shown().layer, 'option');
	assert.equal(caption.textContent, 'is option', 'the list’s own caption');
	assert.equal(chosen.attributes['aria-label'], 'Board. Layer option');
	await window.emit('resize');
	assert.equal(list.value, 'option', 'after a choice, a resize leaves it alone');

	await press('option');
	assert.equal(list.value, 'base');
	await press('grave');
	assert.equal(list.value, 'dead-grave', 'a layer with no line is told by the one it starts with');
}

/** A layer that does not come leaves the last one and says so; it is asked again. */
async function failuresKeepTheLast() {
	const { list, choose, answer, requests, caption, chosen, errors, shown, press, keys } = board({
		list: true
	});
	await choose('option');
	await answer(requests[0], false);
	assert.equal(list.value, 'base');
	assert.equal(caption.textContent, 'No drawing');
	assert.equal(chosen.hidden, true);
	assert.equal(errors[0][0], '[board] The layer did not come:');
	assert.equal(errors[0][1].message, '/layers/option.svg: 404');
	requests[0].done = true;
	await press('option');
	assert.equal(shown().layer, 'option', 'the next press asks again');
	keys('shift')[0].dispatch('click');
	await settle();
	requests.at(-1).reject(new Error('offline'));
	requests.at(-1).done = true;
	await settle();
	assert.equal(shown().layer, 'option');
	assert.equal(list.value, 'option');
	assert.equal(errors[1][1].message, 'offline');

	// The answer of a layer no longer chosen is dropped.
	const before = requests.length;
	choose('shift');
	await settle();
	choose('dead-grave-base');
	await settle();
	await answer(requests[before + 1]);
	await answer(requests[before]);
	assert.equal(shown().dead, 'grave');
	assert.equal(errors.length, 2);
}

check(async () => {
	await picturesStayStill();
	await everyKeyGoesDown();
	await modifiersStayOn();
	await deadKeysOpen();
	await quickPressesQueue();
	await keyboardWalksTheKeys();
	await phonesHaveButtons();
	await listAndKeysAgree();
	await failuresKeepTheLast();
});
