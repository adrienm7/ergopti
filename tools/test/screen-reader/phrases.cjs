// tools/test/screen-reader/phrases.cjs

/**
 * ==============================================================================
 * MODULE: Screen Reader Phrase Matching
 * DESCRIPTION:
 * Judges what a real screen reader said (NVDA, VoiceOver or Orca, driven by
 * Guidepup in tools/test/screen-reader/run.cjs) against what the page's
 * accessibility tree says it should hear: each heading with its level, each
 * landmark with its name, each focused control with its name, role and state,
 * and each live region's new text. Pure, so test-screen-reader-phrases.cjs
 * proves without a reader that a wrong name, role, level or state, or a
 * silent live region, is refused.
 *
 * The three readers word the same fact differently (« Title, heading, level 1 »
 * for NVDA, « heading level 1, Title » for VoiceOver, « Title heading level 1 »
 * for Orca), so a phrase is matched on its words, not its order: it must hold
 * the accessible name and one of the reader's words for the role and state.
 * ==============================================================================
 */

'use strict';

// The longest part of a name matched: a reader may cut a long name, and a
// prefix this long still tells two controls apart.
const NAME_PREFIX_CHARACTERS = 48;
// The words a reader may say for one symbol of a name (« 🛑 » is « stop sign »,
// « 🖥 » « desktop computer », « 👉 » « backhand index pointing right »).
const SYMBOL_WORDS = 4;

/**
 * Lower case, accents kept, punctuation and repeated spaces folded, so « Title, »
 * and « title » compare equal and « É » stays itself (the pages are French).
 * @param {string} text
 * @returns {string}
 */
