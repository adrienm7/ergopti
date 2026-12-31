// apps/lab/src/web/layout_phone/phone_sheets.js

/**
 * ==============================================================================
 * MODULE: The Sheets Of The Lab's Phone Page
 * DESCRIPTION:
 * The sheet of a key (what it writes on each level, what a long press offers, the
 * swap with another key) and the sheet of the dead keys.
 *
 * FEATURES & RATIONALE:
 * 1. Each change is one step of the history as soon as it is made: there is no
 *    « OK » to forget, and Undo takes back exactly one thing.
 * 2. A change the model refuses is said beside the field, and the field shows
 *    again what the layout holds.
 * ==============================================================================
 */

/* global LAYOUT_PHONE, LAYOUT_PHONE_PARTS */
/* exported LAYOUT_PHONE_SHEETS */
var LAYOUT_PHONE_SHEETS = (function () {
	'use strict';

	const { t, el, button, actions, labelled, select, signs, sheet } = LAYOUT_PHONE_PARTS;
	const Desk = LAYOUT_PHONE;

	const TEXT = 'text';
	const NONE = 'none';
	const DEAD = 'dead:';
	const deadLabel = ({ name }) => t('layout_editor.board.dead_key', { name });

	/** One level of a key: what kind of thing it writes, then the text. */
	function levelField(desk, code, level) {
		const { state } = desk;
		const value = Desk.cell(state, code, level);
		const kind = !value ? NONE : value.dead ? DEAD + value.dead : TEXT;
		const words = t(`layout_editor.fill.level.${Desk.LEVELS[level]}`);
		const text = signs(value && value.text ? value.text : '', (typed) =>
			desk.edit(Desk.setCell(state, code, level, typed === '' ? null : { text: typed }))
		);
		text.setAttribute(
			'aria-label',
			t('common.label_value', { 1: words, 2: t('layout_phone.kind_text') })
		);
		const kinds = [
			[TEXT, t('layout_phone.kind_text')],
			...Desk.deadKeys(state).map((dead) => [DEAD + dead.id, deadLabel(dead)]),
			[NONE, t('common.none')]
		];
		const choice = select(kinds, kind === NONE ? TEXT : kind, (chosen) => {
			if (chosen === TEXT) {
				text.hidden = false;
				text.focus();
			} else
				desk.edit(
					Desk.setCell(
						state,
						code,
						level,
						chosen === NONE ? null : { dead: chosen.slice(DEAD.length) }
					)
				);
		});
		text.hidden = kind.startsWith(DEAD);
		return el('div', { className: 'lp-level' }, labelled(words, choice), text);
	}

	/**
	 * Opens the sheet of a key.
	 * @param {object} desk - The page: `state`, `edit(change)`, `order` (the keys as they are drawn),
	 *   `swapFrom(code)`, `focus(code)`.
	 * @param {string} code - The key.
	 */
	function key(desk, code) {
		const { order } = desk;
		const body = el('div', { className: 'lp-sheet-body' });
		let one = code;
		const show = (next) => {
			one = next;
			draw();
		};
		let opened = null;
		const title = () => t('keyboard_map.key', { key: Desk.named(desk.state, one) });
		const beside = (step) => order[(order.indexOf(one) + step + order.length) % order.length];

		function draw() {
			const { state } = desk;
			const held = signs(state.held[one] || '', (typed) =>
				desk.edit(Desk.setHeld(desk.state, one, typed.trim() === '' ? null : typed))
			);
			const note = el('p', {
				id: 'lp-held-note',
				className: 'lp-note',
				textContent: t('layout_phone.held_note')
			});
			held.setAttribute('aria-describedby', note.id);
			body.replaceChildren(
				...Desk.LEVELS.map((_, level) => levelField(desk, one, level)),
				labelled(t('layout_phone.held'), held),
				note,
				el(
					'div',
					{ className: 'lp-pair lp-beside' },
					button(t('layout_phone.key_previous'), () => show(beside(-1))),
					button(t('layout_phone.key_next'), () => show(beside(1)))
				),
				actions(
					button(t('layout_editor.swap.button'), () => {
						const from = one;
						opened.close();
						desk.swapFrom(from);
					}),
					button(t('common.close'), () => opened.close(), { main: true })
				)
			);
			if (opened) opened.node.querySelector('h2').textContent = title();
		}

		desk.redraw = draw;
		draw();
		opened = sheet(title(), [body], () => {
			desk.redraw = null;
			desk.focus(one);
		});
	}

	/** The rules of one dead key: what each sign becomes. */
	function rules(desk, dead) {
		const line = (rule) => {
			const typed =
				rule.input ||
				t('layout_editor.board.dead_key', { name: Desk.deadName(desk.state, rule.input_dead_key) });
			const made =
				rule.text ||
				t('layout_editor.board.dead_key', { name: Desk.deadName(desk.state, rule.next) });
			const field = rule.text
				? signs(rule.text, (text) => desk.edit(Desk.setRule(desk.state, dead.id, rule.input, text)))
				: el('span', { textContent: made });
			if (rule.text) field.setAttribute('aria-label', typed);
			return el(
				'li',
				{ className: 'lp-rule' },
				el('span', {
					className: 'lp-typed',
					textContent: typed,
					attributes: { 'aria-hidden': 'true' }
				}),
				field,
				button('✕', () => desk.edit(Desk.removeRule(desk.state, dead.id, rule)), {
					attributes: { 'aria-label': `${t('layout_editor.btn.remove')} ${typed} → ${made}` }
				})
			);
		};
		const input = signs('', () => {});
		const text = signs('', () => {});
		return el(
			'div',
			{},
			labelled(
				t('layout_phone.dead_alone'),
				signs(dead.alone, (alone) => desk.edit(Desk.setAlone(desk.state, dead.id, alone)))
			),
			el('ul', { className: 'lp-rules' }, ...dead.rules.map(line)),
			el(
				'div',
				{ className: 'lp-pair' },
				labelled(t('layout_analysis.details.typing_char'), input),
				labelled(t('layout_phone.dead_gives'), text)
			),
			actions(
				button(t('layout_editor.dead.add_rule'), () => {
					if (input.value === '' || text.value === '') (input.value === '' ? input : text).focus();
					else desk.edit(Desk.setRule(desk.state, dead.id, input.value, text.value));
				}),
				button(t('layout_editor.dead.remove', { id: dead.name }), () =>
					desk.edit(Desk.removeDead(desk.state, dead.id))
				)
			)
		);
	}

	/** Opens the sheet of the dead keys. */
	function dead(desk) {
		const body = el('div', { className: 'lp-sheet-body' });
		let shown = null;
		let opened = null;

		function draw() {
			const all = Desk.deadKeys(desk.state);
			const one = all.find(({ id }) => id === shown) || all[0];
			shown = one ? one.id : null;
			const accents = Desk.accents(desk.state).map(({ accent, name }) => [accent, name]);
			const accent = select(accents, accents.length ? accents[0][0] : '', () => {});
			body.replaceChildren(
				el('p', { className: 'lp-note', textContent: t('layout_editor.dead.note') }),
				...(one
					? [
							labelled(
								t('layout_editor.dead.title'),
								select(
									all.map((entry) => [entry.id, deadLabel(entry)]),
									shown,
									(id) => {
										shown = id;
										draw();
									}
								)
							),
							rules(desk, one)
						]
					: []),
				...(accents.length
					? [
							el(
								'div',
								{ className: 'lp-pair' },
								labelled(t('layout_phone.dead_accent'), accent),
								button(t('layout_editor.btn.add'), () => {
									const change = Desk.addDead(desk.state, accent.value);
									shown = change.id;
									desk.edit(change);
								})
							)
						]
					: []),
				actions(button(t('common.close'), () => opened.close(), { main: true }))
			);
		}

		desk.redraw = draw;
		draw();
		opened = sheet(t('layout_editor.dead.title'), [body], () => {
			desk.redraw = null;
		});
	}

	return Object.freeze({ key, dead });
})();
