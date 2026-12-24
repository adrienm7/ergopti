// tools/test/svelte-site/static/site-static-board.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Layers Test
 * DESCRIPTION:
 * Behaviour of the page script board.js on a stand-in figure.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, plain, settle, run, check } = require('../support/site-static-page.cjs');

/** One option of the layer list. */
const option = (value) => ({ value, text: `Layer ${value}`, dataset: { caption: `is ${value}` } });

/** A figure whose second drawing is the one the stylesheet shows. */
function page() {
	const figure = new Element('figure', {
		dataset: { source: '/layers', label: 'Board', failed: 'No drawing' }
	});
	const list = new Element('select', { value: '', selectedOptions: [] });
	const drawings = [
		new Element('div', { dataset: { layer: 'wide' }, offsetParent: null }),
		new Element('div', { dataset: { layer: 'narrow' }, offsetParent: {} })
	];
	const chosen = new Element('div', { hidden: true, innerHTML: '' });
	const caption = new Element('p', { hidden: true });
	figure
		.on('select', list)
		.on('[data-layer]', ...drawings)
		.on('.chosen', chosen, caption);
	const document = new Element('document').on('.layered', figure);
	return { document, figure, list, drawings, chosen, caption };
}

/** board.js run on the figure, with its requests held for the test to answer. */
function board() {
	const parts = page();
	const { document, list } = parts;
	const requests = [];
	const { window, errors } = run('board.js', {
		document,
		fetch: (url) => new Promise((resolve, reject) => requests.push({ url, resolve, reject }))
	});
	const answer = (request, ok = true) =>
		request.resolve({
			ok,
			status: ok ? 200 : 404,
			url: request.url,
			text: async () => `<svg>${request.url}</svg>`
		});
	const choose = (value) => {
		list.value = value;
		list.selectedOptions = [option(value)];
		return list.emit('change');
	};

	return { ...parts, requests, window, errors, answer, choose };
}

check(async () => {
	const { figure, list, drawings, chosen, caption, requests, window, errors, answer, choose } =
		board();

	assert.equal(list.value, 'narrow', 'the list says what the stylesheet shows');
	// Before any choice, a resize follows the stylesheet.
	drawings[0].offsetParent = {};
	await window.emit('resize');
	assert.equal(list.value, 'wide');
	drawings[0].offsetParent = null;
	await window.emit('resize');
	assert.equal(list.value, 'narrow');

	// A first choice that fails goes back to what the stylesheet showed.
	let pending = choose('a');
	assert.equal(requests[0].url, '/layers/a.svg');
	answer(requests[0], false);
	await pending;
	assert.equal(list.value, 'narrow');
	assert.equal(caption.textContent, 'No drawing');
	assert.equal(caption.hidden, false);
	assert.deepEqual(plain(figure.dataset), {
		source: '/layers',
		label: 'Board',
		failed: 'No drawing',
		chosen: ''
	});
	assert.equal(chosen.hidden, true);
	assert.equal(chosen.innerHTML, '');
	assert.equal(errors.length, 1);
	assert.equal(errors[0][0], '[board] The layer did not come:');
	assert.equal(errors[0][1].message, '/layers/a.svg: 404');

	// A drawing that comes is shown, named and captioned.
	pending = choose('b');
	answer(requests[1]);
	await pending;
	assert.equal(chosen.innerHTML, '<svg>/layers/b.svg</svg>');
	assert.equal(chosen.hidden, false);
	assert.equal(chosen.attributes['aria-label'], 'Board. Layer b');
	assert.equal(figure.dataset.drawn, '');
	assert.equal(caption.textContent, 'is b');

	// After a choice, a resize leaves the list alone.
	list.value = 'b';
	drawings[0].offsetParent = {};
	await window.emit('resize');
	assert.equal(list.value, 'b');

	// A later failure goes back to the last layer chosen, not to the width's.
	pending = choose('c');
	requests[2].reject(new Error('offline'));
	await pending;
	assert.equal(list.value, 'b');
	assert.equal(errors[1][1].message, 'offline');
	assert.equal(chosen.innerHTML, '<svg>/layers/b.svg</svg>');

	// The answer of a layer no longer chosen is dropped.
	const older = choose('d');
	const newer = choose('e');
	answer(requests[4]);
	await newer;
	answer(requests[3]);
	await older;
	await settle();
	assert.equal(chosen.innerHTML, '<svg>/layers/e.svg</svg>');
	assert.equal(caption.textContent, 'is e');
	assert.equal(errors.length, 2);
});
