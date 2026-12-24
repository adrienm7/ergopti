// tools/test/svelte-site/static/site-static-routes.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Page Actions Test
 * DESCRIPTION:
 * Behaviour of the page's count-up and reveal actions, tab keys and action
 * platform filter.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import repoPaths from '../../../lib/repo-paths.cjs';
import names from '../support/site-names.cjs';

const ROUTES = pathToFileURL(repoPaths.abs('site.routes', names.APP_ROUTE) + path.sep);
let copy = 0;
/** A module with fresh state: the shared observer lives in the module. */
const fresh = (name) => import(new URL(`${name}?copy=${++copy}`, ROUTES).href);

let observers = [];
globalThis.IntersectionObserver = class {
	constructor(callback, options) {
		Object.assign(this, { callback, options, observed: [], dropped: [] });
		observers.push(this);
	}
	observe(node) {
		this.observed.push(node);
	}
	unobserve(node) {
		this.dropped.push(node);
	}
};
let reduced = false;
globalThis.window = { ErgoptiA11yPrefs: { reducedMotion: () => reduced } };
let now = 0;
Object.defineProperty(globalThis, 'performance', { value: { now: () => now }, configurable: true });
let frames = [];
globalThis.requestAnimationFrame = (task) => frames.push(task);
/** Run the next frame at a time. */
const frame = (at) => {
	assert.equal(frames.length, 1);
	frames.shift()(at);
};

// countup

{
	const { countup } = await fresh('countup.js');
	const node = { textContent: 'final' };
	const other = { textContent: 'other' };
	const action = countup(node, '2000');
	countup(other, 'abc');
	assert.equal(observers.length, 1, 'one observer for every number');
	const [observer] = observers;
	assert.deepEqual(observer.options, { threshold: 0.6 });
	assert.deepEqual(observer.observed, [node, other]);

	// Not seen yet: a new value waits, the text stays.
	action.update(1000);
	assert.equal(node.textContent, 'final');
	observer.callback([
		{ isIntersecting: false, target: node },
		{ isIntersecting: true, target: {} }
	]);
	assert.equal(frames.length, 0);
	assert.equal(observer.dropped.length, 0);

	now = 100;
	observer.callback([{ isIntersecting: true, target: node }]);
	assert.deepEqual(observer.dropped, [node]);
	frame(100);
	assert.equal(node.textContent, '0');
	frame(750);
	assert.equal(node.textContent, '875', 'half the time, seven eighths of the way');
	frame(1399);
	assert.equal(node.textContent, '1\u202f000');
	frame(5000);
	assert.equal(node.textContent, '1\u202f000');
	assert.equal(frames.length, 0, 'the animation ends');

	// Seen once: a second intersection does not count again.
	observer.callback([{ isIntersecting: true, target: node }]);
	assert.equal(frames.length, 0);
	assert.equal(observer.dropped.length, 1);

	// A change re-counts quickly from the previous value.
	now = 0;
	action.update(3000);
	frame(225);
	assert.equal(node.textContent, '2\u202f750');
	frame(450);
	assert.equal(node.textContent, '3\u202f000');
	assert.equal(frames.length, 0);

	// The same value is written without an animation.
	node.textContent = 'stale';
	action.update('3000');
	assert.equal(node.textContent, '3\u202f000');
	assert.equal(frames.length, 0);
	action.update('nonsense');
	frame(450);
	assert.equal(node.textContent, '0');

	// A value that is no number counts as zero.
	observer.callback([{ isIntersecting: true, target: other }]);
	frame(1300);
	assert.equal(other.textContent, '0');

	// Destroyed: the running animation writes nothing more.
	now = 0;
	action.update(10);
	action.destroy();
	assert.deepEqual(observer.dropped, [node, other, node]);
	frame(450);
	assert.equal(node.textContent, '0');
	assert.equal(frames.length, 0);
}

