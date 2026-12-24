// tools/test/analyzer-formats/info_popover.popover.test.cjs

/**
 * ==============================================================================
 * MODULE: Info Popover Behaviour Tests
 * DESCRIPTION:
 * What a reader gets from the « i » buttons and percentile chips: their names
 * and states, the popover's words and links, its keyboard and mouse handling,
 * its place on the page and where the focus goes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { page, open, texts, STRINGS, DATA } = require('./info_popover.page.cjs');

const NB = '\u00a0';

const links = (p) => p.part('ul').children.map((li) => li.textContent);

// ===============================
// ======= 1/ Buttons ============
// ===============================

function infoButtons() {
	const p = page({ strings: STRINGS });
	const info = p.INFO.button('sfb');
	assert.equal(info.localName, 'button');
	assert.equal(info.type, 'button');
	assert.equal(info.className, 'la-info');
	assert.equal(info.textContent, 'i');
	assert.equal(info.dataset.info, 'sfb');
	assert.equal(info.getAttribute('aria-label'), 'Where from?');
	assert.equal(info.title, 'Where from?');
	assert.equal(info.getAttribute('aria-expanded'), 'false');
	assert.equal(info.getAttribute('aria-controls'), 'la-popover');
	assert.equal(p.INFO.button('shortcut_left').dataset.info, 'shortcut_left');
	assert.throws(() => p.INFO.button('nothing'), /no sources for nothing/);
	// An item whose second explanation lacks its sources is refused too.
	const half = page({ strings: STRINGS, items: { shortcut_left: ['doc'] } });
	assert.throws(() => half.INFO.button('shortcut_left'), /no sources for shortcut_letters/);
	assert.deepEqual(p.INFO.ALSO_EXPLAINS.shortcut_left, ['shortcut_letters']);
}

function chipsAndNotes() {
	const p = page({ strings: STRINGS });
	const chip = p.INFO.percentile('SFB', { percent: 70, count: 1200 });
	assert.equal(chip.localName, 'button');
	assert.equal(chip.type, 'button');
	assert.equal(chip.className, 'la-note la-pct');
	assert.equal(chip.textContent, 'P70');
	assert.equal(chip.style['--la-pct'], '70');
	assert.equal(chip.dataset.note, 'P70 of SFB is better than 1,200');
	assert.equal(chip.getAttribute('aria-label'), 'P70, 70 on SFB, better, of 1,200');
	assert.equal(chip.getAttribute('aria-controls'), 'la-popover');
	assert.equal(chip.getAttribute('aria-expanded'), 'false');
	const neutral = p.INFO.percentile('Rows', { percent: 5, count: 9 }, true);
	assert.equal(neutral.className, 'la-note la-pct la-pct-neutral');
	assert.equal(neutral.dataset.note, 'P5 of Rows ranks in 9');
	assert.equal(neutral.getAttribute('aria-label'), 'P5, 5 on Rows, higher, of 9');
	const note = p.INFO.note('About X', 'X does Y');
	assert.equal(note.type, 'button');
	assert.equal(note.className, 'la-note la-note-info');
	assert.equal(note.textContent, 'i');
	assert.equal(note.title, 'About X');
	assert.equal(note.getAttribute('aria-label'), 'About X');
	assert.equal(note.dataset.note, 'X does Y');
	assert.equal(note.getAttribute('aria-controls'), 'la-popover');
	assert.equal(note.getAttribute('aria-expanded'), 'false');
}

function namesAtStart() {
	// Buttons already in the page get their names when the popover starts,
	// once the page is read, and again when the strings change.
	let written;
	const p = page({
		strings: { ...STRINGS },
		loading: true,
		before: (document) => {
			written = document.createElement('button');
			written.className = 'la-info';
			written.setAttribute('data-info', 'sfb');
			document.body.append(written);
		}
	});
	assert.equal(p.popover(), null, 'nothing before the page is read');
	p.document.readyState = 'complete';
	p.document.dispatchEvent({ type: 'DOMContentLoaded' });
	assert.equal(written.getAttribute('aria-label'), 'Where from?');
	assert.equal(written.getAttribute('aria-expanded'), 'false');
	const popover = p.popover();
	assert.equal(popover.localName, 'dialog');
	assert.equal(popover.className, 'la-popover');
	assert.equal(popover.hidden, true);
	assert.ok(popover.parentNode === p.document.body);
	const close = p.part('.la-popover-close');
	assert.equal(close.type, 'button');
	assert.equal(close.textContent, 'Close', 'named before any opening');
	p.window._i18n_strings['layout_analysis.info.button'] = 'D’où ?';
	p.window._i18n_strings['layout_analysis.info.close'] = 'Fermer';
	p.document.dispatchEvent({ type: 'i18n:applied' });
	assert.equal(written.getAttribute('aria-label'), 'D’où ?');
	assert.equal(close.textContent, 'Fermer');
	// An open button stays said open when relabelled.
	p.click(written);
	p.document.dispatchEvent({ type: 'i18n:applied' });
	assert.equal(written.getAttribute('aria-expanded'), 'true');
}

// ===============================
// ======= 2/ Contents ===========
// ===============================

/** The popover of an item with a metric; returns its page. */
function metricContents() {
	const p = page({ strings: { ...STRINGS } });
	const info = p.INFO.button('sfb');
	p.document.body.append(info);
	p.click(info);
	assert.ok(open(p));
	assert.deepEqual(texts(p), ['About SFB {pinky}']);
	assert.equal(p.part('.la-popover-texts').children[0].className, 'la-popover-text');
	const name = p.part('.la-popover-name');
	assert.equal(name.textContent, 'Same-finger bigrams (SFB)');
	assert.equal(name.hidden, false);
	assert.equal(p.popover().getAttribute('aria-labelledby'), name.id);
	assert.ok(name.id);
	const formula = p.part('.la-popover-formula');
	assert.equal(formula.hidden, false);
	assert.equal(formula.textContent, 'Formula: bigram share');
	assert.equal(formula.children[0].localName, 'strong');
	assert.equal(formula.children[0].textContent, 'Formula: ');
	assert.equal(p.part('.la-popover-title').textContent, 'Sources:');
	assert.equal(p.part('.la-popover-title').hidden, false);
	assert.equal(p.part('ul').hidden, false);
	assert.deepEqual(links(p), ['The paper', 'The doc']);
	const anchors = p.part('ul').querySelectorAll('a');
	assert.deepEqual(
		anchors.map((a) => [a.href, a.target, a.rel]),
		[
			['https://example.test/paper', '_blank', 'noopener'],
			['https://forge.test/me/layouts/blob/main/notes-a.md', '_blank', 'noopener']
		]
	);
	assert.equal(anchors[0].onclick, undefined, 'the browser opens it');
	return p;
}

