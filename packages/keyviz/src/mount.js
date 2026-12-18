// packages/keyviz/src/mount.js

/**
 * ==============================================================================
 * MODULE: Interactive Keyboard
 * DESCRIPTION:
 * mountKeyviz puts a keyboard in a page: the SVG drawing, a status line for
 * assistive technology and the table view, and wires them: arrow keys move
 * between keys, Enter, Space or a click on a dead key shows what it gives,
 * Escape goes back.
 *
 * FEATURES & RATIONALE:
 * 1. One tab stop for the board (roving tabindex): a keyboard user enters the
 *    board once, walks it with the arrows and leaves with Tab.
 * 2. Explicit lifecycle: a controller is mounted once, updated with new
 *    options and destroyed once; a second mount on the same container or a
 *    call after destroy throws.
 * 3. No framework: plain DOM, so the site, the Lab and the app WebViews use it
 *    the same way.
 * ==============================================================================
 */

import { buildViewModel, format } from './view_model.js';
import { renderSvg, renderTable } from './render.js';

const MOUNTED = new WeakSet();
let instances = 0;

/** The centre of a key, for moving between keys with the arrows. */
function centre(key) {
	return { x: key.x + key.w / 2, y: key.y + key.h / 2 };
}

/**
 * The nearest key in one direction, or null.
 * @param {object[]} keys - View keys.
 * @param {object} from - The current key.
 * @param {'left'|'right'|'up'|'down'} direction
 * @returns {object|null}
 */
export function nearestKey(keys, from, direction) {
	const origin = centre(from);
	let best = null;
	let bestScore = Infinity;
	for (const key of keys) {
		if (key === from) continue;
		const point = centre(key);
		const dx = point.x - origin.x;
		const dy = point.y - origin.y;
		const along = { left: -dx, right: dx, up: -dy, down: dy }[direction];
		const across = direction === 'left' || direction === 'right' ? Math.abs(dy) : Math.abs(dx);
		if (along <= 0.01) continue;
		const score = along + across * 2;
		if (score < bestScore) {
			bestScore = score;
			best = key;
		}
	}
	return best;
}

const ARROWS = Object.freeze({
	ArrowLeft: 'left',
	ArrowRight: 'right',
	ArrowUp: 'up',
	ArrowDown: 'down'
});

/**
 * Mounts an interactive keyboard in a container.
 * @param {Element} container - Where the keyboard goes; its content is replaced.
 * @param {{model: object, geometry: object, options?: object, onKey?: Function,
 *   table?: boolean}} config - The layout model, the geometry, buildViewModel
 *   options, a callback for every activated key ({key, view}) and whether the
 *   table view is shown (true by default).
 * @returns {{update: Function, destroy: Function, view: Function}} The controller.
 * @throws {Error} When the container already holds a keyboard.
 */
export function mountKeyviz(container, config) {
	if (MOUNTED.has(container)) throw new Error('keyviz: this container already holds a keyboard');
	MOUNTED.add(container);
	const id = `keyviz-${++instances}`;
	let state = { ...config, options: { ...(config.options ?? {}) } };
	let view = null;
	let focusId = null;
	let destroyed = false;

	const root = document.createElement('div');
	root.className = 'keyviz-root';
	const board = document.createElement('div');
	board.className = 'keyviz-board';
	const status = document.createElement('p');
	status.className = 'keyviz-status';
	status.setAttribute('role', 'status');
	const details = document.createElement('details');
	details.className = 'keyviz-details';
	const summary = document.createElement('summary');
	const tableHost = document.createElement('div');
	tableHost.className = 'keyviz-table-host';
	details.append(summary, tableHost);
	root.append(board, status);
	if (config.table !== false) root.append(details);
	container.replaceChildren(root);

	const keyElement = (keyId) =>
		board.querySelector(`[data-key-id="${CSS.escape(keyId)}"] > .keyviz-button`);

	function render(keepFocus) {
		view = buildViewModel(state.model, state.geometry, state.options);
		if (!view.keys.some((key) => key.id === focusId))
			focusId = view.keys.find((key) => !key.classes.includes('keyviz-blank'))?.id ?? null;
		board.innerHTML = renderSvg(view, { focusId, id });
		summary.textContent = view.labels.tableView;
		tableHost.innerHTML = renderTable(view);
		if (keepFocus && focusId) keyElement(focusId)?.focus();
	}

	function move(toId) {
		const previous = keyElement(focusId);
		if (previous) previous.setAttribute('tabindex', '-1');
		focusId = toId;
		const next = keyElement(toId);
		next.setAttribute('tabindex', '0');
		next.focus();
	}

	function activate(keyId) {
		const key = view.keys.find((candidate) => candidate.id === keyId);
		if (!key) return;
		focusId = keyId;
		if (key.deadState) {
			const opening = state.options.deadKey !== key.deadState;
			state.options = { ...state.options, deadKey: opening ? key.deadState : null };
			render(true);
			status.textContent = opening
				? format(view.labels.deadKeyOpen, { key: view.deadKeyLegend })
				: view.labels.deadKeyClosed;
		}
		if (state.onKey) state.onKey({ key, view });
	}

	function onClick(event) {
		const target = event.target.closest('[data-key-id]');
		if (target) activate(target.getAttribute('data-key-id'));
	}

	function onKeyDown(event) {
		const target = event.target.closest('[data-key-id]');
		if (!target) return;
		const keyId = target.getAttribute('data-key-id');
		if (Object.hasOwn(ARROWS, event.key)) {
			const from = view.keys.find((key) => key.id === keyId);
			const next = nearestKey(view.keys, from, ARROWS[event.key]);
			if (next) move(next.id);
			event.preventDefault();
		} else if (event.key === 'Enter' || event.key === ' ') {
			activate(keyId);
			event.preventDefault();
		} else if (event.key === 'Escape' && state.options.deadKey) {
			state.options = { ...state.options, deadKey: null };
			focusId = keyId;
			render(true);
			status.textContent = view.labels.deadKeyClosed;
			event.preventDefault();
		}
	}

	board.addEventListener('click', onClick);
	board.addEventListener('keydown', onKeyDown);
	render(false);

	return {
		/** Replaces options (merged), the model or the geometry, and redraws. */
		update(change) {
			if (destroyed) throw new Error('keyviz: update after destroy');
			state = {
				...state,
				...change,
				options: { ...state.options, ...(change.options ?? {}) }
			};
			render(root.contains(document.activeElement));
		},
		/** The root element, for a page that marks keys (data-key-id) itself. */
		element: root,
		/** The current view model. */
		view() {
			return view;
		},
		/** Removes the keyboard and its listeners. */
		destroy() {
			if (destroyed) throw new Error('keyviz: destroyed twice');
			destroyed = true;
			board.removeEventListener('click', onClick);
			board.removeEventListener('keydown', onKeyDown);
			root.remove();
			MOUNTED.delete(container);
		}
	};
}
