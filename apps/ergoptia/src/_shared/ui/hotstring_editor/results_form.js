// _shared/ui/hotstring_editor/results_form.js

/**
 * ==============================================================================
 * MODULE: Hotstring Results Form
 * DESCRIPTION:
 * The « Other results » box of the hotstrings editor: the texts one trigger can
 * type besides its first one, their order, and how one is taken (`alternatives`
 * and `pick`, docs: hotstring-templates.md, « Several results »).
 *
 * FEATURES & RATIONALE:
 * 1. The replacement field stays the first result: moving the second one up swaps
 *    the two, so the box never holds a copy of it.
 * 2. Every action is a button with a name of its own and keeps the focus where the
 *    user works, so the list is ordered without a mouse.
 * 3. A text that would refuse the entry when it loads is named under its own field.
 * 4. An entry with one text writes nothing: the two keys exist only in use.
 * ==============================================================================
 */

'use strict';

// eslint-disable-next-line no-unused-vars
var HOTSTRING_RESULTS_FORM;
{
	const CHOOSE = 'choose';
	const RANDOM = 'random';
	const PREFIX = 'editor.hotstrings.results.';
	const el = (id) => document.getElementById(id);
	const make = (tag, className) => Object.assign(document.createElement(tag), { className });

	/** Text areas hold line breaks; a template spells them {enter}. */
	const toField = (text) => text.replace(/\{enter\}/g, '\n');
	const toTemplate = (text) => text.replace(/\r?\n/g, '{enter}');

	/** The number the user reads: the replacement field is result 1. */
	const number = (index) => index + 2;

	/** What is wrong with one text, or ''. */
	const problemOf = function (page, texts, index) {
		if (texts[index].trim() === '') return page.text(PREFIX + 'err_empty', number(index));
		const all = [page.first(), ...texts];
		if (all.indexOf(texts[index]) !== index + 1)
			return page.text(PREFIX + 'err_same', number(index));
		return page.refusal(texts[index]) || '';
	};

	/**
	 * Shows the problem of each text under its field; an empty one only when `strict`.
	 * @returns {number} The index of the first wrong text, or -1.
	 */
	const judge = function (page, texts, strict) {
		let first = -1;
		texts.forEach((text, index) => {
			const problem = strict || text !== '' ? problemOf(page, texts, index) : '';
			const out = el('result-err-' + index);
			out.textContent = problem;
			out.classList.toggle('on', problem !== '');
			el('result-' + index).setAttribute('aria-invalid', String(problem !== ''));
			if (problem !== '' && first < 0) first = index;
		});
		return first;
	};

	/** One of the three buttons of a row. */
	const button = function (page, name, index, disabled, act) {
		const node = make('button', 'btn btn-s btn-sm');
		node.type = 'button';
		node.id = 'result-' + name + '-' + index;
		node.textContent = { up: '↑', down: '↓', remove: '✕' }[name];
		node.title = page.text(PREFIX + name, number(index));
		node.setAttribute('aria-label', node.title);
		node.disabled = disabled;
		node.addEventListener('click', act);
		return node;
	};

	/** The row of one text: its label, field, buttons and problem. */
	const row = function (page, texts, index, act) {
		const label = make('label', 'result-label');
		label.htmlFor = 'result-' + index;
		label.textContent = page.text(PREFIX + 'item', number(index));
		const field = make('textarea', 'result-text');
		field.id = 'result-' + index;
		field.rows = 2;
		field.spellcheck = false;
		field.dir = 'auto';
		field.value = toField(texts[index]);
		field.setAttribute('aria-describedby', 'result-err-' + index);
		field.addEventListener('input', () => act.edit(index, toTemplate(field.value)));
		const actions = make('p', 'result-actions');
		actions.append(
			button(page, 'up', index, false, () => act.move(index, -1)),
			button(page, 'down', index, index === texts.length - 1, () => act.move(index, 1)),
			button(page, 'remove', index, false, () => act.remove(index))
		);
		const error = make('output', 'field-error-msg');
		error.id = 'result-err-' + index;
		error.htmlFor = field.id;
		const item = make('li', 'result-row');
		item.append(label, field, actions, error);
		return item;
	};

	/**
	 * @param {object} page {
	 *   text(key, number): string, a translation with its {n} filled;
	 *   max: number, the most results an entry holds, the first one included;
	 *   first(): string, the replacement field, as a template;
	 *   setFirst(text): void;
	 *   refusal(text): ?string, why a template is refused, in plain words;
	 *   changed(count): void, after any edit, with the number of other results }
	 */
	function create(page) {
		let texts = [];
		const act = {
			edit(index, text) {
				texts[index] = text;
				judge(page, texts, false);
				page.changed(texts.length);
			},
			/** Moves a result one place; above the second one is the replacement field. */
			move(index, step) {
				const to = index + step;
				if (to < 0) {
					const first = page.first();
					page.setFirst(texts[0]);
					texts[0] = first;
				} else [texts[index], texts[to]] = [texts[to], texts[index]];
				const at = Math.max(to, 0);
				// The button of the next step keeps the focus, unless it is now disabled.
				const ends = step > 0 && at === texts.length - 1;
				draw(ends ? 'result-' + at : 'result-' + (step < 0 ? 'up-' : 'down-') + at);
			},
			remove(index) {
				texts.splice(index, 1);
				draw(texts.length ? 'result-' + Math.min(index, texts.length - 1) : 'results-add');
			}
		};

		/** Draws the list again and puts the focus on one element of it. */
		const draw = function (focus) {
			const list = el('results-list');
			list.textContent = '';
			texts.forEach((text, index) => list.appendChild(row(page, texts, index, act)));
			el('results-pick').hidden = texts.length === 0;
			el('results-add').disabled = texts.length + 1 >= page.max;
			judge(page, texts, false);
			page.changed(texts.length);
			if (focus) el(focus).focus();
		};

		el('results-add').addEventListener('click', () => {
			texts.push('');
			draw('result-' + (texts.length - 1));
		});

		return Object.freeze({
			/** Shows the results of an entry, or none. */
			fill(entry) {
				texts = Array.isArray(entry.alternatives) ? entry.alternatives.map(String) : [];
				el(entry.pick === RANDOM ? 'pick-random' : 'pick-choose').checked = true;
				draw();
			},
			/** Adds the two keys to an entry, when it has several results. */
			read(entry) {
				if (texts.length === 0) return;
				entry.alternatives = texts.slice();
				entry.pick = el('pick-random').checked ? RANDOM : CHOOSE;
			},
			/** Shows every problem; the field of the first one takes the focus. */
			check() {
				const first = judge(page, texts, true);
				if (first >= 0) el('result-' + first).focus();
				return first < 0;
			},
			/** Judges again after the replacement field changed. */
			refresh: () => judge(page, texts, false),
			count: () => texts.length
		});
	}

	HOTSTRING_RESULTS_FORM = Object.freeze({ create });
}