{
	observers = [];
	reduced = true;
	const { countup } = await fresh('countup.js');
	const node = { textContent: 'final' };
	const action = countup(node, 1234);
	assert.equal(node.textContent, '1\u202f234');
	assert.equal(observers.length, 0);
	action.update(5.6);
	assert.equal(node.textContent, '6');
	assert.equal(frames.length, 0);
	action.destroy();
	const empty = { textContent: 'final' };
	countup(empty, undefined);
	assert.equal(empty.textContent, '0');
	reduced = false;
}

// reveal

{
	observers = [];
	const { reveal } = await fresh('reveal.js');
	const element = () => {
		const classes = [];
		const styles = [];
		return {
			classes,
			styles,
			classList: { add: (name) => classes.push(name) },
			style: { setProperty: (...args) => styles.push(args) }
		};
	};
	const first = element();
	const second = element();
	const action = reveal(first);
	reveal(second, { delay: 200 });
	assert.deepEqual(first.classes, ['reveal']);
	assert.deepEqual(first.styles, []);
	assert.deepEqual(second.styles, [['--reveal-delay', '200ms']]);
	assert.equal(observers.length, 1);
	const [observer] = observers;
	assert.deepEqual(observer.options, { threshold: 0.15, rootMargin: '0px 0px -40px 0px' });
	assert.deepEqual(observer.observed, [first, second]);
	observer.callback([
		{ isIntersecting: false, target: first },
		{ isIntersecting: true, target: second }
	]);
	assert.deepEqual(first.classes, ['reveal']);
	assert.deepEqual(second.classes, ['reveal', 'is-visible']);
	assert.deepEqual(observer.dropped, [second]);
	action.destroy();
	assert.deepEqual(observer.dropped, [second, first]);
}

// tabs

{
	const { moveTab } = await fresh('tabs.js');
	const press = (key, index, count, { inList = true } = {}) => {
		const log = [];
		const tabs = Array.from({ length: count }, (_, at) => ({
			focus: () => log.push(['focus', at])
		}));
		const list = {
			querySelectorAll: (selector) => {
				assert.equal(selector, '[role="tab"]');
				return tabs;
			}
		};
		const event = {
			key,
			preventDefault: () => log.push(['prevent']),
			currentTarget: {
				closest: (selector) => {
					assert.equal(selector, '[role="tablist"]');
					return inList ? list : null;
				}
			}
		};
		moveTab(event, index, count, (next) => log.push(['select', next]));
		return log;
	};
	const moved = (next) => [['prevent'], ['select', next], ['focus', next]];
	assert.deepEqual(press('ArrowRight', 0, 3), moved(1));
	assert.deepEqual(press('ArrowRight', 2, 3), moved(0));
	assert.deepEqual(press('ArrowLeft', 2, 3), moved(1));
	assert.deepEqual(press('ArrowLeft', 0, 3), moved(2));
	assert.deepEqual(press('Home', 2, 3), moved(0));
	assert.deepEqual(press('End', 0, 3), moved(2));
	assert.deepEqual(press('Enter', 0, 3), []);
	assert.throws(() => press('End', 0, 3, { inList: false }), {
		message: 'A tab must sit inside its role="tablist"'
	});
}

// action platforms

{
	const { isActionOnPlatform } = await fresh('action-platforms.js');
	assert.equal(isActionOnPlatform('all', 'hs'), true);
	assert.equal(isActionOnPlatform('all', null), true);
	assert.equal(isActionOnPlatform('ahk', null), false);
	assert.equal(isActionOnPlatform('ahk', 'ahk'), true);
	assert.equal(isActionOnPlatform('hs , ahk', 'hs'), true);
	assert.equal(isActionOnPlatform('hs , ahk', 'ahk'), true);
	assert.equal(isActionOnPlatform('hs,ahk', 'linux'), false);
	assert.equal(isActionOnPlatform('ahk', 'a'), false);
}

console.log('[OK] passed');
