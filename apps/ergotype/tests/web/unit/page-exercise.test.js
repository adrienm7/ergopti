// apps/ergotype/tests/web/unit/page-exercise.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Page Exercise Tests
 * DESCRIPTION:
 * How a text is written and handed to the visitor: the drills over the corpus
 * tables and texts, the refusals and their sentence, the layouts loaded when
 * they are chosen, a late load dropped, and who holds the keyboard.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {
	fakeDocument,
	openPage,
	plain,
	say,
	settle,
	uncaught,
	ORIGIN,
	TABLES
} = require('./page-fixture.cjs');

const LAYOUTS_SCRIPT = '../layout_analysis/_generated/layouts.js';

/** The whole text of the exercise. */
const written = (page) => page.progress().join('');

/** The sentence shown as an error, or null when none is. */
const refusal = (page) => (page.$('tr-error').hidden ? null : page.text('tr-error'));

/** A promise a test settles when it wants. */
function deferred() {
	const out = {};
	out.promise = new Promise((resolve, reject) => Object.assign(out, { resolve, reject }));
	return out;
}

/** Opens a page whose host loads the word tables, by a function given here. */
const withHost = (loadCorpus, options) =>
	openPage({
		tables: null,
		before: (window) => (window.LAYOUT_ANALYSIS_HOST = { loadCorpus }),
		...options
	});

// ============================
// ======= 1/ Texts ===========
// ============================

test('the words are the most frequent of the corpus the layout types', async () => {
	const words = { ka: 90, se: 3, ba: 9, sa: 5 };
	const page = await openPage({ tables: { ...TABLES, words } });
	assert.equal(written(page), Array(25).fill('ba').join(' '), 'no key types k');
	// Uniform over the ranked words: ba, sa, se.
	page.random = () => 0.4;
	page.click('tr-new');
	await settle();
	assert.equal(written(page), Array(25).fill('sa').join(' '));
	page.random = () => 0.9;
	page.click('tr-new');
	await settle();
	assert.equal(written(page), Array(25).fill('se').join(' '));
});

test('the bigrams and letters are drawn by their rank in the corpus', async () => {
	const page = await openPage({ prefs: { drill: 'bigrams' } });
	assert.match(written(page), /^ba ba ba ba /);
	// The left ring finger types s alone: groups of the one letter it has.
	page.pick('tr-drill', 'finger');
	page.pick('tr-finger', 'lr');
	await settle();
	assert.match(written(page), /^s+( s+){24}$/);
	// Without words, groups draw from the ranked letters: a, listed after s.
	const letters = await openPage({
		prefs: { drill: 'home_row' },
		tables: { words: {}, bigrams: {}, chars: { s: 1, a: 9 } }
	});
	letters.random = () => 0.05;
	letters.click('tr-new');
	await settle();
	assert.match(written(letters), /^a+( a+){24}$/);
});

test('a corpus without pairs or letters says no word is typable', async () => {
	const page = await openPage({ prefs: { drill: 'bigrams' }, tables: { words: TABLES.words } });
	assert.equal(refusal(page), say('.error.no_typable_word'));
	page.pick('tr-drill', 'words_100');
	await settle();
	assert.equal(refusal(page), null);
	assert.match(written(page), /^ba ba/);
});

test('a drill keeps to its keys', async () => {
	const page = await openPage({ prefs: { drill: 'home_row' } });
	// b is on the top row: the first typable word is sa.
	assert.match(written(page), /^sa sa /);
	page.pick('tr-drill', 'top_row');
	await settle();
	assert.equal(refusal(page), say('.error.no_typable_word'));
	assert.equal(written(page), '', 'the last text is taken away');
	assert.equal(page.text('tr-next'), '');
	assert.equal(page.field().disabled, true);
	page.pick('tr-drill', 'words_100');
	await settle();
	assert.equal(refusal(page), null);
	assert.equal(page.text('tr-error'), '');
	assert.equal(page.field().disabled, false);
});

test('a whole text is read from the site and named with its source and licence', async () => {
	const long = `${'a'.repeat(298)}. b. s. e.`;
	const page = await openPage({ text: long });
	assert.deepEqual(page.fetched, [`${ORIGIN}texts/fr_swann.txt`]);
	// Whole sentences until 300 characters: the first one reaches it.
	assert.equal(written(page), `${'a'.repeat(298)}.`);
	page.random = () => 0.3;
	page.click('tr-new');
	await settle();
	assert.equal(written(page), `b. s. e. ${'a'.repeat(298)}.`);
	assert.equal(page.$('tr-source').hidden, false);
	assert.equal(
		page.text('tr-source'),
		say('.text_source', { title: 'Swann', source: "Swann's shelf", licence: 'Public domain' })
	);
	page.pick('tr-drill', 'words_100');
	assert.equal(page.$('tr-source').hidden, true);
	await settle();
	assert.equal(page.$('tr-source').hidden, true);
});

