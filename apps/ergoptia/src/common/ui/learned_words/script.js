// common/ui/learned_words/script.js

/**
 * ==============================================================================
 * MODULE: Learned Words Page
 * DESCRIPTION:
 * The words the computer learned: seen, searched, added, forgotten, exported
 * and brought from another keyboard, with those never proposed.
 * The host owns them: the page sends one message per change and draws the state the
 * host answers with (dictionary/engine/learned_session.lua, and
 * learned_words_window.ahk on Windows).
 *
 * FEATURES & RATIONALE:
 * 1. The search ignores accents and case, so « ete » finds « été ».
 * 2. A page of words at a time: three thousand rows would freeze the window.
 * 3. Forgetting everything is asked twice, in the page, with « Cancel » first.
 * 4. A word forgotten leaves the focus on the next one, so several go in a row.
 * ==============================================================================
 */
'use strict';
{
	const TEXT = 'learned_words.';
	const PAGE_ROWS = 100;
	const LOADING_RETRY_MS = 1000;
	const ACCENTS = /\p{M}/gu;
	/** What became of the last request, in words: the count is the limit it hit. */
	const NOTICES = Object.freeze({
		added: 'learned_words.added',
		forgotten: 'learned_words.forgotten',
		forgotten_all: 'learned_words.forgotten_all',
		forget_failed: 'learned_words.forget_failed',
		exported: 'learned_words.exported',
		export_failed: 'learned_words.export_failed',
		allowed: 'learned_words.allowed',
		banned: 'learned_words.banned',
		import_failed: 'learned_words.import_failed',
		import_too_big: 'learned_words.import_too_big',
		import_not_text: 'learned_words.import_not_text',
		import_newer: 'learned_words.import_newer',
		import_empty: 'learned_words.import_empty',
		short: 'learned_words.short',
		long: 'learned_words.long',
		digit: 'learned_words.digit',
		one_word: 'learned_words.one_word'
	});
	/** What a file brought, in the order it is told. */
	const BROUGHT = Object.freeze({
		added: 'learned_words.imported_added',
		raised: 'learned_words.imported_raised',
		never: 'learned_words.imported_never',
		known: 'learned_words.imported_known',
		full: 'learned_words.imported_full',
		refused: 'learned_words.imported_refused'
	});
	const BETWEEN_COUNTS = ' · ';
	/** What is wrong with the memory itself; « kept » needs no word. */
	const STATES = Object.freeze({
		loading: 'learned_words.loading',
		session_only: 'learned_words.session_only',
		unreadable: 'learned_words.unreadable'
	});
	/** What empties the field: its word was taken. */
	const WORD_TAKEN = Object.freeze(['added', 'banned']);
	const LIMITS = Object.freeze({ short: 'shortest', long: 'longest' });

	/** What the button of a row asks of its word. */
	const ROW_BUTTONS = Object.freeze({
		forget: 'learned_words.forget',
		allow: 'learned_words.allow'
	});

	const post = makeHostBridge('learned_words_bridge');
	const $ = (id) => document.getElementById(id);
	let state = null;
	let shown = PAGE_ROWS;

	const send = (action, word) =>
		post({ session: state.session, action, ...(word === undefined ? {} : { word }) });

	/** The active locale's text of a key, its {names} filled in. */
	function t(key, values = {}) {
		const text = (window._i18n_strings || {})[key] || key;
		return text.replace(/\{(\w+)\}/g, (whole, name) => String(values[name] ?? whole));
	}

	const plain = (text) => text.normalize('NFD').replace(ACCENTS, '').toLowerCase();

	/** The words of a list that hold what is searched. */
	function found(words) {
		const asked = plain($('search').value.trim());
		return words.filter(({ word }) => plain(word).includes(asked));
	}

	/** One word, its times when it has some, and the button that asks something of it. */
	function row({ word, times }, action) {
		const line = document.createElement('tr');
		const name = document.createElement('th');
		name.scope = 'row';
		name.textContent = word;
		const cells = [name];
		if (times !== undefined) {
			const count = document.createElement('td');
			count.textContent = times;
			cells.push(count);
		}
		const last = document.createElement('td');
		const button = document.createElement('button');
		button.type = 'button';
		button.textContent = t(ROW_BUTTONS[action], { word });
		button.addEventListener('click', () => send(action, word));
		last.append(button);
		line.append(...cells, last);
		return line;
	}

	const countText = (words) => t(TEXT + 'count', { count: words.length });
	const neverText = (never) => t(TEXT + 'never_count', { count: never.length });

	/** Says what the search left of both lists, once the typing stops. */
	function sayFound() {
		const never = found(state.never.map((word) => ({ word })));
		const counts = [countText(found(state.words)), ...(never.length > 0 ? [neverText(never)] : [])];
		window.SearchStatus.tellFound($('found'), counts.join(BETWEEN_COUNTS));
	}

	function drawList() {
		const words = found(state.words);
		const never = found(state.never.map((word) => ({ word })));
		const asked = $('search').value.trim();
		$('count').textContent = countText(words);
		$('words').hidden = words.length === 0;
		$('empty').hidden = words.length > 0 || state.state === 'loading';
		$('empty').textContent =
			asked === '' ? t(TEXT + 'empty') : t(TEXT + 'no_match', { word: asked });
		$('list').replaceChildren(...words.slice(0, shown).map((entry) => row(entry, 'forget')));
		$('never').hidden = never.length === 0;
		$('never-count').textContent = neverText(never);
		$('never-list').replaceChildren(...never.slice(0, shown).map((entry) => row(entry, 'allow')));
		$('more').hidden = Math.max(words.length, never.length) <= shown;
	}

	/** What the user must know before reading the list. */
	function drawState() {
		const problem = STATES[state.state];
		const text = problem ? t(problem) : state.learning ? '' : t(TEXT + 'learning_off');
		$('state').textContent = text;
		$('state').hidden = text === '';
		const nothing = state.words.length + state.never.length === 0;
		$('export').disabled = nothing;
		// A file nobody can read is started again from here, even with no word on screen.
		$('forget-all').disabled = nothing && state.state !== 'unreadable';
		$('import').disabled = state.state === 'loading';
	}

	const buttonsOf = (list) => [...$(list).querySelectorAll('button')];

	/** Redraws the page; a word gone from its list hands the focus to the one that took its place. */
	function draw() {
		const list = ['list', 'never-list'].find((id) =>
			buttonsOf(id).includes(document.activeElement)
		);
		const at = list ? buttonsOf(list).indexOf(document.activeElement) : -1;
		drawState();
		drawList();
		if (at < 0) return;
		const next = buttonsOf(list);
		(next[Math.min(at, next.length - 1)] || $('search')).focus();
	}

	/** Asks before everything is forgotten, or puts the question away. */
	function ask(asking) {
		$('confirm').hidden = !asking;
		(asking ? $('keep') : $('forget-all')).focus();
	}

	/** What a file brought: every count that is not zero. */
	const broughtText = (brought) =>
		Object.keys(BROUGHT)
			.filter((kind) => brought[kind] > 0)
			.map((kind) => t(BROUGHT[kind], { count: brought[kind] }))
			.join(BETWEEN_COUNTS);

	/** The host's state. */
	window.receiveLearnedWords = function (next) {
		if (state && next.session !== state.session) return;
		state = next;
		draw();
		if (next.state === 'loading') setTimeout(() => post('ready'), LOADING_RETRY_MS);
		if (!next.notice) return;
		$('status').textContent = next.brought
			? broughtText(next.brought)
			: t(NOTICES[next.notice], { word: next.word, count: next[LIMITS[next.notice]] });
		if (WORD_TAKEN.includes(next.notice)) $('word').value = '';
	};

	/** Asks something of the word in the field. */
	function sendWord(action) {
		if (state) send(action, $('word').value.trim());
		$('word').focus();
	}

	const close = () => post({ action: 'cancel', session: state ? state.session : '' });
	$('adding').addEventListener('submit', (event) => {
		event.preventDefault();
		sendWord('add');
	});
	$('ban').addEventListener('click', () => sendWord('ban'));
	$('search').addEventListener('input', () => {
		shown = PAGE_ROWS;
		if (!state) return;
		drawList();
		sayFound();
	});
	$('more').addEventListener('click', () => {
		const first = shown;
		shown += PAGE_ROWS;
		drawList();
		(buttonsOf('list')[first] || buttonsOf('never-list')[first]).focus();
	});
	$('import').addEventListener('click', () => state && send('import'));
	$('export').addEventListener('click', () => send('export'));
	$('forget-all').addEventListener('click', () => ask(true));
	$('keep').addEventListener('click', () => ask(false));
	$('erase').addEventListener('click', () => {
		send('forget_all');
		$('confirm').hidden = true;
		$('search').focus();
	});
	$('close').addEventListener('click', close);
	document.addEventListener('keydown', (event) => {
		if (event.key !== 'Escape' || event.isComposing) return;
		if ($('confirm').hidden) close();
		else ask(false);
	});
	document.addEventListener('i18n:applied', () => state && draw());
	post('ready');
}
