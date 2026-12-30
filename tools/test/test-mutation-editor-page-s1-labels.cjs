// tools/test/test-mutation-editor-page-s1-labels.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Command Grid and Option Descriptions
 * DESCRIPTION:
 * Opens the editor with a catalogue whose every text is marked, then reads the
 * command grid and the descriptions under the checkboxes: each comes from its
 * own catalogue key, and the grid is built from headings and buttons only.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, payload, strings } = require('./lib/mutation-editor-page.cjs');

const marked = Object.fromEntries(
	Object.entries(strings).map(([key, value]) => [key, `[${key}] ${value}`])
);
const page = openPage({ strings: marked }).open(payload([]));
const say = (key) => marked['editor.hotstrings.' + key];

// Three groups under their headings, one button a command, its name in the tooltip.
{
	const block = page.byId('cmd-block');
	assert.equal(block.childNodes[0].tagName, 'H3', 'the grid starts with a heading');
	assert.deepEqual(
		page.$$('#cmd-block .cmd-grp-lbl').map((node) => node.textContent),
		[say('cmd_group_arrows'), 'Navigation', say('cmd_group_edition')]
	);
	const commands = [
		['Left', 'left'],
		['Right', 'right'],
		['Up', 'up'],
		['Down', 'down'],
		['Home', 'home'],
		['End', 'end'],
		['Tab', 'tab'],
		['Escape', 'escape'],
		['BackSpace', 'backspace'],
		['Delete', 'delete'],
		['Enter', 'enter']
	];
	assert.deepEqual(
		page.$$('#cmd-block .cmd-ref').map((node) => node.title),
		commands.map(([token, key]) => `{${token}} — ${say('cmd_' + key)}`)
	);
}

// A symbol spelled as a word is set smaller than an arrow.
{
	const classes = page.$$('#cmd-block .cmd-sym').map((node) => node.className);
	assert.equal(classes[0], 'cmd-sym', 'an arrow');
	assert.equal(classes[4], 'cmd-sym cmd-sym-word', 'Home');
}

// Each option explains its state, ticked and cleared.
{
	const descriptions = (ticked) => {
		for (const id of ['cb-word', 'cb-auto', 'cb-case', 'cb-final']) {
			page.byId(id).checked = ticked;
		}
		page.run('updateCbDescs()');
		return ['desc-auto', 'desc-case', 'desc-final'].map((id) => page.byId(id).innerHTML);
	};
	// The description is markup: compare it with the same markup parsed.
	const parsed = (html) => {
		const node = page.doc.createElement('p');
		node.innerHTML = html;
		return node.innerHTML;
	};
	const suffix = (name) =>
		[say(`desc_auto_${name}`), say(`desc_case_${name}`), say(`desc_final_${name}`)].map((html) =>
			parsed(html.replace('%s', '★'))
		);
	assert.deepEqual(descriptions(true), suffix('on'));
	assert.deepEqual(descriptions(false), suffix('off'));
}

console.log('hotstring editor names its commands and options from the catalogue');
