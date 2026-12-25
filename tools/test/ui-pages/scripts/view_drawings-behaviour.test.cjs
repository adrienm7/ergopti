// tools/test/ui-pages/scripts/view_drawings-behaviour.test.cjs

/**
 * ==============================================================================
 * MODULE: Drawings of the Views Behaviour
 * DESCRIPTION:
 * Holds when a view's drawing runs, the mark and help of a card, its dismissal
 * by Escape, and the side its help opens on.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');
const { createClassList } = require('../../support/class-list.cjs');

const SOURCE = fs.readFileSync(path.join(repoPaths.abs('lab.ui'), 'view_drawings.js'), 'utf8');

/** An element a selector may match. */
class Element {
	constructor(classes = '') {
		this.classList = createClassList(classes);
		this.help = null;
	}
	matches(selector) {
		assert.equal(selector, '.tooltip');
		return this.classList.contains('tooltip');
	}
	closest(selector) {
		return this.matches(selector) ? this : (this.parent?.closest(selector) ?? null);
	}
	querySelector(selector) {
		assert.equal(selector, '.tooltiptext');
		return this.help;
	}
}

/** A page: the results of its selectors and its listeners. */
function page() {
	const found = {};
	const listeners = [];
	const context = vm.createContext(
		withMutant({
			Element,
			window: { innerWidth: 800 },
			_t: (key) => `words of ${key}`,
			document: {
				querySelectorAll(selector) {
					assert.ok(selector in found, `unexpected selector ${selector}`);
					return found[selector];
				},
				addEventListener(type, listener, capture = false) {
					listeners.push({ type, listener, capture });
				}
			}
		})
	);
	vm.runInContext(SOURCE, context);
	/** Hands an event to the page's listeners, as a document receives it. */
	const fire = (type, target) => {
		// mouseenter and mouseleave do not bubble: only a capture listener hears them.
		const bubbles = !['mouseenter', 'mouseleave'].includes(type);
		for (const entry of listeners)
			if (entry.type === type && (bubbles || entry.capture)) entry.listener({ target });
	};
	return { context, found, fire };
}

// ===== Waiting drawings =====

{
	const { context } = page();
	const drawn = [];
	const ask = (view, name, label = `${view}/${name}`) =>
		context.draw_in_view(view, name, () => drawn.push(label));
	const open = (view) => {
		drawn.length = 0;
		context.draw_waiting(view);
		return drawn.join();
	};

	ask('b', 'one');
	assert.equal(drawn.join(), 'b/one', 'before any view is open everything is drawn');
	assert.equal(open('a'), '');
	drawn.length = 0;
	ask('a', 'two');
	assert.equal(drawn.join(), 'a/two', 'the view on screen is drawn at once');
	drawn.length = 0;
	ask('b', 'one', 'old');
	ask('c', 'three');
	ask('b', 'one', 'new');
	ask('b', 'four');
	assert.equal(drawn.join(), '', 'a hidden view waits');
	assert.equal(open('b'), 'new,b/four', 'only the last request of a name counts');
	assert.equal(open('b'), '', 'what was drawn waits no longer');
	assert.equal(open('c'), 'c/three');

	// A drawing made at once cancels the one that waited under its name.
	ask('b', 'five', 'stale');
	ask('c', 'five');
	assert.equal(open('b'), '');
}

// ===== Marks =====

const SVG =
	'<svg class="info-icon" aria-hidden="true" xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"></circle><line x1="12" y1="16" x2="12" y2="12"></line><line x1="12" y1="8" x2="12.01" y2="8"></line></svg>';

{
	const { context, found } = page();
	// Top-level constants stay inside the script's scope.
	const help = vm.runInContext('info_help("w")', context);
	assert.equal(help, `${SVG}<small class="tooltiptext">w</small>`);
	assert.equal(
		vm.runInContext('info_mark("w")', context),
		`<button type="button" class="tooltip stat-inline-tooltip">${help}</button>`
	);

	const writes = [];
	const mark = (textContent, tip) => ({
		textContent,
		dataset: { tip },
		set innerHTML(value) {
			writes.push([tip, value]);
		}
	});
	found['button[data-tip]'] = [mark('', 'a.b'), mark('words of c', 'c'), mark('old', 'd')];
	context.fill_info_marks();
	assert.deepEqual(writes, [
		['a.b', `${SVG}<small class="tooltiptext">words of a.b</small>`],
		['d', `${SVG}<small class="tooltiptext">words of d</small>`]
	]);
}

// ===== Dismissal =====

{
	const { context, found } = page();
	const SHOWN = '.tooltip:hover, .tooltip:focus-visible';
	const open = new Element('tooltip');
	const other = new Element('tooltip');
	const gone = new Element('tooltip tooltip-dismissed');
	found[SHOWN] = [open, gone, other];
	assert.equal(context.dismiss_info_marks(), true);
	assert.ok(open.classList.contains('tooltip-dismissed'));
	assert.ok(other.classList.contains('tooltip-dismissed'));
	assert.equal(context.dismiss_info_marks(), false, 'all are dismissed already');
	found[SHOWN] = [];
	assert.equal(context.dismiss_info_marks(), false);
}

// ===== Placement =====

for (const opening of ['mouseenter', 'focusin']) {
	const { context, fire } = page();
	context.wire_info_marks();
	const tooltip = new Element('tooltip');
	let right = 792;
	const measured = [];
	tooltip.help = {
		getBoundingClientRect() {
			measured.push(tooltip.classList.contains('tooltip-left'));
			return { right };
		}
	};
	const inner = new Element();
	inner.parent = tooltip;

	fire(opening, inner);
	assert.ok(!tooltip.classList.contains('tooltip-left'), 'a help that just fits stays');
	right = 792.5;
	fire(opening, inner);
	assert.ok(tooltip.classList.contains('tooltip-left'), opening);
	fire(opening, tooltip);
	assert.deepEqual(measured, [false, false, false], 'measured where it would open first');
	right = 100;
	fire(opening, tooltip);
	assert.ok(!tooltip.classList.contains('tooltip-left'));

	// A text node, an element outside any mark and a mark without help are left alone.
	fire(opening, { closest: () => assert.fail('a text node has no closest') });
	fire(opening, new Element());
	const bare = new Element('tooltip tooltip-left');
	fire(opening, bare);
	assert.ok(bare.classList.contains('tooltip-left'));
}

for (const leaving of ['mouseleave', 'focusout']) {
	const { context, fire } = page();
	context.wire_info_marks();
	const tooltip = new Element('tooltip tooltip-dismissed');
	fire(leaving, tooltip);
	assert.ok(!tooltip.classList.contains('tooltip-dismissed'), leaving);
	const other = new Element('tooltip-dismissed');
	fire(leaving, other);
	assert.ok(other.classList.contains('tooltip-dismissed'), 'only a mark is rearmed');
	fire(leaving, { matches: () => assert.fail('a text node has no matches') });
}

console.log('[OK] view drawings behaviour');
