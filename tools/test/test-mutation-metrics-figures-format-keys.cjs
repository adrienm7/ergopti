// tools/test/test-mutation-metrics-figures-format-keys.cjs

/**
 * ==============================================================================
 * MODULE: Key Sequences And Shortcut Chips Of The Typing Dashboard
 * DESCRIPTION:
 * The real typing page shows a typed sequence with its spaces and control keys
 * visible, and a shortcut as colored chips in one modifier order; what the user
 * typed is escaped.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadMetricsTypingPage } = require('./support/metrics-apps-page.cjs');

const { context } = loadMetricsTypingPage();
const t = (key) => context._t(key);
const control = (label) => `<kbd class="shortcut-chip shortcut-key-control">${label}</kbd>`;
const badge = (label) => `<kbd class="key-control space-badge">${label}</kbd>`;

const shown = context.format_display_key;
assert.equal(shown('a<b'), 'a&lt;b');
assert.equal(shown('  '), control(t('key_name.space')).repeat(2));
assert.equal(shown('\u00A0\u00A0'), badge('NBSP').repeat(2));
assert.equal(shown('\u202F\u202F'), badge('NNBSP').repeat(2));
const newline = '<kbd class="key-newline" style="color:var(--text-muted);">&#x21B5;</kbd>';
assert.equal(shown('a\n\n'), `a${newline}${newline}`);
assert.equal(shown('[BS][bs]'), control(t('key_name.backspace')).repeat(2));

const mono = (label) => `<kbd class="mono-space">${label}</kbd>`;
const chips = context.format_seq_chips;
assert.equal(chips('a<'), mono('a') + mono('&lt;'));
assert.equal(chips('[BS]'), control(t('key_name.backspace')));
assert.equal(chips('[esc][F5][f16]'), control('Escape') + control('F5') + control('[F16]'));
assert.equal(chips('\u00A0'), control('NBSP'));
assert.equal(chips('\u202F'), control('NNBSP'));
assert.equal(chips(' '), control(t('key_name.space')));
assert.equal(chips('\n'), '<kbd class="mono-space seq-space">&#x21B5;</kbd>');

assert.deepEqual(
	Array.from(context.sort_modifier_parts(['x', 'Fn', 'shift', 'ALT', 'cmd', 'ctrl', 'a'])),
	['ctrl', 'cmd', 'ALT', 'shift', 'Fn', 'x', 'a']
);

const shortcut = context.format_shortcut_key;
const chip = (kind, label) => `<kbd class="shortcut-chip ${kind}">${label}</kbd>`;
const plus = '<span class="shortcut-plus">+</span>';
for (const nothing of ['', null, undefined, 0, '+', ' + '])
	assert.equal(shortcut(nothing), '', `nothing for ${JSON.stringify(nothing)}`);
assert.equal(
	shortcut(' fn + shift+alt + ctrl +cmd + c'),
	[
		chip('shortcut-mod-ctrl', '⌃'),
		chip('shortcut-mod-cmd', '⌘'),
		chip('shortcut-mod-alt', '⌥'),
		chip('shortcut-mod-shift', '⇧'),
		chip('shortcut-mod-fn', 'fn'),
		chip('shortcut-key', 'C')
	].join(plus)
);
assert.equal(shortcut('CMD'), chip('shortcut-mod-cmd', '⌘'));
assert.equal(shortcut('cmd++c'), chip('shortcut-mod-cmd', '⌘') + plus + chip('shortcut-key', 'C'));
for (const [name, symbol] of Object.entries({
	left: '←',
	right: '→',
	up: '↑',
	down: '↓',
	enter: '⏎',
	tab: '⇥',
	backspace: '⌫',
	escape: '⎋',
	space: '␣',
	delete: '⌦',
	home: '⇱',
	end: '⇲',
	pageup: '⇞',
	pagedown: '⇟'
}))
	assert.equal(shortcut(name.toUpperCase()), chip('shortcut-key-control', symbol), name);
// A named key without a symbol keeps its name; a character is written capital.
assert.equal(shortcut('F5'), chip('shortcut-key-control', 'F5'));
assert.equal(shortcut('é'), chip('shortcut-key', 'É'));
assert.equal(shortcut('Num1'), chip('shortcut-key', 'Num1'));
assert.equal(shortcut('<'), chip('shortcut-key', '&lt;'));

console.log('PASS key sequences and shortcut chips of the typing dashboard');
