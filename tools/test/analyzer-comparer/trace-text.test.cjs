// tools/test/analyzer-comparer/trace-text.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Trace Text Test
 * DESCRIPTION:
 * What a longer text shows: capitals, a dead key, a line break and characters a
 * layout lacks, its events with their shares and its penalised groups, then the
 * text box itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount } = require('../lib/comparer-mount.cjs');
const { NOTHING, plain, corpusOf, counts, openTrace } = require('./trace-group.cjs');

/** With no layout ticked, a text typed traces nothing. */
async function noLayout() {
	const empty = await mount({
		saved: { tab: 'trace', selected: [] },
		host: { corpora: [corpusOf('bare')] }
	});
	await empty.choose('la-trace-text', 'ed');
	assert.equal(empty.$('la-trace-out').childNodes.length, 0);
	empty.restoreConsole();
}

/** The page's own sample is traced until the visitor writes. */
function sample({ $ }) {
	const box = $('la-trace-text');
	assert.equal(box.value, 'The quick brown fox jumps over the lazy dog, then naps in the sun.');
	assert.equal(
		$('la-trace-out').querySelectorAll('h3')[1].textContent,
		$('la-frame-main').selectedOptions[0].textContent
	);
}

/** Each character, the keys that type it, their fingers and what is held. */
function keystrokeTable({ keystrokes }) {
	assert.deepEqual(keystrokes(0), [
		['E', 'E', 'Left middle', 'Shift'],
		['d', 'd', 'Left middle', ''],
		['␣', '␣', 'Left thumb', ''],
		['z', 'z', 'Left pinky', ''],
		['↵', 'Not typed by this layout', '', ''],
		['ß', 'ß', 'Right pinky', ''],
		['Ω', 'Ω', 'Right middle', 'Shift, AltGr'],
		['k', 'k', 'Right middle', ''],
		['␣', '␣', 'Left thumb', ''],
		['é', '´ → e', 'Right pinky, Left middle', ''],
		['p', 'p', 'Right pinky', ''],
		['é', '´ → e', 'Right pinky, Left middle', ''],
		['d', 'd', 'Left middle', ''],
		['␣', '␣', 'Left thumb', ''],
		['漢', 'Not typed by this layout', '', ''],
		['␣', '␣', 'Left thumb', ''],
		['e', 'e', 'Left middle', ''],
		['o', 'o', 'Right ring', ''],
		['d', 'd', 'Left middle', '']
	]);
}

/** The strip: each key under its character, the penalised ones marked. */
function stripOfKeys({ strip }) {
	assert.deepEqual(strip(0), [
		['E', 'E LM!'],
		['d', 'd LM!'],
		['␣', '␣ LT'],
		['z', 'z LP'],
		['↵?'],
		['ß', 'ß RP!'],
		['Ω', 'Ω RM!'],
		['k', 'k RM'],
		['␣', '␣ LT'],
		['é', '´ RP!', 'e LM!'],
		['p', 'p RP!'],
		['é', '´ RP!', 'e LM!'],
		['d', 'd LM!'],
		['␣', '␣ LT'],
		['漢?'],
		['␣', '␣ LT'],
		['e', 'e LM!'],
		['o', 'o RR!'],
		['d', 'd LM!']
	]);
}

/** The events and the penalised groups of both layouts. */
function eventsAndGroups({ events, groups }) {
	// Ten pairs and six triples without the space on Alpha, three and one on Beta.
	assert.deepEqual(events(), [
		['Event', 'Alpha', 'Beta', 'Difference (second − first)'],
		...counts({
			'Same finger twice (SFB)': ['3 (30.0%)', NOTHING, '-3'],
			'Same key twice': ['1 (10.0%)', NOTHING, '-1'],
			'Half scissors': [NOTHING, '1 (33.3%)', '+1'],
			'Row jumps': ['1 (10.0%)', '1 (33.3%)', '0'],
			'Inward rolls': ['1 (10.0%)', '1 (33.3%)', '0'],
			'Hand changes': ['5 (50.0%)', '2 (66.7%)', '-3'],
			'Same finger, one key between (SFS)': ['2 (33.3%)', NOTHING, '-2'],
			Alternation: ['2 (33.3%)', NOTHING, '-2']
		})
	]);
	// The penalised ones alone, the pairs then the triples, each key by what it types.
	assert.deepEqual(groups(0), [
		'E d: Same finger twice (SFB)',
		'ß Ω: Row jumps',
		'p ´: Same finger twice (SFB)',
		'e d: Same finger twice (SFB)',
		'´ e p: Same finger, one key between (SFS)',
		'e o d: Same finger, one key between (SFS)'
	]);
	assert.deepEqual(groups(1), ['o d: Half scissors, Row jumps']);
}

/** What a layout cannot type is counted under its trace. */
function lackingCharacters({ $ }) {
	const lacking = (index) => {
		const last = $(`la-trace-${index}-title`).parentElement.lastElementChild;
		return [last.localName, last.className, plain(last.textContent)];
	};
	assert.deepEqual(lacking(0), ['p', 'la-muted', 'Characters this layout cannot type: 1.']);
	assert.deepEqual(lacking(1), ['p', 'la-muted', 'Characters this layout cannot type: 5.']);
}

/** The box being typed in is left alone; elsewhere it shows the text traced. */
async function textBox({ $, choose }) {
	const box = $('la-trace-text');
	await choose(box, 'ed');
	box.focus();
	box.value = 'half a wo';
	await choose('la-frame-comp', 'gamma');
	assert.equal(box.value, 'half a wo');
	box.blur();
	await choose('la-frame-comp', '');
	assert.equal(box.value, 'ed');
}

async function main() {
	await noLayout();
	const page = await openTrace();
	sample(page);
	await page.choose('la-frame-main', 'alpha');
	await page.choose('la-frame-comp', 'beta');
	await page.choose('la-trace-text', 'Ed z\nßΩk épéd 漢 eod');
	keystrokeTable(page);
	stripOfKeys(page);
	eventsAndGroups(page);
	lackingCharacters(page);
	await textBox(page);
	console.log('comparer trace text: ok');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
