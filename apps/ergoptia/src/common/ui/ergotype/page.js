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
 * layout's keyboard, drawn by @ergopti/keyviz in the site's classic look,
 * marks the next key and its modifiers and shows the layer it types on, and
 * the finger that types it is named. The site, the Lab and the app's window
 * open this one page.
 *
 * FEATURES & RATIONALE:
 * 1. Emulation by default: keys are read where they are (KeyboardEvent
 *    code) through the chosen layout (the engine's keys.js over the « Essayer » typist),
 *    so the layout need not be installed. « My system already uses this
 *    layout » types what the system gives instead (the input's own text), as
 *    the app's window does when it trains the layout its driver types: the
 *    driver's hotstrings and repeat key then replace text as anywhere else
 *    (maintainer, 2026-12-21). A driver's text sent without a physical key
 *    is taken as typed in emulation too.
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
 * 5. Keyboard first: the typing field is a native input named by its label,
 *    focused as soon as a text is ready and when the window comes back, so
 *    typing starts at once (maintainer, 2026-12-21);
 *    the drawn keyboard is a visual aid, inert and hidden from assistive
 *    technology, since the « Next » line says the character, finger and level;
 *    Tab leaves it (WCAG 2.1.2); Escape restarts the exercise; Enter starts
 *    a new one once it is over; the results are said in a status line.
 * 6. Every visible string is a typing_trainer.* key of the 21 locales; the
 *    keyboard's words are the shared keyviz.* keys.
 * 7. Settings from the competitor review (the trainer's audit folder):
 *    equivalences (case, accents, no-break space, apostrophe; the engine's
 *    session.js), key sounds synthesized with Web Audio (no audio file),
 *    the keyboard above, below or hidden (below by default, maintainer
 *    2026-12-20) and the live measures shown or hidden.
 * 8. Semantic markup: the settings are fieldsets, the text to type is a kbd
 *    whose typed part is an ins, the wrong characters a del and the next
 *    character a mark; the results are a status section, a wrong key is said
 *    in its own polite status line.
 * 9. Motion only through transform and opacity (Web Animations and CSS):
 *    a shake on a wrong key, a fade between texts, counters that count up,
 *    confetti on a text typed without error; none of it under
 *    prefers-reduced-motion, and none of it between a key and its drawing.
 * ==============================================================================
 */

// A classic script, not a module: the macOS and Linux app windows inline every
// script of a page without a base URL, where a module cannot run. keyviz comes
// from its generated classic bundle (KEYVIZ), the same on every host.
(function () {
	'use strict';

	const { DEFAULT_LABELS, getGeometry, mountKeyviz } = window.KEYVIZ;
	// This script's folder, for the scripts it loads on demand; none in a host
	// that inlines its pages (it has no base URL), where they are refused.
	const PAGE_BASE =
		document.currentScript && document.currentScript.src
			? new URL('.', document.currentScript.src).href
			: null;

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
	// The keyboard looks as on the site: keyviz's classic look (Ergopti's first
	// site), or keyviz's contrast look under the accessibility menu's high
	// contrast (maintainer, 2026-12-21).
	const BOARD_LOOKS = Object.freeze({ default: 'classic', highContrast: 'contrast' });
	const LIVE_STATS_MS = 500;
	const STORAGE_KEY = 'ergopti.typing_trainer.v1';
	// Where the keyboard goes; below the text by default (maintainer, 2026-12-20).
	const KEYBOARD_POSITIONS = Object.freeze(['below', 'above', 'hidden']);
	const DEFAULT_KEYBOARD_POSITION = KEYBOARD_POSITIONS[0];
	// Key sounds, off by default; each theme is synthesized (playSound).
	const SOUND_THEMES = Object.freeze(['off', 'typewriter', 'mechanical', 'soft']);
	const DEFAULT_SOUND = SOUND_THEMES[0];
	const SOUND_VOLUME = 0.25;
	// How long a pressed key stays lit on the board after its release.
	const HIT_HOLD_MS = 120;
	// A wrong key is said at most this often, so a burst of errors is one sentence.
	const ANNOUNCE_GAP_MS = 700;
	// The equivalence checkboxes, by engine setting (TYPING_TRAINER_SESSION.EQUIVALENCES).
	const EQUIVALENCE_FIELDS = Object.freeze({
		ignoreCase: 'tr-ignore-case',
		ignoreAccents: 'tr-ignore-accents',
		nbspAsSpace: 'tr-nbsp',
		apostrophes: 'tr-apostrophes'
	});
	const COUNT_UP_MS = 600;
	// Scripts loaded only when needed, so the first paint waits for none of them:
	// the readers of an imported file or of the editor's layouts, and the reader
	// of a corpus text. Fetched while the page is idle, awaited where used.
	const IMPORT_SCRIPTS = Object.freeze([
		'../layout_analysis/analysis_engine.js',
		'../layout_composer/_generated/composer_data.js',
		'../layout_composer/composer_model.js',
		'../layout_editor/toml_prelude.js',
		'../vendor/smol-toml.js',
		'../layout_analysis/layout_formats.js',
		'../layout_analysis/readers/layout_us_keys.js',
		'../layout_analysis/readers/layout_formats_keyman.js',
		'../layout_analysis/readers/layout_formats_system.js',
		'../layout_analysis/readers/layout_formats_touch.js',
		'../layout_analysis/readers/layout_formats_firmware.js'
	]);
	// The bridge of the app's window (host_bridge.js names every bridge).
	const BRIDGE = 'ergotype_bridge';
	const CONFETTI_MS = 1600;
	const CONFETTI_PIECES = 120;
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
<section role="region" class="tr-settings" aria-labelledby="tr-settings-title">
	<h2 id="tr-settings-title" class="tr-visually-hidden" data-i18n="typing_trainer.settings_title"></h2>
	<fieldset class="tr-group">
		<legend data-i18n="typing_trainer.exercise_legend"></legend>
		<p class="tr-field tr-field-wide">
			<label for="tr-layout" data-i18n="typing_trainer.layout_label"></label>
			<select id="tr-layout"></select>
		</p>
		<p class="tr-field">
			<label class="tr-file tr-secondary"><strong data-i18n="typing_trainer.import"></strong><input id="tr-import-file" type="file" /></label>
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
	</fieldset>
	<details class="tr-more">
		<summary data-i18n="typing_trainer.options_summary"></summary>
		<fieldset class="tr-group">
			<legend data-i18n="typing_trainer.input_legend"></legend>
			<p class="tr-field">
				<label for="tr-mode" data-i18n="typing_trainer.mode_label"></label>
				<select id="tr-mode"></select>
			</p>
			<p class="tr-check"><input id="tr-native" type="checkbox" aria-describedby="tr-native-note" /><label for="tr-native" data-i18n="typing_trainer.native_label"></label></p>
			<p id="tr-native-note" class="tr-muted" data-i18n="typing_trainer.native_driver" hidden></p>
			<p class="tr-check"><input id="tr-ignore-case" type="checkbox" /><label for="tr-ignore-case" data-i18n="typing_trainer.ignore_case_label"></label></p>
			<p class="tr-check"><input id="tr-ignore-accents" type="checkbox" /><label for="tr-ignore-accents" data-i18n="typing_trainer.ignore_accents_label"></label></p>
			<p class="tr-check"><input id="tr-nbsp" type="checkbox" /><label for="tr-nbsp" data-i18n="typing_trainer.nbsp_label"></label></p>
			<p class="tr-check"><input id="tr-apostrophes" type="checkbox" /><label for="tr-apostrophes" data-i18n="typing_trainer.apostrophe_label"></label></p>
		</fieldset>
		<fieldset class="tr-group">
			<legend data-i18n="typing_trainer.display_legend"></legend>
			<p class="tr-field">
				<label for="tr-keyboard-position" data-i18n="typing_trainer.keyboard_position_label"></label>
				<select id="tr-keyboard-position"></select>
			</p>
			<p class="tr-field">
				<label for="tr-sound" data-i18n="typing_trainer.sound_label"></label>
				<select id="tr-sound"></select>
			</p>
			<p class="tr-check"><input id="tr-error-sound" type="checkbox" /><label for="tr-error-sound" data-i18n="typing_trainer.error_sound_label"></label></p>
			<p class="tr-check"><input id="tr-hide-stats" type="checkbox" /><label for="tr-hide-stats" data-i18n="typing_trainer.hide_stats_label"></label></p>
		</fieldset>
	</details>
</section>
<p id="tr-error" class="tr-error" role="alert" hidden></p>
<section role="region" class="tr-stage" aria-labelledby="tr-typing-title">
	<h2 id="tr-typing-title" class="tr-visually-hidden" data-i18n="typing_trainer.typing_title"></h2>
	<dl class="tr-stats" id="tr-stats"></dl>
	<label class="tr-typing" for="tr-input" data-geometry-intended="empty-room: keeps the height of the longest text so nothing moves from one text to the next"><strong class="tr-input-label" data-i18n="typing_trainer.input_label"></strong><kbd class="tr-text" id="tr-text" aria-hidden="true"><ins></ins><del></del><mark></mark></kbd></label>
	<input id="tr-input" class="tr-input" type="text" autocomplete="off" autocapitalize="off" spellcheck="false" aria-describedby="tr-next tr-help" data-train-state="loading" disabled />
	<p id="tr-next" class="tr-next"></p>
	<p id="tr-help" class="tr-muted" data-i18n="typing_trainer.help"></p>
	<p id="tr-source" class="tr-muted tr-source" hidden></p>
	<p class="tr-actions">
		<button id="tr-restart" type="button" class="tr-secondary" data-i18n="typing_trainer.restart"></button>
		<button id="tr-new" type="button" data-i18n="typing_trainer.new_exercise"></button>
	</p>
	<p id="tr-announce" class="tr-visually-hidden" role="status"></p>
	<section id="tr-results" class="tr-results" role="status"></section>
</section>
<figure class="tr-keyboard" aria-hidden="true" inert>
	<figcaption id="tr-board-title"></figcaption>
	<div id="tr-board" data-colors="fingers"></div>
</figure>
<canvas class="tr-confetti" aria-hidden="true" hidden></canvas>`;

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
	const DATA = window.LAYOUT_ANALYSIS_DATA;
	const LIBRARY = window.LAYOUT_ANALYSIS_LIBRARY;

	const scripts = new Map();
	/** Loads one classic script of the shared tree, once, relative to this page. */
	function loadScript(src) {
		if (!scripts.has(src))
			scripts.set(
				src,
				new Promise((resolve, reject) => {
					const node = document.createElement('script');
					if (!PAGE_BASE) {
						reject(new Error(`typing trainer: no address to load ${src} from`));
						return;
					}
					node.src = new URL(src, PAGE_BASE).href;
					node.onload = resolve;
					node.onerror = () => reject(new Error(`typing trainer: ${src} did not load`));
					document.head.append(node);
				})
			);
		return scripts.get(src);
	}

	/** Loads scripts in order (each may use the previous ones). */
	function loadScripts(list) {
		return list.reduce((chain, src) => chain.then(() => loadScript(src)), Promise.resolve());
	}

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

	/** Whether the visitor asked for less motion (read each time: it can change). */
	function calm() {
		return window.matchMedia('(prefers-reduced-motion: reduce)').matches;
	}

	/**
	 * The key sounds: one AudioContext, made on the first key (a page may not
	 * start audio before a gesture); each theme is a few milliseconds of shaped
	 * noise or tone, so no audio file is loaded.
	 */
	const SOUND = (function () {
		let context = null;
		let noise = null;

		function ready() {
			if (!context) {
				const Context = window.AudioContext || window.webkitAudioContext;
				if (!Context) return null;
				context = new Context();
				noise = context.createBuffer(1, Math.ceil(context.sampleRate * 0.05), context.sampleRate);
				const data = noise.getChannelData(0);
				for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1;
			}
			if (context.state === 'suspended') context.resume();
			return context;
		}

		function envelope(audio, peak, length) {
			const gain = audio.createGain();
			gain.gain.setValueAtTime(peak * SOUND_VOLUME, audio.currentTime);
			gain.gain.exponentialRampToValueAtTime(0.0001, audio.currentTime + length);
			gain.connect(audio.destination);
			return gain;
		}

		function burst(audio, type, frequency, length, peak) {
			const source = audio.createBufferSource();
			source.buffer = noise;
			const filter = audio.createBiquadFilter();
			filter.type = type;
			filter.frequency.value = frequency;
			source.connect(filter).connect(envelope(audio, peak, length));
			source.start();
			source.stop(audio.currentTime + length);
		}

		function tone(audio, wave, frequency, length, peak) {
			const oscillator = audio.createOscillator();
			oscillator.type = wave;
			oscillator.frequency.value = frequency;
			oscillator.connect(envelope(audio, peak, length));
			oscillator.start();
			oscillator.stop(audio.currentTime + length);
		}

		/**
		 * Plays a key or a wrong key in a theme.
		 * @param {string} theme - One of SOUND_THEMES other than off.
		 * @param {boolean} wrong - A wrong key.
		 */
		function play(theme, wrong) {
			const audio = ready();
			if (!audio) return;
			if (wrong) {
				tone(audio, 'square', 160, 0.12, 0.35);
				return;
			}
			if (theme === 'typewriter') {
				burst(audio, 'bandpass', 2200, 0.03, 0.9);
				tone(audio, 'sine', 120, 0.06, 0.6);
			} else if (theme === 'mechanical') burst(audio, 'highpass', 3000, 0.018, 1);
			else if (theme === 'soft') tone(audio, 'sine', 660, 0.02, 0.4);
			else throw new Error(`typing trainer: no sound theme ${theme}`);
		}

		return Object.freeze({ play });
	})();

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
		if (!root || root.dataset.mounted)
			throw new Error('typing trainer: mount needs one fresh root');
		root.dataset.mounted = 'true';
		root.innerHTML = MARKUP;
		const $ = (id) => root.querySelector('#' + id);
		const library = DATA.layouts;
		const byId = new Map(library.map((layout) => [layout.id, layout]));
		if (!byId.has(DEFAULT_LAYOUT))
			throw new Error(`typing trainer: the library has no ${DEFAULT_LAYOUT} layout`);
		const texts = DATA.corpora.filter(
			(corpus) =>
				corpus.kind === TEXT_KIND &&
				corpus.licence === TEXT_LICENCE &&
				corpus.text &&
				corpus.language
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
			language: Object.prototype.hasOwnProperty.call(LANGUAGE_CORPORA, prefs.language)
				? prefs.language
				: DEFAULT_LANGUAGE,
			textId: prefs.text || null,
			mode: SESSION.MODES.includes(prefs.mode) ? prefs.mode : SESSION.DEFAULT_MODE,
			native: prefs.native === true,
			equivalences: SESSION.equivalences(
				Object.fromEntries(
					Object.keys(SESSION.EQUIVALENCES)
						.filter((name) => typeof (prefs.equivalences || {})[name] === 'boolean')
						.map((name) => [name, prefs.equivalences[name]])
				)
			),
			keyboard: KEYBOARD_POSITIONS.includes(prefs.keyboard)
				? prefs.keyboard
				: DEFAULT_KEYBOARD_POSITION,
			sound: SOUND_THEMES.includes(prefs.sound) ? prefs.sound : DEFAULT_SOUND,
			errorSound: prefs.errorSound === true,
			hideStats: prefs.hideStats === true,
			// The key just pressed, lit on the board until shortly after its release.
			hit: null,
			hitTimer: null,
			// The physical keys held now, so a key lit late is put out on release.
			held: new Set(),
			// The layout the app's driver types ('' for the system's), or null
			// outside the app; the page reads the driver's text when it trains it.
			hostLayout: null,
			// The name of the layout whose keys could not be loaded.
			unavailable: null,
			// The board redraw waiting for the next frame (scheduleBoard).
			boardPending: false,
			boardStroke: null,
			announcedAt: -Infinity,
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
			generation: 0,
			// The field takes the keyboard even from a control: a button or Enter
			// asked for a new text while it was disabled. On open it asks nothing.
			focusWanted: false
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
				native: state.native,
				equivalences: state.equivalences,
				keyboard: state.keyboard,
				sound: state.sound,
				errorSound: state.errorSound,
				hideStats: state.hideStats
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
			drawNative();
			for (const [name, id] of Object.entries(EQUIVALENCE_FIELDS))
				$(id).checked = state.equivalences[name];
			$('tr-keyboard-position').replaceChildren(
				...KEYBOARD_POSITIONS.map((place) =>
					option(place, t(`${PREFIX}keyboard_position.${place}`))
				)
			);
			$('tr-keyboard-position').value = state.keyboard;
			$('tr-sound').replaceChildren(
				...SOUND_THEMES.map((theme) => option(theme, t(`${PREFIX}sound.${theme}`)))
			);
			$('tr-sound').value = state.sound;
			$('tr-error-sound').checked = state.errorSound;
			$('tr-hide-stats').checked = state.hideStats;
			root.dataset.keyboard = state.keyboard;
			root.dataset.stats = state.hideStats ? 'hidden' : 'shown';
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
			if (!fingers.includes(state.finger))
				state.finger = fingers.includes('li') ? 'li' : fingers[0];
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

		// ----- Input -----

		/**
		 * Whether the page takes the text the system types rather than reading
		 * the keys through the layout: the visitor's « my system already uses
		 * this layout », or the app's window training the layout its driver
		 * types, where the driver's own text (its hotstrings, the repeat key)
		 * is what reaches the field and the keys would be read twice.
		 */
		function readsText() {
			return state.native || drivenByHost();
		}

		/** Whether the app's driver types the trained layout. */
		function drivenByHost() {
			return Boolean(state.hostLayout) && state.hostLayout === state.layoutId;
		}

		/** The system toggle: checked and locked, with its reason, while the driver types. */
		function drawNative() {
			const forced = drivenByHost();
			$('tr-native').checked = readsText();
			$('tr-native').disabled = forced;
			$('tr-native-note').hidden = !forced;
		}

		// ----- Layout -----

		/** The site's look, unless the accessibility menu asked for high contrast. */
		function boardLook() {
			return document.documentElement.dataset.a11yContrast === 'high'
				? BOARD_LOOKS.highContrast
				: BOARD_LOOKS.default;
		}

		// The accessibility menu changes the root's data-a11y-contrast at once.
		new MutationObserver(() => {
			if (state.board) state.board.update({ look: boardLook() });
		}).observe(document.documentElement, {
			attributes: true,
			attributeFilter: ['data-a11y-contrast']
		});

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

		/**
		 * Trains with another layout, once its keys are loaded (on the site most
		 * of the library is names until one is chosen: library_layouts.js).
		 */
		async function choose(id) {
			const layout = findLayout(id);
			if (!layout) throw new Error(`typing trainer: no layout ${id}`);
			state.layoutId = id;
			state.unavailable = null;
			if (!LIBRARY.isWhole(layout)) {
				select.value = id;
				setReady(false);
				try {
					await LIBRARY.complete(layout);
				} catch (error) {
					console.error(error);
					if (state.layoutId !== id) return;
					// Back to the layout trained before, with a new text.
					state.layoutId = state.layout.trainId || state.layout.id;
					state.unavailable = layout.name;
					trainWith(state.layout);
					return;
				}
				if (state.layoutId !== id) return;
			}
			trainWith(layout);
		}

		/** Trains with a whole layout, the one state.layoutId names. */
		function trainWith(layout) {
			state.layout = layout;
			state.strokes = KEYS.strokeIndex(layout, TYPIST);
			state.input = KEYS.emulatedInput(layout, TYPIST);
			select.value = state.layoutId;
			fillFingers();
			drawNative();
			const geometry = boardOf(layout);
			state.boardStroke = null;
			const config = {
				model: BOARD.keyvizModel(layout),
				geometry,
				look: boardLook(),
				options: { name: layout.name, labels: keyvizLabels(), ...boardDrawing() }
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
			$('tr-results').removeAttribute('aria-labelledby');
			$('tr-source').hidden = true;
			setReady(false);
			const allowed = DRILLS.allowedKeys(state.drill, {
				geometry: DATA.geometry,
				fingering: fingeringOf(state.layout),
				finger: state.finger
			});
			const typable = KEYS.typableBy(state.strokes, allowed || undefined, (char) =>
				SESSION.accepted(char, state.equivalences)
			);
			let text;
			try {
				if (state.drill === DRILLS.TEXT_DRILL) {
					const corpus = texts.find((item) => item.id === state.textId);
					if (!corpus) throw Object.assign(new Error('no text'), { code: 'corpus_has_no_text' });
					const source = await FILES.builtinText(corpus);
					// Another drill was picked while the text loaded: name no source.
					if (generation !== state.generation) return;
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
			showError(
				state.unavailable && t('layout_analysis.layouts.unavailable', { name: state.unavailable })
			);
			start(text);
		}

		function start(text) {
			stopTicking();
			state.input.reset();
			state.session = SESSION.create(text, { mode: state.mode, equivalences: state.equivalences });
			$('tr-results').replaceChildren();
			$('tr-results').removeAttribute('aria-labelledby');
			drawText();
			if (!calm())
				$('tr-text').animate(
					[
						{ opacity: 0, transform: 'translateY(6px)' },
						{ opacity: 1, transform: 'none' }
					],
					{ duration: 220, easing: 'ease-out' }
				);
			drawStats();
			setReady(true);
		}

		function setReady(ready) {
			field.disabled = !ready;
			field.dataset.trainState = ready ? 'ready' : 'loading';
			field.setAttribute('aria-busy', String(!ready));
			if (ready) focusField();
		}

		/** The document the visitor opened: the site's page that frames this one, else this one. */
		function hostDocument() {
			return window.frameElement ? window.frameElement.ownerDocument : document;
		}

		/** Whether nobody took the focus: no control here holds it, nor one of the framing page. */
		function focusIsFree() {
			const unclaimed = (doc, own) =>
				!doc.activeElement || [doc.body, own].includes(doc.activeElement);
			return unclaimed(document, field) && unclaimed(hostDocument(), window.frameElement ?? field);
		}

		/**
		 * Puts the keyboard in the typing field, so typing starts at once
		 * (maintainer, 2026-12-21): once the page is loaded (2026-12-22), when
		 * the window comes back to the front, and after a new text asked for by
		 * a button or Enter. A control the visitor is using keeps the focus.
		 */
		function focusField() {
			if (field.disabled) return;
			const host = hostDocument();
			if (host.readyState !== 'complete') {
				host.defaultView.addEventListener('load', focusField, { once: true });
				return;
			}
			if (state.focusWanted || focusIsFree()) field.focus();
			state.focusWanted = false;
		}

		function stopTicking() {
			if (state.ticking) clearInterval(state.ticking);
			state.ticking = null;
		}

		// ----- Drawing -----

		/** The next stroke to press: the second one once a dead key waits. */
		function nextStroke(expected) {
			if (expected === null) return null;
			const typed = SESSION.accepted(expected, state.equivalences).find((char) =>
				state.strokes.has(char)
			);
			if (typed === undefined) return null;
			const strokes = state.strokes.get(typed);
			const waiting = !readsText() && state.input.pending() !== null;
			return waiting && strokes.length > 1 ? strokes[1] : strokes[0];
		}

		function drawText() {
			const node = $('tr-text');
			const [done, wrong, current] = node.children;
			if (node.lastChild === current) node.append(document.createTextNode(''));
			const rest = node.lastChild;
			const snap = state.session ? state.session.snapshot() : null;
			if (!snap) {
				for (const part of [done, wrong, current, rest]) part.textContent = '';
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
			scheduleBoard(stroke);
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

		/**
		 * Redraws the board's marks after the text has painted: the typed
		 * character never waits for the keyboard drawing, and a burst of keys is
		 * one redraw (the latest stroke).
		 */
		function scheduleBoard(stroke) {
			state.boardStroke = stroke;
			if (state.boardPending || !state.board) return;
			state.boardPending = true;
			requestAnimationFrame(() =>
				setTimeout(() => {
					state.boardPending = false;
					state.board.update({ options: boardDrawing() });
				}, 0)
			);
		}

		function boardIds() {
			return new Set(boardOf(state.layout).keys.map((key) => key.id));
		}

		/** The board's layer, dead key and marks for the next stroke. */
		function boardDrawing() {
			return BOARD.drawing({
				stroke: state.boardStroke,
				pending: readsText() || !state.input ? null : state.input.pending(),
				name: state.layout.name,
				ids: boardIds(),
				hit: state.hit
			});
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
			const title = document.createElement('h3');
			title.id = 'tr-results-title';
			title.textContent = t(`${PREFIX}results_title`);
			const summary = document.createElement('p');
			summary.className = 'tr-summary';
			const values = {
				wpm: Math.round(measure.wpm),
				raw: Math.round(measure.raw),
				accuracy: Math.round(measure.accuracy),
				time: Math.round(measure.elapsedMs / 1000)
			};
			summary.textContent = t(`${PREFIX}result`, values);
			node.replaceChildren(title, summary);
			node.setAttribute('aria-labelledby', title.id);
			if (measure.errors === 0) {
				const perfect = document.createElement('p');
				perfect.className = 'tr-perfect';
				perfect.textContent = t(`${PREFIX}result_perfect`);
				node.append(perfect);
				celebrate();
			}
			countUp(summary, values);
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

		/**
		 * Counts the result line's numbers up to their values; the status line
		 * already holds the final sentence, so a screen reader hears it once.
		 */
		function countUp(line, values) {
			if (calm()) return;
			const final = line.textContent;
			const startAt = performance.now();
			const frame = (now) => {
				const share = Math.min(1, (now - startAt) / COUNT_UP_MS);
				if (share >= 1 || !line.isConnected) {
					line.textContent = final;
					return;
				}
				const eased = 1 - (1 - share) ** 3;
				const shown = Object.fromEntries(
					Object.entries(values).map(([name, value]) => [name, Math.round(value * eased)])
				);
				line.textContent = t(`${PREFIX}result`, shown);
				requestAnimationFrame(frame);
			};
			requestAnimationFrame(frame);
		}

		/** Confetti on a canvas over the page, for a text typed without error. */
		function celebrate() {
			if (calm()) return;
			const canvas = root.querySelector('.tr-confetti');
			const context = canvas.getContext('2d');
			if (!context) return;
			const ratio = window.devicePixelRatio || 1;
			canvas.width = innerWidth * ratio;
			canvas.height = innerHeight * ratio;
			canvas.hidden = false;
			const style = getComputedStyle(root);
			const colours = [
				'--theme-accent',
				'--theme-good-text',
				'--theme-chart-cat-3',
				'--theme-chart-cat-5'
			]
				.map((name) => style.getPropertyValue(name).trim())
				.filter(Boolean);
			const pieces = Array.from({ length: CONFETTI_PIECES }, () => ({
				x: innerWidth / 2,
				y: innerHeight / 3,
				vx: (Math.random() - 0.5) * 12,
				vy: -Math.random() * 10 - 4,
				size: 4 + Math.random() * 5,
				turn: Math.random() * Math.PI,
				colour: colours[Math.floor(Math.random() * colours.length)]
			}));
			const startAt = performance.now();
			const frame = (now) => {
				const age = now - startAt;
				context.setTransform(ratio, 0, 0, ratio, 0, 0);
				context.clearRect(0, 0, innerWidth, innerHeight);
				if (age > CONFETTI_MS) {
					canvas.hidden = true;
					return;
				}
				context.globalAlpha = 1 - age / CONFETTI_MS;
				for (const piece of pieces) {
					piece.vy += 0.35;
					piece.x += piece.vx;
					piece.y += piece.vy;
					piece.turn += 0.2;
					context.fillStyle = piece.colour;
					context.save();
					context.translate(piece.x, piece.y);
					context.rotate(piece.turn);
					context.fillRect(-piece.size / 2, -piece.size / 4, piece.size, piece.size / 2);
					context.restore();
				}
				requestAnimationFrame(frame);
			};
			requestAnimationFrame(frame);
		}

		/** Marks a wrong key: a short shake of the next character, and its sentence. */
		function flash(expected) {
			const node = $('tr-text');
			node.classList.remove('tr-flash');
			// Reading the layout restarts the colour animation when the class comes back.
			void node.offsetWidth;
			node.classList.add('tr-flash');
			if (!calm())
				node
					.querySelector('mark')
					.animate(
						[
							{ transform: 'translateX(0)' },
							{ transform: 'translateX(-3px)' },
							{ transform: 'translateX(3px)' },
							{ transform: 'translateX(0)' }
						],
						{ duration: 160, easing: 'ease-in-out' }
					);
			const now = performance.now();
			if (now - state.announcedAt >= ANNOUNCE_GAP_MS) {
				state.announcedAt = now;
				$('tr-announce').textContent = t(`${PREFIX}announce.error`, { char: charName(expected) });
			}
		}

		/** Lights the key just pressed on the board, right or wrong, and sounds it. */
		function hit(code, right) {
			clearTimeout(state.hitTimer);
			state.hit = code ? { code, right } : null;
			if (state.sound !== 'off' && (right || !state.errorSound)) SOUND.play(state.sound, false);
			if (!right && state.errorSound)
				SOUND.play(state.sound === 'off' ? 'soft' : state.sound, true);
		}

		/** Puts the pressed key out shortly after its release. */
		function release() {
			clearTimeout(state.hitTimer);
			state.hitTimer = setTimeout(() => {
				state.hit = null;
				if (state.session) drawNext(state.session.snapshot());
			}, HIT_HOLD_MS);
		}

		// ----- Typing -----

		/**
		 * A wrong character is said once REPLACE_MS passed without a driver's
		 * Backspace taking it back: the repeat key and a hotstring type a
		 * character the text does not hold and replace it at once.
		 */
		function sayWrong(session, result, code) {
			setTimeout(() => {
				if (state.session !== session || !session.standing(result.serial)) return;
				hit(code, false);
				flash(result.expected);
				if (code && !state.held.has(code)) release();
				drawNext(session.snapshot());
			}, SESSION.REPLACE_MS);
		}

		function typeChars(text, code) {
			for (const char of text) {
				if (!state.session || state.session.snapshot().finished) return;
				const session = state.session;
				const result = session.type(char, performance.now());
				if (session.standing(result.serial)) sayWrong(session, result, code);
				else hit(code, true);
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

		/** Backspace, the visitor's or a driver's (the session tells them apart). */
		function erase(repeat) {
			if (state.session && state.session.erase(performance.now(), { repeat })) {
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
				if (finished) {
					state.focusWanted = true;
					newExercise();
				}
				return;
			}
			if (event.code === 'AltRight') state.altRight = true;
			if (MODIFIER_CODES.has(event.code)) {
				// Right Alt opens no browser menu while it is AltGr here.
				if (event.code === 'AltRight' || event.code === 'AltLeft') event.preventDefault();
				return;
			}
			if (event.code === 'Backspace' && readsText()) {
				event.preventDefault();
				erase(event.repeat);
				return;
			}
			// The system's own text arrives as beforeinput; so does a driver's
			// text sent without a physical key (Windows sends it as a packet).
			if (readsText() || !event.code || event.code === 'Unidentified') return;
			event.preventDefault();
			if (finished) return;
			const result = state.input.press({
				code: event.code,
				shift: event.shiftKey,
				altgr: state.altRight || event.altKey || event.getModifierState('AltGraph'),
				caps: event.getModifierState('CapsLock')
			});
			if (result.kind === 'erase') erase(event.repeat);
			else if (result.kind === 'text') typeChars(result.text, event.code);
			else if (result.kind === 'wait') drawText();
		});
		field.addEventListener('keyup', (event) => {
			state.held.delete(event.code);
			if (event.code === 'AltRight') state.altRight = false;
			if (state.hit && state.hit.code === event.code) release();
		});
		field.addEventListener('blur', () => {
			state.altRight = false;
			state.held.clear();
		});
		// The system's text (« my system already uses this layout », or the
		// app's driver typing the trained layout, its hotstrings included);
		// nothing stays in the field. The physical key of the system's text, for
		// the board to light it up; none for a driver's text without a key.
		let lastCode = null;
		field.addEventListener('keydown', (event) => {
			lastCode = event.code === 'Unidentified' ? '' : event.code;
			if (lastCode) state.held.add(lastCode);
		});
		// The text a system or a driver inserts: typed, or pasted (the Linux
		// driver pastes the text it cannot type).
		const TEXT_INPUTS = new Set(['insertText', 'insertFromPaste', 'insertReplacementText']);
		field.addEventListener('beforeinput', (event) => {
			if (event.inputType === 'insertCompositionText') return;
			event.preventDefault();
			if (!TEXT_INPUTS.has(event.inputType) || !event.data) return;
			if (readsText() || !lastCode) typeChars(event.data, lastCode || null);
		});
		field.addEventListener('compositionend', (event) => {
			field.value = '';
			if (readsText() && event.data) typeChars(event.data, lastCode || null);
		});

		// ----- Settings -----

		select.addEventListener('change', () => choose(select.value));
		// The list is about to be used: the layouts load while it is read.
		select.addEventListener('focus', LIBRARY.prepare);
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
			if (drivenByHost()) throw new Error('typing trainer: the driver types this layout');
			state.native = $('tr-native').checked;
			savePrefs();
			if (state.session) start(state.session.snapshot().text);
		});
		for (const [name, id] of Object.entries(EQUIVALENCE_FIELDS))
			$(id).addEventListener('change', () => {
				state.equivalences = SESSION.equivalences({ ...state.equivalences, [name]: $(id).checked });
				savePrefs();
				newExercise();
			});
		$('tr-keyboard-position').addEventListener('change', () => {
			state.keyboard = $('tr-keyboard-position').value;
			root.dataset.keyboard = state.keyboard;
			savePrefs();
		});
		$('tr-sound').addEventListener('change', () => {
			state.sound = $('tr-sound').value;
			savePrefs();
			// The choice is heard at once (the change is the gesture audio needs).
			if (state.sound !== 'off') SOUND.play(state.sound, false);
		});
		$('tr-error-sound').addEventListener('change', () => {
			state.errorSound = $('tr-error-sound').checked;
			savePrefs();
		});
		$('tr-hide-stats').addEventListener('change', () => {
			state.hideStats = $('tr-hide-stats').checked;
			root.dataset.stats = state.hideStats ? 'hidden' : 'shown';
			savePrefs();
		});
		$('tr-restart').addEventListener('click', () => {
			// start() makes the field ready again, which focuses it.
			state.focusWanted = true;
			if (state.session) start(state.session.snapshot().text);
		});
		$('tr-new').addEventListener('click', () => {
			// The field is disabled until the new text is ready, which focuses it.
			state.focusWanted = true;
			newExercise();
		});
		// The window back in front (the app's tray row or shortcut raises it):
		// the keyboard goes back to the field unless a control holds it.
		window.addEventListener('focus', () => {
			if (state.session) focusField();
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
				analysis: window.LAYOUT_ANALYSIS
			};
		}

		// The readers come while the page is idle; the formats they read narrow the picker.
		// A host that inlines the page loads nothing later: there the import is off, said why.
		if (!PAGE_BASE) {
			const picker = $('tr-import-file');
			picker.disabled = true;
			picker.closest('label').setAttribute('aria-disabled', 'true');
			picker.closest('label').title = t(`${PREFIX}import_unavailable`);
		}
		const readers = new Promise((resolve) =>
			(window.requestIdleCallback || setTimeout)(() =>
				resolve(PAGE_BASE ? loadScripts(IMPORT_SCRIPTS) : Promise.reject(new Error('inlined')))
			)
		).then(() => {
			$('tr-import-file').accept = window.LAYOUT_FORMATS.EXTENSIONS.map((ext) => `.${ext}`).join(
				','
			);
		});
		$('tr-import-file').addEventListener('change', async () => {
			const file = $('tr-import-file').files[0];
			$('tr-import-file').value = '';
			if (!file) return;
			let layout;
			try {
				await readers;
				const FORMATS = window.LAYOUT_FORMATS;
				const bytes = new Uint8Array(await file.arrayBuffer());
				const result = FORMATS.readBytes(file.name, bytes, readerTools());
				layout = window.LAYOUT_ANALYSIS.layoutFromRows(
					Object.assign({}, result.layout, { origin: 'user', source: file.name })
				);
			} catch (error) {
				if (!window.LAYOUT_FORMATS) throw error;
				const refusal = window.LAYOUT_FORMATS.refusalMessage(error);
				showError(t(refusal.key, refusal.values));
				return;
			}
			layout.trainId = `${IMPORT_PREFIX}${state.imported.length + 1}`;
			state.imported.push(layout);
			fillLayouts();
			choose(layout.trainId);
		});

		// A host without the readers (an inlined app window) lists no editor layouts.
		readers.catch(() => {});
		FILES.onEditorLayouts(async (layouts) => {
			const list = Array.isArray(layouts) ? layouts : [];
			if (list.length && !PAGE_BASE) return;
			if (list.length) await readers;
			state.editor = list.map((entry) => {
				const layout = window.LAYOUT_ANALYSIS.layoutFromRows(entry);
				layout.trainId = `${EDITOR_PREFIX}${layout.id}`;
				return layout;
			});
			const kept = findLayout(state.layoutId);
			fillLayouts();
			if (!kept && state.layout) choose(DEFAULT_LAYOUT);
		});

		// ----- Start -----

		// Drawn with until the layout asked for is whole.
		const first = findLayout(state.layoutId);
		state.layout = LIBRARY.isWhole(first) ? first : byId.get(DEFAULT_LAYOUT);
		applyStrings();
		document.addEventListener('i18n:applied', applyStrings);
		if (!hosted()) {
			choose(state.layoutId);
			return { choose };
		}
		// In the app's window the host sends the layout in use and the corpus
		// loaders (initData) once it hears ready; the first text waits for them.
		const post = makeHostBridge(BRIDGE);
		listenToHost(post, (data) => {
			const wanted = typeof data.layout === 'string' ? data.layout : '';
			state.hostLayout = wanted;
			choose(byId.has(wanted) ? wanted : state.layoutId);
		});
		post('ready');
		return { choose };
	}

	/** Whether an app window hosts the page (a host bridge is there). */
	function hosted() {
		return Boolean(
			(window.chrome && window.chrome.webview) ||
				(window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[BRIDGE])
		);
	}

	/**
	 * The app's side of the corpora: the host reads a built-in corpus's tables
	 * and runs them in the page, and downloads a text once into its cache (the
	 * messages and answers of the Lab's Studio window, which the hosts already
	 * serve). corpus_files.js prefers these loaders when they are set.
	 * @param {function(object|string): void} post - The page's bridge.
	 * @param {function(object): void} onInit - Called once with the host's data.
	 */
	function listenToHost(post, onInit) {
		let next = 0;
		const waiting = new Map();
		const request = (action, extra) =>
			new Promise((resolve, reject) => {
				const id = ++next;
				waiting.set(id, { resolve, reject });
				post(Object.assign({ action, request: id }, extra));
			});
		const settle = (answer) => {
			const entry = answer && waiting.get(answer.request);
			if (!entry) return;
			waiting.delete(answer.request);
			if (answer.ok) entry.resolve(answer);
			else
				entry.reject(
					Object.assign(new Error(answer.code || 'host refused'), {
						code: 'corpus_text_unavailable'
					})
				);
		};
		window.studioCorpus = settle;
		window.studioCorpusText = settle;
		let started = false;
		window.initData = (data) => {
			const host = (window.LAYOUT_ANALYSIS_HOST = window.LAYOUT_ANALYSIS_HOST || {});
			host.loadCorpus = (id) =>
				request('studio_corpus', { id: String(id) }).then(() => {
					if (!window.LAYOUT_ANALYSIS_CORPORA || !window.LAYOUT_ANALYSIS_CORPORA[id])
						throw Object.assign(
							new Error(`typing trainer: the host ran no tables for the corpus ${id}`),
							{ code: 'corpus_tables_unavailable' }
						);
				});
			if (data && data.corpus_text === true)
				host.loadCorpusText = async (corpus) => {
					const answer = await request('studio_corpus_text', {
						path: corpus.text.path,
						sha256: corpus.text.sha256,
						bytes: corpus.text.bytes
					});
					const binary = atob(answer.data);
					const bytes = Uint8Array.from(binary, (char) => char.charCodeAt(0));
					// The host's cache is checked against the corpus register's pin.
					if (bytes.length !== corpus.text.bytes || !crypto.subtle)
						throw Object.assign(new Error('corpus text size'), { code: 'corpus_text_unavailable' });
					const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));
					const hex = Array.from(digest, (byte) => byte.toString(16).padStart(2, '0')).join('');
					if (hex !== corpus.text.sha256)
						throw Object.assign(new Error('corpus text digest'), {
							code: 'corpus_text_unavailable'
						});
					return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
				};
			if (started) return;
			started = true;
			onInit(data || {});
		};
	}

	const params = new URLSearchParams(location.search);
	const lang = params.get('lang');
	if (lang && /^[a-z]{2}$/.test(lang)) window._i18n_locale = lang;
	// The scripts are deferred: the document is parsed when this runs.
	mount(document.getElementById('typing-trainer'));
})();
