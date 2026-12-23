// packages/layout/keyviz/src/web/mount.js

/**
 * ==============================================================================
 * MODULE: Interactive Keyboard
 * DESCRIPTION:
 * mountKeyviz puts a keyboard in a page: the SVG drawing, a status line for
 * assistive technology, the legend and the table view, and on request a
 * layer selector, a geometry selector and export buttons. Arrow keys move
 * between keys; Enter, Space or a click on a dead key opens what it gives, on
 * a modifier key (Shift, AltGr, Caps Lock, Ctrl, a layer key) latches or
 * releases it; Escape goes back. Hovering or focusing a key shows it large in
 * a magnifier with each character's code point and name.
 *
 * FEATURES & RATIONALE:
 * 1. One tab stop for the board (roving tabindex): a keyboard user enters the
 *    board once, walks it with the arrows and leaves with Tab.
 * 2. One layer state (layers.js) behind the keys, the selector and Escape.
 *    A page with its own controls owns that state: it passes `layerState`
 *    and `onLayerState`, the board asks instead of changing itself, and the
 *    page redraws it, so controls and board never disagree.
 * 3. Explicit lifecycle: a controller is mounted once, updated with new
 *    options and destroyed once; a second mount on the same container or a
 *    call after destroy throws.
 * 4. No framework: plain DOM, so the site, the Lab and the app WebViews use it
 *    the same way.
 * 5. Keys a page lets the reader move (`onMove`): a key dragged onto another
 *    asks the page to move its outputs there, Ctrl or Alt held to copy them.
 *    The drag follows pointer events, which every key of an SVG receives
 *    (an SVG element is no HTML drag source).
 * ==============================================================================
 */

import { buildViewModel, format } from '../common/view_model.js';
import { renderSvgParts, renderTable } from '../common/render.js';
import { deadKeyText } from '../common/text.js';
import { LOOKS, checkLook } from '../common/legends.js';
import { getGeometry } from '../common/geometries/index.js';
import {
	INITIAL_LAYER_STATE,
	layerStateChoices,
	layerStateId,
	layerStateOptions,
	nextLayerState,
	parseLayerStateId
} from '../common/layers.js';
import { deadPanelText, renderKeyLegend, renderMagnifier } from '../common/panels.js';
import { boardPngBlob, boardSvgText, download, fileStem } from './exporter.js';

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

/**
 * The first or the last key of a key's row: the keys whose centre sits within
 * half the key's height of its own, the leftmost or the rightmost of them.
 * @param {object[]} keys - View keys.
 * @param {object} from - The current key.
 * @param {'start'|'end'} edge
 * @returns {object} The key itself when it is the row's edge.
 */
export function rowEdge(keys, from, edge) {
	if (edge !== 'start' && edge !== 'end') throw new Error(`keyviz: no row edge ${edge}`);
	const origin = centre(from);
	let best = from;
	for (const key of keys) {
		const point = centre(key);
		if (Math.abs(point.y - origin.y) >= from.h / 2) continue;
		if (edge === 'start' ? point.x < centre(best).x : point.x > centre(best).x) best = key;
	}
	return best;
}

// Home and End move along the row, as in a grid (WAI-ARIA APG).
const ROW_EDGES = Object.freeze({ Home: 'start', End: 'end' });

const ARROWS = Object.freeze({
	ArrowLeft: 'left',
	ArrowRight: 'right',
	ArrowUp: 'up',
	ArrowDown: 'down'
});

// Where the legend's unfolded state is kept for the browsing session.
const LEGEND_OPEN_KEY = 'keyviz.legend.open';

/** Whether the reader unfolded the legend earlier in this session. */
function legendOpen() {
	return (
		typeof sessionStorage !== 'undefined' && sessionStorage.getItem(LEGEND_OPEN_KEY) === 'true'
	);
}

// What stands before the keys in the board's SVG: its description.
const KEYS_AFTER = 1;
// The gap between a key and its magnifier, in CSS pixels.
const MAGNIFIER_GAP = 8;
// How far a pressed pointer travels, in CSS pixels, before a press becomes a drag.
const DRAG_THRESHOLD = 6;

