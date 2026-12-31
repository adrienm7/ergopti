// tools/test/test-mutation-editor-form-row.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Entry Row
 * DESCRIPTION:
 * The row of one hotstring in the list (hotstring_editor/entry_row.js): its box,
 * trigger, replacement, option tags and delete button, with the text of the user
 * escaped.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const { loadCompanions } = require('./lib/hotstring-editor-companions.cjs');

const read = (...parts) => fs.readFileSync(shared('ui', ...parts), 'utf8');

/** A context with the row's script over recorders of what it draws with. */
function open() {
	const drawn = [];
	const context = vm.createContext({
		_t: (key) => `<${key}>`,
		dispTrig: (trigger) => `[trig ${trigger}]`,
		dispOutput: (output, template) => {
			drawn.push([output, template]);
			return `[out ${output}]`;
		},
		TRIGGER_INSIGHT: { badge: (entry) => `[badge ${entry.trigger}]` },
		LIST_KEYS: { SHORTCUTS: 'Delete Enter' },
		STAR: '★',
		toShown: (text) => text
	});
	vm.runInContext(read('dom_utils.js'), context);
	vm.runInContext(read('hotstring_editor', 'entry_row.js'), context);
	return { context, drawn };
}

// The tags: one per option the entry has, in the order of the form.
{
	const { context } = open();
	const tags = (entry) => context.entryTagsHtml(entry);
	const tag = (field, key) =>
		`<li class="tag on" data-f="${field}">&lt;editor.hotstrings.${key}&gt;</li>`;
	const signs = (...shown) => `<ul class="e-tags">${shown.join('')}</ul>`;
	// The usual hotstring: a whole word, which expands at once when it ends with ★.
	assert.equal(tags({ trigger: 'a', is_word: true }), signs('[badge a]'));
	assert.equal(tags({ trigger: 'a★', is_word: true, auto_expand: true }), signs('[badge a★]'));
	assert.equal(
		tags({ trigger: 'a★', is_word: true }),
		signs(tag('cb-auto', 'tag_waits'), '[badge a★]')
	);
	assert.equal(
		tags({
			trigger: 'all',
			is_word: false,
			auto_expand: true,
			is_case_sensitive: true,
			final_result: true,
			template: true,
			action: 'lock',
			enabled: false,
			priority: 0
		}),
		'<ul class="e-tags">' +
			tag('cb-word', 'tag_inside') +
			tag('cb-auto', 'tag_auto') +
			tag('cb-case', 'tag_case') +
			tag('cb-final', 'tag_final') +
			tag('cb-template', 'tag_template') +
			tag('e-action', 'tag_action') +
			tag('cb-enabled', 'tag_off') +
			'<li class="tag on tag-prio" data-f="prio">P0</li>' +
			'[badge all]</ul>'
	);
	assert.equal(
		tags({ trigger: 'n', is_word: true, template: 'yes', enabled: true, priority: '5' }),
		'<ul class="e-tags">[badge n]</ul>'
	);
}

// The whole row: where it is, what a click and a key do, and the names said.
{
	const { context, drawn } = open();
	const row = context.entryRowHtml(
		{ trigger: 'a"<b>', output: 'out', is_word: true, template: 1 },
		2,
		5
	);
	const edit = '&lt;editor.hotstrings.click_to_edit&gt;';
	const select = '&lt;editor.hotstrings.select_entry&gt; a&quot;&lt;b&gt;';
	const more = '&lt;editor.hotstrings.more_actions&gt;';
	assert.equal(
		row,
		'<li class="entry-row" onmousedown="onRowMouseDown(event)" onclick="handleRowClick(event,2,5)">' +
			`<label class="entry-cb-wrap"><input type="checkbox" class="entry-cb" data-si="2" data-ei="5" aria-label="${select}" onclick="event.stopPropagation(); updateBulk()" onmousedown="event.stopPropagation()"></label>` +
			`<div class="e-trig"><button type="button" class="trig-lbl" data-f="trig" aria-keyshortcuts="Delete Enter" title="${edit}">[trig a"<b>]</button></div>` +
			`<div class="e-out-cell"><p class="e-out" data-f="out" title="${edit}">[out out]</p></div>` +
			'<ul class="e-tags">[badge a"<b>]</ul>' +
			`<button type="button" class="e-more icon-btn icon icon-more" aria-haspopup="dialog" aria-expanded="false" aria-label="${more} : a&quot;&lt;b&gt;" title="${more}" onclick="MENUS.entry(event,2,5)"></button>` +
			'</li>'
	);
	assert.deepEqual(drawn, [['out', false]], 'only a template is drawn as one');
	const off = context.entryRowHtml(
		{ trigger: 't', output: 'o', template: true, enabled: false },
		0,
		0
	);
	assert.match(off, /^<li class="entry-row off" /);
	assert.deepEqual(drawn[1], ['o', true]);
}

// With the page's own trigger and replacement drawing, nothing typed is markup.
{
	const context = vm.createContext({
		console,
		document: {},
		makeHostBridge: () => function () {},
		setTimeout() {},
		clearTimeout() {}
	});
	context.window = context;
	vm.runInContext(read('dom_utils.js'), context);
	loadCompanions(context);
	const script = read('hotstring_editor', 'script.js');
	vm.runInContext(script.slice(0, script.indexOf('// ======= 15/ Event Wiring')), context);
	context.seed = {
		trigger: '<img src=x>&',
		output: '<script>alert("x")</script>',
		is_word: true
	};
	const row = vm.runInContext(
		'D = { sections: [{ name: "s", entries: [seed] }] }; entryRowHtml(seed, 0, 0)',
		context
	);
	assert.doesNotMatch(row, /<img|<script/);
	assert.match(row, /&lt;img/);
	assert.match(row, /&lt;script&gt;alert\(&quot;x&quot;\)&lt;\/script&gt;/);
}

console.log('editor entry row: tags, row and escaping hold');
