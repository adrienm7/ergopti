// _shared/ui/learned_words/script.js

/**
 * ==============================================================================
 * MODULE: Learned Words Page
 * DESCRIPTION:
 * The words the computer learned: seen, searched, added, forgotten and exported.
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
		short: 'learned_words.short',
		long: 'learned_words.long',
		digit: 'learned_words.digit',
		one_word: 'learned_words.one_word'
	});
	/** What is wrong with the memory itself; « kept » needs no word. */
	const STATES = Object.freeze({
		loading: 'learned_words.loading',
		session_only: 'learned_words.session_only',
		unreadable: 'learned_words.unreadable'
	});
	const LIMITS = Object.freeze({ short: 'shortest', long: 'longest' });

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

	/** The words that hold what is searched. */
	function found() {
		const asked = plain($('search').value.trim());
		return state.words.filter(({ word }) => plain(word).includes(asked));
	}

	function row({ word, times }) {
		const line = document.createElement('tr');
		const name = document.createElement('th');
		name.scope = 'row';
		name.textContent = word;
		const count = document.createElement('td');
		count.textContent = times;
		const last = document.createElement('td');
		const button = document.createElement('button');
		button.type = 'button';
		button.textContent = t(TEXT + 'forget', { word });
		button.addEventListener('click', () => send('forget', word));
		last.append(button);
		line.append(name, count, last);
		return line;
	}

	function drawList() {
		const words = found();
		const asked = $('search').value.trim();
		$('count').textContent = t(TEXT + 'count', { count: words.length });
		$('words').hidden = words.length === 0;
		$('empty').hidden = words.length > 0 || state.state === 'loading';
		$('empty').textContent =
			asked === '' ? t(TEXT + 'empty') : t(TEXT + 'no_match', { word: asked });
		$('list').replaceChildren(...words.slice(0, shown).map(row));
		$('more').hidden = words.length <= shown;
	}

	/** What the user must know before reading the list. */
	function drawState() {
		const problem = STATES[state.state];
		const text = problem ? t(problem) : state.learning ? '' : t(TEXT + 'learning_off');
		$('state').textContent = text;
		$('state').hidden = text === '';
		const nothing = state.words.length === 0;
		$('export').disabled = nothing;
		// A file nobody can read is started again from here, even with no word on screen.
		$('forget-all').disabled = nothing && state.state !== 'unreadable';
	}

	/** Redraws the page; a word forgotten hands the focus to the one that took its place. */
	function draw() {
		const buttons = [...$('list').querySelectorAll('button')];
		const at = buttons.indexOf(document.activeElement);
		drawState();
		drawList();
		if (at < 0) return;
		const next = $('list').querySelectorAll('button');
		(next[Math.min(at, next.length - 1)] || $('search')).focus();
	}

	/** Asks before everything is forgotten, or puts the question away. */
	function ask(asking) {
		$('confirm').hidden = !asking;
		(asking ? $('keep') : $('forget-all')).focus();
	}

	/** The host's state. */
	window.receiveLearnedWords = function (next) {
		if (state && next.session !== state.session) return;
		state = next;
		draw();
		if (next.state === 'loading') setTimeout(() => post('ready'), LOADING_RETRY_MS);
		if (!next.notice) return;
		$('status').textContent = t(NOTICES[next.notice], {
			word: next.word,
			count: next[LIMITS[next.notice]]
		});
		if (next.notice === 'added') $('word').value = '';
	};

	const close = () => post({ action: 'cancel', session: state ? state.session : '' });
	$('adding').addEventListener('submit', (event) => {
		event.preventDefault();
		if (state) send('add', $('word').value.trim());
		$('word').focus();
	});
	$('search').addEventListener('input', () => {
		shown = PAGE_ROWS;
		if (state) drawList();
	});
	$('more').addEventListener('click', () => {
		const first = shown;
		shown += PAGE_ROWS;
		drawList();
		$('list').querySelectorAll('button')[first].focus();
	});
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
