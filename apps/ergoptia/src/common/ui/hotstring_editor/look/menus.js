// common/ui/hotstring_editor/look/menus.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Menus
 * DESCRIPTION:
 * The panels a button opens: the displays and the « … » of the bar, and the one
 * « … » panel that every row and every section shares.
 *
 * FEATURES & RATIONALE:
 * 1. One panel for all the rows: a library of 3,400 entries draws one button per
 *    row and nothing else.
 * 2. Escape, a click elsewhere, or a choice closes a panel; the focus goes back
 *    to its button when it was in the panel.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var MENUS = (function () {
	'use strict';

	// The panel shown and the button that opened it.
	let open = null;

	/** Closes the panel shown. */
	function close() {
		if (!open) return;
		const { panel, button } = open;
		open = null;
		const held = panel.contains(document.activeElement);
		panel.hidden = true;
		button.setAttribute('aria-expanded', 'false');
		if (held && button.isConnected) button.focus();
	}

	/** Shows a panel under its button, or above it near the window's end. */
	function show(panel, button) {
		const same = open && open.button === button;
		close();
		if (same) return;
		open = { panel, button };
		panel.hidden = false;
		button.setAttribute('aria-expanded', 'true');
		const at = button.getBoundingClientRect();
		const { width, height } = panel.getBoundingClientRect();
		const isLtr = document.documentElement.dir !== 'rtl';
		const wanted = isLtr ? at.right - width : at.left;
		const left = Math.max(0, Math.min(wanted, window.innerWidth - width));
		const below = at.bottom + height <= window.innerHeight;
		const top = below ? at.bottom : Math.max(0, at.top - height);
		panel.style.setProperty('left', left + 'px');
		panel.style.setProperty('top', top + 'px');
		const first = panel.querySelector('input:checked, button:not([disabled])');
		if (first) first.focus();
	}

	/** One line of the shared panel. */
	function line(icon, words, run) {
		const button = document.createElement('button');
		button.type = 'button';
		button.className = 'menu-item icon icon-' + icon;
		button.textContent = words;
		button.addEventListener('click', () => {
			close();
			run();
		});
		return button;
	}

	/** Shows the shared panel with the lines of what its button belongs to. */
	function showLines(event, lines) {
		event.stopPropagation();
		const panel = document.getElementById('row-menu');
		const button = event.currentTarget;
		panel.replaceChildren(...lines);
		show(panel, button);
	}

	/**
	 * The « … » of a hotstring.
	 * @param {Event} event - The click.
	 * @param {number} si - Section index.
	 * @param {number} ei - Entry index.
	 */
	function entry(event, si, ei) {
		const { enabled } = D.sections[si].entries[ei];
		const off = enabled === false;
		showLines(event, [
			line('duplicate', _t('editor.hotstrings.duplicate'), () =>
				SIDE_FORM.leave(() => LIST_KEYS.duplicate(si, ei))
			),
			line('power', _t(off ? 'editor.hotstrings.turn_on' : 'editor.hotstrings.turn_off'), () =>
				turn(si, ei, off)
			),
			line('delete', _t('common.delete'), () => delEntry(si, ei))
		]);
	}

	/** Turns a hotstring on or off; it stays in the list and in the file. */
	function turn(si, ei, on) {
		const target = D.sections[si].entries[ei];
		if (on) delete target.enabled;
		else target.enabled = false;
		persist();
	}

	/** Moves a section, for who can neither drag it nor press an arrow (WCAG 2.5.7). */
	function move(si, step) {
		moveSection(si, step);
		document.querySelector(`#sc-${si + step} .sec-more`).focus();
	}

	/**
	 * The « … » of a section.
	 * @param {Event} event - The click.
	 * @param {number} si - Section index.
	 */
	function section(event, si) {
		// A filtered list has no order of its own to change: it draws no handle either.
		const isWhole = document.getElementById('dh-' + si) !== null;
		const moves = isWhole
			? [
					{ step: -1, icon: 'up', key: 'workflows.editor.move_up' },
					{ step: 1, icon: 'down', key: 'workflows.editor.move_down' }
				].filter(({ step }) => D.sections[si + step])
			: [];
		showLines(event, [
			line('edit', _t('editor.hotstrings.sec_modal_title_rename'), () => showEditSec(si)),
			...moves.map(({ step, icon, key }) => line(icon, _t(key), () => move(si, step))),
			line('export', _t('editor.hotstrings.export'), () => LIBRARY_EXPORT.section(si)),
			line('delete', _t('common.delete'), () => delSec(si))
		]);
	}

	/** Wires the page once it is ready. */
	function wire() {
		[
			['view-btn', 'view-menu'],
			['more-btn', 'more-menu']
		].forEach(([button, panel]) => {
			document
				.getElementById(button)
				.addEventListener('click', (event) =>
					show(document.getElementById(panel), event.currentTarget)
				);
		});
		// A narrow screen shows the check boxes of the rows only while they are asked for.
		document.getElementById('select-btn').addEventListener('click', (event) => {
			const on = document.body.classList.toggle('selecting');
			event.currentTarget.setAttribute('aria-pressed', String(on));
			if (!on) window.clearBulk();
		});
		// A choice of the bar's « … » closes it first, so that a dialog it opens gives the
		// focus back to the button still shown. Undo and Redo may be pressed again.
		document.getElementById('more-menu').addEventListener(
			'click',
			(event) => {
				if (event.target.closest('.menu-item:not(.hs-history-button)')) close();
			},
			true
		);
		document.addEventListener('pointerdown', (event) => {
			if (open && !open.panel.contains(event.target) && !open.button.contains(event.target))
				close();
		});
		document.addEventListener(
			'keydown',
			(event) => {
				if (event.key !== 'Escape' || !open) return;
				event.stopPropagation();
				event.preventDefault();
				close();
			},
			true
		);
		document.getElementById('content').addEventListener('scroll', close);
	}

	return Object.freeze({ wire, close, entry, section });
})();
