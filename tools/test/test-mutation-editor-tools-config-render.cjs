// tools/test/test-mutation-editor-tools-config-render.cjs

/**
 * ==============================================================================
 * MODULE: Delays and Colors Window — What It Shows
 * DESCRIPTION:
 * Runs the real window: the groups, the cards and their fields show the state
 * the host pushes, each control is named after its category or section, a
 * folded category stays folded and the never-corrected list turns entries on.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openWindow, state, category } = require('./lib/mutation-editor-tools-config.cjs');

const groups = [
	{ key: 'common', label: 'Commun' },
	{ key: 'personal', label: 'Personnel' }
];
const titles = (page) => Array.from(page.all('#content [data-role=toggle]'), (e) => e.textContent);
const options = (page) =>
	Array.from(page.all('#group-select option'), (o) => [o.value, o.textContent, o.selected]);
const two = () =>
	state({
		groups,
		categories: [
			category({ title: 'A', group: 'common' }),
			category({ title: 'B', group: 'personal', sections: [] })
		]
	});

/** A pushed window with its cards. */
function opened(data) {
	const page = openWindow();
	page.push(data);
	page.take();
	return page;
}

// The first group is chosen; choosing another shows its categories, and the
// choice outlives the next state.
{
	const page = opened(two());
	assert.deepEqual(options(page), [
		['common', 'Commun', true],
		['personal', 'Personnel', false]
	]);
	assert.deepEqual(titles(page), ['A']);
	page.change(page.$('#group-select'), 'personal');
	assert.deepEqual(titles(page), ['B']);
	page.push(two());
	assert.deepEqual(titles(page), ['B']);
	assert.equal(options(page)[1][2], true);
	// The chosen group gone, the first one is shown.
	page.push(state({ groups: [groups[0]], categories: two().categories }));
	assert.deepEqual(titles(page), ['A']);
	assert.equal(options(page).length, 1);
}

// Without groups or categories there is nothing to show, and nothing breaks; a
// state that is no object is ignored.
{
	const page = opened(two());
	for (const junk of [null, undefined, 'x', 5, 0]) page.context.setData(junk);
	assert.deepEqual(titles(page), ['A']);
	page.push(state({ groups: [], categories: two().categories }));
	assert.deepEqual(options(page), []);
	assert.deepEqual(titles(page), ['A'], 'the group stays without a list of groups');
	page.push({ disabled_entries: { title: 't', none: 'n', entries: [] } });
	assert.deepEqual(titles(page), []);
}

// The template's words are applied to each card: labels and reset names.
{
	const page = opened(state({ categories: [category()] }));
	const labels = Array.from(page.all('#content .sec label'), (l) => l.textContent);
	assert.deepEqual(
		labels,
		[
			'hs_config.label_delay',
			'hs_config.label_color',
			'hs_config.label_priority',
			'hs_config.label_tooltip'
		].map((key) => page.t(key))
	);
	assert.equal(page.$('.cat-head .field-priority label').title, page.t('hs_config.priority_help'));
	assert.equal(page.$('.cat-head .reset').title, page.t('hs_config.btn_reset_default'));
}

// A missing string shows its key; the strings that arrive later redraw.
{
	const page = openWindow({ locale: false });
	page.push(two());
	assert.equal(page.$('.cat-head label').textContent, 'hs_config.label_delay');
	page.context._i18n_strings = { 'hs_config.label_delay': 'Delai' };
	page.document.dispatchEvent(new page.context.Event('i18n:applied'));
	assert.equal(page.$('.cat-head label').textContent, 'Delai');
	assert.equal(options(page).length, 2);
}