test('a text still loading names no source under the drill picked meanwhile', async () => {
	const page = await openPage({ text: 'ab.' });
	page.click('tr-new');
	page.pick('tr-drill', 'words_100');
	await settle();
	assert.equal(page.$('tr-source').hidden, true);
});

test('a word table that cannot be loaded is said', async () => {
	// The script of the table fails to load, or loads and defines no table.
	for (const end of ['onerror', 'onload']) {
		let page;
		const reasons = await uncaught(async () => {
			page = await openPage({ tables: null });
			page.script('fr_books_words.js')[end]();
		});
		assert.deepEqual(reasons, []);
		assert.equal(refusal(page), say('.error.corpus_unavailable'));
		assert.equal(page.field().disabled, true);
	}
	// The app's host answers but ran no table.
	const messageHandlers = { ergotype_bridge: { postMessage() {} } };
	const mute = await openPage({
		tables: null,
		before: (window) => (window.webkit = { messageHandlers })
	});
	mute.window.initData({});
	await settle();
	mute.window.studioCorpus({ request: 1, ok: true });
	await settle();
	assert.equal(refusal(mute), say('.error.corpus_unavailable'));
});

test('a text that cannot be read or typed says so', async () => {
	const page = await openPage({ text: 'Kwô. Üç.' });
	assert.equal(refusal(page), say('.error.no_typable_passage'));
	page.texts['texts/fr_swann.txt'] = undefined;
	page.click('tr-new');
	await settle();
	assert.equal(refusal(page), say('.error.corpus_unavailable'));
	// A language without any text: the drill has nothing to read.
	const none = await openPage({
		text: 'ab.',
		data: (data) =>
			(data.corpora = data.corpora.filter((corpus) => !/swann|bovary/.test(corpus.id)))
	});
	assert.deepEqual(none.list('tr-text-source'), []);
	assert.equal(refusal(none), say('.error.corpus_unavailable'));
	assert.equal(none.saved().text, null);
	assert.deepEqual(none.fetched, []);
});

test('a refused corpus is said; any other failure is left to the console', async () => {
	const refused = await withHost(async () => {
		throw Object.assign(new Error('refused'), { code: 'corpus_text_unavailable' });
	});
	assert.equal(refusal(refused), say('.error.corpus_unavailable'));
	for (const reason of [
		new Error('no code'),
		Object.assign(new Error('another code'), { code: 'no_corpus_here' }),
		undefined
	]) {
		let page;
		const reasons = await uncaught(async () => {
			page = await withHost(() => Promise.reject(reason));
		});
		assert.deepEqual(reasons, [reason]);
		assert.equal(refusal(page), null);
		assert.equal(page.field().disabled, true);
	}
});

test('while a text is written the field waits, busy and disabled', async () => {
	const page = await openPage({ text: 'ab.' });
	page.press('KeyA', 'KeyQ', 'Period');
	assert.equal(page.$('tr-results').getAttribute('aria-labelledby'), 'tr-results-title');
	page.click('tr-new');
	assert.equal(page.field().disabled, true);
	assert.equal(page.field().dataset.trainState, 'loading');
	assert.equal(page.field().getAttribute('aria-busy'), 'true');
	assert.equal(page.text('tr-results'), '');
	assert.equal(page.$('tr-results').getAttribute('aria-labelledby'), null);
	await settle();
	assert.equal(page.field().disabled, false);
	assert.equal(page.field().dataset.trainState, 'ready');
	assert.equal(page.field().getAttribute('aria-busy'), 'false');
	assert.deepEqual(page.stats(), ['0', '0', '100 %', '0', '0.0 s']);
});

test('a new text fades in, unless less motion is asked for', async () => {
	const page = await openPage({ text: 'ab.', calm: false });
	const fade = {
		frames: [
			{ opacity: 0, transform: 'translateY(6px)' },
			{ opacity: 1, transform: 'none' }
		],
		timing: { duration: 220, easing: 'ease-out' }
	};
	assert.deepEqual(plain(page.$('tr-text').animations), [fade]);
	page.calm = true;
	page.click('tr-new');
	await settle();
	assert.equal(page.$('tr-text').animations.length, 1);
});

// ============================
// ======= 2/ Late loads ======
// ============================

