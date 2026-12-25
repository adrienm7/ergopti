// tools/test/analyzer-formats/shortcut_option.view.test.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Option View Tests
 * DESCRIPTION:
 * What the option's markup and view promise: labelled controls, the sections a
 * visitor ticks, and a report that says what was typed, saved and left out.
 *
 * FEATURES & RATIONALE:
 * 1. See shortcut_option.page.cjs; the markup is parsed into the small DOM.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { page, t } = require('./shortcut_option.page.cjs');

const CLASSES = { muted: 'm', check: 'c', list: 'l', srOnly: 's' };

/** Builds the elements of the constant markup under a parent. */
function parseInto(parent, html) {
	const stack = [parent];
	for (const [all, tag, attributes, closed] of html.matchAll(/<\/?([a-z]+)([^>]*?)(\/?)>/g)) {
		if (all.startsWith('</')) stack.pop();
		else {
			const node = parent.ownerDocument.createElement(tag);
			for (const [, name, value] of attributes.matchAll(/([\w-]+)(?:="([^"]*)")?/g))
				node.setAttribute(name, value ?? '');
			stack[stack.length - 1].append(node);
			if (!closed && tag !== 'input') stack.push(node);
		}
	}
}

/** A view bound to a fresh markup; the list answers the two selectors dom.cjs lacks. */
function mounted({ host = null, ticked = [], lang = 'de' } = {}) {
	const world = page({ lang });
	const { option, document } = world;
	const root = document.createElement('div');
	parseInto(root, option.markup('x', CLASSES));
	const foreign = document.createElement('span');
	foreign.setAttribute('data-i18n', 'other.string');
	foreign.textContent = 'kept';
	root.append(foreign);
	document.body.append(root);
	const $ = (suffix) => root.querySelector(`#x${suffix}`);
	const list = $('-list');
	list.querySelector = (selector) => {
		assert.equal(selector, ':scope > legend');
		return list.children.find((child) => child.localName === 'legend');
	};
	list.querySelectorAll = (selector) => {
		assert.equal(selector, 'input:checked');
		return list.children.flatMap((label) => label.children).filter((box) => box.checked);
	};
	const heard = { ticked: [], toggled: [] };
	const view = option.view(root, {
		prefix: 'x',
		check: 'tick',
		host,
		ticked: () => ticked,
		onTicked: (ids) => heard.ticked.push(ids),
		onToggle: (on) => heard.toggled.push(on)
	});
	return { ...world, root, view, heard, foreign, $ };
}

const HOST = { loadHotstrings: async () => {} };

// ====================================
// ====================================
// ======= 1/ Markup and sections =====
// ====================================
// ====================================

/** Every control the view drives is there, labelled and hidden until shown. */
function markup() {
	const { $, root } = mounted();
	assert.equal($('').type, 'checkbox');
	assert.equal($('').getAttribute('aria-describedby'), 'x-help');
	assert.equal(root.querySelector('label').getAttribute('for'), 'x');
	for (const suffix of ['-source', '-sections', '-report', '-top', '-savings'])
		assert.equal($(suffix).hidden, true, suffix);
	assert.equal($('-report').getAttribute('role'), 'status');
	assert.equal($('-help').className, 'm');
	assert.equal($('-list').className, 'l');
	assert.equal(root.querySelector('legend').className, 's');
	assert.equal(root.querySelector('p').className, 'c');
	assert.equal($('-top-list').localName, 'ul');
	assert.equal($('-savings-list').localName, 'ul');
}

/** The strings and the sections a visitor can tick, in the page's language. */
function sections() {
	const { $, root, foreign, heard, view } = mounted({ ticked: ['b.literal'] });
	const own = root.querySelectorAll('[data-i18n]').filter((node) => node !== foreign);
	assert.ok(own.length > 5);
	for (const node of own)
		if (node.localName !== 'legend') assert.equal(node.textContent, node.dataset.i18n);
	assert.equal(foreign.textContent, 'kept');

	const [legend, ...labels] = $('-list').children;
	assert.equal(legend.localName, 'legend');
	const boxes = () =>
		$('-list')
			.children.slice(1)
			.map((label) => label.firstChild);
	assert.deepStrictEqual(
		labels.map((label) => label.textContent),
		['menu.a', 'Literal', 'Drei', 'Four', 'Cinq', 'f.bare']
	);
	assert.ok(labels.every((label) => label.localName === 'label' && label.className === 'tick'));
	assert.deepStrictEqual(
		boxes().map((box) => [box.type, box.value, box.checked]),
		['a.key', 'b.literal', 'c.german', 'd.english', 'e.french', 'f.bare'].map((id) => [
			'checkbox',
			id,
			id === 'b.literal'
		])
	);
	boxes()[0].click();
	assert.deepStrictEqual(heard.ticked, [['a.key', 'b.literal']]);

	view.label();
	assert.equal($('-list').children.length, 7, 'filled again, not twice');

	$('').click();
	$('').click();
	assert.deepStrictEqual(heard.toggled, [true, false]);
}

// ====================================
// ====================================
// ======= 2/ What is shown ===========
// ====================================
// ====================================

/** A state with defaults. */
const state = (more) => ({
	on: true,
	active: null,
	refusal: null,
	typed: null,
	missing: [],
	savings: [],
	...more
});

const REPORT = {
	replaced: 4,
	saved: 25,
	characters: 200,
	undos: 1,
	triggers: Array.from({ length: 12 }, (_, i) => ({
		trigger: `t${i}`,
		output: `o${i}`,
		count: 12 - i
	}))
};

/** Where the hotstrings come from, and which parts show. */
function sources() {
	const site = mounted();
	site.view.show(state({}));
	assert.equal(site.$('').checked, true);
	assert.equal(site.$('-source').textContent, 'layout_analysis.plus_typing.source_choice');
	assert.equal(site.$('-source').hidden, false);
	assert.equal(site.$('-sections').hidden, false);
	site.view.show(state({ on: false }));
	assert.equal(site.$('').checked, false);
	assert.equal(site.$('-source').hidden, true);
	assert.equal(site.$('-sections').hidden, true);

	// A host that cannot read them is the site's case.
	const other = mounted({ host: {} });
	other.view.show(state({}));
	assert.equal(other.$('-sections').hidden, false);

	const app = mounted({ host: HOST });
	for (const active of [null, { fromHost: false, sections: [], personal: [] }]) {
		app.view.show(state({ active }));
		assert.equal(app.$('-source').textContent, '');
		assert.equal(app.$('-source').hidden, true);
		assert.equal(app.$('-sections').hidden, true);
	}
	app.view.show(state({ active: { fromHost: true, sections: [1, 2], personal: [3] } }));
	assert.equal(
		app.$('-source').textContent,
		t('layout_analysis.plus_typing.source_host', { sections: 2, personal: 1 })
	);
	assert.equal(app.$('-source').hidden, false);
}

/** The report: refusal, nothing enabled, or what the shortcuts did. */
function report() {
	const { view, $ } = mounted();
	const savings = [
		{ name: 'Low', saved: 1, share: 0.5 },
		{ name: 'High', saved: 30, share: 15 },
		{ name: 'Mid', saved: 10, share: 5 }
	];
	const shown = () => [$('-report').hidden, $('-top').hidden, $('-savings').hidden];
	const full = state({ typed: { report: REPORT }, savings });
	view.show(full);
	assert.deepStrictEqual(shown(), [false, false, false]);
	const line = t('layout_analysis.plus_typing.report', {
		replaced: '4',
		saved: '25',
		share: '12.5',
		undos: '1'
	});
	assert.equal($('-report').textContent, line);
	const top = $('-top-list').children;
	assert.deepStrictEqual(
		top.map((item) => [item.localName, item.textContent]),
		REPORT.triggers.slice(0, 10).map((u) => ['li', `${u.trigger} → ${u.output} ×${u.count}`])
	);
	assert.deepStrictEqual(
		$('-savings-list').children.map((item) => `${item.localName} ${item.textContent}`),
		[
			['High', '30', '15.0'],
			['Mid', '10', '5.0'],
			['Low', '1', '0.5']
		].map(
			([layout, saved, share]) =>
				`li ${t('layout_analysis.plus_typing.saving', { layout, saved, share })}`
		)
	);
	assert.equal(savings[0].name, 'Low', 'the caller keeps its order');

	// Turned off, the last results stay out of sight.
	view.show({ ...full, on: false });
	assert.deepStrictEqual(shown(), [true, true, true]);

	view.show(full);
	view.show(state({ refusal: 'corpus_has_no_text' }));
	assert.equal($('-report').textContent, 'layout_analysis.plus_typing.error.corpus_has_no_text');
	assert.deepStrictEqual(shown(), [false, true, true]);

	view.show(full);
	view.show(state({}));
	assert.equal($('-report').textContent, 'layout_analysis.plus_typing.none');
	assert.deepStrictEqual(shown(), [false, true, true]);

	const empty = { ...REPORT, characters: 0, triggers: [] };
	const missing = [
		{ name: 'A', char: 'ù', count: 2 },
		{ name: 'B', char: ';', count: 3 }
	];
	view.show(state({ typed: { report: empty }, missing }));
	assert.equal(
		$('-report').textContent,
		`${t('layout_analysis.plus_typing.report', {
			replaced: '4',
			saved: '25',
			share: '0.0',
			undos: '1'
		})} ${t('layout_analysis.plus_typing.trigger_not_typeable', { layouts: 'A (ù ×2), B (; ×3)' })}`
	);
	assert.deepStrictEqual(shown(), [false, true, true]);
}

module.exports = async () => {
	markup();
	sections();
	sources();
	report();
};