/** The popover of items other than a single metric's. */
function otherContents(p) {
	const name = p.part('.la-popover-name');
	const formula = p.part('.la-popover-formula');
	// The left hand's shortcuts add the letters' explanation and each reference once.
	p.window._i18n_strings['layout_analysis.info.close'] = 'Shut';
	const left = p.make('button', { class: 'la-info', 'data-info': 'shortcut_left' });
	p.click(left);
	assert.deepEqual(texts(p), ['About the left hand', 'About the letters']);
	assert.deepEqual(links(p), ['The doc', 'The study (to verify)', 'The paper']);
	assert.equal(p.part('.la-popover-close').textContent, 'Shut');

	// An item with no metric has no name nor formula, and names no dialog.
	const fingering = p.make('button', { class: 'la-info', 'data-info': 'fingering' });
	p.click(fingering);
	assert.equal(name.hidden, true);
	assert.equal(name.textContent, '');
	assert.equal(p.popover().getAttribute('aria-labelledby'), null);
	assert.equal(formula.hidden, true);
	assert.equal(formula.textContent, '');
	assert.equal(
		p.part('ul').querySelector('a').href,
		'https://forge.test/me/layouts/blob/main/notes-b.md#angle'
	);

	// The score's popover: its name and formula, the figures from the data.
	const weights = p.make('button', { class: 'la-info', 'data-info': 'weights' });
	p.click(weights);
	assert.equal(name.textContent, 'Score');
	assert.equal(name.hidden, false);
	assert.equal(formula.hidden, false);
	assert.equal(formula.textContent, `Formula: sum; cap 1,000, key 19.05${NB}mm, 0% to 100%`);

	// The quoted ideal loads are the data's.
	const load = p.make('button', { class: 'la-info', 'data-info': 'ideal_finger_load' });
	p.click(load);
	const ideal = DATA.model.ideal_finger_load;
	const one = (v) => v.toFixed(1);
	assert.deepEqual(texts(p), [
		`P ${one(ideal.lp)} R ${one(ideal.lr)} M ${one(ideal.lm)} I ${one(ideal.li)}`
	]);
	return weights;
}

/** A note's popover, after the score's button `weights`. */
function noteContents(p, weights) {
	// A note after them: its text only, nothing left of the earlier popover.
	p.click(weights);
	p.window._i18n_strings['layout_analysis.info.close'] = 'Done';
	const chip = p.INFO.percentile('SFB', { percent: 70, count: 3 });
	p.document.body.append(chip);
	p.click(chip);
	assert.ok(open(p));
	assert.deepEqual(texts(p), ['P70 of SFB is better than 3']);
	assert.equal(p.part('.la-popover-texts').children[0].className, 'la-popover-text');
	for (const selector of ['.la-popover-title', 'ul', '.la-popover-name', '.la-popover-formula'])
		assert.equal(p.part(selector).hidden, true, selector);
	assert.equal(p.popover().getAttribute('aria-labelledby'), null);
	assert.equal(p.part('.la-popover-close').textContent, 'Done');
	// And the title and links come back.
	p.click(weights);
	assert.equal(p.part('.la-popover-title').hidden, false);
	assert.equal(p.part('ul').hidden, false);

	const bad = p.make('button', { class: 'la-info', 'data-info': 'nothing' });
	assert.throws(() => p.click(bad), /no sources for nothing/);
}