/** A labelled select of the toolbar. */
function labelledSelect(id, className) {
	const wrapper = document.createElement('div');
	wrapper.className = `keyviz-control ${className}`;
	const label = document.createElement('label');
	label.htmlFor = id;
	const select = document.createElement('select');
	select.id = id;
	wrapper.append(label, select);
	return { wrapper, label, select };
}

/** Replaces a select's options, keeping the one with this value chosen. */
function fillSelect(select, choices, value) {
	select.replaceChildren(
		...choices.map(([optionValue, text]) => {
			const option = document.createElement('option');
			option.value = optionValue;
			option.textContent = text;
			return option;
		})
	);
	select.value = value;
}

/**
 * Measures a glyph's ink in the legends' font, for the renderer's stacked
 * marks: in em, its centre above the em box's middle and its height. The
 * legends' font is the root's --keyviz-font, read at each measure.
 * @param {Element} root - The keyviz root.
 * @returns {(text: string, weight: number) => {centre: number, height: number}}
 */
function inkMeter(root) {
	const context = document.createElement('canvas').getContext('2d');
	const cache = new Map();
	const measure = (text, weight) => {
		const family = getComputedStyle(root).getPropertyValue('--keyviz-font').trim();
		const font = `${weight} 100px ${family}`;
		const key = `${font}|${text}`;
		if (!cache.has(key)) {
			context.font = font;
			context.textBaseline = 'middle';
			const metrics = context.measureText(text);
			const ascent = metrics.actualBoundingBoxAscent;
			const descent = metrics.actualBoundingBoxDescent;
			cache.set(key, { centre: (ascent - descent) / 200, height: (ascent + descent) / 100 });
		}
		return cache.get(key);
	};
	// A measure taken before the web font loaded read the fallback font's ink.
	measure.forget = () => cache.clear();
	return measure;
}

/**
 * Mounts an interactive keyboard in a container.
 * @param {Element} container - Where the keyboard goes; its content is replaced.
 * @param {object} config
 * @param {object} config.model - From parseKeylayout.
 * @param {object} config.geometry - A geometry.
 * @param {object} [config.options] - buildViewModel options.
 * @param {Function} [config.onKey] - Called with {key, view} for every activated key.
 * @param {boolean} [config.layerKeys] - Whether activating a dead key or a modifier
 *   changes the shown layer (true by default); false for a board whose keys the page
 *   selects (an editor, a board of toggles), its onKey alone acting.
 * @param {Function} [config.onMove] - With it the reader may drag a key onto another:
 *   called with {from, to, copy} (key ids; copy when Ctrl or Alt is held at the drop).
 * @param {string} [config.focusKey] - The key the board's tab stop starts on (and moves
 *   to when an update gives another); the first key that shows something otherwise.
 * @param {boolean} [config.table] - Whether the table view is shown (true by default).
 * @param {{layer: string, deadKey: string|null}} [config.layerState] - What the board shows.
 * @param {Function} [config.onLayerState] - With it the page owns the layer state: the
 *   board calls it with the state a key, the selector or Escape asks for, and the page
 *   redraws it through update({layerState, options}).
 * @param {{layer?: object|null}} [config.overlays] - Overlay layers by layer id; null
 *   when the page draws that layer itself (with onLayerState).
 * @param {{layers?: boolean, geometries?: string[]}} [config.controls] - The built-in
 *   layer selector and a geometry selector over these geometry ids.
 * @param {Function} [config.onGeometry] - With it the page owns the geometry: called
 *   with the id the geometry selector picks.
 * @param {boolean} [config.exports] - Whether the SVG and PNG download buttons show.
 * @param {string} [config.look] - How the keys look, one of LOOKS (`contrast` by default);
 *   the root carries it as data-look for keyviz.css.
 * @param {boolean} [config.magnifier] - Whether hovering a key magnifies it (true by default).
 * @param {boolean} [config.legend] - Whether the legend shows (true by default).
 * @param {'fingers'|object|null} [config.colorLegend] - The colours the legend explains.
 * @param {(char: string) => string|null|Promise<string|null>} [config.characterName] -
 *   The name of one character, for the magnifier.
 * @returns {{update: (change: object) => void, element: HTMLElement, view: () => object,
 *   layerState: () => {layer: string, deadKey: string|null}, exportSvg: () => string,
 *   exportPng: () => Promise<Blob>, destroy: () => void}} The controller.
 * @throws {Error} When the container already holds a keyboard.
 */
