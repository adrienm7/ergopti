// packages/features/hotstrings/src/web/output_tokens.js

/**
 * ==============================================================================
 * MODULE: Hotstring Output Tokens (web)
 * DESCRIPTION:
 * Reads a hotstring output the way the three drivers do: {name} and {name N}
 * press a key of the send_keys.json vocabulary, {U+XXXX} types a code point,
 * {{} and {}} type a brace, a line break is Enter and a tab is Tab; anything
 * else is literal text. It is the browser port of parse_output in
 * apps/ergoptia/_shared/platform/input/send_input.lua (Windows:
 * SendKeysParseOutput), and it replays the same corpus,
 * apps/ergoptia/_shared/tests/corpus/hotstrings/output_token_vectors.json.
 *
 * FEATURES & RATIONALE:
 * 1. The catalogue writes invisible and combining characters as {U+XXXX}
 *    (a no-break space, a zero-width joiner), which @ergopti/hotstrings-web
 *    would type as the literal text; reading the drivers' grammar first gives
 *    the visitor the character the drivers type.
 * 2. toMatcherOutput re-escapes the typed text in hotstrings-web's own
 *    placeholder syntax ({{ and }}), so a literal brace never becomes a
 *    placeholder there.
 * 3. Pure: the vocabulary is a parameter (index.json outputVocabulary, the
 *    projection of send_keys.json), never a constant of this file; its index
 *    is cached per object only, so nothing is shared between callers.
 * 4. Fail fast: a vocabulary of the wrong shape or a non-string output throws.
 * ==============================================================================
 */

// ============================
// ======= 1/ Grammar =========
// ============================

