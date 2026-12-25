// packages/layout/keyviz/tests/web/unit/mutation_mount_structure_helpers.js

/**
 * What mountKeyviz puts in a page and takes away: the elements and their
 * roles, the options each part follows, the toolbar's selectors and export
 * buttons, the legend's remembered state, and one lifecycle per container.
 */

import assert from 'node:assert/strict';
import { getGeometry, mountKeyviz } from '../../../src/web/index.js';
import { AZERTY, openPage, send } from './mutation_dom.js';

export const ISO = getGeometry('iso');

/** A board in a page. */
export function mounted(t, config = {}) {
	const document = openPage(t);
	const container = document.createElement('div');
	document.body.append(container);
	const board = mountKeyviz(container, { model: AZERTY, geometry: ISO, ...config });
	const root = board.element;
	const one = (selector) => root.querySelector(selector);
	return { document, container, board, root, one };
}

/** An element as its tag, its class and the attributes given. */
export const shape = (element, ...names) =>
	[element.localName, element.className, ...names.map((name) => element.getAttribute(name))].join(
		' | '
	);

export const optionsOf = (select) =>
	select.children.map((option) => [option.value, option.textContent]);

/** Picks a value of a select, as a reader does. */
export function pick(select, value) {
	select.value = value;
	assert.equal(select.value, value, 'the choice is offered');
	send(select, 'change');
}

/** A layout that types nothing, and a row of keys. */
export const EMPTY = {
	name: 'none',
	keys: {},
	combinations: {},
	deadKeys: { d: { state: 'd', terminator: '^', keys: {} } }
};

export const rowOf = (...ids) => ({
	id: 'row',
	name: 'Row',
	family: 'ortholinear',
	keys: ids.map((id, x) => ({ id, x, y: 0 }))
});

export const LAYERS = [
	['all', 'All layers'],
	['base', 'Base'],
	['shift', 'Shift'],
	['option', 'AltGr'],
	['caps', 'Caps Lock'],
	['command', 'Command']
];

export const DEAD = [
	['dead:circumflex', 'Dead key ^'],
	['dead:diaeresis', 'Dead key ¨']
];