test('a text that comes after another was asked for is dropped', async () => {
	const slow = deferred();
	const page = await openPage({ text: 'ab.' });
	page.texts['texts/fr_swann.txt'] = slow.promise;
	page.click('tr-new');
	page.pick('tr-drill', 'words_100');
	await settle();
	assert.match(written(page), /^ba ba/);
	page.press('KeyQ');
	slow.resolve('sa.');
	await settle();
	assert.equal(page.progress()[0], 'b', 'the exercise under way goes on');
	assert.match(written(page), /^ba ba/);
});

test('a failure that comes after another text was asked for says nothing', async () => {
	const slow = deferred();
	const page = await openPage({ text: 'ab.' });
	page.texts['texts/fr_swann.txt'] = slow.promise;
	page.click('tr-new');
	page.pick('tr-drill', 'words_100');
	await settle();
	slow.resolve('Kwô.');
	await settle();
	assert.equal(refusal(page), null);
	assert.match(written(page), /^ba ba/);
});

// ============================
// ======= 3/ Layouts =========
// ============================

test('a layout that is only a name is loaded, then trained', async () => {
	const page = await openPage();
	page.pick('tr-layout', 'thin');
	assert.deepEqual(page.wanted(), [LAYOUTS_SCRIPT]);
	assert.equal(page.$('tr-layout').value, 'thin');
	assert.equal(page.field().disabled, true);
	assert.equal(page.saved().layout, 'ergopti', 'not trained yet');
	await page.layoutsArrive();
	assert.equal(page.$('tr-layout').value, 'thin');
	assert.equal(page.saved().layout, 'thin');
	assert.equal(page.text('tr-board-title'), say('.board_title', { name: 'Thin' }));
	// It types e alone: the corpus has no word of that.
	assert.equal(refusal(page), say('.error.no_typable_word'));
	assert.deepEqual(page.errors, []);
});

test('the page opened on a layout that is only a name draws with Ergopti until it comes', async () => {
	const page = await openPage({ search: '?layout=thin' });
	assert.equal(page.$('tr-layout').value, 'thin');
	assert.equal(page.list('tr-finger').length, 7, "Ergopti's fingers meanwhile");
	assert.equal(page.board.mounts.length, 0);
	assert.equal(page.field().disabled, true);
	await page.layoutsArrive();
	assert.equal(page.board.mounts[0].config.model.name, 'Thin');
});

test('a layout that does not load leaves the one trained before, and says it', async () => {
	const page = await openPage({ search: '?layout=azerty', prefs: { drill: 'home_row' } });
	page.pick('tr-drill', 'words_1000');
	await settle();
	page.pick('tr-layout', 'ergopti');
	await settle();
	page.press('KeyQ');
	page.pick('tr-layout', 'thin');
	page.script('layouts.js').onerror();
	await settle();
	assert.equal(page.$('tr-layout').value, 'ergopti');
	assert.equal(page.saved().layout, 'ergopti');
	assert.equal(refusal(page), say('layout_analysis.layouts.unavailable', { name: 'Thin' }));
	assert.equal(page.progress()[0], '', 'with a new text');
	assert.equal(page.field().disabled, false);
	assert.equal(page.errors.length, 1);
	assert.match(page.errors[0][0].message, /layouts\.js did not load/);
	// The next choice clears it.
	page.pick('tr-layout', 'ergopti');
	await settle();
	assert.equal(refusal(page), null);
});

test('a layout chosen while another loads is the one trained', async () => {
	const loaded = await openPage();
	loaded.pick('tr-layout', 'thin');
	loaded.pick('tr-layout', 'zeta');
	await settle();
	const drawings = loaded.board.updates.length;
	await loaded.layoutsArrive();
	assert.equal(loaded.$('tr-layout').value, 'zeta');
	assert.equal(loaded.saved().layout, 'zeta');
	assert.equal(loaded.board.updates.length, drawings);

	const failed = await openPage();
	failed.pick('tr-layout', 'thin');
	failed.pick('tr-layout', 'zeta');
	await settle();
	failed.script('layouts.js').onerror();
	await settle();
	assert.equal(failed.$('tr-layout').value, 'zeta');
	assert.equal(failed.saved().layout, 'zeta');
	assert.equal(refusal(failed), refusal(loaded));
	assert.notEqual(refusal(failed), say('layout_analysis.layouts.unavailable', { name: 'Thin' }));
});

// ============================
// ======= 4/ Focus ===========
// ============================

