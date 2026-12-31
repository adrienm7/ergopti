// tools/codegen/layouts/codegen-layout-analysis-data-js.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Data Codegen
 * DESCRIPTION:
 * Generates `@ergopti/analyzer _generated/analysis_data.js`, every
 * datum the layout analysis engine reads, from:
 *   - @ergopti/analyzer catalog/common/analysis_model.json (fingers, keyboards…);
 *   - @ergopti/analyzer catalog/common/score_weights.json (default weights,
 *     the penalty metrics' floors and the graded costs);
 *   - @ergopti/analyzer catalog/common/layout_library.json (alphabetic blocks
 *     and whole layouts);
 *   - @ergopti/analyzer catalog/common/sources.json (the « i » references);
 *   - @ergopti/analyzer catalog/common/corpora.json and the corpus register.json
 *     (the built-in corpora and the license of every corpus text);
 *   - @ergopti/analyzer catalog/common/analyser_models.json (the constants of the
 *     scorers that reproduce other analyzers, analyser_scores.js);
 *   - common/layouts/data/keycodes/physical_keys.json (key geometry);
 *   - common/layouts/data/keycodes/keyboard_forms.json (the JIS and ABNT boards);
 *   - the registry layouts and the reference QWERTY and AZERTY, read through
 *     the layout composer model (tools/lib/layouts/layout-composer.cjs).
 *
 * FEATURES & RATIONALE:
 * 1. Classic script: `common/ui/*` pages load plain `<script src>` tags and
 *    the hosts inline them, so the data is a top-level const, not a fetch.
 * 2. One library for the site and the app: registry layouts keep all their
 *    layers and dead keys; an alphabetic block of the library JSON gets the US
 *    number row and the US Shift pairs, the convention of its source; a whole
 *    layout of the library JSON (KLA's) is taken as it is, and its
 *    « dead_keys » (a character of its rows → a standard accent) become dead
 *    keys that compose as the Studio's importers compose them
 *    (layout_formats.js composeAccent).
 * 3. Deterministic: no timestamp, keys in a fixed order.
 * ==============================================================================
 */

'use strict';

const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const { REPO_ROOT, shared, sharedRel } = require('../../lib/paths.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { publicUrl } = require('../../build/build-site-static.cjs');
const { derived } = require('../../lib/host/derived-cache.cjs');
const KeyboardForms = require('../../lib/layouts/keyboard-forms.cjs');
const { TABLE_READER, tableText } = require('../../lib/layouts/analysis/corpus-table-pack.cjs');
const { TREE_READER, treeText } = require('../../lib/layouts/analysis/corpus-tree-pack.cjs');
const { loadComposer, REGISTRY_DIR } = require('../../lib/layouts/layout-composer.cjs');
const { parse: parseToml } = require('smol-toml');

const OUT_PATH = repoPaths.abs('analyzer', '_generated', 'analysis_data.js');
/** Beside it, the scan codes alone. */
const SCANCODES_FILE = 'scancodes.js';
const MODEL_PATH = repoPaths.abs('analyzer', 'catalog', 'common', 'analysis_model.json');
const WEIGHTS_PATH = repoPaths.abs('analyzer', 'catalog', 'common', 'score_weights.json');
const LIBRARY_PATH = repoPaths.abs('analyzer', 'catalog', 'common', 'layout_library.json');
const CORPORA_PATH = repoPaths.abs('analyzer', 'catalog', 'common', 'corpora.json');
// The license register of every text of the corpus folder (manifest/paths.json corpus).
const CORPUS_DIR = repoPaths.abs('corpus');
const CORPUS_REGISTER_REL = repoPaths.rel('corpus.common', 'register.json');
// The analyzer package (manifest/paths.json), named in the generated banners.
const ANALYZER_REL = repoPaths.rel('analyzer');
const CORPUS_REGISTER_PATH = repoPaths.abs('corpus.common', 'register.json');
const SHIP_STATUS = 'ship';
const REGISTER_STATUSES = ['ship', 'hold', 'refused'];
// The folders of the corpus the register covers: each language's texts and word
// frequency lists, and the code texts beside the register.
const CORPUS_FOLDERS = [repoPaths.abs('corpus.languages'), repoPaths.abs('corpus.common', 'code')];
const CORPUS_FORMATS = ['text', 'word_frequencies', 'tsv', 'count_table'];
// What sort of text a corpus is (corpora.json kind): the Comparer's corpus
// picker groups by it, prose apart from word lists and code.
const CORPUS_KINDS = ['literature', 'encyclopedia', 'news', 'sentences', 'words', 'code'];
// The language of a code corpus: no natural language.
const CODE_LANGUAGE = 'code';
// How a count table was counted: as running text, or by the word-list rule.
const COUNTED_AS = ['text', 'word_list'];
// The count-table file (frequency/<source>/<id>.json of the corpus) a large corpus
// ships instead of its text: tools/build/import-count-tables.cjs writes it.
const COUNT_TABLE_FORMAT = 'ergopti-count-table';
// Version 2 adds the word table (words): its most frequent words.
const COUNT_TABLE_VERSION = 2;
// The most words a count table's word table keeps: the engine's WORD_TABLE_SIZE
// (tools/test/test-corpus-count-tables.cjs checks they agree).
const COUNT_TABLE_MAX_WORDS = 1000;
// A word of a word table, as the engine's countWords keeps it: two or more
// letters or combining marks, folded to lower case.
const COUNT_TABLE_WORD = /^[\p{L}\p{M}]{2,}$/u;
// The i18n key family of a corpus's localized name (corpora.json title_key).
const CORPUS_TITLE_KEY_PREFIX = 'layout_analysis.corpus.name.';
const CREDITS_PATH = repoPaths.abs('analyzer', 'catalog', 'common', 'layout_credits.json');
const INFO_SOURCES_PATH = repoPaths.abs('analyzer', 'catalog', 'common', 'sources.json');
// The repository and the host a repository document is linked on (one source each).
const REPOSITORY_DEFAULTS_PATH = shared('updater', 'data', 'defaults.json');
const LAYOUT_DEFAULTS_PATH = shared('layouts', 'data', 'defaults.json');
const IDENTIFIERS_PATH = shared('core', 'text', 'data', 'identifiers.json');
const BOARDS_PATH = repoPaths.abs('analyzer', 'catalog', 'common', 'board_geometries.json');
// The values the « i » popovers explain besides the metrics.
const INFO_VALUES = ['ideal_finger_load', 'shortcut_letters', 'weights', 'fingering'];
// The ideal finger load per hand, pinky to index (maintainer 2026-11-14).
const HAND_FINGERS = [
	['lp', 'lr', 'lm', 'li'],
	['rp', 'rr', 'rm', 'ri']
];
const HAND_SHARE = 50;
const MAX_PINKY_SHARE = 8;
const ANALYSERS_PATH = repoPaths.abs('analyzer', 'catalog', 'common', 'analyser_models.json');
// keycraft's reference layouts, written by tools/build/import-keycraft-layouts.cjs.
const KEYCRAFT_REFERENCE_PATH = repoPaths.abs(
	'analyzer',
	'catalog',
	'common',
	'keycraft_reference.json'
);
// The text patterns the Windows antivirus-surface gate refuses in the shipped
// bundle (tools/ci/security/windows-exe-av-surface.cjs reads the same file).
const AV_POLICY_PATH = path.join(REPO_ROOT, 'tools', 'ci', 'security/windows-exe-av-surface.json');
// The Windows suite's shared-purity scanner, which refuses OS calls such as
// `hs.` in common JS; its pattern list is read from the test itself.
// Floor: a parse that lost the list must not read as « nothing forbidden ».
const MIN_PURITY_PATTERNS = 5;
const PURITY_TEST_PATH = path.join(
	REPO_ROOT,
	'apps',
	'ergoptia',
	'src',
	'windows',
	'tests',
	'meta',
	'platform',
	'system',
	'test_port_adapter_coverage.ahk'
);
const CORPUS_OUT_DIR = repoPaths.abs('analyzer', '_generated');
const ENGINE_PATH = repoPaths.abs('analyzer', 'src', 'common', 'analysis_engine.js');
const FORMATS_PATH = repoPaths.abs('analyzer', 'src', 'common', 'layout_formats.js');
const ANALYSER_SCORES_PATH = repoPaths.abs('analyzer', 'src', 'common', 'analyser_scores.js');
// The text rule of a corpus file, shared with the page that types a built-in
// corpus with the user's Ergopti+ shortcuts (sourceText).
const SHORTCUT_TYPING_PATH = repoPaths.abs(
	'analyzer',
	'src',
	'common',
	'shortcut_typing',
	'shortcut_typing.js'
);
const PHYSICAL_KEYS_PATH = shared('layouts', 'data', 'keycodes', 'physical_keys.json');
const SOURCES = [
	`${ANALYZER_REL}/catalog/common/analysis_model.json`,
	`${ANALYZER_REL}/catalog/common/score_weights.json`,
	`${ANALYZER_REL}/catalog/common/layout_library.json`,
	`${ANALYZER_REL}/catalog/common/corpora.json`,
	`${ANALYZER_REL}/catalog/common/layout_credits.json`,
	`${ANALYZER_REL}/catalog/common/sources.json`,
	`${ANALYZER_REL}/catalog/common/board_geometries.json`,
	CORPUS_REGISTER_REL,
	`${ANALYZER_REL}/catalog/common/analyser_models.json`,
	`${ANALYZER_REL}/catalog/common/keycraft_reference.json`,
	`${ANALYZER_REL}/src/common/analyser_scores.js (textTables, referenceTables)`,
	'layouts/data/keycodes/physical_keys.json',
	'layouts/data/keycodes/keyboard_forms.json',
	'the layout registry (through layout_composer)'
];

// The Shift character of an unshifted US symbol, the convention of the
// alphabetic blocks the library imports.
const US_SHIFT = {
	',': '<',
	'.': '>',
	'/': '?',
	';': ':',
	"'": '"',
	'[': '{',
	']': '}',
	'\\': '|',
	'-': '_',
	'=': '+',
	'`': '~'
};
const NUMBER_ROW = [
	'Backquote',
	'Digit1',
	'Digit2',
	'Digit3',
	'Digit4',
	'Digit5',
	'Digit6',
	'Digit7',
	'Digit8',
	'Digit9',
	'Digit0',
	'Minus',
	'Equal'
];
// The keys an alphabetic block leaves to QWERTY, in the order the characters
// it displaced take their free cells.
const OUTER_KEYS = ['Quote', 'BracketLeft', 'BracketRight', 'Backslash', 'IntlBackslash'];
const REGISTRY_ORIGIN = 'registry';
const REFERENCE_ORIGIN = 'reference';
const LIBRARY_ORIGIN = 'library';
// The levels of a whole layout's row: base, Shift, AltGr, Shift+AltGr (an
// entry may declare more: its « levels »).
const LIBRARY_LEVELS = 4;

// ======================
// ======= 1/ Keys ======
// ======================

/**
 * The keys the row-staggered keyboards finger: the standard fingering's, then
 * the keys a JIS or ABNT keyboard adds (its extra_fingers).
 * @param {object} model - analysis_model.json.
 * @returns {string[]}
 */
function fingeredCodes(model) {
	const codes = new Set(Object.keys(model.fingerings.standard));
	for (const spec of Object.values(model.keyboards))
		for (const code of Object.keys(spec.extra_fingers || {})) codes.add(code);
	return [...codes];
}

/**
 * The geometry of each finger-assigned key on the ISO and ANSI boards, and on
 * the JIS and ABNT boards a keyboard measures on (keyboard_forms.json); a
 * two-row key by its lower part.
 * @param {object} model - analysis_model.json.
 * @returns {object} code → {iso: {row, col, width}, ansi: {...}, jis: {...}, abnt: {...}}.
 * @throws {Error} When a key has no geometry, or a keyboard names an unknown board.
 */
function buildGeometry(model) {
	const registry = JSON.parse(fs.readFileSync(PHYSICAL_KEYS_PATH, 'utf8'));
	const forms = KeyboardForms.readForms(registry);
	const measured = ['iso', 'ansi'];
	for (const [id, spec] of Object.entries(model.keyboards)) {
		if (!spec.geometry || ['iso', 'ansi', 'ortho'].includes(spec.geometry)) continue;
		if (!forms[spec.geometry]) throw new Error(`keyboard ${id}: no board ${spec.geometry}`);
		if (!measured.includes(spec.geometry)) measured.push(spec.geometry);
	}
	const out = {};
	for (const code of fingeredCodes(model)) {
		const record = registry.keys[code];
		if (!record || !record.geometry)
			throw new Error(`${code} has no geometry in physical_keys.json`);
		out[code] = {};
		for (const form of measured) {
			const g = KeyboardForms.geometryOn(registry, forms, code, form);
			if (!g) continue;
			// A two-row key (ISO Enter) is pressed on its lower part, level with
			// the home row the pinky reaches it from.
			out[code][form] =
				g.height === 2 && g.bottom_col !== undefined
					? { row: g.row + 1, col: g.bottom_col, width: g.bottom_width }
					: { row: g.row, col: g.col, width: g.width };
		}
	}
	return out;
}

/**
 * The physical key of each Windows scan code (KLC files number keys by it),
 * for the keys the engine measures.
 * @param {object} model - analysis_model.json.
 * @returns {object} lower-case hex scan code → KeyboardEvent.code.
 */
function buildScancodes(model) {
	const physical = JSON.parse(fs.readFileSync(PHYSICAL_KEYS_PATH, 'utf8')).keys;
	const out = {};
	for (const code of fingeredCodes(model)) {
		const match = /^SC([0-9A-F]{3})$/.exec(physical[code].ahk);
		if (!match) throw new Error(`${code} has no scan code in physical_keys.json`);
		out[parseInt(match[1], 16).toString(16).padStart(2, '0')] = code;
	}
	return out;
}

// =========================
// ======= 2/ Layouts ======
// =========================

/**
 * The analysis engine, loaded as the classic script a page loads; only its
 * data-free converter is used here, so no data is defined yet.
 * @returns {object} LAYOUT_ANALYSIS.
 */
function loadEngine() {
	const sandbox = {};
	vm.createContext(sandbox);
	vm.runInContext(fs.readFileSync(ENGINE_PATH, 'utf8'), sandbox, { filename: ENGINE_PATH });
	return vm.runInContext('LAYOUT_ANALYSIS', sandbox);
}

/**
 * The analyzer scorers (analyser_scores.js), loaded as the classic script a
 * page loads with only their constants defined, after the engine:
 * textTables() reads nothing else, referenceTables() the engine's
 * prepareNgrams() only.
 * @param {object} analyzers - buildAnalysers() output.
 * @returns {object} LAYOUT_ANALYSER_SCORES.
 */
function loadAnalyserScores(analysers) {
	const sandbox = { LAYOUT_ANALYSIS_DATA: { analysers } };
	vm.createContext(sandbox);
	vm.runInContext(fs.readFileSync(ENGINE_PATH, 'utf8'), sandbox, { filename: ENGINE_PATH });
	vm.runInContext(fs.readFileSync(ANALYSER_SCORES_PATH, 'utf8'), sandbox, {
		filename: ANALYSER_SCORES_PATH
	});
	return vm.runInContext('LAYOUT_ANALYSER_SCORES', sandbox);
}

/**
 * The text rule of the Studio's shortcut typing (shortcut_typing.js), loaded
 * once as the classic script a page loads.
 * @returns {object} LAYOUT_SHORTCUT_TYPING.
 */
let shortcutTyping = null;
function loadShortcutTyping() {
	if (!shortcutTyping) {
		const sandbox = {};
		vm.createContext(sandbox);
		vm.runInContext(fs.readFileSync(SHORTCUT_TYPING_PATH, 'utf8'), sandbox, {
			filename: SHORTCUT_TYPING_PATH
		});
		shortcutTyping = vm.runInContext('LAYOUT_SHORTCUT_TYPING', sandbox);
	}
	return shortcutTyping;
}

/**
 * The Studio's layout file reader (layout_formats.js), loaded as the classic
 * script a page loads: its standard accents compose the library's dead keys.
 * @returns {object} LAYOUT_FORMATS.
 */
function loadFormats() {
	const sandbox = {};
	vm.createContext(sandbox);
	vm.runInContext(fs.readFileSync(FORMATS_PATH, 'utf8'), sandbox, { filename: FORMATS_PATH });
	return vm.runInContext('LAYOUT_FORMATS', sandbox);
}

/**
 * A registry or reference layout, with all its layers and dead keys, through
 * the composer's own converter.
 * @param {object} Composer - LayoutComposer.
 * @param {object} source - The composer source.
 * @param {string} origin - REGISTRY_ORIGIN or REFERENCE_ORIGIN.
 * @param {string[]} codes - The measured codes.
 * @param {string} name - The display name.
 * @returns {object} The library entry.
 */
function fromComposer(Composer, source, origin, codes, name) {
	const layout = Composer.libraryLayout(source, codes);
	return {
		id: layout.id,
		name,
		language: 'fr',
		origin,
		rows: layout.rows,
		command: layout.command,
		dead: layout.dead
	};
}

/**
 * An alphabetic block of the library JSON, completed with the US number row
 * and US Shift pairs, and the space bar unless a key of the block types the
 * space (a block with a thumb letter puts the space on its other thumb).
 * @param {object} entry - One layout_library.json entry.
 * @param {object} qwerty - The reference QWERTY rows.
 * @returns {object} The library entry.
 */
function fromAlphaBlock(entry, qwerty) {
	const rows = {};
	const used = new Set(Object.values(entry.keys));
	for (const code of NUMBER_ROW) {
		const [base, shift] = qwerty[code];
		// A symbol the block moved to the letters leaves the number row.
		rows[code] = [used.has(base) ? null : base, used.has(shift) ? null : shift, null, null];
	}
	// A block with a letter on a thumb key states its space key (the other
	// thumb's): the shared space bar would put both on one thumb.
	if (!Object.values(entry.keys).includes(' ')) rows.Space = [' ', ' ', null, null];
	for (const [code, base] of Object.entries(entry.keys)) {
		const upper = base.toUpperCase();
		const shift = base === ' ' ? ' ' : upper !== base ? upper : US_SHIFT[base] || null;
		rows[code] = [base, shift, null, null];
	}
	// The keys outside the block keep QWERTY's characters the block did not
	// place, then take the QWERTY characters the block displaced and placed
	// nowhere (Dvorak's / and ?), so a 30-key layout types what QWERTY types.
	const placed = new Set(
		Object.values(rows)
			.flat()
			.filter((cell) => cell !== null)
	);
	const outer = OUTER_KEYS.filter((code) => !rows[code] && qwerty[code]);
	for (const code of outer) {
		const [base, shift] = qwerty[code];
		rows[code] = [placed.has(base) ? null : base, placed.has(shift) ? null : shift, null, null];
		rows[code].forEach((cell) => cell !== null && placed.add(cell));
	}
	const missing = Object.values(qwerty)
		.flatMap((row) => row.slice(0, 2))
		.filter((cell) => typeof cell === 'string' && !placed.has(cell));
	// Free cells: the outer keys first, then the number-row cells the block
	// emptied, then the Shift cells the block left empty (Engram's " key).
	for (const code of outer.concat(NUMBER_ROW, Object.keys(entry.keys)))
		for (const level of [0, 1])
			if (rows[code][level] === null && missing.length > 0) rows[code][level] = missing.shift();
	// What finds no free cell stays out: the unsupported metric shows it.
	return {
		id: entry.id,
		name: entry.name,
		language: entry.language,
		origin: LIBRARY_ORIGIN,
		fingering: entry.fingering,
		source: entry.source,
		rows,
		command: {},
		dead: {}
	};
}

/**
 * A whole layout of the library JSON (every key and level its source states),
 * taken as it is: nothing is completed. Its « dead_keys » name the cells that
 * are dead keys of a standard accent (a KLA file cannot say so): each such
 * cell becomes that dead key, which composes every character the layout types
 * by Unicode normalization, as an imported file's standard accent does. A
 * layout encoded from its official files states its dead keys as cells
 * ({dead: state}) and their compositions as « dead_rules »; a standard
 * accent's state composes the characters its rules leave out the same way.
 * A rule may enter another state ({dead: state}), one of a cell or one only
 * its rules reach (a sequence of three keys or more: Neo's « dead ^, dead
 * ´, a »), which needs rules of its own. An entry with more levels than
 * four (Neo's Mod3 and Mod4) states them as « levels » and « modifiers »,
 * which the engine checks (layoutFromRows), and a row has a cell per level.
 * @param {object} entry - One layout_library.json entry with rows.
 * @param {string[]} codes - The measured codes.
 * @param {object} formats - LAYOUT_FORMATS (loadFormats).
 * @returns {object} The library entry.
 * @throws {Error} On a key the engine does not measure, a malformed row, or a
 *   dead key that is no standard accent or no cell of the rows.
 */
function fromWholeRows(entry, codes, formats) {
	const measured = new Set(codes);
	const rows = {};
	const width = entry.levels ? entry.levels.length : LIBRARY_LEVELS;
	const deadCell = (cell) =>
		cell !== null && typeof cell === 'object' && typeof cell.dead === 'string' && cell.dead !== '';
	for (const [code, row] of Object.entries(entry.rows)) {
		if (!measured.has(code)) throw new Error(`${entry.id}: ${code} is not a measured key`);
		if (
			!Array.isArray(row) ||
			row.length !== width ||
			!row.every(
				(cell) => cell === null || (typeof cell === 'string' && cell !== '') || deadCell(cell)
			)
		)
			throw new Error(`${entry.id}: ${code} is not ${width} characters, dead keys or null`);
		rows[code] = row.map((cell) => (deadCell(cell) ? { dead: cell.dead } : cell));
	}
	const layout = {
		id: entry.id,
		name: entry.name,
		language: entry.language,
		origin: LIBRARY_ORIGIN,
		fingering: entry.fingering,
		source: entry.source,
		rows,
		command: {},
		dead: {}
	};
	if (entry.levels) Object.assign(layout, { levels: entry.levels, modifiers: entry.modifiers });
	const deadKeys = Object.entries(entry.dead_keys || {});
	for (const [char, accent] of deadKeys) {
		if (!formats.ACCENTS[accent])
			throw new Error(`${entry.id}: dead key ${char} names no standard accent (${accent})`);
		let found = false;
		for (const row of Object.values(rows))
			row.forEach((cell, level) => {
				if (cell !== char) return;
				row[level] = { dead: accent };
				found = true;
			});
		if (!found) throw new Error(`${entry.id}: dead key ${char} is on no key`);
	}
	// A dead cell of the rows ({dead: state}) types the rules its source states
	// (« dead_rules »: the second key's character, or « dead:<state> » for a
	// dead key, → the output, or {dead: state} for a sequence that goes on); a
	// standard accent's state also composes the rest by normalization. Another
	// state needs its rules: nothing is guessed.
	const states = new Set();
	for (const row of Object.values(entry.rows))
		for (const cell of row) if (deadCell(cell)) states.add(cell.dead);
	const deadRules = entry.dead_rules || {};
	// The states the rules reach from the cells' (a chain of three keys or more).
	const reached = new Set(states);
	for (let grew = true; grew; ) {
		grew = false;
		for (const [state, rules] of Object.entries(deadRules))
			if (reached.has(state))
				for (const output of Object.values(rules))
					if (deadCell(output) && !reached.has(output.dead)) {
						reached.add(output.dead);
						grew = true;
					}
	}
	for (const [state, rules] of Object.entries(deadRules)) {
		if (!reached.has(state))
			throw new Error(`${entry.id}: dead_rules ${state} is on no key and no rule enters it`);
		for (const [typed, output] of Object.entries(rules)) {
			const target = typed.startsWith('dead:') ? typed.slice('dead:'.length) : null;
			if (target !== null ? !states.has(target) : Array.from(typed).length !== 1)
				throw new Error(`${entry.id}: dead_rules ${state} has the invalid key ${typed}`);
			if (deadCell(output)) {
				if (!deadRules[output.dead])
					throw new Error(
						`${entry.id}: dead_rules ${state}.${typed} enters ${output.dead}, which has no rules`
					);
				continue;
			}
			if (typeof output !== 'string' || output === '')
				throw new Error(`${entry.id}: dead_rules ${state}.${typed} types no text`);
		}
		layout.dead[state] = Object.fromEntries(
			Object.entries(rules).map(([typed, output]) => [
				typed,
				deadCell(output) ? { dead: output.dead } : output
			])
		);
	}
	for (const state of states) {
		if (!formats.ACCENTS[state] && !deadRules[state])
			throw new Error(`${entry.id}: dead key ${state} is no standard accent and has no rules`);
		if (deadKeys.some(([, accent]) => accent === state))
			throw new Error(`${entry.id}: dead key ${state} is both a cell and a dead_keys character`);
	}
	// Composed once every dead cell is known, so no accent composes another's key.
	for (const [, accent] of deadKeys) formats.composeAccent(layout, accent, accent);
	for (const state of states) formats.composeAccent(layout, state, state);
	return layout;
}

/**
 * Checks the files a collection import left out: each names its source and
 * reason, and a duplicate names a layout the library holds.
 * @param {object} library - layout_library.json.
 * @param {Set<string>} ids - The library ids.
 * @throws {Error} On a malformed entry or an unknown layout.
 */
function checkNotImported(library, ids) {
	// Each collection is named as people write it (the Comparer's origin filter).
	for (const [id, source] of Object.entries(library.sources))
		if (typeof source.name !== 'string' || source.name.trim() === '')
			throw new Error(`layout_library.json: source ${id} needs a display name`);
	for (const entry of library.not_imported || []) {
		if (!library.sources[entry.source] || !entry.source_path || !entry.reason)
			throw new Error(
				`not_imported: ${JSON.stringify(entry)} needs a known source, a path and a reason`
			);
		if (entry.same_as !== undefined && !ids.has(entry.same_as))
			throw new Error(
				`not_imported: ${entry.source_path} names ${entry.same_as}, not in the library`
			);
	}
}

/**
 * The whole library, registry layouts first.
 * @param {object} model - analysis_model.json.
 * @returns {object[]} The library entries.
 * @throws {Error} On a duplicate id.
 */
function buildLibrary(model) {
	const engine = loadEngine();
	const formats = loadFormats();
	const codes = engine.typingCodes(model);
	const composer = loadComposer();
	const out = [];
	for (const entry of composer.INDEX.layouts) {
		// A layout the apps only download is not embedded in their pages: the
		// library credits its own re-encoded arrangement (layout_library.json).
		if (entry.distribution !== undefined) continue;
		const layout = fromComposer(
			composer.Composer,
			composer.SOURCES[entry.id],
			REGISTRY_ORIGIN,
			codes,
			entry.name
		);
		// The board a registry layout is made for, and its family: the Comparer
		// ticks by default the variant of the chosen keyboard's geometry.
		layout.family = entry.family;
		if (entry.geometry) layout.geometry = entry.geometry;
		out.push(layout);
	}
	for (const id of Object.keys(composer.REFERENCE)) {
		const layout = fromComposer(
			composer.Composer,
			composer.SOURCES[id],
			REFERENCE_ORIGIN,
			codes,
			composer.REFERENCE[id].name
		);
		layout.language = id === 'qwerty' ? 'en' : 'fr';
		out.push(layout);
	}
	const library = JSON.parse(fs.readFileSync(LIBRARY_PATH, 'utf8'));
	for (const entry of library.layouts) {
		if ((entry.keys === undefined) === (entry.rows === undefined))
			throw new Error(`${entry.id}: a library entry has either keys or rows`);
		out.push(
			entry.rows
				? fromWholeRows(entry, codes.concat(engine.boardExtraCodes(model)), formats)
				: fromAlphaBlock(entry, composer.REFERENCE.qwerty.rows)
		);
	}
	credit(out, library);
	checkNotImported(library, new Set(out.map((layout) => layout.id)));
	const seen = new Set();
	for (const layout of out) {
		if (seen.has(layout.id)) throw new Error(`duplicate layout id ${layout.id}`);
		seen.add(layout.id);
		if (!layout.fingering) layout.fingering = 'standard';
	}
	return out;
}

/**
 * Checks the license each collection states.
 * @param {object} library - layout_library.json.
 * @returns {function((string|null), string): (string|null)} Passes a license the
 *   table names, or null, and throws on any other.
 */
function licenceCheck(library) {
	const known = (licence, where) => {
		if (licence !== null && !library.licences[licence])
			throw new Error(`${where}: layout_library.json has no license ${licence}`);
		return licence;
	};
	for (const [id, source] of Object.entries(library.sources)) {
		if (source.licence_id === undefined || typeof source.reencoded !== 'boolean')
			throw new Error(`layout_library.json: source ${id} needs a licence_id and reencoded`);
		known(source.licence_id, `source ${id}`);
	}
	return known;
}

/** Writes on a layout what layout_credits.json says of it, if anything. */
function creditFrom(entry, layout, known) {
	layout.authors = entry ? entry.authors : [];
	if (!entry) return;
	for (const field of ['year', 'url']) if (entry[field]) layout[field] = entry[field];
	if (entry.licence) layout.licence = known(entry.licence, layout.id);
	layout.credit_basis = entry.basis;
}

/**
 * Credits each layout: a registry layout from its meta.toml, another from
 * layout_credits.json, else the collection it was taken from. Its license is
 * its own when one is stated, else its collection's, read from the source.
 * @param {object[]} layouts - The library entries, completed in place.
 * @param {object} library - layout_library.json, for its licenses.
 * @throws {Error} On a credit for a layout the library does not hold, or a
 *   license its table does not name.
 */
function credit(layouts, library) {
	const known = licenceCheck(library);
	const credits = JSON.parse(fs.readFileSync(CREDITS_PATH, 'utf8')).credits;
	const ids = new Set(layouts.map((layout) => layout.id));
	for (const id of Object.keys(credits))
		if (!ids.has(id))
			throw new Error(`layout_credits.json credits ${id}, which the library does not hold`);
	for (const layout of layouts) {
		// A registry or reference layout comes from this repository.
		if (!layout.source) layout.source = layout.origin;
		if (layout.origin === REGISTRY_ORIGIN) {
			const meta = parseToml(
				fs.readFileSync(path.join(REGISTRY_DIR, layout.id, 'meta.toml'), 'utf8')
			);
			layout.authors = [meta.author];
			if (meta.homepage) layout.url = meta.homepage;
			if (meta.licence) layout.licence = known(meta.licence, layout.id);
			layout.credit_basis = 'source';
			continue;
		}
		creditFrom(credits[layout.id], layout, known);
	}
}

// =========================
// ======= 3/ Corpora ======
// =========================

/**
 * Turns the two-character spellings of the old KLA conversion (^e, ¨i) back
 * into the accented letter they stand for (shortcut_typing.js owns the rule).
 * @param {string} text - The corpus.
 * @returns {string} The text with its accented letters.
 */
function restoreDeadKeyPairs(text) {
	return loadShortcutTyping().restoreDeadKeyPairs(text);
}

/**
 * The license register, checked against the texts on disk.
 * @returns {object} relative path → entry.
 * @throws {Error} On a text with no entry, an entry with no text, an unknown
 *   status, or a shippable entry without license or attribution.
 */
function corpusRegister() {
	const register = JSON.parse(fs.readFileSync(CORPUS_REGISTER_PATH, 'utf8')).files;
	const onDisk = [];
	const walk = (dir) => {
		for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
			const full = path.join(dir, entry.name);
			if (entry.isDirectory()) walk(full);
			else onDisk.push(path.relative(CORPUS_DIR, full).split(path.sep).join('/'));
		}
	};
	for (const folder of CORPUS_FOLDERS) walk(folder);
	for (const file of onDisk)
		if (!register[file])
			throw new Error(
				`${CORPUS_REGISTER_REL}: no entry for ${file} (record its source and license)`
			);
	for (const [file, entry] of Object.entries(register)) {
		if (!onDisk.includes(file)) throw new Error(`${CORPUS_REGISTER_REL}: ${file} does not exist`);
		if (!REGISTER_STATUSES.includes(entry.status))
			throw new Error(`${CORPUS_REGISTER_REL}: ${file} has status ${entry.status}`);
		if (entry.status === SHIP_STATUS && (!entry.licence || !entry.attribution || !entry.source))
			throw new Error(
				`${CORPUS_REGISTER_REL}: ${file} ships without license, attribution or source`
			);
	}
	return register;
}

/**
 * The n-gram counts of a word frequency list (« word count » per line): each
 * word counts its letters and one space, and its bigrams and trigrams with a
 * space on either side, as often as the list says.
 * @param {string} text - The list.
 * @param {string} id - The corpus id, for errors.
 * @returns {{chars: object, bigrams: object, trigrams: object}} Counts.
 * @throws {Error} On a line that is not a word and a positive count.
 */
function wordListCounts(text, id) {
	const chars = {};
	const bigrams = {};
	const trigrams = {};
	const add = (table, key, n) => {
		table[key] = (table[key] || 0) + n;
	};
	for (const { word, count: n } of parseWordList(text, id)) {
		const cells = Array.from(` ${word} `);
		// The leading space stands for the one the previous word ended with.
		for (let i = 1; i < cells.length; i++) add(chars, cells[i], n);
		for (let i = 0; i + 1 < cells.length; i++) add(bigrams, cells[i] + cells[i + 1], n);
		for (let i = 0; i + 2 < cells.length; i++)
			add(trigrams, cells[i] + cells[i + 1] + cells[i + 2], n);
	}
	return { chars, bigrams, trigrams };
}

/**
 * The entries of a word-frequency list, by the rule the Studio types it with
 * (LAYOUT_SHORTCUT_TYPING.parseWordList).
 * @param {string} text - The list.
 * @param {string} id - The corpus id, for errors.
 * @returns {Array<{word: string, count: number}>} Its words.
 * @throws {Error} On a line that is not a word and a positive count.
 */
function parseWordList(text, id) {
	try {
		return loadShortcutTyping().parseWordList(text);
	} catch (error) {
		if (error.code !== 'word_list_line') throw error;
		throw new Error(
			`corpora.json: ${id} ${error.message.replace(/^.*: /, '')} is not « word count »`
		);
	}
}

/**
 * The words of a word-frequency list (« word count » lines, wordListCounts
 * checked them), each counted as often as the list says, by the engine's word
 * rule (countWords).
 * @param {object} engine - LAYOUT_ANALYSIS.
 * @param {string} text - The list.
 * @param {object} [into] - The count to add to; a new one when absent.
 * @returns {object} word → count, unbounded.
 */
function wordListWords(engine, text, into) {
	const counts = into || {};
	for (const { word, count } of parseWordList(text, 'word list'))
		engine.countWords(word, count, counts);
	return counts;
}

/**
 * The tables of a count-table file, checked: each of chars, bigrams and trigrams
 * maps a string of exactly 1, 2 or 3 characters to a positive integer count,
 * pruned_below gives, per table, the smallest count it kept, and words maps at
 * most COUNT_TABLE_MAX_WORDS words to their counts, the most frequent first.
 * @param {string} text - The file.
 * @param {string} id - The corpus id, for errors.
 * @returns {{chars: object, bigrams: object, trigrams: object, words: object,
 *   countedAs: string}} Counts.
 * @throws {Error} On another format or version, an unknown key, or a bad entry.
 */
function countTableCounts(text, id) {
	const table = JSON.parse(text);
	if (table.format !== COUNT_TABLE_FORMAT || table.version !== COUNT_TABLE_VERSION)
		throw new Error(`corpora.json: ${id} is not a ${COUNT_TABLE_FORMAT} v${COUNT_TABLE_VERSION}`);
	const lengths = { chars: 1, bigrams: 2, trigrams: 3 };
	for (const key of Object.keys(table))
		if (
			![
				'format',
				'version',
				'counted_as',
				'pruned_below',
				'prune_check',
				...Object.keys(lengths),
				'words'
			].includes(key)
		)
			throw new Error(`corpora.json: ${id} count table has an unknown field ${key}`);
	// A word list's n-grams stay inside words: the page says so (word_list).
	if (!COUNTED_AS.includes(table.counted_as))
		throw new Error(`corpora.json: ${id} count table has no valid counted_as`);
	// The counts each table was kept from (tools/build/import-count-tables.cjs prune).
	const pruned = table.pruned_below;
	if (
		!pruned ||
		Object.keys(pruned).join() !== Object.keys(lengths).join() ||
		!Object.values(pruned).every((n) => Number.isSafeInteger(n) && n >= 1)
	)
		throw new Error(`corpora.json: ${id} count table has no valid pruned_below`);
	// What pruning changed in the analysis (import-count-tables.cjs pruneDeviation).
	const check = table.prune_check;
	if (
		!check ||
		Object.keys(check).join() !== 'layouts,max_metric_change,at' ||
		!Array.isArray(check.layouts) ||
		check.layouts.length === 0 ||
		!check.layouts.every((layout) => typeof layout === 'string') ||
		!(Number.isFinite(check.max_metric_change) && check.max_metric_change >= 0) ||
		typeof check.at !== 'string'
	)
		throw new Error(`corpora.json: ${id} count table has no valid prune_check`);
	for (const [name, length] of Object.entries(lengths)) {
		const counts = table[name];
		if (!counts || typeof counts !== 'object' || Array.isArray(counts))
			throw new Error(`corpora.json: ${id} count table has no ${name}`);
		for (const [gram, n] of Object.entries(counts))
			if (Array.from(gram).length !== length || !Number.isSafeInteger(n) || n < pruned[name])
				throw new Error(`corpora.json: ${id} ${name} entry ${JSON.stringify(gram)} is invalid`);
	}
	// The word table: the engine's word rule, its most frequent words first.
	const words = table.words;
	if (!words || typeof words !== 'object' || Array.isArray(words))
		throw new Error(`corpora.json: ${id} count table has no words`);
	const wordEntries = Object.entries(words);
	if (wordEntries.length === 0 || wordEntries.length > COUNT_TABLE_MAX_WORDS)
		throw new Error(`corpora.json: ${id} count table has ${wordEntries.length} words`);
	wordEntries.forEach(([word, n], index) => {
		if (
			!COUNT_TABLE_WORD.test(word) ||
			word !== word.toLowerCase() ||
			!Number.isSafeInteger(n) ||
			n < 1 ||
			(index > 0 && n > wordEntries[index - 1][1])
		)
			throw new Error(`corpora.json: ${id} words entry ${JSON.stringify(word)} is invalid`);
	});
	return {
		chars: table.chars,
		bigrams: table.bigrams,
		trigrams: table.trigrams,
		words,
		countedAs: table.counted_as
	};
}

/**
 * The text of one built-in corpus as the engine counts it: without its byte
 * order marks, its dead-key pairs restored, a Leipzig file's sentence numbers
 * and a tab-separated file's other columns dropped. A word list or a count
 * table is returned as read, for its own reader.
 * @param {object} corpus - Its corpora.json entry.
 * @returns {string} The text.
 * @throws {Error} On an unknown kind or format, or a malformed entry.
 */
function corpusText(corpus) {
	if (!CORPUS_KINDS.includes(corpus.kind))
		throw new Error(`corpora.json: ${corpus.id} has kind ${corpus.kind}`);
	// Code, and only code, has no natural language.
	if ((corpus.kind === 'code') !== (corpus.language === CODE_LANGUAGE))
		throw new Error(
			`corpora.json: ${corpus.id} is kind ${corpus.kind} in language ${corpus.language}`
		);
	const format = corpus.format || 'text';
	if (!CORPUS_FORMATS.includes(format))
		throw new Error(`corpora.json: ${corpus.id} has format ${format}`);
	return loadShortcutTyping().sourceText(
		fs.readFileSync(path.join(REPO_ROOT, repoPaths.expand(corpus.file)), 'utf8'),
		corpus
	);
}

/**
 * The n-gram tables of one built-in corpus, counted by the engine itself.
 * @param {object} engine - LAYOUT_ANALYSIS.
 * @param {object} scores - LAYOUT_ANALYSER_SCORES.
 * @param {object} corpus - Its corpora.json entry.
 * @returns {{tables: object, countedAs: string|undefined}} And a count table's rule.
 */
function countCorpus(engine, scores, corpus) {
	const text = corpusText(corpus);
	const format = corpus.format || 'text';
	const counts =
		format === 'word_frequencies'
			? wordListCounts(text, corpus.id)
			: format === 'count_table'
				? countTableCounts(text, corpus.id)
				: engine.ngramsFromText(text);
	// A text gives the analyzers that read it whole their own counts
	// (genkey's and Oxeylyzer's skipgrams of every gap); a word list or a
	// count table has no text to count them from.
	const ownCounts = counts.breaks ? scores.textTables(text) : null;
	// What keycraft takes over its reference layouts on this corpus, so the
	// page does not score them itself (every corpus: they read the tables).
	const references = scores.referenceTables(counts);
	// Its most frequent words, counted from the same text by the engine's rule;
	// a count table brings its own, counted by the importer from its source.
	const words =
		format === 'word_frequencies'
			? engine.wordTable(wordListWords(engine, text))
			: format === 'count_table'
				? counts.words
				: engine.wordsFromText(text);
	const sorted = (table) =>
		Object.fromEntries(Object.entries(table).sort((a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1)));
	const tables = {
		chars: sorted(counts.chars),
		bigrams: sorted(counts.bigrams),
		trigrams: sorted(counts.trigrams)
	};
	// The n-grams with a line break or a tab, for the analyzers that type
	// Enter and Tab (a text's only: word lists and count tables have none).
	if (counts.breaks) {
		const b = counts.breaks;
		tables.breaks = {
			chars: sorted(b.chars),
			bigrams: sorted(b.bigrams),
			trigrams: sorted(b.trigrams)
		};
	}
	if (ownCounts) {
		const o = ownCounts.oxeylyzer;
		tables.analysers = {
			genkey: { skipgrams: sorted(ownCounts.genkey.skipgrams) },
			oxeylyzer: {
				chars: o.chars,
				totals: o.totals,
				bigrams: sorted(o.bigrams),
				skipgrams: o.skipgrams.map(sorted)
			}
		};
	}
	tables.references = references;
	if (words) tables.words = words;
	return { tables, countedAs: counts.countedAs };
}

/**
 * countCorpus(), computed once for the same text, entry, analyzer constants and
 * counting code: the corpora take most of every generator pass.
 */
function countedTables(engine, scores, corpus, analysers) {
	const code = [__filename, ENGINE_PATH, ANALYSER_SCORES_PATH, SHORTCUT_TYPING_PATH];
	return derived(
		'corpus-counts',
		[
			fs.readFileSync(path.join(REPO_ROOT, repoPaths.expand(corpus.file))),
			JSON.stringify(corpus),
			JSON.stringify(analysers),
			...code.map((file) => fs.readFileSync(file))
		],
		() => countCorpus(engine, scores, corpus)
	);
}

/**
 * The n-gram tables of every built-in corpus, counted by the engine itself.
 * @param {object} engine - LAYOUT_ANALYSIS.
 * @param {object} analyzers - buildAnalysers() output.
 * @returns {{catalogue: object[], tables: object}} The list the page shows and
 *   the tables by corpus id.
 */
function buildCorpora(engine, analysers) {
	const scores = loadAnalyserScores(analysers);
	const manifest = JSON.parse(fs.readFileSync(CORPORA_PATH, 'utf8'));
	const register = corpusRegister();
	const catalogue = [];
	const tables = {};
	for (const corpus of manifest.corpora) {
		// corpora.json names each file as a {corpus} template of the paths manifest.
		const file = repoPaths.expand(corpus.file);
		const entry = register[path.posix.relative(repoPaths.rel('corpus'), file)];
		if (!entry || entry.status !== SHIP_STATUS)
			throw new Error(
				`corpora.json: ${corpus.id} is not cleared to ship in ${CORPUS_REGISTER_REL}`
			);
		const format = corpus.format || 'text';
		const table = countedTables(engine, scores, corpus, analysers);
		tables[corpus.id] = table.tables;
		const words = table.tables.words;
		const characters = Object.values(table.tables.chars).reduce((sum, n) => sum + n, 0);
		// A localized name, for a title that describes rather than names a work.
		if (
			corpus.title_key !== undefined &&
			!(
				typeof corpus.title_key === 'string' &&
				corpus.title_key.startsWith(CORPUS_TITLE_KEY_PREFIX) &&
				corpus.title_key.length > CORPUS_TITLE_KEY_PREFIX.length
			)
		)
			throw new Error(
				`corpora.json: ${corpus.id} title_key must start with ${CORPUS_TITLE_KEY_PREFIX}`
			);
		catalogue.push({
			id: corpus.id,
			title: corpus.title,
			...(corpus.title_key ? { title_key: corpus.title_key } : {}),
			language: corpus.language,
			kind: corpus.kind,
			format,
			// Its n-grams stay inside words (layout_analysis.corpus.word_list).
			word_list:
				format === 'word_frequencies' ||
				(format === 'count_table' && table.countedAs === 'word_list'),
			licence: entry.licence,
			attribution: entry.attribution,
			source: entry.source,
			url: entry.url || '',
			characters,
			// How many words its word table keeps (0: none).
			words: words ? Object.keys(words).length : 0,
			// Where the site serves its text and how it is read (sourceText), for
			// typing it with the user's Ergopti+ shortcuts; only a text has one.
			...(format === 'text' || format === 'tsv' || format === 'word_frequencies'
				? {
						text: {
							path: publicUrl(file),
							// The app downloads the text from the site and checks it
							// against these (LAYOUT_ANALYSIS_HOST.loadCorpusText).
							...fileDigest(path.join(REPO_ROOT, file)),
							format,
							restore_dead_key_pairs: corpus.restore_dead_key_pairs === true,
							strip_sentence_numbers: corpus.strip_sentence_numbers === true,
							...(format === 'tsv' ? { tsv_text_column: corpus.tsv_text_column } : {})
						}
					}
				: {}),
			script: `_generated/corpus_${corpus.id}.js`
		});
	}
	return { catalogue, tables };
}

/**
 * The SHA-256 and byte size of a file, as the app checks a downloaded text.
 * @param {string} file - Absolute path.
 * @returns {{sha256: string, bytes: number}}
 */
function fileDigest(file) {
	const data = fs.readFileSync(file);
	// The hosts refuse a text past the layout defaults' bound (studio.max_corpus_text_bytes).
	const bound = JSON.parse(fs.readFileSync(LAYOUT_DEFAULTS_PATH, 'utf8')).studio
		.max_corpus_text_bytes;
	if (!Number.isInteger(bound) || data.length > bound)
		throw new Error(
			`${file} has ${data.length} bytes, past studio.max_corpus_text_bytes (${bound})`
		);
	return { sha256: crypto.createHash('sha256').update(data).digest('hex'), bytes: data.length };
}

/**
 * The patterns of the text scanners the shipped JS must not trip: the
 * antivirus-surface policy's bundle section (case-insensitive) and the shared
 * purity scanner's list (case-sensitive, as AutoHotkey matches it).
 * @returns {RegExp[]} The patterns.
 * @throws {Error} When the purity scanner's list cannot be found.
 */
function scannerPatterns() {
	const bundle = JSON.parse(fs.readFileSync(AV_POLICY_PATH, 'utf8')).bundle;
	// A ledgered pattern is gated site by site (windows-exe-av-sites.json): a
	// corpus token is no site of it either.
	const av = Object.values(bundle.forbidden)
		.concat(Object.values(bundle.ceilings).map((ceiling) => ceiling.pattern))
		.concat(Object.values(bundle.ledgered))
		.map((pattern) => new RegExp(pattern, 'i'));
	// The list ends the line; its patterns hold brackets of their own.
	const match = /ForbiddenPatterns := \[(.*)\]\s*$/m.exec(
		fs.readFileSync(PURITY_TEST_PATH, 'utf8')
	);
	if (!match) throw new Error(`no ForbiddenPatterns list in ${PURITY_TEST_PATH}`);
	const purity = Array.from(match[1].matchAll(/"([^"]+)"/g), (m) => new RegExp(m[1]));
	if (purity.length < MIN_PURITY_PATTERNS)
		throw new Error(`only ${purity.length} purity patterns read from ${PURITY_TEST_PATH}`);
	return av.concat(purity);
}

/**
 * The counts only a text gives some analyzers as a JS expression, each table
 * packed by tableText().
 * @param {{genkey: object, oxeylyzer: object}} counts - From textTables().
 * @param {RegExp[]} patterns - From scannerPatterns().
 * @returns {string} The JS object text.
 */
function analyserText(counts, patterns) {
	const o = counts.oxeylyzer;
	return (
		`{"genkey":{"skipgrams":${tableText(counts.genkey.skipgrams, patterns)}},` +
		`"oxeylyzer":{"chars":${o.chars},"totals":${JSON.stringify(o.totals)},` +
		`"bigrams":${tableText(o.bigrams, patterns)},` +
		`"skipgrams":[${o.skipgrams.map((table) => tableText(table, patterns)).join(',')}]}}`
	);
}

/**
 * The generated file of one corpus's tables.
 * @param {string} id - The corpus id.
 * @param {object} table - Its tables.
 * @returns {string} JS source.
 */
function corpusSource(id, table, licence) {
	const patterns = scannerPatterns();
	return [
		`// ${ANALYZER_REL}/_generated/corpus_${id}.js`,
		'',
		'// ==========================================',
		'// AUTO-GENERATED — do not edit manually',
		`// Source: ${ANALYZER_REL}/catalog/common/corpora.json`,
		'// Run: npm run codegen:layout-analysis-data:js',
		'// ==========================================',
		'',
		'// The n-gram tables of one built-in corpus, and the most frequent words of',
		'// its text when it has one; the page loads this file when the corpus is chosen.',
		`// License of these tables: ${licence.licence}. Attribution: ${licence.attribution}.`,
		'',
		TABLE_READER,
		'',
		TREE_READER,
		'',
		'// eslint-disable-next-line no-var',
		'var LAYOUT_ANALYSIS_CORPORA = typeof LAYOUT_ANALYSIS_CORPORA === "object" ? LAYOUT_ANALYSIS_CORPORA : {};',
		`LAYOUT_ANALYSIS_CORPORA[${JSON.stringify(id)}] = ${treeText(table, patterns)};`,
		`Object.assign(LAYOUT_ANALYSIS_CORPORA[${JSON.stringify(id)}], {` +
			(table.breaks
				? `"breaks":{"chars":${tableText(table.breaks.chars, patterns)},` +
					`"bigrams":${tableText(table.breaks.bigrams, patterns)},` +
					`"trigrams":${tableText(table.breaks.trigrams, patterns)}},`
				: '') +
			(table.analysers ? `"analysers":${analyserText(table.analysers, patterns)},` : '') +
			`"references":${JSON.stringify(table.references)}` +
			(table.words ? `,"words":${tableText(table.words, patterns)}` : '') +
			'});',
		''
	].join('\n');
}

/**
 * GitHub's anchor of a Markdown heading: lower case, punctuation dropped,
 * spaces to hyphens.
 * @param {string} heading - Heading text without the leading #.
 * @returns {string} The anchor.
 */
function headingAnchor(heading) {
	return heading
		.trim()
		.toLowerCase()
		.replace(/[^\p{L}\p{N}\s_-]/gu, '')
		.replace(/\s/g, '-');
}

/**
 * The references of the « i » popovers, each with its link resolved.
 * @param {object} engine - The engine (its METRICS list every metric).
 * @returns {{references: object, items: object}} References and items.
 * @throws {Error} On a metric or value without an item, an unknown or unused
 *   reference, a missing repository file or anchor, or a non-https URL.
 */
function buildInfoSources(engine) {
	const raw = JSON.parse(fs.readFileSync(INFO_SOURCES_PATH, 'utf8'));
	// Each analyzer of analyser_scores.js has its « i » item, analyzer.<id>.
	const analyserItems = Object.keys(
		JSON.parse(fs.readFileSync(ANALYSERS_PATH, 'utf8')).analysers
	).map((id) => `analyser.${id}`);
	const expected = Object.keys(engine.METRICS).concat(INFO_VALUES, analyserItems);
	const items = raw.items;
	for (const id of expected)
		if (!Array.isArray(items[id]) || items[id].length === 0)
			throw new Error(`sources.json: no references for ${id}`);
	for (const id of Object.keys(items))
		if (!expected.includes(id)) throw new Error(`sources.json: unknown item ${id}`);
	const { owner, repo } = JSON.parse(fs.readFileSync(REPOSITORY_DEFAULTS_PATH, 'utf8')).github;
	const host = JSON.parse(fs.readFileSync(IDENTIFIERS_PATH, 'utf8')).hosts.github;
	if (!owner || !repo || !host || !raw.repository_branch)
		throw new Error('sources.json: the repository owner, name, host or branch is missing');
	// Parts, not a typed URL: the page composes the link (repository URL single source).
	const repository = { host, owner, repo, branch: raw.repository_branch };
	const references = {};
	for (const [id, ref] of Object.entries(raw.references)) {
		if (ref.path !== undefined) {
			const file = path.join(REPO_ROOT, ref.path);
			if (!fs.existsSync(file)) throw new Error(`sources.json: ${id}: no ${ref.path}`);
			if (ref.anchor !== undefined) {
				const anchors = Array.from(fs.readFileSync(file, 'utf8').matchAll(/^#+ (.+)$/gm), (m) =>
					headingAnchor(m[1])
				);
				if (!anchors.includes(ref.anchor))
					throw new Error(`sources.json: ${id}: no heading #${ref.anchor} in ${ref.path}`);
			}
			references[id] = {
				title: ref.title,
				path: ref.path,
				anchor: ref.anchor || '',
				checked: true
			};
			continue;
		}
		if (typeof ref.url !== 'string' || !ref.url.startsWith('https://'))
			throw new Error(`sources.json: ${id}: needs an https url or a repository path`);
		references[id] = { title: ref.title, url: ref.url, checked: ref.checked !== null };
	}
	const used = new Set(Object.values(items).flat());
	for (const id of used)
		if (!references[id]) throw new Error(`sources.json: unknown reference ${id}`);
	for (const id of Object.keys(references))
		if (!used.has(id)) throw new Error(`sources.json: unused reference ${id}`);
	return { repository, references, items };
}

/**
 * The split, ortholinear and column-staggered boards, checked against the
 * model: every key has a position, a row and a known finger; every finger has
 * its home key on the board; the held modifiers and its own outer keys exist.
 * @param {object} model - analysis_model.json.
 * @returns {object} board id → {name, source, keys, fingers, home_keys, outer_keys?}.
 * @throws {Error} On a board the engine could not measure.
 */
function buildBoards(model) {
	const boards = JSON.parse(fs.readFileSync(BOARDS_PATH, 'utf8')).boards;
	for (const [id, spec] of Object.entries(model.keyboards))
		if (spec.board && !boards[spec.board])
			throw new Error(`keyboard ${id}: no board ${spec.board}`);
	for (const [id, board] of Object.entries(boards)) {
		for (const [code, key] of Object.entries(board.keys)) {
			if (![key.x, key.y, key.row, key.w].every(Number.isFinite))
				throw new Error(`board ${id}: ${code} has no position`);
			if (!model.fingers.includes(board.fingers[code]))
				throw new Error(`board ${id}: ${code} has no finger`);
		}
		for (const finger of model.fingers)
			if (!board.keys[board.home_keys[finger]])
				throw new Error(`board ${id}: no home key for ${finger}`);
		for (const code of Object.values(model.modifier_keys))
			if (!board.keys[code]) throw new Error(`board ${id}: no ${code}`);
		// A board's own outer columns replace the model's outer_keys on it.
		for (const code of board.outer_keys || [])
			if (!board.keys[code]) throw new Error(`board ${id}: outer key ${code} is not on it`);
		// The left thumb keys a layout types on together are left thumb keys of it.
		for (const code of board.left_thumb_typing_keys || [])
			if (board.fingers[code] !== 'lt')
				throw new Error(`board ${id}: left thumb typing key ${code} is not the left thumb's`);
	}
	return boards;
}

/**
 * Rejects keyboard formats the editor and the Comparer could not show: each
 * block names physical keys, each format hides known blocks, the ids are
 * unique, the default is one of them, and the full-size format hides nothing.
 * @param {object} model - analysis_model.json.
 * @throws {Error} On a broken format.
 */
function checkKeyboardFormats(model) {
	const physical = JSON.parse(fs.readFileSync(PHYSICAL_KEYS_PATH, 'utf8')).keys;
	const known = new Set(Object.keys(physical));
	for (const [block, codes] of Object.entries(model.keyboard_blocks || {})) {
		if (!Array.isArray(codes) || codes.length === 0)
			throw new Error(`keyboard_blocks.${block}: no keys`);
		for (const code of codes)
			if (!known.has(code)) throw new Error(`keyboard_blocks.${block}: unknown key ${code}`);
	}
	const formats = model.keyboard_formats;
	if (!Array.isArray(formats) || formats.length === 0) throw new Error('keyboard_formats: none');
	const ids = new Set();
	for (const format of formats) {
		if (typeof format.id !== 'string' || ids.has(format.id))
			throw new Error(`keyboard_formats: missing or repeated id ${format.id}`);
		ids.add(format.id);
		for (const block of format.hides)
			if (!model.keyboard_blocks[block])
				throw new Error(`keyboard_formats.${format.id}: unknown block ${block}`);
	}
	if (formats[0].hides.length !== 0)
		throw new Error('keyboard_formats: the first must hide nothing');
	if (!ids.has(model.default_keyboard_format))
		throw new Error(`default_keyboard_format ${model.default_keyboard_format} is not a format`);
}

/**
 * Rejects a required character set the engine could not check: one string of
 * distinct single code points, holding the space and the 26 letters a–z in
 * each case (maintainer, 2026-11-17: a layout missing one is incomplete).
 * @param {object} model - analysis_model.json.
 * @throws {Error} On a broken set.
 */
function checkRequiredCharacters(model) {
	const value = model.required_characters;
	if (typeof value !== 'string' || value === '') throw new Error('required_characters: none');
	const chars = Array.from(value);
	if (new Set(chars).size !== chars.length)
		throw new Error('required_characters: a repeated character');
	const letters = 'abcdefghijklmnopqrstuvwxyz';
	for (const char of [' '].concat(Array.from(letters), Array.from(letters.toUpperCase())))
		if (!chars.includes(char)) throw new Error(`required_characters: no ${JSON.stringify(char)}`);
}

/**
 * Rejects a similar mark gap the optimizer could not compare with: the %
 * of the best existing layout's mark under which an existing layout does
 * the job of the optimized one (packages/analysis/optimizer/docs/layout-optimizer.md, « Existing
 * layouts »).
 * @param {object} model - analysis_model.json.
 * @throws {Error} On a gap that is not a finite number ≥ 0.
 */
function checkSimilarMarkGap(model) {
	const gap = model.similar_mark_gap;
	if (typeof gap !== 'number' || !Number.isFinite(gap) || gap < 0)
		throw new Error(`similar_mark_gap: ${JSON.stringify(gap)} is not a number ≥ 0`);
}

/**
 * Rejects a change penalty the optimizer could not offer: each preset a
 * finite weight ≥ 0 within the slider's largest weight, the free preset 0,
 * the default one of the presets, the default limit an integer ≥ 0 (packages/analysis/optimizer/docs/layout-optimizer.md).
 * @param {object} penalty - score_weights.json change_penalty.
 * @throws {Error} On a broken penalty.
 */
function checkChangePenalty(penalty) {
	if (!penalty || typeof penalty !== 'object') throw new Error('change_penalty: missing');
	const { presets, default_preset: chosen, max_weight: max } = penalty;
	if (typeof max !== 'number' || !Number.isFinite(max) || max <= 0)
		throw new Error(`change_penalty.max_weight: ${JSON.stringify(max)} is not a number > 0`);
	if (!presets || typeof presets !== 'object' || Object.keys(presets).length === 0)
		throw new Error('change_penalty.presets: none');
	for (const [id, weight] of Object.entries(presets))
		if (typeof weight !== 'number' || !Number.isFinite(weight) || weight < 0 || weight > max)
			throw new Error(
				`change_penalty.presets.${id}: ${JSON.stringify(weight)} is not in [0, ${max}]`
			);
	if (presets.free !== 0) throw new Error('change_penalty.presets.free: must be 0');
	if (!Number.isInteger(penalty.default_limit) || penalty.default_limit < 0)
		throw new Error(
			`change_penalty.default_limit: ${JSON.stringify(penalty.default_limit)} is not an integer ≥ 0`
		);
	if (!Object.prototype.hasOwnProperty.call(presets, chosen))
		throw new Error(`change_penalty.default_preset: ${JSON.stringify(chosen)} is no preset`);
}

/**
 * Rejects thumb keys the engine could not measure: each a physical key, each
 * rest key one of them, and on every keyboard that has one (a board, or a
 * JIS keyboard's extra fingers) pressed by a thumb. A thumb-letter layout
 * types its thumbs there (packages/analysis/analyzer/docs/layout-analysis.md, « Thumb keys »).
 * @param {object} model - analysis_model.json.
 * @throws {Error} On a broken thumb key.
 */
function checkThumbKeys(model) {
	const physical = JSON.parse(fs.readFileSync(PHYSICAL_KEYS_PATH, 'utf8')).keys;
	const boards = JSON.parse(fs.readFileSync(BOARDS_PATH, 'utf8')).boards;
	const thumbs = new Set(['lt', 'rt']);
	if (!Array.isArray(model.thumb_keys) || model.thumb_keys.length === 0)
		throw new Error('thumb_keys: none');
	const boardOnly = new Set(model.board_only_keys);
	for (const code of model.thumb_keys) {
		if (!physical[code] && !boardOnly.has(code)) throw new Error(`thumb_keys: unknown key ${code}`);
		if (model.fingerings.standard[code]) throw new Error(`thumb_keys: ${code} is on ISO and ANSI`);
	}
	for (const code of model.thumb_rest_keys)
		if (!model.thumb_keys.includes(code))
			throw new Error(`thumb_rest_keys: ${code} is no thumb key`);
	if (!Array.isArray(model.mod_tap_thumb_keys)) throw new Error('mod_tap_thumb_keys: not a list');
	for (const code of model.mod_tap_thumb_keys)
		if (!model.thumb_keys.includes(code) || !boardOnly.has(code))
			throw new Error(`mod_tap_thumb_keys: ${code} is no board-only thumb key`);
	const fingered = [];
	for (const spec of Object.values(model.keyboards))
		fingered.push(spec.board ? boards[spec.board].fingers : spec.extra_fingers || {});
	for (const fingers of fingered)
		for (const code of model.thumb_keys)
			if (fingers[code] !== undefined && !thumbs.has(fingers[code]))
				throw new Error(`thumb_keys: ${code} is pressed by ${fingers[code]}, not a thumb`);
}

/**
 * Rejects board-only keys (board_only_keys: the keys of a board that have no
 * KeyboardEvent code, packages/analysis/analyzer/docs/layout-analysis.md « ErgoDox keys ») that
 * could be mistaken for a physical key or measured nowhere: none is a code of
 * the drivers' registry (physical_keys.json) or of a row-staggered keyboard,
 * each is on a board, and each one a thumb presses is a thumb key or an idle
 * thumb key (idle_thumb_keys, under the left thumb, never typed on).
 * @param {object} model - analysis_model.json.
 * @throws {Error} On a broken board-only key.
 */
function checkBoardOnlyKeys(model) {
	const physical = JSON.parse(fs.readFileSync(PHYSICAL_KEYS_PATH, 'utf8')).keys;
	const boards = JSON.parse(fs.readFileSync(BOARDS_PATH, 'utf8')).boards;
	if (!Array.isArray(model.board_only_keys)) throw new Error('board_only_keys: not a list');
	const row = new Set(fingeredCodes(model));
	for (const code of model.board_only_keys) {
		if (physical[code]) throw new Error(`board_only_keys: ${code} is a physical key`);
		if (row.has(code)) throw new Error(`board_only_keys: ${code} is on a row-staggered keyboard`);
		const on = Object.values(boards).filter((board) => board.fingers[code] !== undefined);
		if (on.length === 0) throw new Error(`board_only_keys: ${code} is on no board`);
		for (const board of on)
			if (
				['lt', 'rt'].includes(board.fingers[code]) &&
				!model.thumb_keys.includes(code) &&
				!model.idle_thumb_keys.includes(code)
			)
				throw new Error(`board_only_keys: ${code} is pressed by a thumb but no thumb key`);
	}
	// An idle thumb key is a board-only key under a left thumb, no thumb key:
	// the left thumb types on one key (maintainer, 2026-11-21).
	if (!Array.isArray(model.idle_thumb_keys)) throw new Error('idle_thumb_keys: not a list');
	for (const code of model.idle_thumb_keys) {
		if (!model.board_only_keys.includes(code))
			throw new Error(`idle_thumb_keys: ${code} is no board-only key`);
		if (model.thumb_keys.includes(code)) throw new Error(`idle_thumb_keys: ${code} is a thumb key`);
		if (!Object.values(boards).every((board) => [undefined, 'lt'].includes(board.fingers[code])))
			throw new Error(`idle_thumb_keys: ${code} is not under a left thumb`);
	}
	if (new Set(model.board_only_keys).size !== model.board_only_keys.length)
		throw new Error('board_only_keys: a code twice');
}

/**
 * Rejects an ideal finger load that breaks the maintainer's rule: each hand
 * sums to half, index ≥ middle ≥ ring ≥ pinky, pinkies under 8 %.
 * @param {object} load - finger → %.
 * @throws {Error} On a broken rule.
 */
function checkIdealLoad(load) {
	for (const hand of HAND_FINGERS) {
		const shares = hand.map((f) => load[f]);
		if (!shares.every(Number.isFinite))
			throw new Error(`ideal_finger_load: ${hand.join(', ')} needed`);
		const sum = shares.reduce((a, b) => a + b, 0);
		if (Math.abs(sum - HAND_SHARE) > 1e-9)
			throw new Error(`ideal_finger_load: ${hand.join(', ')} sum to ${sum}, not ${HAND_SHARE}`);
		for (let i = 1; i < shares.length; i++)
			if (shares[i] < shares[i - 1])
				throw new Error(`ideal_finger_load: ${hand[i]} is below ${hand[i - 1]}`);
		if (shares[0] >= MAX_PINKY_SHARE)
			throw new Error(`ideal_finger_load: ${hand[0]} is not under ${MAX_PINKY_SHARE} %`);
	}
}

// ============================
// ======= 4/ Analyzers =======
// ============================

// The fields every analyzer entry of analyser_models.json carries.
const ANALYSER_FIELDS = [
	'name',
	'url',
	'revision',
	'licence',
	'fidelity',
	'better',
	'unit',
	'model'
];
const FIDELITIES = new Set(['exact', 'close', 'approximate']);
// What a scorer reads, each with its own fidelity: a text's own counts, or
// n-gram tables alone (word lists, count tables, blends, « Ma frappe »).
const FIDELITY_CORPORA = ['text', 'tables'];
const DIRECTIONS = new Set(['higher', 'lower', 'none']);

/**
 * Checks the analyzer entries of analyser_models.json.
 * @param {object} analyzers - analyzer id → entry.
 * @returns {object} The same entries.
 * @throws {Error} On a missing field, an unknown fidelity or direction, or a
 *   fidelity that does not name each corpus a scorer reads.
 */
function checkAnalysers(analysers) {
	for (const [id, entry] of Object.entries(analysers)) {
		for (const field of ANALYSER_FIELDS)
			if (entry[field] === undefined)
				throw new Error(`analyser_models.json: ${id} has no ${field}`);
		const fidelity = entry.fidelity;
		if (
			!fidelity ||
			typeof fidelity !== 'object' ||
			Object.keys(fidelity).sort().join() !== FIDELITY_CORPORA.slice().sort().join()
		)
			throw new Error(
				`analyser_models.json: ${id} fidelity must name ${FIDELITY_CORPORA.join(' and ')}`
			);
		for (const corpus of FIDELITY_CORPORA)
			if (!FIDELITIES.has(fidelity[corpus]))
				throw new Error(`analyser_models.json: ${id} fidelity ${corpus} ${fidelity[corpus]}`);
		if (!DIRECTIONS.has(entry.better))
			throw new Error(`analyser_models.json: ${id} better ${entry.better}`);
	}
	return analysers;
}

/**
 * The constants of the analyzer scorers, checked.
 * @returns {object} analyzer id → entry.
 * @throws {Error} As checkAnalysers().
 */
function buildAnalysers() {
	const analysers = checkAnalysers(JSON.parse(fs.readFileSync(ANALYSERS_PATH, 'utf8')).analysers);
	analysers.keycraft.model.reference_layouts = keycraftReferenceLayouts();
	return analysers;
}

// Floor: a reference set read as empty must not ship statistics of nothing.
const MIN_KEYCRAFT_LAYOUTS = 100;
const KEYCRAFT_KEYS = 42;

/**
 * keycraft's reference layouts (keycraft_reference.json), checked.
 * @returns {{name: string, type: string, keys: string}[]} The layouts.
 * @throws {Error} On a malformed or short reference set.
 */
function keycraftReferenceLayouts() {
	const { layouts } = JSON.parse(fs.readFileSync(KEYCRAFT_REFERENCE_PATH, 'utf8'));
	if (!Array.isArray(layouts) || layouts.length < MIN_KEYCRAFT_LAYOUTS)
		throw new Error('keycraft_reference.json: too few layouts');
	return layouts.map(({ name, type, keys }) => {
		if (
			typeof name !== 'string' ||
			typeof keys !== 'string' ||
			Array.from(keys).length !== KEYCRAFT_KEYS
		)
			throw new Error(`keycraft_reference.json: ${name} is malformed`);
		return { name, type, keys };
	});
}

// ==========================
// ======= 5/ JS source =====
// ==========================

/**
 * Builds the data object.
 * @returns {object} The data the engine reads.
 */
function buildData() {
	const model = JSON.parse(fs.readFileSync(MODEL_PATH, 'utf8'));
	const weights = JSON.parse(fs.readFileSync(WEIGHTS_PATH, 'utf8'));
	const library = JSON.parse(fs.readFileSync(LIBRARY_PATH, 'utf8'));
	const engine = loadEngine();
	const corpora = buildCorpora(engine, buildAnalysers());
	checkIdealLoad(model.ideal_finger_load);
	// The engine keeps an edited load in the same order (analysis_engine.js idealLoad).
	model.ideal_finger_load_hands = HAND_FINGERS;
	checkKeyboardFormats(model);
	checkRequiredCharacters(model);
	checkSimilarMarkGap(model);
	checkThumbKeys(model);
	checkChangePenalty(weights.change_penalty);
	checkBoardOnlyKeys(model);
	delete model._description;
	return {
		schema_version: 1,
		model,
		geometry: buildGeometry(model),
		boards: buildBoards(model),
		scancodes: buildScancodes(model),
		weights: weights.weights,
		floors: weights.floors,
		grades: weights.grades,
		change_penalty: weights.change_penalty,
		library_sources: library.sources,
		licences: library.licences,
		layouts: buildLibrary(model),
		corpora: corpora.catalogue,
		sources: buildInfoSources(engine),
		corpusTables: corpora.tables,
		analysers: buildAnalysers()
	};
}

/**
 * Builds the complete generated file.
 * @param {object} data - buildData() output.
 * @returns {string} JS source with LF line ends and a final newline.
 */
function buildSource(data) {
	const layoutLines = data.layouts.map((layout) => `\t\t${JSON.stringify(layout)}`).join(',\n');
	const lines = [
		`// ${ANALYZER_REL}/_generated/analysis_data.js`,
		'',
		'// ==========================================',
		'// AUTO-GENERATED — do not edit manually',
		...SOURCES.map(
			(s) =>
				`// Source: ${s.startsWith('..') || s === CORPUS_REGISTER_REL || s.startsWith(ANALYZER_REL) ? s : sharedRel(s)}`
		),
		'// Run: npm run codegen:layout-analysis-data:js',
		'// ==========================================',
		'',
		'// The fingers, keyboards, default weights and layout library of the layout',
		'// analysis engine. Loaded by a <script> tag before analysis_engine.js.',
		'// eslint-disable-next-line no-unused-vars',
		'var LAYOUT_ANALYSIS_DATA = {',
		`\t"schema_version": ${data.schema_version},`,
		`\t"model": ${JSON.stringify(data.model)},`,
		`\t"geometry": ${JSON.stringify(data.geometry)},`,
		`\t"boards": ${JSON.stringify(data.boards)},`,
		`\t"scancodes": ${JSON.stringify(data.scancodes)},`,
		`\t"weights": ${JSON.stringify(data.weights)},`,
		`\t"floors": ${JSON.stringify(data.floors)},`,
		`\t"grades": ${JSON.stringify(data.grades)},`,
		`\t"change_penalty": ${JSON.stringify(data.change_penalty)},`,
		`\t"library_sources": ${JSON.stringify(data.library_sources)},`,
		`\t"licences": ${JSON.stringify(data.licences)},`,
		`\t"corpora": ${JSON.stringify(data.corpora)},`,
		`\t"sources": ${JSON.stringify(data.sources)},`,
		`\t"analysers": ${JSON.stringify(data.analysers)},`,
		'\t"layouts": [',
		layoutLines,
		'\t]',
		'};',
		''
	];
	return lines.join('\n');
}

/**
 * The scan codes alone, for a page that reads a KLC without the analysis (the phone page of the Lab).
 * @param {object} data - buildData() output.
 * @returns {string} JS source with LF line ends and a final newline.
 */
function scancodesSource(data) {
	return [
		`// ${ANALYZER_REL}/_generated/${SCANCODES_FILE}`,
		'',
		'// ==========================================',
		'// AUTO-GENERATED — do not edit manually',
		`// Source: ${sharedRel('layouts/data/keycodes/physical_keys.json')}`,
		'// Run: npm run codegen:layout-analysis-data:js',
		'// ==========================================',
		'',
		'// The key of each scan code, as LAYOUT_ANALYSIS_DATA.scancodes holds them.',
		'// eslint-disable-next-line no-unused-vars',
		`var LAYOUT_SCANCODES = ${JSON.stringify(data.scancodes)};`,
		''
	].join('\n');
}

/**
 * Writes the generated files.
 */
function main() {
	console.log('codegen:layout-analysis-data:js — generating the layout analysis data…');
	fs.mkdirSync(path.dirname(OUT_PATH), { recursive: true });
	const data = buildData();
	fs.writeFileSync(OUT_PATH, buildSource(data));
	fs.writeFileSync(path.join(path.dirname(OUT_PATH), SCANCODES_FILE), scancodesSource(data));
	for (const [id, table] of Object.entries(data.corpusTables))
		fs.writeFileSync(
			path.join(CORPUS_OUT_DIR, `corpus_${id}.js`),
			corpusSource(
				id,
				table,
				data.corpora.find((corpus) => corpus.id === id)
			)
		);
	console.log(`codegen:layout-analysis-data:js — wrote ${OUT_PATH}`);
}

if (require.main === module) main();

module.exports = {
	ENGINE_PATH,
	checkAnalysers,
	COUNTED_AS,
	countTableCounts,
	loadEngine,
	COUNT_TABLE_FORMAT,
	COUNT_TABLE_VERSION,
	COUNT_TABLE_MAX_WORDS,
	CORPUS_TITLE_KEY_PREFIX,
	wordListWords,
	buildData,
	buildSource,
	corpusSource,
	corpusText,
	restoreDeadKeyPairs,
	wordListCounts,
	OUT_PATH
};