function normalize(text) {
	return String(text ?? '')
		.normalize('NFC')
		.toLowerCase()
		.replace(/[   ]/g, ' ')
		.replace(/[|¦:;,.!?'"’‘`«»“”\-‐–—·_()[\]{}\\^~/*+=<>…]/g, ' ')
		.replace(/\s+/g, ' ')
		.trim();
}

// The words each role is spoken with, in any of the three readers (English
// voices, as the hosted runners are set). A role absent here is matched on its
// name alone.
const ROLE_WORDS = Object.freeze({
	button: /\bbutton\b/,
	link: /\blink\b/,
	checkbox: /\bcheck ?box\b/,
	radio: /\bradio\b/,
	textbox: /\b(edit|edit text|text field|text|entry|editable)\b/,
	searchbox: /\b(search|edit|text field|entry)\b/,
	combobox: /\b(combo ?box|pop ?up|menu button|list box|collapsed|expanded)\b/,
	slider: /\bslider\b/,
	spinbutton: /\b(spin ?button|stepper|incrementable|edit|text field|entry)\b/,
	switch: /\b(switch|toggle|check ?box|on|off)\b/,
	tab: /\btab\b/,
	menuitem: /\bmenu ?item\b/,
	option: /\b(option|list ?item|selected|not selected)\b/,
	// NVDA says an ARIA listbox as « list » (its LIST role), Orca and VoiceOver
	// as « list box ».
	listbox: /\blist( ?box)?\b/,
	heading: /\bheading\b/,
	banner: /\bbanner\b/,
	contentinfo: /\b(content ?info|footer)\b/,
	main: /\bmain\b/,
	navigation: /\bnavigation\b/,
	region: /\bregion\b/,
	complementary: /\bcomplementary\b/,
	search: /\bsearch\b/,
	form: /\bform\b/
});

// Orca says a page's footer as « information », alone between two pauses. The
// word is ordinary in a page's text, so only that whole part of a phrase counts.
const ORCA_CONTENTINFO = /(?:^|,)\s*information\s*(?:,|$)/i;

// The landmark roles the readers' landmark commands visit.
const LANDMARK_ROLES = Object.freeze([
	'banner',
	'navigation',
	'main',
	'contentinfo',
	'region',
	'complementary',
	'search',
	'form'
]);

/**
 * A pattern that finds a name's words in a phrase, whole and in order, said
 * the way the readers say them: each symbol of the name (an emoji, an arrow,
 * « + », « % », « # », the dot of a version) may be said as up to SYMBOL_WORDS
 * words or not at all (NVDA: « 🔐 » is « locked with key », « → » « flèche
 * droite », « Ergopti+ » « Ergopti plus », « dev.150 » « dev dot 150 »), and a
 * word may be split or joined where its letters change case or turn to digits
 * (« KLAnext » is said « KL Anext », « v0 » « v 0 », « 1 Letter » « 1Letter »).
 * No word is ever added where the name has none, and a name made of symbols
 * only has no word to find, so a control named by a glyph alone is refused.
 * @param {string} name - The accessible name, as the tree gives it.
 * @returns {RegExp|null}
 */
function symbolTolerantPattern(name) {
	const text = String(name ?? '')
		.normalize('NFC')
		.replace(/(\p{Ll})(\p{Lu})/gu, '$1 $2')
		.replace(/(\p{Lu})(\p{Lu}\p{Ll})/gu, '$1 $2')
		.replace(/(\p{L})(\p{N})|(\p{N})(\p{L})/gu, (_, a, b, c, d) => (a ? a + ' ' + b : c + ' ' + d))
		.toLowerCase();
	const words = [];
	const joins = [];
	for (const [, word, gap] of text.matchAll(/([\p{L}\p{N}]+)([^\p{L}\p{N}]*)/gu)) {
		words.push(word);
		const symbol = /\S/u.test(gap);
		joins.push(symbol ? '\\s*(?:\\S+\\s+){0,' + SYMBOL_WORDS + '}' : '\\s*');
	}
	if (words.length === 0) return null;
	let body = words[0];
	for (let index = 1; index < words.length; index++) body += joins[index - 1] + words[index];
	return new RegExp('(?:^|\\s)' + body + '(?=\\s|$)', 'u');
}

/**
 * Whether a phrase holds a name: the whole normalized name, or its first
 * NAME_PREFIX_CHARACTERS characters cut at a word, each also as the readers
 * say its symbols and word joins (symbolTolerantPattern).
 * @param {string} phrase - Already normalized.
 * @param {string} name
 * @returns {boolean}
 */
function holdsName(phrase, name) {
	const wanted = normalize(name);
	if (wanted === '') return true;
	if (phrase.includes(wanted)) return true;
	const held = (text) => {
		const pattern = symbolTolerantPattern(text);
		return pattern !== null && pattern.test(phrase);
	};
	if (held(name)) return true;
	if (wanted.length <= NAME_PREFIX_CHARACTERS) return false;
	const cut = wanted.slice(0, NAME_PREFIX_CHARACTERS).replace(/\s+\S*$/, '');
	if (cut.length > 0 && phrase.includes(cut)) return true;
	const rawCut = String(name)
		.slice(0, NAME_PREFIX_CHARACTERS)
		.replace(/\s+\S*$/, '');
	return rawCut.length > 0 && held(rawCut);
}

/**
 * Why one spoken phrase does not announce one heading, or null when it does.
 * @param {string} spoken
 * @param {{name: string, level: number}} heading
 * @returns {string|null}
 */
function headingMismatch(spoken, heading) {
	const phrase = normalize(spoken);
	if (!ROLE_WORDS.heading.test(phrase)) return 'no « heading »';
	if (!new RegExp('\\b' + heading.level + '\\b').test(phrase)) return 'not level ' + heading.level;
	if (!holdsName(phrase, heading.name)) return 'not its name';
	return null;
}

/**
 * Why VoiceOver's phrase does not announce one heading, or null when it does. A heading
 * made of several parts (a number, a key, a link) is said whole, with the depth of the
 * parts, one less than the heading's level, around each: « heading level 3 247 level 2
 * actions to assign. level 2 2 items » is « 247 actions to assign. » at level 3. Past
 * ten parts it stops and counts the others (« level 2 V level 2 2 more items »): what it
 * said must then be the beginning of the name, word for word.
 * @param {string} spoken
 * @param {{name: string, level: number}} heading
 * @returns {string|null}
 */
function voiceOverHeadingMismatch(spoken, heading) {
	const reason = headingMismatch(spoken, heading);
	if (reason === null) return null;
	const depth = new RegExp('(?<!heading )\\blevel ' + (heading.level - 1) + '\\b', 'g');
	const phrase = normalize(normalize(spoken).replace(depth, ' '));
	const cut = /^heading level (\d) (.+) \d+ more items\b/.exec(phrase);
	if (cut && Number(cut[1]) === heading.level && normalize(heading.name).startsWith(cut[2] + ' '))
		return null;
	return headingMismatch(phrase, heading);
}

/**
 * Why one spoken phrase does not announce one landmark, or null when it does.
 * @param {string} spoken
 * @param {{role: string, name: string}} landmark
 * @returns {string|null}
 */
function landmarkMismatch(spoken, landmark) {
	const phrase = normalize(spoken);
	const words = ROLE_WORDS[landmark.role];
	if (!words) throw new Error('No reader words for the landmark role ' + landmark.role);
	const said =
		words.test(phrase) || (landmark.role === 'contentinfo' && ORCA_CONTENTINFO.test(spoken));
	if (!said) return 'no role word for ' + landmark.role;
	if (!holdsName(phrase, landmark.name)) return 'not its name';
	return null;
}

// What Orca says before the content it lands on: what it leaves, and what it enters.
const ORCA_ENTERING =
	/^(?:leaving .*|main content|banner|information|article|panel|navigation|search|complementary content)$/i;

/**
 * Why Orca's phrase does not announce one landmark, or null when it does. When the first
 * thing in a region has the region's own name (its heading, a group), Orca leaves the
 * name to that thing and the role with it (generator.py,
 * _generate_accessible_label_and_name, and speech_generator.py, _generate_region,
 * Orca 51): « Settings, heading 2 » is its whole announcement of the region « Settings ».
 * @param {string} spoken
 * @param {{role: string, name: string}} landmark
 * @returns {string|null}
 */
function orcaLandmarkMismatch(spoken, landmark) {
	// « main » is also a word of the pages: a region named « … a key's main role » passed
	// for the main landmark, and its own announcement was then missing.
	if (landmark.role === 'main' && !/\bmain content\b/i.test(spoken)) return 'no role word for main';
	const reason = landmarkMismatch(spoken, landmark);
	const name = normalize(landmark.name);
	if (reason === null || landmark.role !== 'region' || !name) return reason;
	const parts = spoken.split(',').map((part) => part.trim());
	const content = parts.slice(parts.findIndex((part) => part && !ORCA_ENTERING.test(part)));
	const isItsName = content.some((_, at) => normalize(content.slice(0, at + 1).join(' ')) === name);
	return isItsName ? null : reason;
}

/**
 * Why the phrases said when a control took the focus do not announce it, or
 * null when they do: its name, a word for its role, and its checked, pressed,
 * expanded or disabled state when it has one. Orca says « expanded » of a combo
 * box only from inside it (51.1, _generate_combo_box): on the box itself it says
 * that a list opens and what is chosen, as for the native ones of GTK, so that is
 * what it is held to.
 * @param {string} spoken - Every phrase said after the key, joined.
 * @param {{role: string, name: string, checked?: boolean|'mixed', pressed?: boolean,
 *   expanded?: boolean, disabled?: boolean, value?: string}} control
 * @param {string} [reader] - The reader's name.
 * @returns {string|null}
 */
function controlMismatch(spoken, control, reader = '') {
	const phrase = normalize(spoken);
	// A focusable element with no widget role (a scrolling text, a heading the
	// page moves the focus to) is read by its content, which its snapshot
	// does not name: nothing to compare.
	if (!ROLE_WORDS[control.role] && !normalize(control.name)) return null;
	if (!control.name || !normalize(control.name)) return 'the control has no accessible name';
	// A name of symbols alone (« ↺ ») is said as the symbol's own name
	// (« anticlockwise open circle arrow »), not as what the control does.
	if (!/[\p{L}\p{N}]/u.test(control.name)) return 'its name « ' + control.name + ' » has no word';
	if (!holdsName(phrase, control.name)) return 'not its name « ' + control.name + ' »';
	const words = ROLE_WORDS[control.role];
	if (words && !words.test(phrase)) return 'no role word for ' + control.role;
	if (control.checked === true) {
		const saidUnchecked = /\b(not checked|unchecked)\b/.test(phrase);
		const saidChecked = /\bchecked\b/.test(phrase.replace(/\b(not checked|unchecked)\b/g, ''));
		if (saidUnchecked || !(saidChecked || /\b(on|selected)\b/.test(phrase)))
			return 'not said checked';
	}
	if (control.checked === false && !/\b(not checked|unchecked|off|not selected)\b/.test(phrase))
		return 'not said unchecked';
	if (control.pressed === true && !/\b(pressed|selected|on)\b/.test(phrase))
		return 'not said pressed';
	const orcaCombo = reader === 'orca' && control.role === 'combobox';
	if (orcaCombo && !/\bopens (popup|listbox|menu|tree|grid|dialog)\b/.test(phrase))
		return 'not said to open a list';
	if (orcaCombo && control.value && !holdsName(phrase, control.value))
		return 'not its value « ' + control.value + ' »';
	if (control.expanded === true && !orcaCombo && !/\bexpanded\b/.test(phrase))
		return 'not said expanded';
	if (control.expanded === false && !/\bcollapsed\b/.test(phrase)) return 'not said collapsed';
	if (control.disabled === true && !/\b(unavailable|dimmed|disabled|grayed|greyed)\b/.test(phrase))
		return 'not said unavailable';
	return null;
}

/**
 * Why the phrases said as an arrow moved through the list a field drives do not
 * tell which choice is active, or null when they do. The focus stays in the field,
 * so nothing else tells a blind user where they are.
 *
 * A search field is refused as such. WebKit, the engine of the windows on Linux and
 * macOS, follows the active choice of a combo box and of a text box, never of a search
 * field: with Orca 51.1, WebKitGTK 2.52.6 said nothing of it, and its page crashed when
 * the field also named its list (aria-controls). Chromium and Firefox say it.
 * @param {string} spoken - Every phrase said after the key, joined.
 * @param {string} role - The field's role.
 * @param {string|null} choice - The active choice's name; null when the field points at none.
 * @returns {string|null}
 */
function choiceMismatch(spoken, role, choice) {
	if (role === 'searchbox') return 'a search field tells no active choice in WebKit';
	if (choice === null) return 'the arrow points at no choice';
	if (!normalize(choice)) return 'the active choice has no accessible name';
	return holdsName(normalize(spoken), choice)
		? null
		: 'active choice not said: « ' + choice.slice(0, 80) + ' »';
}

/**
 * Matches the expected items, in order, against the phrases a reader said
 * while it moved through them; a phrase may announce something the
 * expectation leaves out (a frame's heading, a landmark the tree folds), so
 * the expected items are a subsequence of the phrases.
 * @param {string[]} phrases - One per move.
 * @param {object[]} expected
 * @param {function(string, object): (string|null)} mismatch
 * @param {function(object): string} describe
 * @param {{nested?: boolean}} [options] - nested: one phrase may announce an item, then
 *   those that start inside it, each in the words the one before left.
 * @returns {string[]} One problem per expected item no later phrase announced.
 */
function subsequenceProblems(phrases, expected, mismatch, describe, { nested = false } = {}) {
	const problems = [];
	const left = [...phrases];
	let next = 0;
	for (const item of expected) {
		let found = -1;
		for (let index = next; index < left.length; index++)
			if (mismatch(left[index], item) === null) {
				found = index;
				break;
			}
		if (found === -1) problems.push('not announced in order: ' + describe(item));
		else if (nested) {
			left[found] = afterItem(left[found], item, mismatch);
			next = found;
		} else next = found + 1;
	}
	return problems;
}

/**
 * What a phrase still says after the shortest beginning that announces an item.
 * NVDA says a landmark and the one that starts inside it in one move (« content info
 * landmark, Site map, navigation landmark »), and its next move is past both.
 * @param {string} phrase
 * @param {object} item
 * @param {function(string, object): (string|null)} mismatch
 * @returns {string}
 */
function afterItem(phrase, item, mismatch) {
	const parts = phrase.split(',');
	for (let count = 1; count <= parts.length; count++)
		if (mismatch(parts.slice(0, count).join(','), item) === null)
			return parts.slice(count).join(',');
	return '';
}

/**
 * The headings a reader's next-heading walk did not announce.
 * @param {string[]} phrases
 * @param {{name: string, level: number}[]} headings
 * @param {string} [reader] - The reader's name: VoiceOver words a heading's parts its own way.
 * @returns {string[]}
 */
function headingProblems(phrases, headings, reader = '') {
	return subsequenceProblems(
		phrases,
		headings,
		reader === 'voiceover' ? voiceOverHeadingMismatch : headingMismatch,
		(heading) => 'heading level ' + heading.level + ' « ' + heading.name + ' »'
	);
}

/**
 * The landmarks a reader's next-landmark walk did not announce.
 * @param {string[]} phrases
 * @param {{role: string, name: string}[]} landmarks
 * @param {string} [reader] - The reader's name: Orca words a region its own way.
 * @returns {string[]}
 */
function landmarkProblems(phrases, landmarks, reader = '') {
	return subsequenceProblems(
		phrases,
		landmarks.filter((landmark) => LANDMARK_ROLES.includes(landmark.role)),
		reader === 'orca' ? orcaLandmarkMismatch : landmarkMismatch,
		(landmark) => landmark.role + (landmark.name ? ' « ' + landmark.name + ' »' : ''),
		{ nested: true }
	);
}

/**
 * The live-region texts a reader did not say once they changed.
 * @param {string} spoken - Every phrase said after the change, joined.
 * @param {string[]} texts - The new text of each live region that changed.
 * @returns {string[]}
 */
function liveRegionProblems(spoken, texts) {
	const phrase = normalize(spoken);
	return texts
		.filter((text) => normalize(text) !== '')
		.filter((text) => !holdsName(phrase, text))
		.map((text) => 'live region not said: « ' + text.slice(0, 80) + ' »');
}

/**
 * The live-region problems of texts that entered the reader's tree together
 * with their region (a region created or shown with its text): NVDA and Orca
 * announce a change only inside a region they already hold, so such a text
 * is never said (2026-12-13: the config cleanup, the
 * download window, the install panel, the metrics banners, the hotstring
 * editor's selection count).
 * @param {string[]} texts
 * @returns {string[]}
 */
function liveRegionAppearedProblems(texts) {
	return texts
		.filter((text) => normalize(text) !== '')
		.map((text) => 'live region shown with its text: « ' + text.slice(0, 80) + ' »');
}

/**
 * A line of a Playwright aria snapshot without the quotes it takes when a name holds
 * « : » or « # », a sign of YAML: « - 'heading "A: b"' ». Read with them, such a line
 * held nothing: its heading was not expected, and a Tab walk ended on its control.
 * @param {string} line
 * @returns {string}
 */
const unquoted = (line) =>
	line.replace(/^(\s*- )'((?:[^']|'')*)'/, (_, dash, key) => dash + key.replace(/''/g, "'"));

