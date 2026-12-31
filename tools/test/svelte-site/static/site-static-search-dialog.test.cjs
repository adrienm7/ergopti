// tools/test/svelte-site/static/site-static-search-dialog.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Search Dialog Test
 * DESCRIPTION:
 * Behavior of the page script site.js: the search opened over the page.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { settle, check } = require('../support/site-static-page.cjs');
const { page } = require('../support/site-frame-page.cjs');

/** An event that notes whether its own effect was kept from the browser. */
const event = (values) => {
	const made = { ...values, defaultPrevented: false };
	made.preventDefault = () => (made.defaultPrevented = true);
	return made;
};

/** The search opens from its button and closes from its own. */
async function opensTheSearch() {
	const made = page({ still: true });
	const { link, finder, field, close } = made.search;
	assert.equal(link.attributes['aria-haspopup'], 'dialog');
	assert.equal(link.attributes['aria-keyshortcuts'], 'Control+K Meta+K');
	assert.deepEqual(made.imports, [], 'nothing is loaded before it opens');
	const click = event({});
	await link.emit('click', click);
	assert.deepEqual([click.defaultPrevented, finder.opened, field.focused], [true, 1, 1]);
	await settle();
	assert.deepEqual(made.imports, ['./search.js']);
	await close.emit('click');
	assert.equal(finder.open, false);
	for (const held of ['ctrlKey', 'metaKey', 'shiftKey']) {
		const elsewhere = event({ [held]: true });
		await link.emit('click', elsewhere);
		assert.deepEqual([elsewhere.defaultPrevented, finder.open], [false, false], held);
	}
}

/** Ctrl or Command and K opens it, Escape closes it, and every other key is left alone. */
async function followsItsKeys() {
	const made = page({ still: true });
	const { finder } = made.search;
	const NONE = { ctrlKey: false, metaKey: false, altKey: false, shiftKey: false };
	const press = async (values) => {
		const pressed = event({ ...NONE, ...values });
		await made.document.emit('keydown', pressed);
		return [pressed.defaultPrevented, finder.open];
	};
	for (const values of [{ ctrlKey: true }, { metaKey: true }]) {
		assert.deepEqual(await press({ key: 'K', ...values }), [true, true]);
		assert.deepEqual(await press({ key: 'k', ...values }), [true, true], 'once open, it stays');
		const typed = event({ key: 'a' });
		await finder.emit('keydown', typed);
		assert.deepEqual([typed.defaultPrevented, finder.open], [false, true]);
		const escape = event({ key: 'Escape' });
		await finder.emit('keydown', escape);
		assert.deepEqual([escape.defaultPrevented, finder.open], [true, false]);
	}
	for (const values of [
		{ key: 'k' },
		{ key: 'j', ctrlKey: true },
		{ key: 'k', ctrlKey: true, metaKey: true },
		{ key: 'k', ctrlKey: true, altKey: true },
		{ key: 'k', ctrlKey: true, shiftKey: true }
	])
		assert.deepEqual(await press(values), [false, false], JSON.stringify(values));
	made.dialog.open = true;
	assert.deepEqual(
		await press({ key: 'k', ctrlKey: true }),
		[false, false],
		'one dialog at a time'
	);
	made.dialog.open = false;
	const taken = { ...event({ ...NONE, key: 'k', ctrlKey: true }), defaultPrevented: true };
	await made.document.emit('keydown', taken);
	assert.equal(finder.open, false, 'a tool of the page keeps its key');
}

/** The search page has no dialog; a script that does not come is said. */
async function saysAMissingSearch() {
	const itself = page({ searching: true });
	assert.equal(itself.search.link.attributes['aria-haspopup'], undefined);
	assert.equal(itself.search.link.listeners.length, 0);
	const lost = page({ still: true, missing: true });
	await lost.search.link.emit('click', event({}));
	await settle();
	assert.equal(lost.search.said.textContent, 'no search');
	assert.equal(lost.script.errors[0][1].message, 'blocked');
}

check(async () => {
	await opensTheSearch();
	await followsItsKeys();
	await saysAMissingSearch();
});