// Every control is named after its field and its category or section, each with
// ids of its own.
{
	const page = opened(state({ categories: [category(), category({ name: 'o', title: 'O' })] }));
	const cardsOf = Array.from(page.cards());
	const seen = [];
	for (const card of cardsOf) {
		for (const [head, heading] of [
			[card.querySelector('.cat-head'), card.querySelector('.cat-title')],
			[card.querySelector('.sec'), card.querySelector('.sec-title')]
		]) {
			assert.match(heading.id, /^hs-heading-\d+$/);
			seen.push(heading.id);
			for (const name of ['delay', 'color', 'priority', 'tooltip']) {
				const item = head.querySelector(`.field-${name}`);
				const input = item.querySelector('input, select');
				const label = item.querySelector('label');
				const resetter = item.querySelector('.reset');
				assert.match(input.id, /^hs-field-\d+$/);
				seen.push(input.id);
				assert.equal(label.htmlFor, input.id);
				assert.equal(label.id, `${input.id}-label`);
				assert.equal(input.getAttribute('aria-labelledby'), `${label.id} ${heading.id}`);
				assert.equal(resetter.id, `${input.id}-reset`);
				assert.equal(resetter.getAttribute('aria-label'), page.t('hs_config.btn_reset_default'));
				assert.equal(
					resetter.getAttribute('aria-labelledby'),
					`${resetter.id} ${label.id} ${heading.id}`
				);
			}
		}
	}
	assert.equal(new Set(seen).size, seen.length);
}

// A section is titled by its title, else its name.
{
	const page = opened(
		state({ categories: [category({ sections: [{ name: 'raw' }, { name: 'n', title: 'T' }] })] })
	);
	assert.deepEqual(
		Array.from(page.all('.sec-title'), (e) => e.textContent),
		['raw', 'T']
	);
}

// The values shown: the delay or its default, the priority or nothing, the color
// and the tooltip box; an override is marked.
{
	const cat = category({
		delay_ms: 100,
		delay_default_ms: 200,
		delay_overridden: true,
		priority: 0,
		priority_default: 50,
		priority_overridden: true,
		color: '#0000ff',
		color_overridden: true,
		show_tooltip: false,
		show_tooltip_overridden: true,
		sections: [{ name: 's', delay_default_ms: 300 }]
	});
	const page = opened(state({ categories: [cat] }));
	const at = (level, name, selector) => page.$(`${level} .field-${name}`).querySelector(selector);
	const marked = (level) =>
		['delay', 'color', 'priority', 'tooltip'].map((name) =>
			page.$(`${level} .field-${name}`).classList.contains('overridden')
		);
	assert.equal(at('.cat-head', 'delay', 'input').value, '100');
	assert.equal(at('.cat-head', 'delay', 'input').placeholder, '200');
	assert.equal(at('.cat-head', 'priority', 'input').value, '0');
	assert.equal(at('.cat-head', 'priority', 'input').placeholder, '50');
	assert.equal(at('.cat-head', 'color', 'select').value, '#0000FF');
	assert.equal(at('.cat-head', 'color', '.swatch').style.background, '#0000ff');
	assert.equal(at('.cat-head', 'tooltip', 'input').checked, false);
	assert.equal(at('.cat-head', 'tooltip', '.reset').disabled, false);
	assert.deepEqual(marked('.cat-head'), [true, true, true, true]);

	assert.equal(at('.sec', 'delay', 'input').value, '300');
	assert.equal(at('.sec', 'delay', 'input').placeholder, '300');
	assert.equal(at('.sec', 'priority', 'input').value, '');
	assert.equal(at('.sec', 'priority', 'input').placeholder, '');
	assert.equal(at('.sec', 'color', '.swatch').style.background, 'transparent');
	assert.equal(at('.sec', 'tooltip', 'input').checked, true);
	assert.equal(at('.sec', 'tooltip', '.reset').disabled, true);
	assert.deepEqual(marked('.sec'), [false, false, false, false]);
}

// Default delays: a section's own default beats the category's and the global
// one, a zero default gives way to the global delay.
{
	const page = opened(
		state({
			global_default_delay_ms: 500,
			categories: [category({ delay_default_ms: 0, sections: [{ name: 's', delay_ms: 9 }] })]
		})
	);
	assert.equal(page.$('.cat-head .field-delay input').value, '500');
	assert.equal(page.$('.sec .field-delay input').value, '9');
	assert.equal(page.$('.sec .field-delay input').placeholder, '500');
}

// The colors offered: the presets, plus the current color when it is none of
// them, chosen whatever its case.
{
	const colors = (color) => {
		const page = opened(state({ categories: [category({ color })] }));
		return Array.from(page.all('.cat-head select option'), (o) => [
			o.value,
			o.textContent,
			o.selected
		]);
	};
	assert.deepEqual(colors('#0000ff'), [
		['#808080', 'Gris', false],
		['#0000FF', 'Bleu', true]
	]);
	assert.deepEqual(colors('#123456'), [
		['#123456', '#123456', true],
		['#808080', 'Gris', false],
		['#0000FF', 'Bleu', false]
	]);
	assert.equal(colors(undefined).length, 2);
	// A color added for one card is not offered by the next one.
	const page = opened(
		state({ categories: [category({ color: '#123456' }), category({ name: 'other' })] })
	);
	assert.equal(page.cards()[1].querySelectorAll('.cat-head select option').length, 2);
}

