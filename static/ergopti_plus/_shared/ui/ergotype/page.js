// apps/ergotype/src/web/page.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Page
 * DESCRIPTION:
 * The typing trainer (maintainer, 2026-12-20; its product name lives in
 * manifest/products.json): typing practice with any layout the Lab knows.
 * The visitor picks a layout (Ergopti by default, any layout of the library,
 * a layout open in the Lab's editor, or a file imported in the formats the
 * Comparer reads), a drill and a language, and types the generated text; the
 * layout's keyboard, drawn by @ergopti/keyviz, marks the next key and its
 * modifiers, and the finger that types it is named. The site, the Lab and
 * the app's window open this one page.
 *
 * FEATURES & RATIONALE:
 * 1. Emulation by default: keys are read where they are (KeyboardEvent
 *    code) through the chosen layout (the engine's keys.js over the « Essayer » typist),
 *    so the layout need not be installed. « My system already uses this
 *    layout » types what the system gives instead (the input's own text).
 * 2. Errors are impossible by default (strict mode, the engine's session.js): a
 *    wrong key flashes and counts, and the right one is still expected. The
 *    insert mode is a setting.
 * 3. The pure parts are separate scripts: the engine package
 *    (path id ergotype.engine of manifest/paths.json: drills, keys, session, statistics,
 *    board model) and the metrics engine's words per minute (metrics_wpm.js);
 *    this module only wires them to the DOM.
 * 4. The data is the Lab's: the library and fingering of the analysis data,
 *    the editor's open layouts (LAYOUT_ANALYSIS_FILES.onEditorLayouts), the
 *    readers of layout_formats.js, and the corpus module's tables and
 *    public-domain texts (corpus_files.js), each text shown with its source
 *    and licence.
 * 5. Keyboard first: the typing field is a native input named by its label;
 *    the drawn keyboard is a visual aid, inert and hidden from assistive
 *    technology, since the « Next » line says the character, finger and level;
 *    Tab leaves it (WCAG 2.1.2); Escape restarts the exercise; Enter starts
 *    a new one once it is over; the results are said in a status line.
 * 6. Every visible string is a typing_trainer.* key of the 21 locales; the
 *    keyboard's words are the shared keyviz.* keys.
 * ==============================================================================
 */

import { DEFAULT_LABELS, getGeometry, mountKeyviz } from '@ergopti/keyviz';

// ============================
// ======= 1/ Constants =======
// ============================

const PREFIX = 'typing_trainer.';
// The layout trained when the address names none (maintainer, 2026-12-20).
const DEFAULT_LAYOUT = 'ergopti';
// The library's origins, in the order the list groups them (as « Essayer »).
const ORIGINS = ['registry', 'reference', 'library'];
const EDITOR_PREFIX = 'editor:';
const IMPORT_PREFIX = 'import:';
// The word and bigram frequencies of each language: a built-in corpus of the
// corpus module (written French usage, Google Books 1-grams).
const LANGUAGE_CORPORA = Object.freeze({ fr: 'fr_books_words' });
const DEFAULT_LANGUAGE = 'fr';
// A whole text is a public-domain literary text of the corpus with its file.
const TEXT_KIND = 'literature';
const TEXT_LICENCE = 'Public domain';
const DEFAULT_DRILL = 'words_100';
const WORD_COUNT = 25;
const PASSAGE_LENGTH = 300;
// The board each library geometry is drawn on (the rows are keyed like ISO).
const BOARDS = Object.freeze({ '': 'iso', iso: 'iso', ansi: 'ansi' });
const LIVE_STATS_MS = 500;
const STORAGE_KEY = 'ergopti.lab.train.v1';
const MODIFIER_CODES = new Set([
	'ShiftLeft',
	'ShiftRight',
	'ControlLeft',
	'ControlRight',
	'AltLeft',
	'AltRight',
	'MetaLeft',
	'MetaRight',
	'CapsLock'
]);

const MARKUP = `<header class="tr-header">
	<h1 data-i18n="typing_trainer.title"></h1>
	<p class="tr-lead" data-i18n="typing_trainer.intro"></p>
</header>
<div class="tr-settings">
	<p class="tr-field tr-field-wide">
		<label for="tr-layout" data-i18n="typing_trainer.layout_label"></label>
		<span class="tr-inline">
			<select id="tr-layout"></select>
			<label class="tr-file tr-secondary"><span data-i18n="typing_trainer.import"></span><input id="tr-import-file" type="file" /></label>
		</span>
	</p>
	<p class="tr-field">
		<label for="tr-drill" data-i18n="typing_trainer.drill_label"></label>
		<select id="tr-drill"></select>
	</p>
	<p class="tr-field" id="tr-finger-field" hidden>
		<label for="tr-finger" data-i18n="typing_trainer.finger_label"></label>
		<select id="tr-finger"></select>
	</p>
	<p class="tr-field" id="tr-text-field" hidden>
		<label for="tr-text-source" data-i18n="typing_trainer.text_label"></label>
		<select id="tr-text-source"></select>
	</p>
	<p class="tr-field">
		<label for="tr-language" data-i18n="typing_trainer.language_label"></label>
		<select id="tr-language"></select>
	</p>
	<p class="tr-field">
		<label for="tr-mode" data-i18n="typing_trainer.mode_label"></label>
		<select id="tr-mode"></select>
	</p>
	<p class="tr-field tr-check">
		<input id="tr-native" type="checkbox" />
		<label for="tr-native" data-i18n="typing_trainer.native_label"></label>
	</p>
</div>
<p id="tr-error" class="tr-error" role="alert" hidden></p>
<section class="tr-stage" aria-labelledby="tr-typing-title">
	<h2 id="tr-typing-title" class="tr-visually-hidden" data-i18n="typing_trainer.typing_title"></h2>
	<dl class="tr-stats" id="tr-stats"></dl>
	<label class="tr-typing" for="tr-input">
		<span class="tr-input-label" data-i18n="typing_trainer.input_label"></span>
		<span class="tr-text" id="tr-text" aria-hidden="true"><span class="tr-done"></span><span class="tr-wrong"></span><span class="tr-current"></span><span class="tr-rest"></span></span>
		<input id="tr-input" class="tr-input" type="text" autocomplete="off" autocapitalize="off" spellcheck="false" aria-describedby="tr-next tr-help" data-train-state="loading" disabled />
	</label>
	<p id="tr-next" class="tr-next"></p>
	<p id="tr-help" class="tr-muted" data-i18n="typing_trainer.help"></p>
	<p id="tr-source" class="tr-muted tr-source" hidden></p>
	<p class="tr-actions">
		<button id="tr-restart" type="button" class="tr-secondary" data-i18n="typing_trainer.restart"></button>
		<button id="tr-new" type="button" data-i18n="typing_trainer.new_exercise"></button>
	</p>
	<div id="tr-results" class="tr-results" role="status"></div>
</section>
<section class="tr-keyboard" aria-hidden="true" inert>
	<h2 id="tr-board-title"></h2>
	<div id="tr-board" data-colors="fingers"></div>
</section>`;

// ============================
// ======= 2/ Helpers =========
// ============================

const KEYS = window.TYPING_TRAINER_KEYS;
const DRILLS = window.TYPING_TRAINER_DRILLS;
const SESSION = window.TYPING_TRAINER_SESSION;
const STATS = window.TYPING_TRAINER_STATS;
const BOARD = window.TYPING_TRAINER_BOARD;
const TYPIST = window.LAYOUT_TRY_TYPING;
const WPM = window.METRICS_WPM;
const FILES = window.LAYOUT_ANALYSIS_FILES;
const FORMATS = window.LAYOUT_FORMATS;
const ENGINE = window.LAYOUT_ANALYSIS;
const DATA = window.LAYOUT_ANALYSIS_DATA;

const t = (key, values) => window.LAYOUT_ANALYSIS_INFO.t(key, values);

/** The visitor's last choices, or none (a private window keeps none). */
function readPrefs() {
	try {
		const raw = window.localStorage.getItem(STORAGE_KEY);
		return raw === null ? {} : JSON.parse(raw);
	} catch {
		return {};
	}
}

function writePrefs(prefs) {
	try {
		window.localStorage.setItem(STORAGE_KEY, JSON.stringify(prefs));
	} catch {
		// Blocked storage: the choices hold for this page only.
	}
}

/** A character as the page names it: Space has a word, others stand as they are. */
function charName(char) {
	return char === ' ' ? t(`${PREFIX}space`) : char;
}

/** The keyviz words from the shared catalogue's keyviz.* keys. */
function keyvizLabels() {
	const strings = window._i18n_strings || {};
	const family = (prefix) =>
		Object.fromEntries(
			Object.keys(strings)
				.filter((key) => key.startsWith(prefix))
				.map((key) => [key.slice(prefix.length), strings[key]])
		);
	const labels = {
		layers: family('keyviz.layer.'),
		legends: family('keyviz.legend.'),
		hands: family('keyviz.hand.'),
		fingers: family('keyviz.finger.')
	};
	for (const [name, value] of Object.entries(DEFAULT_LABELS)) {
		if (typeof value !== 'string') continue;
		const snake =
			name === 'finger' ? 'finger_label' : name.replace(/[A-Z]/g, (c) => `_${c.toLowerCase()}`);
		const key = `keyviz.${snake}`;
		if (typeof strings[key] === 'string') labels[name] = strings[key];
	}
	return labels;
}

// ============================
// ======= 3/ Mount ===========
// ============================

/**
 * Mounts the trainer.
 * @param {HTMLElement} root - The element the page fills.
 */
function mount(root) {
	if (!root || root.dataset.mounted) throw new Error('typing trainer: mount needs one fresh root');
	root.dataset.mounted = 'true';
	root.innerHTML = MARKUP;
	const $ = (id) => root.querySelector('#' + id);
	const library = DATA.layouts;
	const byId = new Map(library.map((layout) => [layout.id, layout]));
	if (!byId.has(DEFAULT_LAYOUT))
		throw new Error(`typing trainer: the library has no ${DEFAULT_LAYOUT} layout`);
	const texts = DATA.corpora.filter(
		(corpus) =>
			corpus.kind === TEXT_KIND && corpus.licence === TEXT_LICENCE && corpus.text && corpus.language
	);
	for (const [language, id] of Object.entries(LANGUAGE_CORPORA))
		if (!DATA.corpora.some((corpus) => corpus.id === id && corpus.language === language))
			throw new Error(`typing trainer: no ${language} corpus ${id}`);

	const params = new URLSearchParams(location.search);
	const prefs = readPrefs();
	const asked = params.get('layout');
	const state = {
		layoutId:
			asked && byId.has(asked)
				? asked
				: prefs.layout && byId.has(prefs.layout)
					? prefs.layout
					: DEFAULT_LAYOUT,
		drill: DRILLS.DRILLS.includes(prefs.drill) ? prefs.drill : DEFAULT_DRILL,
		finger: prefs.finger || null,
		language: Object.hasOwn(LANGUAGE_CORPORA, prefs.language) ? prefs.language : DEFAULT_LANGUAGE,
		textId: prefs.text || null,
		mode: SESSION.MODES.includes(prefs.mode) ? prefs.mode : SESSION.DEFAULT_MODE,
		native: prefs.native === true,
		editor: [],
		imported: [],
		layout: null,
		strokes: null,
		input: null,
		session: null,
		board: null,
		ticking: null,
		// Right Alt held: the AltGr level on a system layout without AltGr.
		altRight: false,
		// Each new exercise gets its own number, so a late load is dropped.
		generation: 0
	};

	const field = $('tr-input');
	const select = $('tr-layout');

	function savePrefs() {
		writePrefs({
			layout: state.layoutId.startsWith(IMPORT_PREFIX) ? undefined : state.layoutId,
			drill: state.drill,
			finger: state.finger,
			language: state.language,
			text: state.textId,
			mode: state.mode,
			native: state.native
		});
	}

	/** Every layout the list offers, by id. */
	function findLayout(id) {
		if (id.startsWith(EDITOR_PREFIX))
			return state.editor.find((layout) => layout.trainId === id) || null;
		if (id.startsWith(IMPORT_PREFIX))
			return state.imported.find((layout) => layout.trainId === id) || null;
		return byId.get(id) || null;
	}

	// ----- Strings and lists -----

	function option(value, label) {
		const node = document.createElement('option');
		node.value = value;
		node.textContent = label;
		return node;
	}

	function fillLayouts() {
		const group = (label, layouts) => {
			const node = document.createElement('optgroup');
			node.label = label;
			for (const layout of layouts) node.append(option(layout.trainId || layout.id, layout.name));
			return node;
		};
		const groups = [];
		if (state.editor.length) groups.push(group(t(`${PREFIX}origin_editor`), state.editor));
		if (state.imported.length) groups.push(group(t(`${PREFIX}origin_imported`), state.imported));
		for (const origin of ORIGINS) {
			const members = library
				.filter((layout) => layout.origin === origin)
				.sort((a, b) => a.name.localeCompare(b.name));
			const label =
				origin === 'library'
					? t(`${PREFIX}origin_library`)
					: t(`layout_analysis.filter.origin_${origin}`);
			if (members.length) groups.push(group(label, members));
		}
		const unknown = library.find((layout) => !ORIGINS.includes(layout.origin));
		if (unknown)
			throw new Error(`typing trainer: ${unknown.id} has the unknown origin ${unknown.origin}`);
		select.replaceChildren(...groups);
		select.value = state.layoutId;
	}

	function fillChoices() {
		$('tr-drill').replaceChildren(
			...DRILLS.DRILLS.map((drill) => option(drill, t(`${PREFIX}drill.${drill}`)))
		);
		$('tr-drill').value = state.drill;
		$('tr-language').replaceChildren(
			...Object.keys(LANGUAGE_CORPORA).map((id) => option(id, t(`${PREFIX}language.${id}`)))
		);
		$('tr-language').value = state.language;
		$('tr-mode').replaceChildren(
			...SESSION.MODES.map((mode) => option(mode, t(`${PREFIX}mode.${mode}`)))
		);
		$('tr-mode').value = state.mode;
		const ofLanguage = texts.filter((corpus) => corpus.language === state.language);
		$('tr-text-source').replaceChildren(
			...ofLanguage.map((corpus) => option(corpus.id, corpus.title))
		);
		if (!ofLanguage.some((corpus) => corpus.id === state.textId))
			state.textId = ofLanguage.length ? ofLanguage[0].id : null;
		if (state.textId) $('tr-text-source').value = state.textId;
		$('tr-native').checked = state.native;
		fillFingers();
		$('tr-finger-field').hidden = state.drill !== DRILLS.FINGER_DRILL;
		$('tr-text-field').hidden = state.drill !== DRILLS.TEXT_DRILL;
	}

	/** The fingers of the layout's fingering, the thumbs left out (they only press Space). */
	function fillFingers() {
		if (!state.layout) return;
		const fingering = fingeringOf(state.layout);
		const used = new Set(Object.values(fingering));
		const fingers = DATA.model.fingers.filter(
			(finger) => used.has(finger) && !finger.endsWith('t')
		);
		$('tr-finger').replaceChildren(
			...fingers.map((finger) => option(finger, t(`${PREFIX}finger.${finger}`)))
		);
		if (!fingers.includes(state.finger)) state.finger = fingers.includes('li') ? 'li' : fingers[0];
		$('tr-finger').value = state.finger;
	}

	function applyStrings() {
		for (const node of root.querySelectorAll('[data-i18n]'))
			node.textContent = t(node.dataset.i18n);
		document.title = t(`${PREFIX}title`);
		fillLayouts();
		fillChoices();
		if (state.board) {
			$('tr-board-title').textContent = t(`${PREFIX}board_title`, { name: state.layout.name });
			state.board.update({ options: { labels: keyvizLabels() } });
		}
		drawStats();
		drawText();
	}

	// ----- Layout -----

	function fingeringOf(layout) {
		const fingering = DATA.model.fingerings[layout.fingering];
		if (!fingering) throw new Error(`typing trainer: no fingering ${layout.fingering}`);
		return fingering;
	}

	function boardOf(layout) {
		const id = BOARDS[layout.geometry || ''];
		if (!id)
			throw new Error(`typing trainer: ${layout.id} has the unknown board ${layout.geometry}`);
		return getGeometry(id);
	}

	/** Trains with another layout. */
	function choose(id) {
		const layout = findLayout(id);
		if (!layout) throw new Error(`typing trainer: no layout ${id}`);
		state.layoutId = id;
		state.layout = layout;
		state.strokes = KEYS.strokeIndex(layout, TYPIST);
		state.input = KEYS.emulatedInput(layout, TYPIST);
		select.value = id;
		fillFingers();
		const geometry = boardOf(layout);
		const config = {
			model: BOARD.keyvizModel(layout),
			geometry,
			options: { name: layout.name, keys: {}, labels: keyvizLabels() }
		};
		if (state.board) state.board.update(config);
		else
			state.board = mountKeyviz($('tr-board'), {
				...config,
				magnifier: false,
				legend: false,
				table: false,
				colorLegend: 'fingers'
			});
		$('tr-board-title').textContent = t(`${PREFIX}board_title`, { name: layout.name });
		savePrefs();
		newExercise();
	}

	// ----- Exercise -----

	function showError(message) {
		const node = $('tr-error');
		node.hidden = !message;
		node.textContent = message || '';
	}

	function failure(error) {
		if (error && (error.code === 'no_typable_word' || error.code === 'no_typable_passage'))
			return t(`${PREFIX}error.${error.code}`);
		if (error && /^corpus_/.test(error.code || '')) return t(`${PREFIX}error.corpus_unavailable`);
		throw error;
	}

	/** The languages of the drill and their tables (one language weighs all for now). */
	async function languages() {
		const mix = [{ id: state.language, weight: 1 }];
		return Promise.all(
			mix.map(async (entry) => {
				const corpus = DATA.corpora.find((item) => item.id === LANGUAGE_CORPORA[entry.id]);
				const tables = await FILES.builtinTables(corpus);
				const ranked = (table) => Object.entries(table || {}).sort((a, b) => b[1] - a[1]);
				return {
					id: entry.id,
					weight: entry.weight,
					words: ranked(tables.words),
					bigrams: ranked(tables.bigrams),
					chars: ranked(tables.chars)
				};
			})
		);
	}

	/** Writes a new text for the drill and starts it. */
	async function newExercise() {
		const generation = ++state.generation;
		stopTicking();
		state.session = null;
		state.input.reset();
		$('tr-results').replaceChildren();
		$('tr-source').hidden = true;
		setReady(false);
		const allowed = DRILLS.allowedKeys(state.drill, {
			geometry: DATA.geometry,
			fingering: fingeringOf(state.layout),
			finger: state.finger
		});
		const typable = KEYS.typableBy(state.strokes, allowed || undefined);
		let text;
		try {
			if (state.drill === DRILLS.TEXT_DRILL) {
				const corpus = texts.find((item) => item.id === state.textId);
				if (!corpus) throw Object.assign(new Error('no text'), { code: 'corpus_has_no_text' });
				const source = await FILES.builtinText(corpus);
				text = DRILLS.passage(source, { typable, random: Math.random, length: PASSAGE_LENGTH });
				const node = $('tr-source');
				node.hidden = false;
				node.textContent = t(`${PREFIX}text_source`, {
					title: corpus.title,
					source: corpus.source,
					licence: corpus.licence
				});
			} else
				text = DRILLS.words({
					drill: state.drill,
					languages: await languages(),
					typable,
					random: Math.random,
					count: WORD_COUNT
				});
		} catch (error) {
			if (generation !== state.generation) return;
			showError(failure(error));
			drawText();
			return;
		}
		if (generation !== state.generation) return;
		showError(null);
		start(text);
	}

	function start(text) {
		stopTicking();
		state.input.reset();
		state.session = SESSION.create(text, { mode: state.mode });
		$('tr-results').replaceChildren();
		drawText();
		drawStats();
		setReady(true);
	}

	function setReady(ready) {
		field.disabled = !ready;
		field.dataset.trainState = ready ? 'ready' : 'loading';
		// The focus never moves by itself on load: the visitor clicks the text or tabs to it.
		field.setAttribute('aria-busy', String(!ready));
	}

	function stopTicking() {
		if (state.ticking) clearInterval(state.ticking);
		state.ticking = null;
	}

	// ----- Drawing -----

	/** The next stroke to press: the second one once a dead key waits. */
	function nextStroke(expected) {
		if (expected === null) return null;
		const strokes = state.strokes.get(expected);
		if (!strokes) return null;
		const waiting = !state.native && state.input.pending() !== null;
		return waiting && strokes.length > 1 ? strokes[1] : strokes[0];
	}

	function drawText() {
		const node = $('tr-text');
		const [done, wrong, current, rest] = node.children;
		const snap = state.session ? state.session.snapshot() : null;
		if (!snap) {
			for (const part of node.children) part.textContent = '';
			$('tr-next').textContent = '';
			return;
		}
		const chars = Array.from(snap.text);
		done.textContent = chars.slice(0, snap.done).join('');
		wrong.textContent = snap.wrong;
		current.textContent = snap.expected === null ? '' : snap.expected;
		current.classList.toggle('tr-space', snap.expected === ' ');
		rest.textContent = chars.slice(snap.done + 1).join('');
		drawNext(snap);
	}

	function drawNext(snap) {
		const stroke = snap.finished || snap.wrong ? null : nextStroke(snap.expected);
		if (state.board) state.board.update({ options: { keys: BOARD.marks(stroke, boardIds()) } });
		const next = $('tr-next');
		if (snap.finished) next.textContent = t(`${PREFIX}finished`);
		else if (snap.wrong) next.textContent = t(`${PREFIX}erase_first`);
		else {
			// A key the fingering does not place (none of the library's) is named without a finger.
			const finger = stroke ? fingeringOf(state.layout)[stroke.code] : undefined;
			next.textContent = finger
				? t(`${PREFIX}next`, {
						char: charName(snap.expected),
						finger: t(`${PREFIX}finger.${finger}`),
						level: t(`${PREFIX}level.${stroke.level}`)
					})
				: t(`${PREFIX}next_unknown`, { char: charName(snap.expected) });
		}
	}

	function boardIds() {
		return new Set(boardOf(state.layout).keys.map((key) => key.id));
	}

	function drawStats() {
		const list = $('tr-stats');
		const snap = state.session ? state.session.snapshot() : null;
		const measure = snap ? STATS.measure(snap, performance.now(), WPM) : null;
		const items = [
			['wpm', measure ? Math.round(measure.wpm) : 0],
			['raw', measure ? Math.round(measure.raw) : 0],
			['accuracy', `${measure ? Math.round(measure.accuracy) : 100} %`],
			['errors', measure ? measure.errors : 0],
			['time', `${measure ? (measure.elapsedMs / 1000).toFixed(1) : '0.0'} s`]
		];
		list.replaceChildren(
			...items.map(([id, value]) => {
				const item = document.createElement('div');
				item.className = 'tr-stat';
				const term = document.createElement('dt');
				term.textContent = t(`${PREFIX}stat.${id}`);
				const data = document.createElement('dd');
				data.textContent = String(value);
				item.append(term, data);
				return item;
			})
		);
	}

	function drawResults() {
		const snap = state.session.snapshot();
		const measure = STATS.measure(snap, performance.now(), WPM);
		const node = $('tr-results');
		const summary = document.createElement('p');
		summary.className = 'tr-summary';
		summary.textContent = t(`${PREFIX}result`, {
			wpm: Math.round(measure.wpm),
			raw: Math.round(measure.raw),
			accuracy: Math.round(measure.accuracy),
			time: Math.round(measure.elapsedMs / 1000)
		});
		node.replaceChildren(summary);
		if (measure.errorsByKey.length) {
			const table = document.createElement('table');
			table.className = 'tr-errors';
			const caption = document.createElement('caption');
			caption.textContent = t(`${PREFIX}errors_caption`);
			const head = document.createElement('tr');
			for (const key of ['errors_char', 'errors_count']) {
				const cell = document.createElement('th');
				cell.scope = 'col';
				cell.textContent = t(`${PREFIX}${key}`);
				head.append(cell);
			}
			table.append(caption, head);
			for (const entry of measure.errorsByKey) {
				const row = document.createElement('tr');
				const char = document.createElement('td');
				char.textContent = charName(entry.char);
				const count = document.createElement('td');
				count.textContent = String(entry.count);
				row.append(char, count);
				table.append(row);
			}
			node.append(table);
		}
	}

	/** Marks a wrong key: the stylesheet's short animation, restarted on each error, no timer. */
	function flash() {
		const node = $('tr-text');
		node.classList.remove('tr-flash');
		// Reading the layout restarts the animation when the class comes back.
		void node.offsetWidth;
		node.classList.add('tr-flash');
	}

	// ----- Typing -----

	function typeChars(text) {
		for (const char of text) {
			if (!state.session || state.session.snapshot().finished) return;
			const result = state.session.type(char, performance.now());
			if (!result.accepted || (state.mode === 'insert' && state.session.snapshot().wrong)) flash();
			if (!state.ticking) state.ticking = setInterval(drawStats, LIVE_STATS_MS);
			if (result.finished) {
				stopTicking();
				drawText();
				drawStats();
				drawResults();
				return;
			}
		}
		drawText();
		drawStats();
	}

	function erase() {
		if (state.session && state.session.erase()) {
			drawText();
			drawStats();
		}
	}

	field.addEventListener('keydown', (event) => {
		if (event.isComposing || !state.session) return;
		const finished = state.session.snapshot().finished;
		if (event.code === 'Tab' && !event.ctrlKey && !event.altKey && !event.metaKey) return;
		if ((event.ctrlKey && !event.altKey) || event.metaKey) return;
		if (event.key === 'Escape') {
			event.preventDefault();
			start(state.session.snapshot().text);
			return;
		}
		if (event.key === 'Enter' || event.code === 'Enter' || event.code === 'NumpadEnter') {
			event.preventDefault();
			if (finished) newExercise();
			return;
		}
		if (event.code === 'AltRight') state.altRight = true;
		if (MODIFIER_CODES.has(event.code)) {
			// Right Alt opens no browser menu while it is AltGr here.
			if (event.code === 'AltRight' || event.code === 'AltLeft') event.preventDefault();
			return;
		}
		if (state.native) {
			if (event.code === 'Backspace') {
				event.preventDefault();
				erase();
			}
			// The system's own text arrives as beforeinput.
			return;
		}
		event.preventDefault();
		if (finished) return;
		const result = state.input.press({
			code: event.code,
			shift: event.shiftKey,
			altgr: state.altRight || event.altKey || event.getModifierState('AltGraph'),
			caps: event.getModifierState('CapsLock')
		});
		if (result.kind === 'erase') erase();
		else if (result.kind === 'text') typeChars(result.text);
		else if (result.kind === 'wait') drawText();
	});
	field.addEventListener('keyup', (event) => {
		if (event.code === 'AltRight') state.altRight = false;
	});
	field.addEventListener('blur', () => {
		state.altRight = false;
	});
	// The system's text (« my system already uses this layout »); nothing stays in the field.
	field.addEventListener('beforeinput', (event) => {
		if (event.inputType === 'insertCompositionText') return;
		event.preventDefault();
		if (state.native && event.inputType === 'insertText' && event.data) typeChars(event.data);
	});
	field.addEventListener('compositionend', (event) => {
		field.value = '';
		if (state.native && event.data) typeChars(event.data);
	});

	// ----- Settings -----

	select.addEventListener('change', () => choose(select.value));
	$('tr-drill').addEventListener('change', () => {
		state.drill = $('tr-drill').value;
		fillChoices();
		savePrefs();
		newExercise();
	});
	$('tr-finger').addEventListener('change', () => {
		state.finger = $('tr-finger').value;
		savePrefs();
		newExercise();
	});
	$('tr-text-source').addEventListener('change', () => {
		state.textId = $('tr-text-source').value;
		savePrefs();
		newExercise();
	});
	$('tr-language').addEventListener('change', () => {
		state.language = $('tr-language').value;
		fillChoices();
		savePrefs();
		newExercise();
	});
	$('tr-mode').addEventListener('change', () => {
		state.mode = $('tr-mode').value;
		savePrefs();
		if (state.session) start(state.session.snapshot().text);
	});
	$('tr-native').addEventListener('change', () => {
		state.native = $('tr-native').checked;
		savePrefs();
		if (state.session) start(state.session.snapshot().text);
	});
	$('tr-restart').addEventListener('click', () => {
		if (state.session) start(state.session.snapshot().text);
		field.focus();
	});
	$('tr-new').addEventListener('click', () => {
		newExercise();
		field.focus();
	});

	// ----- Imports and the editor's layouts -----

	function readerTools() {
		return {
			parseToml: window.exports && window.exports.parse,
			scancodes: DATA.scancodes,
			composer: window.LayoutComposer,
			// A top-level const of composer_data.js: a page global, not a window property.
			// eslint-disable-next-line no-undef
			table: LAYOUT_COMPOSER_DATA,
			analysis: ENGINE
		};
	}

	$('tr-import-file').accept = FORMATS.EXTENSIONS.map((ext) => `.${ext}`).join(',');
	$('tr-import-file').addEventListener('change', async () => {
		const file = $('tr-import-file').files[0];
		$('tr-import-file').value = '';
		if (!file) return;
		let layout;
		try {
			const bytes = new Uint8Array(await file.arrayBuffer());
			const result = FORMATS.readBytes(file.name, bytes, readerTools());
			layout = ENGINE.layoutFromRows(
				Object.assign({}, result.layout, { origin: 'user', source: file.name })
			);
		} catch (error) {
			const refusal = FORMATS.refusalMessage(error);
			showError(t(refusal.key, refusal.values));
			return;
		}
		layout.trainId = `${IMPORT_PREFIX}${state.imported.length + 1}`;
		state.imported.push(layout);
		fillLayouts();
		choose(layout.trainId);
	});

	FILES.onEditorLayouts((layouts) => {
		state.editor = (Array.isArray(layouts) ? layouts : []).map((entry) => {
			const layout = ENGINE.layoutFromRows(entry);
			layout.trainId = `${EDITOR_PREFIX}${layout.id}`;
			return layout;
		});
		const kept = findLayout(state.layoutId);
		fillLayouts();
		if (!kept && state.layout) choose(DEFAULT_LAYOUT);
	});

	// ----- Start -----

	state.layout = findLayout(state.layoutId);
	applyStrings();
	document.addEventListener('i18n:applied', applyStrings);
	choose(state.layoutId);
	return { choose };
}

const params = new URLSearchParams(location.search);
const lang = params.get('lang');
if (lang && /^[a-z]{2}$/.test(lang)) window._i18n_locale = lang;
mount(document.getElementById('typing-trainer'));
