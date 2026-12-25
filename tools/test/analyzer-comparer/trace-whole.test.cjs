// tools/test/analyzer-comparer/trace-whole.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Trace Structure Test
 * DESCRIPTION:
 * A two-letter text traced on two layouts, compared whole, element by element:
 * the events side by side, then each layout's strip, keystrokes and groups.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { NOTHING, plain, counts, openTrace } = require('./trace-group.cjs');

/** An element's tree, a line each: its tag, what it carries and its own words. */
function outline(node, depth = 0) {
	const carried = node.attributes
		.map(({ name, value }) => ` ${name}=${value}`)
		.concat(node.scope ? [` scope=${node.scope}`] : [])
		.join('');
	const words = node.childNodes
		.filter((child) => child.nodeType === 3)
		.map((child) => plain(child.data))
		.join('');
	return [`${'  '.repeat(depth)}${node.localName}${carried}${words ? ` | ${words}` : ''}`].concat(
		...node.children.map((child) => outline(child, depth + 1))
	);
}

const LEGEND =
	"Each character over the keys that type it, each key's finger written under it. A thick border marks a key of a penalised pair or triple, named in the list below.";

/** The whole of a traced « ed », by the finger of its D and its list of groups. */
const tracedPair = (index, name, d, list) => [
	`  section class=la-figure la-figure-wide la-trace-layout aria-labelledby=la-trace-${index}-title`,
	`    h3 id=la-trace-${index}-title | ${name}`,
	'    ol class=la-trace-strip aria-hidden=true',
	...[
		['e', 'lm', 'LM'],
		['d', ...d.short]
	].flatMap(([char, finger, short]) => [
		'      li class=la-trace-cell',
		`        span class=la-trace-char | ${char}`,
		`        span class=la-trace-key${list.length > 0 ? ' la-trace-bad' : ''} data-finger=${finger}`,
		`          span class=la-trace-key-text | ${char}`,
		`          span class=la-trace-finger | ${short}`
	]),
	`    p class=la-muted | ${LEGEND}`,
	'    details class=la-section',
	`      summary id=la-trace-${index}-keys | Keystroke by keystroke (table)`,
	`      section class=la-table-wrap tabindex=0 aria-labelledby=la-trace-${index}-keys`,
	'        table class=la-table data-words=2 3 4',
	'          thead',
	'            tr',
	'              th scope=col | Character',
	'              th scope=col | Keys',
	'              th scope=col | Fingers',
	'              th scope=col | Modifiers held',
	'          tbody',
	...[
		['e', 'Left middle'],
		['d', d.long]
	].flatMap(([char, finger]) => [
		'            tr',
		`              th scope=row | ${char}`,
		`              td | ${char}`,
		`              td | ${finger}`,
		'              td'
	]),
	`    h4 | Penalised pairs and triples: ${list.length > 0 ? 1 : 0}`,
	...list
];

/** An event's row of the table: its count on each layout and their difference. */
const row = (name, a, b, delta) => [
	'          tr data-figures=',
	`            th scope=row | ${name}`,
	`            td class=la-num | ${a}`,
	`            td class=la-num | ${b}`,
	`            td class=la-num data-figure-of=difference: td:nth-child(3), td:nth-child(2) | ${delta}`
];

// The only pair of the text.
const ONCE = '1 (100.0%)';

// The events of « ed »: one finger on Alpha, two hands on Beta.
const EVENTS_OF_ED = [
	'div id=la-trace-out',
	'  section class=la-figure',
	'    h3 id=la-trace-events-label | Events in the text',
	'    p class=la-muted | How many key pairs (or triples) of the text raise each event, and their share of the pairs (or triples) the metrics count.',
	'    section class=la-table-wrap tabindex=0 aria-labelledby=la-trace-events-label',
	'      table class=la-table id=la-trace-events',
	'        thead',
	'          tr',
	'            th scope=col | Event',
	'            th scope=col | Alpha',
	'            th scope=col | Beta',
	'            th scope=col | Difference (second − first)',
	'        tbody',
	...counts({
		'Same finger twice (SFB)': [ONCE, NOTHING, '-1'],
		'Hand changes': [NOTHING, ONCE, '+1']
	}).flatMap((cells) => row(...cells))
];

async function main() {
	const { $, choose } = await openTrace();
	await choose('la-frame-main', 'alpha');
	await choose('la-frame-comp', 'beta');
	await choose('la-trace-text', 'ed');
	assert.deepEqual(outline($('la-trace-out')), [
		...EVENTS_OF_ED,
		...tracedPair(0, 'Alpha', { short: ['lm', 'LM'], long: 'Left middle' }, [
			'    ul class=la-trace-groups',
			'      li | e d: Same finger twice (SFB) ',
			'        button class=la-trace-words-button type=button aria-label=Corpus words with e d aria-expanded=false aria-controls=la-trace-0-words-0 | Corpus words',
			'        p class=la-muted la-trace-words id=la-trace-0-words-0 hidden='
		]),
		...tracedPair(1, 'Beta', { short: ['rm', 'RM'], long: 'Right middle' }, [])
	]);
	console.log('comparer trace structure: ok');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
