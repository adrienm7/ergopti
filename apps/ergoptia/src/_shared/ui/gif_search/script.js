// _shared/ui/gif_search/script.js

/**
 * ==============================================================================
 * MODULE: GIF Search Page
 * DESCRIPTION:
 * The search of GIFs and memes: turned on, the site and its key, the words, and the
 * pictures found, one of which goes to the clipboard. The host owns the choices and
 * the network (keyboard/engine/gifs/session.lua, and session.ahk on Windows).
 *
 * FEATURES & RATIONALE:
 * 1. The answers of the sites are read here, once for the three systems. Each site
 *    has its own form; all give a list of objects that hold addresses with a width.
 * 2. Imgflip has no free search: the names of its hundred memes are searched here.
 * 3. A picture stands still when the user asked the system for less motion, or the
 *    page itself (WCAG 2.2.2): its first frame is drawn, and nothing moves.
 * 4. A number goes with each request: an answer that comes too late is dropped.
 * ==============================================================================
 */
'use strict';
{
	const TEXT = 'gif_search.';
	const TYPING_PAUSE_MS = 450;
	/** Widths looked for: the picture shown, and the one copied. */
	const PREVIEW_WIDTH = 220;
	const COPY_WIDTH = 480;
	const ACCENTS = /\p{M}/gu;
	const PICTURE = /\.(gif|webp|png|jpe?g)$/i;
	const HTTP_OK = 200;
	const HTTP_TOO_MANY = 429;
	/** What a site answers to a key it does not know. */
	const REFUSED = Object.freeze([401, 403, 404]);
	const KINDS = Object.freeze({ gif: 'gif_search.kind_gif', meme: 'gif_search.kind_meme' });

	/** What became of a change, in words. */
	const NOTICES = Object.freeze({
		key_kept: 'gif_search.key_kept',
		key_removed: 'gif_search.key_removed',
		key_refused: 'gif_search.key_refused',
		not_kept: 'gif_search.not_kept'
	});

	const post = makeHostBridge('gif_search_bridge');
	const $ = (id) => document.getElementById(id);
	const still = $('still');
	still.checked = matchMedia('(prefers-reduced-motion: reduce)').matches;
	let state = null;
	/** The last search asked and the last picture taken. */
	let searched = 0;
	let taken = 0;
	let typing = 0;
	/** What the last search asked for, so that a state redrawn asks nothing twice. */
	let asked = '';
	let found = [];
	let told = null;

	const send = (action, values) => post({ session: state.session, action, ...values });
	const site = () => state.sites.find(({ id }) => id === state.site);

	/** The active locale's text of a key, its {names} filled in. */
	function t(key, values = {}) {
		const text = (window._i18n_strings || {})[key] || key;
		return text.replace(/\{(\w+)\}/g, (whole, name) => String(values[name] ?? whole));
	}

	const plain = (text) => text.normalize('NFD').replace(ACCENTS, '').toLowerCase();
	/** Tells how things go, and again once the texts of the page arrive. */
	function say(key, values) {
		told = [key, values];
		$('status').textContent = t(key, values);
	}

	/* Answers */

	/** Every picture an object names, at any depth. */
	function picturesIn(value) {
		const own = [];
		if (typeof value.url === 'string' && value.url.startsWith('https://')) {
			const [path] = value.url.split(/[?#]/);
			if (PICTURE.test(path))
				own.push({
					address: value.url,
					width: Number(value.width) || COPY_WIDTH,
					moves: /\.gif$/i.test(path)
				});
		}
		const inner = Object.values(value).filter(
			(part) => part && typeof part === 'object' && !Array.isArray(part)
		);
		return own.concat(...inner.map(picturesIn));
	}

	/** The picture whose width is nearest; a GIF before another form, as every application takes one. */
	function nearest(pictures, width) {
		const moving = pictures.filter(({ moves }) => moves);
		const away = (picture) => Math.abs(picture.width - width);
		return (moving.length > 0 ? moving : pictures).reduce((best, picture) =>
			away(picture) < away(best) ? picture : best
		).address;
	}

	/** The list of an answer, whatever it is wrapped in; null when there is none. */
	function listOf(body) {
		let data = null;
		try {
			({ data } = JSON.parse(body));
		} catch {
			return null;
		}
		while (data && typeof data === 'object' && !Array.isArray(data)) data = data.data ?? data.memes;
		return Array.isArray(data) ? data : null;
	}

	/** The pictures of an answer: a title, one to show and one to copy. */
	function read(list) {
		return list
			.filter((entry) => entry && typeof entry === 'object')
			.map((entry) => ({ title: entry.title || entry.name || '', pictures: picturesIn(entry) }))
			.filter(({ pictures }) => pictures.length > 0)
			.map(({ title, pictures }) => ({
				title: String(title),
				preview: nearest(pictures, PREVIEW_WIDTH),
				full: nearest(pictures, COPY_WIDTH)
			}));
	}

	/** What a site without a search of its own has for the words. */
	function named(pictures, words) {
		const wanted = plain(words).split(/\s+/);
		return pictures.filter(({ title }) => wanted.every((word) => plain(title).includes(word)));
	}

	/* Drawing */

	/** The first frame of a picture, once it is there. */
	function freeze(picture) {
		const frame = document.createElement('canvas');
		// The button names the picture.
		frame.setAttribute('aria-hidden', 'true');
		frame.width = picture.naturalWidth;
		frame.height = picture.naturalHeight;
		frame.getContext('2d').drawImage(picture, 0, 0);
		picture.replaceWith(frame);
	}

	function drawPicture({ title, preview, full }, index) {
		const button = document.createElement('button');
		button.type = 'button';
		const name = title || t(TEXT + 'untitled', { number: index + 1 });
		button.setAttribute('aria-label', t(TEXT + 'copy', { title: name }));
		button.title = name;
		button.addEventListener('click', () => {
			say('gif_search.copying');
			send('take', { address: full, number: ++taken });
		});
		const picture = document.createElement('img');
		picture.alt = '';
		if (still.checked) picture.addEventListener('load', () => freeze(picture), { once: true });
		picture.src = preview;
		button.append(picture);
		const item = document.createElement('li');
		item.append(button);
		return item;
	}

	function drawPictures() {
		$('pictures').hidden = found.length === 0;
		$('pictures').replaceChildren(...found.map(drawPicture));
	}

	function drawSites() {
		$('site').replaceChildren(
			...state.sites.map(({ id, name, kind }) => {
				const option = document.createElement('option');
				option.value = id;
				option.textContent = `${name} (${t(KINDS[kind])})`;
				return option;
			})
		);
		$('site').value = state.site;
	}

	function draw() {
		const { name, credit, hint, needs_key: needsKey, ready, rated } = site();
		$('on').checked = state.on;
		$('choices').hidden = !state.on;
		drawSites();
		$('safe').checked = state.safe;
		$('safe-choice').hidden = !rated;
		$('key-form').hidden = ready;
		$('key-kept').hidden = !needsKey || !ready;
		$('key-label').textContent = t(TEXT + 'key_label', { site: name });
		$('key-help').textContent = t(TEXT + 'key_help', { site: name });
		$('key-forget').textContent = t(TEXT + 'key_forget');
		$('searching').hidden = !state.on || !ready;
		$('words-label').textContent = t(TEXT + 'search', { site: name });
		$('words').placeholder = hint || '';
		$('credit').hidden = !state.on;
		$('credit').textContent = credit;
	}

	/* Requests */

	/** Asks the site, unless nothing changed since the last time. */
	function search(again) {
		clearTimeout(typing);
		if (!state.on || !site().ready) {
			asked = '';
			found = [];
			drawPictures();
			return;
		}
		const words = $('words').value.trim();
		const request = JSON.stringify([state.site, state.safe, words]);
		if (request === asked && !again) return;
		asked = request;
		say('gif_search.searching');
		send('search', { site: state.site, words, number: ++searched });
	}

	/** What the user must know of an answer that brings no picture. */
	function problemOf({ status, key_lost: keyLost }) {
		const name = site().name;
		if (keyLost) return ['gif_search.key_lost'];
		if (status === HTTP_TOO_MANY) return ['gif_search.too_many', { site: name }];
		if (site().needs_key && REFUSED.includes(status))
			return ['gif_search.key_wrong', { site: name }];
		return status === 0
			? ['gif_search.no_answer', { site: name }]
			: ['gif_search.site_down', { site: name, status }];
	}

	function answered(answer) {
		if (answer.number !== searched) return;
		const list = answer.status === HTTP_OK ? listOf(answer.body) : null;
		const words = $('words').value.trim();
		found = list ? read(list) : [];
		if (!site().needs_key && words !== '') found = named(found, words);
		drawPictures();
		if (!list) say(...problemOf(answer));
		else if (found.length === 0) say('gif_search.none');
		else say('gif_search.found', { count: found.length });
	}

	/** The host's state, or what it brings later: an answer, or a picture copied. */
	window.receiveGifSearch = function (next) {
		if (state && next.session !== state.session) return;
		if (next.answer) return answered(next.answer);
		if (next.taken) {
			if (next.taken.number === taken)
				say(next.taken.ok ? 'gif_search.copied' : 'gif_search.copy_failed');
			return;
		}
		state = next;
		if (next.notice === 'key_kept') $('key').value = '';
		draw();
		// A key just given is tried at once: the site says whether it knows it.
		search(next.notice === 'key_kept');
		if (next.notice && next.notice !== 'key_kept') say(NOTICES[next.notice]);
	};

	$('on').addEventListener('change', () => send('turn', { on: $('on').checked }));
	$('safe').addEventListener('change', () => send('safe', { on: $('safe').checked }));
	$('site').addEventListener('change', () => send('site', { site: $('site').value }));
	still.addEventListener('change', drawPictures);
	$('key-form').addEventListener('submit', (event) => {
		event.preventDefault();
		const key = $('key').value.trim();
		if (key === '') $('key').focus();
		else send('key', { site: state.site, key });
	});
	$('key-get').addEventListener('click', () => send('visit', { site: state.site, page: 'key' }));
	$('key-forget').addEventListener('click', () => {
		send('key', { site: state.site, key: '' });
		$('site').focus();
	});
	$('credit').addEventListener('click', () => send('visit', { site: state.site, page: 'home' }));
	$('searching').addEventListener('submit', (event) => {
		event.preventDefault();
		search(true);
	});
	$('words').addEventListener('input', () => {
		clearTimeout(typing);
		typing = setTimeout(search, TYPING_PAUSE_MS);
	});
	const close = () => post({ action: 'cancel', session: state ? state.session : '' });
	$('close').addEventListener('click', close);
	document.addEventListener('keydown', (event) => {
		if (event.key === 'Escape' && !event.isComposing) close();
	});
	document.addEventListener('i18n:applied', () => {
		if (state) {
			draw();
			drawPictures();
		}
		if (told) say(...told);
	});
	post('ready');
}