// A category folds by its own identity: same name, another extension or personal
// file, stays open.
{
	const twins = [
		category({ title: 'one' }),
		category({ title: 'ext', ext_id: 'e' }),
		category({ title: 'file', personal_path: '/p' })
	];
	const page = opened(state({ categories: twins }));
	const folded = () => Array.from(page.all('.sections'), (s) => s.hidden);
	const toggle = (i) => page.all('[data-role=toggle]')[i];
	assert.equal(toggle(0).getAttribute('aria-expanded'), 'true');
	assert.ok(toggle(0).classList.contains('open'));
	toggle(0).click();
	assert.deepEqual(folded(), [true, false, false]);
	assert.equal(toggle(0).getAttribute('aria-expanded'), 'false');
	assert.ok(!toggle(0).classList.contains('open'));
	page.push(state({ categories: twins }));
	assert.deepEqual(folded(), [true, false, false]);
	toggle(0).click();
	assert.deepEqual(folded(), [false, false, false]);
}

// A read-only category offers no control at all; one field of a category or
// section can be refused on its own, with its reason.
{
	const readonly = opened(state({ categories: [category({ readonly: true })] }));
	assert.ok(
		Array.from(readonly.all('.cat input, .cat select, .cat button')).every((c) => c.disabled)
	);
	const keys = [
		['delay', 'delay'],
		['color', 'color'],
		['priority', 'priority'],
		['show_tooltip', 'tooltip']
	];
	for (const [key, name] of keys) {
		const page = opened(
			state({
				categories: [
					category({
						readonly_metadata: { [key]: true },
						sections: [
							{ name: 's', readonly_metadata: { [key]: true }, readonly_metadata_reason: 'why' }
						]
					})
				]
			})
		);
		for (const [level, reason] of [
			['.cat-head', ''],
			['.sec', 'why']
		]) {
			for (const [, other] of keys) {
				const item = page.$(`${level} .field-${other}`);
				const controls = Array.from(item.querySelectorAll('input, select, button'));
				const enabled = controls.filter((c) => !c.disabled && !c.classList.contains('reset'));
				if (other === name) {
					assert.ok(
						controls.every((c) => c.disabled),
						`${key} ${level}`
					);
					assert.equal(item.title, reason);
				} else assert.ok(enabled.length > 0, `${key} ${level} leaves ${other}`);
			}
		}
	}
	// A flag that is not exactly true refuses nothing.
	const page = opened(state({ categories: [category({ readonly_metadata: { delay: 'yes' } })] }));
	assert.equal(page.$('.cat-head .field-delay input').disabled, false);
}

// The words never corrected, each with the button that turns it on again.
{
	const disabled = (entries) => ({ title: 'Jamais corrigés', none: 'Aucun mot', entries });
	const page = opened(state({ disabled_entries: disabled({}) }));
	assert.equal(page.$('#disabled-entries-title').textContent, 'Jamais corrigés');
	const items = () => Array.from(page.all('#disabled-entries-list li'));
	assert.equal(items().length, 1);
	assert.equal(items()[0].textContent, 'Aucun mot');
	assert.equal(items()[0].className, 'hint');
	page.push(
		state({
			disabled_entries: disabled([
				{ key: 'k1', label: 'one' },
				{ key: 'k2', label: 'two' }
			])
		})
	);
	const buttons = Array.from(page.all('#disabled-entries-list button'));
	assert.deepEqual(
		buttons.map((b) => [b.textContent, b.className]),
		[
			['one', 'btn'],
			['two', 'btn']
		]
	);
	assert.equal(items().length, 2);
	buttons[1].click();
	assert.deepEqual(page.take(), [{ action: 'enable_entry', key: 'k2' }]);
	for (const broken of [undefined, {}, { entries: null }, { entries: 'x' }])
		assert.throws(
			() => page.push(state({ disabled_entries: broken })),
			/disabled_entries/,
			JSON.stringify(broken)
		);
}

console.log('[OK] the window shows the host state and keeps the fold and the group.');
