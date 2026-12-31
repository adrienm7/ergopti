// apps/lab/src/web/layout_phone/phone_board.js

/**
 * ==============================================================================
 * MODULE: The Keyboard Of The Lab's Phone Page
 * DESCRIPTION:
 * Draws the keys of a layout large enough for a finger: the half of each hand one
 * under the other on a narrow screen, side by side on a wide one, then the space
 * bar and the thumb keys.
 *
 * FEATURES & RATIONALE:
 * 1. One key is in the tab order and the arrows go from key to key, as in the
 *    Studio, so a keyboard, a switch or a screen reader crosses the board at once.
 * 2. Two keys are swapped by holding one and sliding to the other, or with the
 *    button of a key's sheet: nothing needs a drag.
 * 3. The keys keep their place in a language written right to left.
 * ==============================================================================
 */

/* global LAYOUT_PHONE, LAYOUT_PHONE_PARTS */
/* exported LAYOUT_PHONE_BOARD */
var LAYOUT_PHONE_BOARD = (function () {
	'use strict';

	const { t, el } = LAYOUT_PHONE_PARTS;
	const Desk = LAYOUT_PHONE;

	/** How long a key is held before it follows the finger, as the long press of the systems. */
	const HOLD_MS = 500;
	/** A finger that moved further than this scrolls the page. */
	const STILL_PX = 10;
	const STEPS = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] };

	/** What a cell shows: its text, or the sign of its dead key in a class of its own. */
	function face(state, value) {
		if (!value) return { text: '', dead: false };
		if (value.text) return { text: value.text === ' ' ? '␣' : value.text, dead: false };
		const { alone, name } = Desk.deadKeys(state).find(({ id }) => id === value.dead);
		return { text: alone.trim() || name, dead: true };
	}

	/** What a screen reader says of a cell. */
	function spoken(state, value) {
		if (!value) return t('common.none');
		return (
			value.text || t('layout_editor.board.dead_key', { name: Desk.deadName(state, value.dead) })
		);
	}

	/** One key of the board. `first` is the one the Tab key reaches. */
	function key(state, code, level, first, pick) {
		const value = Desk.cell(state, code, level);
		const { text, dead } = face(state, value);
		const cap = el(
			'span',
			{ className: `lp-cap${dead ? ' lp-dead' : ''}` },
			el('span', { className: 'lp-sign', textContent: text })
		);
		// The letter in the corner says which key this is, on a level that hides it.
		if (level > 0)
			cap.append(
				el('span', {
					className: 'lp-corner',
					textContent: face(state, Desk.cell(state, code, 0)).text
				})
			);
		const label = t('common.label_value', {
			1: Desk.named(state, code),
			2: spoken(state, value)
		});
		return el(
			'button',
			{
				type: 'button',
				className: code === 'Space' ? 'lp-key lp-space' : 'lp-key',
				tabIndex: first ? 0 : -1,
				attributes: { 'data-code': code, 'aria-label': label },
				onclick: () => pick(code)
			},
			cap
		);
	}

	/** A key held, then slid to another one, swaps the two. */
	function slides(node, swap) {
		let lifted = null;

		function letGo() {
			if (!lifted) return;
			clearTimeout(lifted.timer);
			for (const one of node.querySelectorAll('.lp-lifted, .lp-under'))
				one.classList.remove('lp-lifted', 'lp-under');
			lifted = null;
		}
		const under = ({ clientX, clientY }) => {
			const found = document.elementFromPoint(clientX, clientY);
			const target = found && found.closest('.lp-key');
			return target && node.contains(target) ? target : null;
		};
		node.addEventListener('pointerdown', (event) => {
			const from = under(event);
			if (!from || !event.isPrimary) return;
			lifted = { from, x: event.clientX, y: event.clientY, held: false };
			lifted.timer = setTimeout(() => {
				lifted.held = true;
				from.classList.add('lp-lifted');
			}, HOLD_MS);
		});
		node.addEventListener('pointermove', (event) => {
			if (!lifted) return;
			if (!lifted.held) {
				if (Math.hypot(event.clientX - lifted.x, event.clientY - lifted.y) > STILL_PX) letGo();
				return;
			}
			for (const one of node.querySelectorAll('.lp-under')) one.classList.remove('lp-under');
			const target = under(event);
			if (target && target !== lifted.from) target.classList.add('lp-under');
		});
		node.addEventListener('pointerup', (event) => {
			const moved = lifted && lifted.held ? { from: lifted.from, to: under(event) } : null;
			letGo();
			if (!moved || !moved.to || moved.to === moved.from) return;
			swap(moved.from.dataset.code, moved.to.dataset.code);
		});
		node.addEventListener('pointercancel', letGo);
		// The page would scroll under a key that follows the finger, and the system select its text.
		node.addEventListener('touchmove', (event) => lifted && lifted.held && event.preventDefault(), {
			passive: false
		});
		node.addEventListener('contextmenu', (event) => event.preventDefault());
	}

	/**
	 * The board, drawn again at each change.
	 * @param {{pick: function(string): void, swap: function(string, string): void}} does - What a key
	 *   does when it is chosen, and two keys when one is dropped on the other.
	 * @returns {{node: HTMLElement, draw: function(object, number): void, focus: function(string=): void}}
	 */
	function board(does) {
		const node = el('div', {
			className: 'lp-board',
			attributes: { dir: 'ltr', role: 'group', 'aria-label': t('layout_editor.heading') }
		});
		let rows = [];
		let current = '';

		const keyOf = (code) => node.querySelector(`[data-code="${code}"]`);

		function draw(state, level) {
			const { left, right, below } = Desk.board(state);
			const codes = (row) => row.map(({ code }) => code);
			rows = left.map((row, index) => [...codes(row), ...codes(right[index] || [])]);
			rows.push(below);
			if (!rows.some((row) => row.includes(current))) current = rows[0][0];
			const focused = node.contains(document.activeElement);
			const drawn = (list) =>
				el(
					'div',
					{ className: 'lp-row' },
					...list.map((code) => key(state, code, level, code === current, does.pick))
				);
			const half = (name, list) =>
				el(
					'div',
					{ className: 'lp-half', attributes: { role: 'group', 'aria-label': t(name) } },
					...list.map((row) => drawn(codes(row)))
				);
			node.replaceChildren(
				half('layout_analysis.details.hand_left', left),
				half('layout_analysis.details.hand_right', right),
				el('div', { className: 'lp-below' }, drawn(below))
			);
			if (focused) keyOf(current).focus();
		}

		function focus(code = current) {
			const before = keyOf(current);
			if (before) before.tabIndex = -1;
			current = code;
			keyOf(code).tabIndex = 0;
			keyOf(code).focus();
		}

		node.addEventListener('focusin', ({ target }) => {
			const { code } = target.dataset;
			if (!code || code === current) return;
			keyOf(current).tabIndex = -1;
			current = code;
			target.tabIndex = 0;
		});
		node.addEventListener('keydown', (event) => {
			const step = STEPS[event.key];
			if (!step || event.altKey || event.ctrlKey || event.metaKey) return;
			event.preventDefault();
			const at = rows.findIndex((row) => row.includes(current));
			const row = rows[at + step[1]];
			if (!row) return;
			const from = rows[at].indexOf(current);
			const to = step[0]
				? from + step[0]
				: Math.round((from * (row.length - 1)) / Math.max(1, rows[at].length - 1));
			if (row[to]) focus(row[to]);
		});

		slides(node, does.swap);
		return { node, draw, focus };
	}

	/** The whole layout as a table, for who reads it key by key. */
	function table(state) {
		const { left, right, below } = Desk.board(state);
		const codes = [...left, ...right].flat().map(({ code }) => code);
		const levels = Desk.LEVELS.map((level) => t(`layout_editor.fill.level.${level}`));
		const head = [t('layout_editor.board.table_key'), ...levels];
		const line = (code) =>
			el(
				'tr',
				{},
				el('th', { textContent: Desk.named(state, code), attributes: { scope: 'row' } }),
				...levels.map((_, level) => {
					const value = Desk.cell(state, code, level);
					return el('td', { textContent: value ? spoken(state, value) : '' });
				})
			);
		return el(
			'table',
			{ className: 'lp-table' },
			el(
				'thead',
				{},
				el(
					'tr',
					{},
					...head.map((words) => el('th', { textContent: words, attributes: { scope: 'col' } }))
				)
			),
			el('tbody', {}, ...[...codes, ...below].map(line))
		);
	}

	return Object.freeze({ board, table });
})();