function popoverContents() {
	const p = metricContents();
	noteContents(p, otherContents(p));
}

function hostLinks() {
	// A host with its own browser opens the links itself.
	const opened = [];
	const p = page({ strings: STRINGS, host: { openLink: (url) => opened.push(url) } });
	const info = p.make('button', { class: 'la-info', 'data-info': 'sfb' });
	p.click(info);
	const event = p.click(p.part('ul').querySelector('a'));
	assert.deepEqual(opened, ['https://example.test/paper']);
	assert.equal(event.defaultPrevented, true);
	assert.ok(open(p), 'a click inside the popover keeps it');
	const plain = page({ strings: STRINGS, host: {} });
	const link = plain.make('a');
	plain.INFO.routeLink(link);
	assert.equal(link.onclick, undefined);
	assert.equal(link.target, '_blank');
}

// ===============================
// ======= 3/ Handling ===========
// ===============================

/** A button inside a listening box, and what the mouse does with it. */
function mouseHandling() {
	const p = page({ strings: STRINGS });
	const header = p.make('div', { id: 'head' });
	const seen = [];
	header.addEventListener('click', () => seen.push('click'));
	header.addEventListener('keydown', () => seen.push('keydown'));
	const info = p.make('button', { class: 'la-info', 'data-info': 'sfb' }, header);
	const inner = p.make('span', {}, info);
	const elsewhere = p.make('button');
	const close = p.part('.la-popover-close');

	// A click on the button or inside it opens, reaches nothing around it,
	// and puts the focus on « Close ».
	let event = p.click(inner);
	assert.ok(open(p));
	assert.equal(event.defaultPrevented, true);
	assert.deepEqual(seen, []);
	assert.ok(p.document.activeElement === close);
	assert.equal(info.getAttribute('aria-expanded'), 'true');
	// The same button closes it and keeps the focus.
	p.click(info);
	assert.ok(!open(p));
	assert.equal(p.popover().hidden, true);
	assert.equal(p.popover().hasAttribute('open'), false);
	assert.equal(info.getAttribute('aria-expanded'), 'false');
	assert.ok(p.document.activeElement === info);

	// « Close » and Escape give the focus back.
	for (const shut of [() => p.click(close), () => p.key(close, 'Escape')]) {
		p.click(info);
		p.document.activeElement = elsewhere;
		shut();
		assert.ok(!open(p));
		assert.ok(p.document.activeElement === info);
		assert.equal(info.getAttribute('aria-expanded'), 'false');
	}
	// A click elsewhere closes and leaves the focus alone.
	p.click(info);
	p.click(p.part('.la-popover-texts'));
	assert.ok(open(p), 'a click inside keeps it');
	p.document.activeElement = elsewhere;
	p.click(elsewhere);
	assert.ok(!open(p));
	assert.ok(p.document.activeElement === elsewhere);
	assert.equal(info.getAttribute('aria-expanded'), 'false');
	// Other keys neither open nor close; a closed popover ignores Escape.
	p.key(info, 'Escape');
	assert.ok(p.document.activeElement === elsewhere);
	p.click(info);
	p.key(close, 'Tab');
	assert.ok(open(p));
	p.key(close, 'Escape');
	return { p, info, elsewhere, seen };
}

/** Enter on a button inside a listening box; `seen` is what reached the box. */
function enterKey({ p, info, elsewhere, seen }) {
	// Enter opens once, before anything around sees it, and closes on a second.
	seen.length = 0;
	let event = p.key(info, 'Enter');
	assert.ok(open(p));
	assert.equal(event.defaultPrevented, true);
	assert.deepEqual(seen, []);
	p.key(info, 'Enter');
	assert.ok(!open(p));
	// A held key repeats, a disabled button does nothing, another key is left alone.
	assert.equal(p.key(info, 'Enter', { repeat: true }).defaultPrevented, false);
	info.disabled = true;
	p.key(info, 'Enter');
	info.disabled = false;
	event = p.key(info, ' ');
	assert.equal(event.defaultPrevented, false);
	event = p.key(elsewhere, 'Enter');
	assert.equal(event.defaultPrevented, false);
	p.send(p.document, 'keydown', { key: 'Enter' });
	assert.ok(!open(p));
}

function mouseAndKeyboard() {
	enterKey(mouseHandling());
}

function enterOnNotes() {
	// Buttons and chips answer Enter alike.
	const p = page({ strings: STRINGS });
	const chip = p.INFO.note('About X', 'X does Y');
	p.document.body.append(chip);
	p.key(chip, 'Enter');
	assert.ok(open(p));
	assert.deepEqual(texts(p), ['X does Y']);
	assert.equal(chip.getAttribute('aria-expanded'), 'true');
}

// ===============================
module.exports = async () => {
	infoButtons();
	chipsAndNotes();
	namesAtStart();
	popoverContents();
	hostLinks();
	mouseAndKeyboard();
	enterOnNotes();
};
