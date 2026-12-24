// packages/analysis/optimizer/tests/web/unit/page_constraints_zones.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Zones Tests
 * DESCRIPTION:
 * Holds the zone board to its reader: the characters a zone can hold, the keys
 * a click gives to the chosen one, what the page says of the zones and keeps of
 * them, and what a start layout without their character leaves.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, openPage, said } = require('../support/optimizer_page.js');

const SAVED = 'ergopti.layout_optimizer.v1';
const EDITOR_LAYOUTS = 'ergopti.studio.editor_layouts.v1';
const LAYOUTS = ['azerty', 'qwerty'];

const keysOf = (page) => page.$('lo-zone-board').querySelectorAll('[data-key-id]');
const press = (page, code) =>
	keysOf(page)
		.find((key) => key.getAttribute('data-key-id') === code)
		.querySelector('.keyviz-button')
		.click();
const codesWith = (page, className) =>
	keysOf(page)
		.filter((key) => key.classList.contains(className))
		.map((key) => key.getAttribute('data-key-id'))
		.sort();
const keyShowing = (page, code) =>
	keysOf(page).find((key) => key.getAttribute('data-key-id') === code).textContent;
const optionsOf = (page) => page.$('lo-zone-char').options.map((option) => option.textContent);

const page = openPage({ library: LAYOUTS });

test('a zone can hold each character of the start typed alone, in alphabetical order', () => {
	page.$('lo-tab-zones').click();
	const listed = optionsOf(page);
	// Every key of AZERTY without Shift, but the dead ^ and the space.
	assert.deepEqual(
		[...listed].sort(),
		[...'²&é"\'(-è_çà)=azertyuiop$qsdfghjklmù*<wxcvbn,;:!'].sort()
	);
	assert.equal(
		listed.filter((char) => /\p{L}/u.test(char)).join(''),
		'aàbcçdeéèfghijklmnopqrstuùvwxyz'
	);
	assert.equal(page.$('lo-zones-summary').textContent, said('layout_optimizer.zones.none'));
	// The first one is chosen, its own key outlined.
	const [first] = listed;
	assert.equal(page.$('lo-zone-char').value, first);
	assert.deepEqual(
		codesWith(page, 'lo-changed').map((code) => keyShowing(page, code)),
		[first]
	);
});

test('a click adds a key to the chosen character, another click takes it off', () => {
	change(page.$('lo-zone-char'), 'é');
	assert.deepEqual(codesWith(page, 'lo-changed'), ['Digit2']);
	assert.deepEqual(codesWith(page, 'keyviz-pressed'), []);
	press(page, 'KeyK');
	press(page, 'KeyJ');
	press(page, 'Space');
	assert.deepEqual(codesWith(page, 'keyviz-pressed'), ['KeyJ', 'KeyK']);
	assert.deepEqual(codesWith(page, 'lo-changed'), ['Digit2']);
	assert.equal(page.$('lo-zone-char').value, 'é');
	assert.deepEqual(
		optionsOf(page).filter((text) => text.length > 1),
		['é ●']
	);
	assert.deepEqual(page.local.json(SAVED).zones, { é: ['KeyJ', 'KeyK'] });

	change(page.$('lo-zone-char'), 'a');
	assert.deepEqual(codesWith(page, 'keyviz-pressed'), []);
	press(page, 'KeyF');
	assert.equal(
		page.$('lo-zones-summary').textContent,
		[
			said('layout_optimizer.zones.summary', { char: 'a', count: 1 }),
			said('layout_optimizer.zones.summary', { char: 'é', count: 2 })
		].join(' · ')
	);
	// The last key of a zone taken off, the character goes anywhere again.
	press(page, 'KeyF');
	assert.deepEqual(page.local.json(SAVED).zones, { é: ['KeyJ', 'KeyK'] });
	assert.equal(
		page.$('lo-zones-summary').textContent,
		said('layout_optimizer.zones.summary', { char: 'é', count: 2 })
	);
});

test('a start without the character of a zone drops that zone alone', () => {
	change(page.$('lo-zone-char'), 'a');
	press(page, 'KeyF');
	change(page.$('lo-zone-char'), 'é');
	change(page.$('lo-start'), 'qwerty');
	assert.deepEqual(page.local.json(SAVED).zones, { a: ['KeyF'] });
	// The list shows its first character once the one chosen is not typed.
	assert.equal(page.$('lo-zone-char').value, page.$('lo-zone-char').options[0].value);
});

test('a key typing several characters or none holds no character of a zone', () => {
	const rows = {
		KeyQ: ['ch', 'CH', null, null],
		KeyW: [null, 'W', null, null],
		KeyE: ['e', 'E', null, null],
		KeyR: ['\u00a0', null, null, null],
		Space: [' ', ' ', null, null]
	};
	const own = openPage({
		library: LAYOUTS,
		local: {
			[EDITOR_LAYOUTS]: JSON.stringify([{ id: 'editor_1', name: 'Mine', rows }]),
			[SAVED]: JSON.stringify({ start: 'editor_1', placeTab: 'zones' })
		}
	});
	assert.equal(own.$('lo-start').value, 'editor_1');
	own.$('lo-tab-zones').click();
	assert.deepEqual(optionsOf(own), ['e']);
});