/**
 * Parses the first line of a Playwright aria snapshot of one element
 * (« - checkbox "Name" [checked] ») into its role, name and states.
 * @param {string} snapshot
 * @returns {{role: string, name: string, checked?: boolean|'mixed', pressed?: boolean,
 *   expanded?: boolean, disabled?: boolean, level?: number}|null}
 */
function parseSnapshotLine(snapshot) {
	const line = unquoted(String(snapshot || '').split('\n')[0]);
	const match = /^\s*- ([a-z]+)(?: "((?:[^"\\]|\\.)*)")?((?: \[[^\]]+\])*)/.exec(line);
	if (!match) return null;
	const control = { role: match[1], name: (match[2] || '').replace(/\\(.)/g, '$1') };
	for (const [, state] of (match[3] || '').matchAll(/\[([^\]]+)\]/g)) {
		const [key, value] = state.split('=');
		if (key === 'checked') control.checked = value === 'mixed' ? 'mixed' : value !== 'false';
		else if (key === 'pressed') control.pressed = value !== 'false';
		else if (key === 'expanded') control.expanded = value !== 'false';
		else if (key === 'disabled') control.disabled = value !== 'false';
		else if (key === 'level') control.level = Number(value);
	}
	if (control.role === 'checkbox' && control.checked === undefined) control.checked = false;
	return control;
}