export function mountKeyviz(container, config) {
	if (MOUNTED.has(container)) throw new Error('keyviz: this container already holds a keyboard');
	MOUNTED.add(container);
	const id = `keyviz-${++instances}`;
	let state = {
		...config,
		options: { ...(config.options ?? {}) },
		layerState: config.layerState ?? INITIAL_LAYER_STATE
	};
	let view = null;
	let focusId = config.focusKey ?? null;
	let drag = null;
	let dropped = false;
	let shownKeyId = null;
	let destroyed = false;
	const names = new Map();

	const root = document.createElement('div');
	root.className = 'keyviz-root';
	const toolbar = document.createElement('div');
	toolbar.className = 'keyviz-toolbar';
	const layerControl = labelledSelect(`${id}-layer`, 'keyviz-layer-control');
	const geometryControl = labelledSelect(`${id}-geometry`, 'keyviz-geometry-control');
	const exportSvgButton = document.createElement('button');
	exportSvgButton.type = 'button';
	exportSvgButton.className = 'keyviz-export keyviz-export-svg';
	const exportPngButton = document.createElement('button');
	exportPngButton.type = 'button';
	exportPngButton.className = 'keyviz-export keyviz-export-png';
	const deadPanel = document.createElement('div');
	deadPanel.className = 'keyviz-dead-panel';
	const deadText = document.createElement('p');
	const deadClose = document.createElement('button');
	deadClose.type = 'button';
	deadPanel.append(deadText, deadClose);
	const board = document.createElement('div');
	board.className = 'keyviz-board';
	const magnifier = document.createElement('div');
	magnifier.className = 'keyviz-magnifier';
	magnifier.id = `${id}-magnifier`;
	magnifier.setAttribute('role', 'tooltip');
	magnifier.hidden = true;
	const status = document.createElement('p');
	status.className = 'keyviz-status';
	status.setAttribute('role', 'status');
	const legend = document.createElement('div');
	legend.className = 'keyviz-legend-host';
	const details = document.createElement('details');
	details.className = 'keyviz-details';
	const summary = document.createElement('summary');
	const tableHost = document.createElement('div');
	tableHost.className = 'keyviz-table-host';
	details.append(summary, tableHost);
	// Under the board: above it, opening would push the key just clicked from under the pointer.
	root.append(toolbar, board, deadPanel, magnifier, status, legend);
	if (config.table !== false) root.append(details);
	container.replaceChildren(root);

	// The board as last drawn (null: nothing to compare with), and the keys
	// changed since outside a drawing.
	let drawnParts = null;
	const altered = new Set();
	const alterations = new MutationObserver(noteAltered);
	alterations.observe(board, {
		attributes: true,
		characterData: true,
		childList: true,
		subtree: true
	});

	const keyElement = (keyId) =>
		board.querySelector(`[data-key-id="${CSS.escape(keyId)}"] > .keyviz-button`);
	const controlled = () => typeof state.onLayerState === 'function';
	const ink = inkMeter(root);
	const currentLook = () => checkLook(state.look ?? LOOKS[0]);
	const overlays = () => state.overlays ?? {};

	/** The options the board is drawn with. */
	/**
	 * The page's keys, and the half-height arrows as figures: under 44 pixels high
	 * (WCAG 2.5.5), they do nothing here unless the page listens to its keys.
	 */
	function drawnKeys() {
		const keys = { ...(state.options.keys ?? {}) };
		if (state.onKey || state.onMove) return keys;
		for (const key of state.geometry.keys)
			if (key.h < 1 && !keys[key.id]) keys[key.id] = { figure: true };
		return keys;
	}

	function drawOptions() {
		const { layer, deadKey } = state.layerState;
		const look = currentLook();
		const options = { ...state.options, keys: drawnKeys() };
		// A board left on every slot keeps the options its page gave it.
		if (controlled() || (layer === 'all' && deadKey === null))
			return { ...options, look, layerState: state.layerState };
		return { ...options, look, ...layerStateOptions(state.layerState, overlays()) };
	}

	function renderToolbar() {
		const { labels } = view;
		const controls = state.controls ?? {};
		const parts = [];
		if (controls.layers) {
			layerControl.label.textContent = labels.layerSelector;
			const choices = layerStateChoices(state.model, labels, overlays(), deadKeyText).map(
				(choice) => [choice.id, choice.label]
			);
			const current = layerStateId(state.layerState);
			if (!choices.some(([value]) => value === current)) {
				const { deadKey, layer } = state.layerState;
				const dead = deadKey === null ? '' : `${labels.deadKeyChoice} ${view.deadKeyLegend} + `;
				choices.push([current, `${dead}${labels.layers[layer] ?? layer}`]);
			}
			fillSelect(layerControl.select, choices, current);
			parts.push(layerControl.wrapper);
		}
		if (controls.geometries?.length) {
			geometryControl.label.textContent = labels.geometrySelector;
			fillSelect(
				geometryControl.select,
				controls.geometries.map((geometryId) => [
					geometryId,
					labels.geometries?.[geometryId] ?? getGeometry(geometryId).name
				]),
				state.geometry.id
			);
			parts.push(geometryControl.wrapper);
		}
		if (state.exports) {
			exportSvgButton.textContent = labels.exportSvg;
			exportPngButton.textContent = labels.exportPng;
			parts.push(exportSvgButton, exportPngButton);
		}
		toolbar.replaceChildren(...parts);
		toolbar.hidden = parts.length === 0;
	}

	function render(keepFocus) {
		view = buildViewModel(state.model, state.geometry, drawOptions());
		if (!view.keys.some((key) => key.id === focusId))
			focusId =
				view.keys.find((key) => !key.figure && !key.classes.includes('keyviz-blank'))?.id ?? null;
		const look = currentLook();
		root.dataset.look = look;
		// A page may let the reader move keys only while it edits (update({onMove})).
		if (typeof state.onMove === 'function') root.dataset.movable = 'true';
		else delete root.dataset.movable;
		drawKeys(renderSvgParts(view, { focusId, id, look, ink }));
		renderToolbar();
		deadText.textContent = deadPanelText(view);
		deadClose.textContent = view.labels.deadPanelClose;
		deadPanel.hidden = view.deadKey === null;
		legend.innerHTML =
			state.legend === false
				? ''
				: renderKeyLegend(view, { colors: state.colorLegend ?? null, open: legendOpen() });
		summary.textContent = view.labels.tableView;
		// Written for the page that shows it only (config.table).
		if (config.table !== false) tableHost.innerHTML = renderTable(view);
		hideMagnifier();
		if (keepFocus && focusId) refocus(keyElement(focusId));
	}

	/** Gives the focus back to a key after a drawing, its magnifier with it. */
	function refocus(button) {
		if (!button) return;
		// A key the drawing kept never lost the focus: only its magnifier was hidden.
		if (document.activeElement === button) onFocusIn({ target: button });
		else button.focus();
	}

	/**
	 * Draws the board, only the keys whose markup changed when it is the same
	 * board: a trainer's board marks one or two keys at each key typed, and
	 * drawing all of them made the browser style, lay out and paint sixty.
	 * A key altered since the last drawing, by this file (the tab stop, the
	 * magnifier) or by the page (its marks), is drawn again whatever its markup.
	 * @param {{open: string, keys: string[], close: string}} parts - From renderSvgParts.
	 */
	function drawKeys(parts) {
		noteAltered(alterations.takeRecords());
		const svg = board.firstElementChild;
		const same =
			drawnParts !== null &&
			svg !== null &&
			svg.childElementCount === parts.keys.length + KEYS_AFTER &&
			drawnParts.open === parts.open &&
			drawnParts.keys.length === parts.keys.length;
		if (same) {
			const nodes = Array.from(svg.children).slice(KEYS_AFTER);
			const changed = nodes
				.map((_, i) => i)
				.filter((i) => altered.has(nodes[i]) || drawnParts.keys[i] !== parts.keys[i]);
			if (changed.length > 0) {
				const fresh = document.createElementNS(svg.namespaceURI, 'svg');
				fresh.innerHTML = changed.map((i) => parts.keys[i]).join('');
				const drawn = Array.from(fresh.children);
				changed.forEach((i, at) => svg.replaceChild(drawn[at], nodes[i]));
			}
		} else board.innerHTML = parts.open + parts.keys.join('') + parts.close;
		drawnParts = parts;
		altered.clear();
		alterations.takeRecords();
	}

	/** Remembers the keys these changes touched, so the next drawing draws them again. */
	function noteAltered(records) {
		for (const { target } of records) {
			// A change to the board itself, not in a key, draws the whole board again.
			const key = (target.closest ? target : target.parentElement)?.closest('[data-key-id]');
			if (key) altered.add(key);
			else drawnParts = null;
		}
	}

	function move(toId) {
		const previous = keyElement(focusId);
		if (previous) previous.setAttribute('tabindex', '-1');
		focusId = toId;
		const next = keyElement(toId);
		next.setAttribute('tabindex', '0');
		next.focus();
	}

	/** What the status line says after the board moved to a state. */
	function announce(previous, next) {
		const { labels } = view;
		if (next.deadKey !== null && next.deadKey !== previous.deadKey)
			return format(labels.deadKeyOpen, {
				key: deadKeyText(state.model.deadKeys[next.deadKey].terminator)
			});
		if (next.deadKey === null && previous.deadKey !== null) return labels.deadKeyClosed;
		if (next.layer === 'all') return labels.deadKeyClosed;
		const layer = Object.prototype.hasOwnProperty.call(overlays(), next.layer)
			? (overlays()[next.layer]?.name ?? labels.layers[next.layer] ?? next.layer)
			: (labels.layers[next.layer] ?? next.layer);
		return format(labels.layerShown, { layer });
	}

	/** Moves the board to a layer state, or asks the page that owns it to. */
	function apply(next, keepFocus) {
		const previous = state.layerState;
		if (next === previous) return false;
		if (controlled()) state.onLayerState(next);
		else {
			state.layerState = next;
			render(keepFocus);
		}
		status.textContent = announce(previous, next);
		return true;
	}

	function activate(keyId) {
		const key = view.keys.find((candidate) => candidate.id === keyId);
		if (!key || key.figure) return;
		focusId = keyId;
		let action = null;
		// A board whose keys the page selects (layerKeys: false) leaves its layers alone.
		if (state.layerKeys !== false) {
			if (key.deadState) action = { deadKey: key.deadState };
			else if (key.modifier) action = { modifier: key.modifier };
		}
		if (action) apply(nextLayerState(state.model, state.layerState, action, overlays()), true);
		if (state.onKey) state.onKey({ key, view });
	}

	// ======= The magnifier =======

	/** The name of a text: each character's name, joined. */
	function textName(text) {
		if (typeof state.characterName !== 'function') return null;
		const parts = [];
		for (const char of Array.from(text)) {
			if (!names.has(char)) {
				const answer = state.characterName(char);
				if (answer && typeof answer.then === 'function') {
					names.set(char, null);
					answer.then((name) => {
						names.set(char, name ?? null);
						if (destroyed || !shownKeyId) return;
						refreshMagnifier();
						// A name makes it taller: left where it was, it would cover its key.
						placeMagnifier();
					});
				} else names.set(char, answer ?? null);
			}
			const name = names.get(char);
			if (!name) return null;
			parts.push(name);
		}
		return parts.join(' + ');
	}

	function refreshMagnifier() {
		const key = view.keys.find((candidate) => candidate.id === shownKeyId);
		if (!key) return hideMagnifier();
		magnifier.innerHTML = renderMagnifier(view, key, textName);
	}

	/** Puts the magnifier above its key, or under it where there is no room. */
	function placeMagnifier() {
		const button = keyElement(shownKeyId);
		if (!button) return;
		// Measured from the left edge, where it has all its width: squeezed at its last
		// place, it would have more lines there than where it goes.
		magnifier.style.left = '0';
		const keyBox = button.getBoundingClientRect();
		const rootBox = root.getBoundingClientRect();
		const box = magnifier.getBoundingClientRect();
		let left = keyBox.left - rootBox.left + keyBox.width / 2 - box.width / 2;
		left = Math.max(0, Math.min(left, rootBox.width - box.width));
		let top = keyBox.top - rootBox.top - box.height - MAGNIFIER_GAP;
		if (top < 0) top = keyBox.bottom - rootBox.top + MAGNIFIER_GAP;
		magnifier.style.left = `${Math.round(left)}px`;
		magnifier.style.top = `${Math.round(top)}px`;
	}

	function showMagnifier(keyId) {
		if (state.magnifier === false) return;
		const button = keyElement(keyId);
		if (!button) return;
		if (shownKeyId && shownKeyId !== keyId) unmark();
		shownKeyId = keyId;
		button.parentElement.classList.add('keyviz-magnified');
		button.setAttribute('aria-describedby', magnifier.id);
		refreshMagnifier();
		magnifier.hidden = false;
		placeMagnifier();
	}

	function unmark() {
		const button = shownKeyId ? keyElement(shownKeyId) : null;
		if (button) {
			button.parentElement.classList.remove('keyviz-magnified');
			button.removeAttribute('aria-describedby');
		}
	}

	function hideMagnifier() {
		unmark();
		shownKeyId = null;
		magnifier.hidden = true;
	}

	// ======= Events =======

	function onClick(event) {
		// The click that ends a drag is the drop, not a key's activation.
		if (dropped) {
			dropped = false;
			return;
		}
		const target = event.target.closest('[data-key-id]');
		if (target) activate(target.getAttribute('data-key-id'));
	}

	function onKeyDown(event) {
		const target = event.target.closest('[data-key-id]');
		if (!target) return;
		const keyId = target.getAttribute('data-key-id');
		if (
			Object.prototype.hasOwnProperty.call(ARROWS, event.key) ||
			Object.prototype.hasOwnProperty.call(ROW_EDGES, event.key)
		) {
			const from = view.keys.find((key) => key.id === keyId);
			// A key drawn as a figure takes no focus.
			const reachable = view.keys.filter((key) => !key.figure);
			const next = Object.prototype.hasOwnProperty.call(ARROWS, event.key)
				? nearestKey(reachable, from, ARROWS[event.key])
				: rowEdge(reachable, from, ROW_EDGES[event.key]);
			if (next) {
				move(next.id);
				showMagnifier(next.id);
			}
			event.preventDefault();
		} else if (event.key === 'Enter' || event.key === ' ') {
			activate(keyId);
			event.preventDefault();
		} else if (event.key === 'Escape') {
			const wasShown = shownKeyId !== null;
			hideMagnifier();
			focusId = keyId;
			const changed = apply(
				nextLayerState(state.model, state.layerState, { escape: true }, overlays()),
				true
			);
			if (changed || wasShown) event.preventDefault();
		}
	}

	function onPointerOver(event) {
		const target = event.target.closest?.('[data-key-id]');
		if (target) showMagnifier(target.getAttribute('data-key-id'));
	}

	function onFocusIn(event) {
		const target = event.target.closest?.('[data-key-id]');
		if (target && event.target.matches(':focus-visible'))
			showMagnifier(target.getAttribute('data-key-id'));
	}

	function onFocusOut(event) {
		if (!board.contains(event.relatedTarget)) hideMagnifier();
	}

	// ======= Moving keys =======

	/** The key group under a viewport point, or null. */
	function keyAt(x, y) {
		const hit = document.elementFromPoint(x, y)?.closest?.('[data-key-id]');
		return hit && board.contains(hit) ? hit : null;
	}

	function endDrag() {
		if (!drag) return;
		root.classList.remove('keyviz-dragging');
		for (const node of board.querySelectorAll('.keyviz-drag-source, .keyviz-drop-target'))
			node.classList.remove('keyviz-drag-source', 'keyviz-drop-target');
		drag = null;
	}

	function onPointerDown(event) {
		if (typeof state.onMove !== 'function' || event.button !== 0) return;
		const target = event.target.closest?.('[data-key-id]');
		if (!target) return;
		dropped = false;
		drag = {
			from: target.getAttribute('data-key-id'),
			x: event.clientX,
			y: event.clientY,
			moving: false
		};
	}

	function onPointerMove(event) {
		if (!drag) return;
		if (!drag.moving) {
			if (Math.hypot(event.clientX - drag.x, event.clientY - drag.y) < DRAG_THRESHOLD) return;
			drag.moving = true;
			hideMagnifier();
			root.classList.add('keyviz-dragging');
			board
				.querySelector(`[data-key-id="${CSS.escape(drag.from)}"]`)
				?.classList.add('keyviz-drag-source');
		}
		for (const node of board.querySelectorAll('.keyviz-drop-target'))
			node.classList.remove('keyviz-drop-target');
		const over = keyAt(event.clientX, event.clientY);
		if (over && over.getAttribute('data-key-id') !== drag.from)
			over.classList.add('keyviz-drop-target');
		event.preventDefault();
	}

	function onPointerUp(event) {
		if (!drag) return;
		const { from, moving } = drag;
		endDrag();
		if (!moving) return;
		dropped = true;
		const over = keyAt(event.clientX, event.clientY);
		const to = over?.getAttribute('data-key-id');
		if (to && to !== from) state.onMove({ from, to, copy: event.ctrlKey || event.altKey });
	}

	function onLayerSelect() {
		apply(
			nextLayerState(
				state.model,
				state.layerState,
				{ select: parseLayerStateId(layerControl.select.value) },
				overlays()
			),
			false
		);
	}

	function onGeometrySelect() {
		const geometryId = geometryControl.select.value;
		if (typeof state.onGeometry === 'function') state.onGeometry(geometryId);
		else {
			state.geometry = getGeometry(geometryId);
			render(false);
		}
	}

	function onLegendToggle(event) {
		if (!event.target.matches('.keyviz-key-legend') || typeof sessionStorage === 'undefined')
			return;
		sessionStorage.setItem(LEGEND_OPEN_KEY, String(event.target.open));
	}

	function onDeadClose() {
		apply(nextLayerState(state.model, state.layerState, { escape: true }, overlays()), false);
		if (focusId) keyElement(focusId)?.focus();
	}

	const exportSvg = () =>
		boardSvgText(board.querySelector('svg.keyviz'), {
			background: getComputedStyle(board).backgroundColor
		});
	const onExportSvg = () =>
		download(new Blob([exportSvg()], { type: 'image/svg+xml' }), `${fileStem(view.name)}.svg`);
	const onExportPng = () =>
		boardPngBlob(exportSvg()).then((blob) => download(blob, `${fileStem(view.name)}.png`));

	const listeners = [
		[board, 'click', onClick],
		[board, 'keydown', onKeyDown],
		[board, 'pointerover', onPointerOver],
		[board, 'focusin', onFocusIn],
		[board, 'focusout', onFocusOut],
		[root, 'pointerleave', hideMagnifier],
		[board, 'pointerdown', onPointerDown],
		[document, 'pointermove', onPointerMove],
		[document, 'pointerup', onPointerUp],
		[document, 'pointercancel', endDrag],
		[layerControl.select, 'change', onLayerSelect],
		[geometryControl.select, 'change', onGeometrySelect],
		[deadClose, 'click', onDeadClose],
		// toggle does not bubble: the legend host listens in the capture phase.
		[legend, 'toggle', onLegendToggle, true],
		[exportSvgButton, 'click', onExportSvg],
		[exportPngButton, 'click', onExportPng]
	];
	for (const [target, type, listener, capture] of listeners)
		target.addEventListener(type, listener, capture === true);
	render(false);
	// The legends' web font loads after the first drawing, and a font served in
	// Unicode subsets loads each subset when a glyph first needs it: the stacked
	// marks are measured again whenever a font finishes loading.
	const remeasure = () => {
		if (destroyed) return;
		ink.forget();
		render(board.contains(document.activeElement));
	};
	document.fonts?.addEventListener('loadingdone', remeasure);

	return {
		/** Replaces options (merged), the model, the geometry or the layer state, and redraws. */
		update(change) {
			if (destroyed) throw new Error('keyviz: update after destroy');
			state = {
				...state,
				...change,
				options: { ...state.options, ...(change.options ?? {}) }
			};
			if (change.focusKey !== undefined) focusId = change.focusKey;
			render(board.contains(document.activeElement));
		},
		/** The root element, for a page that marks keys (data-key-id) itself. */
		element: root,
		/** The current view model. */
		view() {
			return view;
		},
		/** The current layer state. */
		layerState() {
			return state.layerState;
		},
		/** The board as a standalone SVG file's text. */
		exportSvg,
		/** The board as a PNG image. */
		exportPng() {
			return boardPngBlob(exportSvg());
		},
		/** Removes the keyboard and its listeners. */
		destroy() {
			if (destroyed) throw new Error('keyviz: destroyed twice');
			destroyed = true;
			document.fonts?.removeEventListener('loadingdone', remeasure);
			for (const [target, type, listener, capture] of listeners)
				target.removeEventListener(type, listener, capture === true);
			alterations.disconnect();
			root.remove();
			MOUNTED.delete(container);
		}
	};
}
