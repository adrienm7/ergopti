// tools/test/analyzer-comparer/state-helpers.cjs

/**
 * ==============================================================================
 * MODULE: Helpers of the State Tests
 * DESCRIPTION:
 * What the tests of the Comparer's state share to read and drive a mounted page.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { strings, read } = require('../lib/comparer-mount.cjs');

const EN = strings('en');
const say = (key, values = {}) =>
	EN[key].replace(/\{(\w+)\}/g, (whole, name) => (name in values ? values[name] : whole));

// An empty pasted text: nothing is compared, so a mount costs only its page.
const IDLE = { corpus: 'custom', selected: ['qwerty'] };

const value = (p, id) => p.$(id).value;
const options = (p, id) => Array.from(p.$(id).options);
/** The view on screen. */
const shownView = (p) =>
	Array.from(p.all('[id^="view_"]'))
		.filter((view) => !view.hidden)
		.map((view) => view.id.slice('view_'.length));
/** The layouts ticked in the list, by their names. */
const ticked = (p) =>
	Array.from(p.all('#la-layout-list .la-layout'))
		.filter((label) => label.querySelector('input').checked)
		.map((label) => label.querySelector('.la-layout-name').textContent);
const boxOf = (p, name) => {
	const label = Array.from(p.all('#la-layout-list .la-layout')).find(
		(entry) => entry.querySelector('.la-layout-name').textContent === name
	);
	assert.ok(label, `the list has no layout ${name}`);
	return label.querySelector('input');
};
/** Saves the conveniences without changing one, as a view's own choice does. */
const resave = (p) => p.choose('la-keyboard', value(p, 'la-keyboard'));
const nameOf = (id) =>
	read('LAYOUT_ANALYSIS')
		.libraryLayouts()
		.find((l) => l.id === id).name;
/** A layout of the visitor's own, in the shape a file import keeps. */
function ownLayout(id, name) {
	const E = read('LAYOUT_ANALYSIS');
	const base = E.libraryLayouts().find((l) => l.id === 'qwerty');
	return JSON.parse(JSON.stringify({ ...base, id, name, origin: 'user', family: undefined }));
}
/** Types into the pasted text and waits for the page to read it, without the typing rest. */
async function typeText(p, content) {
	read('window.LAYOUT_ANALYSIS_FILES').TEXT_DEBOUNCE_MS = 0;
	p.$('la-text').value = content;
	await p.fire('la-text', 'input');
	await new Promise((resolve) => setTimeout(resolve, 5));
	await p.settle();
}

/** The layouts of the one family drawn once per board: its ISO and its ANSI one. */
function twins() {
	const all = read('LAYOUT_ANALYSIS').libraryLayouts();
	const ansi = all.find((l) => l.geometry === 'ansi');
	const iso = all.find((l) => l.geometry === 'iso' && l.family === ansi.family);
	assert.ok(iso, 'the family has a layout for each board');
	return [iso, ansi];
}

module.exports = {
	twins,
	IDLE,
	say,
	value,
	options,
	shownView,
	ticked,
	boxOf,
	resave,
	nameOf,
	ownLayout,
	typeText
};