// A {U+XXXX} group, its hex digits captured.
const UNICODE_GROUP = /^[Uu]\+([0-9A-Fa-f]+)$/;
// The longest {U+XXXX} the drivers accept.
const UNICODE_MAX_DIGITS = 6;
const UNICODE_MAX = 0x10ffff;
// A {name N} group (Lua `^(%w[%w_]*) ([1-9]%d*)$`) and a bare {name}.
const REPEATED_KEY_GROUP = /^([A-Za-z0-9][A-Za-z0-9_]*) ([1-9][0-9]*)$/;
const KEY_GROUP = /^([A-Za-z0-9][A-Za-z0-9_]*)$/;
// The characters at which plain text stops.
const SPECIAL = /[{\r\n\t]/g;

/**
 * Whether a code point is a C0 or C1 control character.
 * @param {number} code - A code point.
 * @returns {boolean}
 */
function isControl(code) {
	return code <= 0x1f || (code >= 0x7f && code <= 0x9f);
}

// One index per vocabulary object: a catalogue parses thousands of outputs.
const indexed = new WeakMap();

/**
 * Checks the vocabulary and indexes its ids and aliases, once per object.
 * @param {{maxRepeat: number, keys: string[][]}} vocabulary - index.json outputVocabulary.
 * @returns {{maxRepeat: number, byName: Map<string, string>}}
 */
function indexVocabulary(vocabulary) {
	if (vocabulary && indexed.has(vocabulary)) return indexed.get(vocabulary);
	if (
		!vocabulary ||
		!Number.isInteger(vocabulary.maxRepeat) ||
		vocabulary.maxRepeat < 1 ||
		!Array.isArray(vocabulary.keys)
	)
		throw new TypeError('output tokens: the vocabulary is not index.json outputVocabulary');
	const byName = new Map();
	for (const names of vocabulary.keys) {
		if (!Array.isArray(names) || names.length === 0 || names.some((n) => typeof n !== 'string'))
			throw new TypeError('output tokens: a vocabulary key is not [id, ...aliases]');
		// The first entry naming a token wins, as find_entry walks the list in order.
		for (const name of names) if (!byName.has(name)) byName.set(name, names[0]);
	}
	const words = { maxRepeat: vocabulary.maxRepeat, byName };
	indexed.set(vocabulary, words);
	return words;
}

/**
 * Reads the inside of one {group} (read_output_group).
 * @param {string} inner - The text between the braces.
 * @param {{maxRepeat: number, byName: Map<string, string>}} vocabulary
 * @returns {{text: string}|{key: string, count: number}|null}
 */
function readGroup(inner, vocabulary) {
	const hex = UNICODE_GROUP.exec(inner);
	if (hex) {
		if (hex[1].length > UNICODE_MAX_DIGITS) return null;
		const code = parseInt(hex[1], 16);
		if (code > UNICODE_MAX || (code >= 0xd800 && code <= 0xdfff) || isControl(code)) return null;
		return { text: String.fromCodePoint(code) };
	}
	let name;
	let count = 1;
	const repeated = REPEATED_KEY_GROUP.exec(inner);
	if (repeated) {
		name = repeated[1];
		count = Number(repeated[2]);
	} else {
		const bare = KEY_GROUP.exec(inner);
		if (!bare) return null;
		name = bare[1];
	}
	if (count > vocabulary.maxRepeat) return null;
	// Only A to Z is lowered, as on every driver.
	const key = vocabulary.byName.get(name.replace(/[A-Z]/g, (c) => c.toLowerCase()));
	return key ? { key, count } : null;
}

// ============================
// ======= 2/ Parser ==========
// ============================

/**
 * Parses a hotstring output into what it types and what it presses.
 * @param {string} output - The output as the catalogue holds it.
 * @param {{maxRepeat: number, keys: string[][]}} vocabulary - index.json outputVocabulary.
 * @returns {{tokens: Array<{text: string}|{key: string, count: number}>, text: string, hasKeys: boolean}}
 *   `text` is the typed text alone; `hasKeys` says a key is pressed.
 * @throws {TypeError} On a non-string output or an invalid vocabulary.
 */
export function parseOutput(output, vocabulary) {
	const words = indexVocabulary(vocabulary);
	if (typeof output !== 'string') throw new TypeError('output tokens: an output must be a string');
	const tokens = [];
	let typed = '';
	let hasKeys = false;
	const pushText = (text) => {
		typed += text;
		const last = tokens[tokens.length - 1];
		if (last && 'text' in last) last.text += text;
		else tokens.push({ text });
	};
	const pushKey = (key, count) => {
		hasKeys = true;
		tokens.push({ key, count });
	};
	let index = 0;
	while (index < output.length) {
		SPECIAL.lastIndex = index;
		const found = SPECIAL.exec(output);
		if (!found) {
			pushText(output.slice(index));
			break;
		}
		const at = found.index;
		if (at > index) pushText(output.slice(index, at));
		const char = output[at];
		index = at + 1;
		if (char === '\t') pushKey('tab', 1);
		else if (char === '\r' || char === '\n') {
			if (char === '\r' && output[index] === '\n') index += 1;
			pushKey('enter', 1);
		} else if (output.startsWith('{{}', at)) {
			pushText('{');
			index = at + 3;
		} else if (output.startsWith('{}}', at)) {
			pushText('}');
			index = at + 3;
		} else {
			const close = output.indexOf('}', index);
			const group = close === -1 ? null : readGroup(output.slice(index, close), words);
			if (group && 'text' in group) {
				pushText(group.text);
				index = close + 1;
			} else if (group) {
				pushKey(group.key, group.count);
				index = close + 1;
			} else {
				// Only the brace: what follows may still hold a real token.
				pushText('{');
			}
		}
	}
	return { tokens, text: typed, hasKeys };
}

/**
 * The output @ergopti/hotstrings-web's matcher takes for a catalogue output:
 * its typed text, braces escaped in that engine's placeholder syntax.
 * @param {string} output - The output as the catalogue holds it.
 * @param {{maxRepeat: number, keys: string[][]}} vocabulary - index.json outputVocabulary.
 * @returns {string}
 * @throws {RangeError} When the output presses a key, which the matcher cannot type.
 */
export function toMatcherOutput(output, vocabulary) {
	const parsed = parseOutput(output, vocabulary);
	if (parsed.hasKeys)
		throw new RangeError(
			`output tokens: ${JSON.stringify(output)} presses a key, which a text expansion cannot type`
		);
	return parsed.text.replace(/[{}]/g, (brace) => brace + brace);
}
