// tools/test/svelte-site/static/site-static-starters.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Starters Test
 * DESCRIPTION:
 * Behavior of the page scripts keyviz.js, playground.js and motion.js: what they
 * load, when, and what they animate.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, plain, settle, run, check } = require('../support/site-static-page.cjs');

/** An IntersectionObserver that records what it is asked. */
function observers() {
	const made = [];
	class IntersectionObserver {
		constructor(callback, options) {
			Object.assign(this, { callback, options, observed: [], dropped: [], closed: 0 });
			made.push(this);
		}
		observe(target) {
			this.observed.push(target);
		}
		unobserve(target) {
			this.dropped.push(target);
		}
		disconnect() {
			this.closed++;
		}
	}
	return { made, IntersectionObserver };
}

/** The live board, with the words of the page when it has some. */
async function keyviz(words) {
	const given = words && { words: JSON.stringify(words) };
	const box = new Element('div', {
		dataset: { liveBoard: '../js/board.js', layout: 'ergo', ...given }
	});
	const document = new Element('document', { baseURI: 'https://s.test/a/b/' }).on(
		'[data-live-board]',
		box
	);
	const { made, IntersectionObserver } = observers();
	const imports = [];
	const starts = [];
	run('keyviz.js', {
		document,
		IntersectionObserver,
		__import: async (url) => {
			imports.push(url);
			return { start: (...args) => starts.push(args) };
		}
	});
	const [near] = made;
	assert.deepEqual(near.observed, [box]);
	near.callback([{ isIntersecting: false }]);
	await settle();
	assert.equal(near.closed, 0);
	assert.equal(imports.length, 0);
	near.callback([{ isIntersecting: false }, { isIntersecting: true }]);
	await settle();
	assert.equal(near.closed, 1);
	assert.deepEqual(imports, ['https://s.test/a/js/board.js']);
	assert.equal(starts.length, 1);
	assert.equal(starts[0][0], box);
	assert.equal(starts[0][1], 'ergo');
	assert.deepEqual(plain([starts[0][2]]), plain([words]));
}

/** The playground button. */
async function playground() {
	const button = new Element('button', { hidden: true, disabled: false });
	const status = new Element('p');
	const box = new Element('div', {
		dataset: {
			words: '{"loading":"Loading","failed":"Failed"}',
			playground: 'play.js',
			layout: 'ergo'
		}
	})
		.on('button', button)
		.on('[role=status]', status);
	const board = {};
	const document = new Element('document', {
		baseURI: 'https://s.test/a/',
		documentElement: { lang: 'fr' }
	})
		.on('[data-playground]', box)
		.on('.board .keyviz-root', board);
	const imports = [];
	const starts = [];
	let fail = true;
	run('playground.js', {
		document,
		__import: async (url) => {
			imports.push(url);
			assert.equal(button.disabled, true);
			assert.equal(status.textContent, 'Loading');
			if (fail) throw new Error('blocked');
			return { start: (...args) => starts.push(args) };
		}
	});
	assert.equal(button.hidden, false);
	assert.equal(imports.length, 0);
	await assert.rejects(button.emit('click'), /blocked/);
	assert.equal(button.disabled, false);
	assert.equal(status.textContent, 'Failed');
	fail = false;
	await button.emit('click');
	assert.deepEqual(imports, ['https://s.test/a/play.js', 'https://s.test/a/play.js']);
	assert.equal(button.disabled, true);
	assert.equal(starts.length, 1);
	const [target, options] = starts[0];
	assert.equal(target, box);
	assert.equal(options.board, board);
	assert.deepEqual(plain({ ...options, board: null }), {
		words: { loading: 'Loading', failed: 'Failed' },
		board: null,
		layout: 'ergo',
		language: 'fr'
	});
}

/** An element that records its animations. */
function animated(parentNode, bars = [], columns = []) {
	const element = new Element('div').on('.track > span', ...bars).on('.columns > span', ...columns);
	element.parentNode = parentNode;
	element.played = [];
	element.animate = (frames, options) => element.played.push(plain([frames, options]));
	return element;
}

const BLOCKS =
	'main :is(.intro, .card, .features > li, .reading h2, .group h2, .ranking, .statement section)';
const entrance = (from, delay) => [
	[from, {}],
	{ delay, duration: 400, easing: 'cubic-bezier(0.2, 0.7, 0.3, 1)', fill: 'backwards' }
];
const RISE = { opacity: 0, translate: '0 1rem' };

/** The entrances. */
async function motion() {
	const group = {};
	const bar = animated(null);
	const column = animated(null);
	const first = animated(group);
	const blocks = Array.from({ length: 8 }, () => animated(group));
	const chart = animated({}, [bar], [column]);
	const document = new Element('document').on(BLOCKS, first, ...blocks, chart);
	const { made, IntersectionObserver } = observers();
	run('motion.js', { document, IntersectionObserver });
	const [watcher] = made;
	assert.deepEqual(plain(watcher.options), { rootMargin: '0px 0px 5% 0px' });
	assert.equal(watcher.observed.length, 10);

	// What the first screen shows never moves.
	watcher.callback([{ isIntersecting: true, target: first }]);
	assert.deepEqual(watcher.dropped, [first]);
	assert.equal(first.played.length, 0);

	// A block out of sight waits; a group enters in steps, the last ones together.
	const unseen = blocks[7];
	watcher.callback([
		{ isIntersecting: false, target: unseen },
		...blocks.slice(0, 7).map((target) => ({ isIntersecting: true, target })),
		{ isIntersecting: true, target: chart }
	]);
	assert.deepEqual(watcher.dropped, [first, ...blocks.slice(0, 7), chart]);
	assert.equal(unseen.played.length, 0);
	assert.deepEqual(
		blocks.slice(0, 7).map((block) => block.played),
		[0, 60, 120, 180, 240, 300, 300].map((delay) => [entrance(RISE, delay)])
	);
	assert.deepEqual(chart.played, [entrance(RISE, 0)]);
	assert.deepEqual(bar.played, [entrance({ scale: '0 1' }, 0)]);
	assert.deepEqual(column.played, [entrance({ scale: '1 0' }, 0)]);

	// A disclosure that opens fades its content in, not its summary.
	const summary = animated(null);
	summary.tagName = 'SUMMARY';
	const content = animated(null);
	const details = new Element('details', { open: false, children: [summary, content] });
	const click = (node) =>
		document.emit('click', {
			target: { closest: (selector) => (selector === 'summary' ? node : null) }
		});
	await click(null);
	details.open = true;
	await click({ parentNode: details });
	assert.equal(details.listeners.length, 0);
	details.open = false;
	await click({ parentNode: details });
	assert.equal(details.listeners.length, 1);
	assert.equal(content.played.length, 0);
	await details.emit('toggle');
	assert.deepEqual(content.played, [entrance({ opacity: 0 }, 0)]);
	assert.equal(summary.played.length, 0);
	assert.equal(details.listeners.length, 0, 'the fade is listened for once');
}

check(async () => {
	await keyviz();
	await keyviz({ layer: 'Layer' });
	await playground();
	await motion();
});