test('the field takes the keyboard on open, unless a control holds it', async () => {
	const page = await openPage({ text: 'ab.' });
	assert.equal(page.holder(), 'tr-input');
	const busy = await openPage({ wait: false });
	busy.$('tr-layout').focus();
	await settle();
	assert.equal(busy.field().disabled, false);
	assert.equal(busy.holder(), 'tr-layout');
	const nobody = await openPage({ wait: false });
	nobody.document.activeElement = null;
	await settle();
	assert.equal(nobody.holder(), 'tr-input');
});

test('a button gives the keyboard to the field once, not for good', async () => {
	const page = await openPage({ text: 'ab.' });
	const drill = page.$('tr-drill');
	page.press('KeyA');
	page.$('tr-restart').focus();
	page.click('tr-restart');
	assert.deepEqual(page.progress(), ['', '', 'a', 'b.']);
	assert.equal(page.holder(), 'tr-input');
	page.$('tr-new').focus();
	page.click('tr-new');
	await settle();
	assert.equal(page.holder(), 'tr-input');
	drill.focus();
	page.windowEvent('focus');
	assert.equal(page.holder(), 'tr-drill', 'a control in use keeps the keyboard');
	page.pick('tr-drill', 'words_100');
	await settle();
	assert.equal(page.holder(), 'tr-drill');
	// The window back in front gives it back when nobody holds it.
	page.document.activeElement = page.document.body;
	page.windowEvent('focus');
	assert.equal(page.holder(), 'tr-input');
});

test('a restart asked for while a text is written waits for that text', async () => {
	const page = await openPage({ text: 'ab.', wait: false });
	page.click('tr-restart');
	page.windowEvent('focus');
	assert.equal(page.field().disabled, true);
	page.$('tr-drill').focus();
	await settle();
	assert.equal(page.holder(), 'tr-input');
});

test('the keyboard is not taken before the page around is loaded', async () => {
	const page = await openPage({
		text: 'ab.',
		before: (window, { document }) => {
			document.readyState = 'interactive';
			document.defaultView = window;
		}
	});
	assert.equal(page.field().disabled, false);
	assert.equal(page.holder(), 'body');
	page.document.readyState = 'complete';
	page.windowEvent('load');
	assert.equal(page.holder(), 'tr-input');
	// That wait is over with the first load.
	page.document.activeElement = page.document.body;
	page.windowEvent('load');
	assert.equal(page.holder(), 'body');
});

test('a load that ends while the field is disabled keeps the wish for the keyboard', async () => {
	const page = await openPage({
		text: 'ab.',
		before: (window, { document }) => {
			document.readyState = 'interactive';
			document.defaultView = window;
		}
	});
	page.click('tr-restart');
	page.pick('tr-layout', 'slim');
	page.document.readyState = 'complete';
	page.windowEvent('load');
	page.$('tr-layout').focus();
	page.texts['texts/fr_swann.txt'] = 's.';
	page.window.LAYOUT_ANALYSIS_DATA.layouts[4].rows = { KeyA: ['s', '.', null, null] };
	page.window.LAYOUT_ANALYSIS_DATA.layouts[4].fingering = 'standard';
	page.script('layouts.js').onload();
	await settle();
	assert.equal(page.field().disabled, false);
	assert.equal(page.holder(), 'tr-input');
});

test('framed, the page around has its say on the keyboard', async () => {
	const open = async (hold) => {
		const host = fakeDocument();
		const frame = host.createElement('iframe');
		const search = host.createElement('input');
		host.body.append(frame, search);
		hold(host, frame, search);
		return openPage({ text: 'ab.', before: (window) => (window.frameElement = frame) });
	};
	const focused = (page) => page.holder() === 'tr-input';
	assert.equal(focused(await open(() => {})), true, 'nobody holds it');
	assert.equal(focused(await open((host, frame) => frame.focus())), true, 'this frame holds it');
	const busy = await open((host, frame, search) => search.focus());
	assert.equal(focused(busy), false, 'a control of the page around holds it');
	busy.click('tr-new');
	await settle();
	assert.equal(focused(busy), true, 'a new text asked for in the frame');
	// The frame around still loads: its own load is waited for.
	const loads = [];
	const early = await open((host) => {
		host.readyState = 'loading';
		host.defaultView = { addEventListener: (type, run) => loads.push([type, run, host]) };
	});
	assert.equal(focused(early), false);
	assert.deepEqual(
		loads.map(([type]) => type),
		['load']
	);
	loads[0][2].readyState = 'complete';
	loads[0][1]();
	assert.equal(focused(early), true);
	// A control of the trainer holds it while the page around does not.
	const inner = await open((host, frame) => frame.focus());
	inner.$('tr-drill').focus();
	inner.windowEvent('focus');
	assert.equal(focused(inner), false);
});
