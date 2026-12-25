// packages/layout/keyviz/tests/web/unit/mutation_mount_keys_helpers.js

/**
 * What a reader does on a mounted board: arrows, Home and End, Enter, Space,
 * Escape and clicks; the layers and dead keys they open, what the status line
 * says of it, and the magnifier that shows the key under the pointer or focus.
 */

import { getGeometry, mountKeyviz } from '../../../src/web/index.js';
import { AZERTY, buttonOf, openPage, send } from './mutation_dom.js';

const ISO = getGeometry('iso');

export const ALL = { layer: 'all', deadKey: null };

/** A board in a page, with what a reader does and sees. */
export function mounted(t, config = {}) {
	const document = openPage(t);
	const container = document.createElement('div');
	document.body.append(container);
	const board = mountKeyviz(container, { model: AZERTY, geometry: ISO, ...config });
	const root = board.element;
	const magnifier = root.querySelector('.keyviz-magnifier');
	return {
		document,
		board,
		root,
		magnifier,
		host: root.querySelector('.keyviz-board'),
		status: () => root.querySelector('.keyviz-status').textContent,
		click: (id) => send(buttonOf(root, id), 'click'),
		hover: (id, init) => send(buttonOf(root, id), 'pointerover', init),
		press: (key) => send(document.activeElement, 'keydown', { key }),
		/** The keys marked as magnified, and those the magnifier describes. */
		marked: () => [
			root.querySelectorAll('.keyviz-magnified').map((key) => key.getAttribute('data-key-id')),
			root
				.querySelectorAll(`[aria-describedby="${magnifier.id}"]`)
				.map((button) => button.parentElement.getAttribute('data-key-id'))
		],
		shown: () => (magnifier.hidden ? null : magnifier.querySelector('.keyviz-mag-char').textContent)
	};
}

/** An element the page itself puts in the board, with an id the view lacks. */
export function ghost(host, button) {
	const group = document.createElement('span');
	group.setAttribute('data-key-id', 'Ghost');
	group.innerHTML = button ? '<span class="keyviz-button" tabindex="-1"></span>' : '<b></b>';
	host.append(group);
	return group.firstElementChild;
}

/** The names line of the magnifier's first character. */
export const nameOf = (magnifier) => magnifier.querySelector('.keyviz-mag-name').textContent;
