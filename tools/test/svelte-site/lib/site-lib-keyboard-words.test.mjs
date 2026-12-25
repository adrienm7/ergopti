// tools/test/svelte-site/lib/site-lib-keyboard-words.test.mjs

/**
 * ==============================================================================
 * MODULE: Keyboard Legends and Labels Behaviour
 * DESCRIPTION:
 * What a key of a drawing prints, the words written around the drawings and the
 * name of a reference layout's file.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const ACCENTS = {
	'\u0300': '`',
	'\u0301': '´',
	'\u0302': '^',
	'\u0303': '~',
	'\u0304': '¯',
	'\u0306': '˘',
	'\u0307': '˙',
	'\u0308': '¨',
	'\u030a': '˚',
	'\u030b': '˝',
	'\u030c': 'ˇ',
	'\u0327': '¸',
	'\u0328': '˛'
};

/** The label of each word, by the key of the app's catalogue it comes from. */
const WORDS = {
	finger: 'finger_label',
	deadKey: 'dead_key',
	deadKeyOpen: 'dead_key_open',
	deadKeyClosed: 'dead_key_closed',
	empty: 'empty',
	key: 'key',
	tap: 'tap',
	hold: 'hold',
	keyboard: 'keyboard',
	instructions: 'instructions',
	tableView: 'table_view',
	tableCaption: 'table_caption',
	tableDeadCaption: 'table_dead_caption',
	terminator: 'terminator',
	allLayers: 'all_layers',
	deadKeyChoice: 'dead_key_choice',
	layerSelector: 'layer_selector',
	geometrySelector: 'geometry_selector',
	exportSvg: 'export_svg',
	exportPng: 'export_png',
	legendTitle: 'legend_title',
	legendToggle: 'legend_toggle',
	legendSlots: 'legend_slots',
	legendDead: 'legend_dead',
	legendEmpty: 'legend_empty',
	legendSpace: 'legend_space',
	fingersTitle: 'fingers_title',
	deadPanel: 'dead_panel',
	deadPanelClose: 'dead_panel_close',
	layerShown: 'layer_shown',
	frequencyTitle: 'frequency_title',
	frequencyLow: 'frequency_low',
	frequencyHigh: 'frequency_high'
};

/** What a key prints. */
async function checkLegends(site) {
	const legend = await site.import('lib/keyboard/keyLegend.js');
	assert.equal(legend.visibleText(''), '∅');
	assert.equal(legend.visibleText(' '), '␣');
	assert.equal(legend.visibleText('a b'), 'a b');
	assert.equal(legend.visibleText('\u0000\u001f '), '␀␟ ');
	assert.equal(legend.visibleText('\u0300x\u036f'), '◌\u0300x◌\u036f');
	assert.equal(legend.visibleText('\u02ff\u0370'), '\u02ff\u0370');

	for (const [mark, accent] of Object.entries(ACCENTS))
		assert.equal(legend.deadKeyText(`◌${mark}`), accent);
	assert.equal(legend.deadKeyText('◌\u030d'), '\u030d');
	assert.equal(legend.deadKeyText('µ¤'), 'µ¤');
	assert.equal(legend.deadKeyText('\u0001 '), '␁ ');
	assert.equal(legend.deadKeyText(''), '');

	const toggled = [];
	const node = { classList: { toggle: (...args) => toggled.push(args) } };
	legend.applyLegend(node, '^', true);
	assert.equal(node.textContent, '^');
	assert.deepEqual(toggled, [['key-legend-dead', true]]);
	assert.equal(legend.DEAD_KEY_CLASS, 'key-legend-dead');
}

/** The words of the drawings, and the reference files. */
async function checkWords(site) {
	const labels = await site.import('lib/keyboard/keyboardLabels.js');
	assert.equal(labels.text({ a: '' }, 'a'), '');
	for (const locale of [{}, { a: 2 }])
		assert.throws(() => labels.text(locale, 'a'), new Error('The locale has no a'));
	assert.deepEqual(labels.family({ 'p.a': '1', 'q.b': '2', 'x.p.': '3' }, 'p.'), { a: '1' });

	const locale = Object.fromEntries(
		Object.values(WORDS).map((key) => [`keyviz.${key}`, `said ${key}`])
	);
	Object.assign(locale, {
		'keyviz.layer.base': 'Base',
		'keyviz.legend.dead': 'Dead',
		'keyviz.hand.left': 'Left',
		'keyviz.finger.thumb': 'Thumb'
	});
	const words = labels.keyboardLabels(locale);
	assert.equal(Object.isFrozen(words), true);
	assert.deepEqual(words, {
		layers: { base: 'Base' },
		legends: { dead: 'Dead' },
		hands: { left: 'Left' },
		fingers: { thumb: 'Thumb' },
		...Object.fromEntries(Object.entries(WORDS).map(([name, key]) => [name, `said ${key}`]))
	});

	const reference = await site.import('lib/keyboard/referenceLayouts.js');
	assert.equal(reference.REFERENCE_CONVENTION, 'iso');
	assert.equal(reference.referenceFile('azerty'), 'azerty.keylayout');
}

await run('keyboard legends and labels', async () => {
	const site = openSite();
	await checkLegends(site);
	await checkWords(site);
});