/**
 * What a combo box holds, by its Playwright aria snapshot: the text typed in it, or
 * the option chosen in it.
 * @param {string} snapshot - « - combobox "Name" [expanded]: text », or the options below it.
 * @returns {string} Empty when it holds nothing.
 */
function chosenValue(snapshot) {
	const [first, ...options] = String(snapshot || '')
		.split('\n')
		.map(unquoted);
	const typed = /^\s*- combobox(?: "(?:[^"\\]|\\.)*")?(?: \[[^\]]+\])*: (.+)$/.exec(first);
	if (typed) return typed[1].replace(/^(["'])(.*)\1$/, '$2');
	const chosen = options.find((line) => /^\s*- option .*\[selected\]/.test(line));
	const name = /option "((?:[^"\\]|\\.)*)"/.exec(chosen ?? '');
	return name ? name[1].replace(/\\(.)/g, '$1') : '';
}

/**
 * The headings and landmarks of a Playwright aria snapshot of a page, in
 * document order: « - heading "Name" [level=2] », « - navigation "Name": ».
 * @param {string} snapshot
 * @returns {{headings: {name: string, level: number}[], landmarks: {role: string, name: string}[]}}
 */
function outlineOfSnapshot(snapshot) {
	const headings = [];
	const landmarks = [];
	for (const line of String(snapshot || '').split('\n')) {
		const item = parseSnapshotLine(line);
		if (!item) continue;
		if (item.role === 'heading' && item.level)
			headings.push({ name: item.name, level: item.level });
		else if (LANDMARK_ROLES.includes(item.role)) {
			// An unnamed region or form is no landmark (ARIA 1.2).
			if ((item.role === 'region' || item.role === 'form') && !item.name) continue;
			landmarks.push({ role: item.role, name: item.name });
		}
	}
	return { headings, landmarks };
}

module.exports = {
	LANDMARK_ROLES,
	NAME_PREFIX_CHARACTERS,
	ROLE_WORDS,
	choiceMismatch,
	chosenValue,
	controlMismatch,
	headingMismatch,
	headingProblems,
	landmarkMismatch,
	landmarkProblems,
	liveRegionAppearedProblems,
	liveRegionProblems,
	normalize,
	outlineOfSnapshot,
	parseSnapshotLine
};
