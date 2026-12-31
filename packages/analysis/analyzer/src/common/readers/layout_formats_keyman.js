// packages/analysis/analyzer/src/common/readers/layout_formats_keyman.js

/**
 * ==============================================================================
 * MODULE: Keyman Keyboards
 * DESCRIPTION:
 * Reads the source of a Keyman keyboard (.kmn), the program of the languages
 * no system has a layout for. It joins the readers of layout_formats.js, which
 * this file is loaded after.
 *
 * FEATURES & RATIONALE:
 * 1. Keyman is a language of rules, not a table. What it writes from one key,
 *    and what a dead key makes of the next one, is read; a rule that looks
 *    further back is named as left aside.
 * 2. The first rule of a key wins, and a key without a rule types what it does
 *    on a US keyboard: both are Keyman's own ways.
 * 3. A keyboard often shows a sign and remembers that it was a dead key: the
 *    dead key of the layout is named after both, and gives the sign back with
 *    the space bar.
 * ==============================================================================
 */

(function () {
	'use strict';

	const { fail, start, put, slug } = LAYOUT_FORMATS.BUILD;
	const { PLACES, complete } = LAYOUT_US_KEYS;
	const SHIFT = 1;
	const ALTGR = 2;

	// =========================
	// ======= 1/ Keyman =======
	// =========================

	/** Keyman's names of the keys of a US keyboard, beyond the letters and the digits (K_A, K_1). */
	const KEYMAN_KEYS = Object.freeze({
		K_BKQUOTE: 'Backquote',
		K_HYPHEN: 'Minus',
		K_EQUAL: 'Equal',
		K_LBRKT: 'BracketLeft',
		K_RBRKT: 'BracketRight',
		K_BKSLASH: 'Backslash',
		K_COLON: 'Semicolon',
		K_QUOTE: 'Quote',
		K_COMMA: 'Comma',
		K_PERIOD: 'Period',
		K_SLASH: 'Slash',
		K_SPACE: 'Space',
		K_OE2: 'IntlBackslash'
	});
	// The parts of a line, in the order they are tried.
	const KEYMAN_TOKEN =
		/\s*(?:'([^']*)'|"([^"]*)"|\[([^\]]*)\]|U\+([0-9A-Fa-f]{1,6})|(\.\.)|(>)|(\+)|(\$?&?[\w-]+)\s*\(([^)]*)\)|([^\s'"[\]>+()]+))/y;
	// The words of a rule that change nothing of what is typed.
	const KEYMAN_SILENT = ['nul', 'return', 'beep', 'match', 'nomatch', 'use', 'group'];

	/** A line without its comment, a « c » alone outside of quotes. */
	function keymanUncommented(raw) {
		let line = '';
		for (const part of raw.match(/'[^']*'|"[^"]*"|[^'"]+|['"]/g) || []) {
			const comment = /^['"]./.test(part) ? null : /(?:^|\s)c(?:\s|$)/i.exec(part);
			// Right after a quote, « c » is only a comment with a space before it.
			if (comment && (comment.index > 0 || line === '' || /^\s/.test(part)))
				return line + part.slice(0, comment.index);
			line += part;
		}
		return line;
	}

	/** The lines of a source: comments out, continued lines joined, those of the web alone left out. */
	function keymanLines(text) {
		const lines = [];
		let open = '';
		for (const raw of text.replace(/\r/g, '').split('\n')) {
			const line = open + keymanUncommented(raw);
			// A « \ » at the end goes on with the next line; one that ends a comment does not.
			const goesOn = /\\\s*$/.exec(line);
			open = goesOn ? `${line.slice(0, goesOn.index)} ` : '';
			if (goesOn) continue;
			const only = /^\s*\$(\w+):\s*/.exec(line);
			if (only && !/^keyman(only)?$/i.test(only[1])) continue;
			const rule = line.slice(only ? only[0].length : 0).trim();
			if (rule !== '') lines.push(rule);
		}
		return lines;
	}

	/** One parsed part of a line. */
	function keymanToken(found) {
		const [, single, double, key, hex, range, gives, plus, name, inside, word] = found;
		const text = single ?? double;
		if (text !== undefined) return { is: 'text', text };
		if (key !== undefined) return { is: 'key', key: key.trim() };
		if (hex !== undefined) return { is: 'text', text: String.fromCodePoint(parseInt(hex, 16)) };
		if (range) return { is: 'range' };
		if (gives) return { is: 'gives' };
		if (plus) return { is: 'plus' };
		if (name) return { is: 'call', name: name.toLowerCase(), inside: inside.trim() };
		return { is: 'word', word: word.toLowerCase() };
	}

	/** Splits a line into its parts, or refuses it with its number of characters read. */
	function keymanTokens(line) {
		const out = [];
		KEYMAN_TOKEN.lastIndex = 0;
		const text = line.trimEnd();
		while (KEYMAN_TOKEN.lastIndex < text.length) {
			const at = KEYMAN_TOKEN.lastIndex;
			const found = KEYMAN_TOKEN.exec(text);
			if (!found) fail('format_invalid', `kmn ${text.slice(at).trim()}`);
			out.push(keymanToken(found));
		}
		return out;
	}

	/** The elements of a store: one per character, key or dead key, the ranges opened. */
	function keymanStore(tokens, stores) {
		const out = [];
		for (let i = 0; i < tokens.length; i++) {
			const token = tokens[i];
			const last = out[out.length - 1];
			if (token.is === 'text')
				out.push(...Array.from(token.text, (text) => ({ is: 'text', text })));
			else if (token.is === 'call' && ['outs', 'any'].includes(token.name))
				out.push(...(stores.get(token.inside.toLowerCase()) || []));
			else if (token.is === 'range' && last && tokens[i + 1]) {
				const next = tokens[++i];
				out.push(...keymanRange(last, next));
			} else out.push(token);
		}
		return out;
	}

	/** What follows the start of a range, its end included: letters by their code, keys by their name. */
	function keymanRange(from, to) {
		const out = [];
		const between = (a, b, make) => {
			for (let i = a.codePointAt(0) + 1; i <= b.codePointAt(0); i++)
				out.push(make(String.fromCodePoint(i)));
		};
		if (from.is === 'text' && to.is === 'text') {
			between(from.text, Array.from(to.text)[0], (text) => ({ is: 'text', text }));
			out.push(
				...Array.from(to.text)
					.slice(1)
					.map((text) => ({ is: 'text', text }))
			);
		} else if (from.is === 'key' && to.is === 'key') {
			const a = /^(.*K_)(\w)$/.exec(from.key);
			const b = /^(.*K_)(\w)$/.exec(to.key);
			if (a && b) between(a[2], b[2], (letter) => ({ is: 'key', key: a[1] + letter }));
		}
		return out;
	}

	/** The physical key of a name (K_A, K_1, K_oE2), or undefined for a key no computer has. */
	function keymanCode(name) {
		const plain = name.toUpperCase();
		if (/^K_[A-Z]$/.test(plain)) return `Key${plain[2]}`;
		return /^K_\d$/.test(plain) ? `Digit${plain[2]}` : KEYMAN_KEYS[plain];
	}

	/** The level some modifiers reach, or null for one no layer has: Ctrl alone, Caps Lock. */
	function keymanLevel(words) {
		const held = new Set(words.map((word) => word.toUpperCase()));
		held.delete('NCAPS');
		const level = held.delete('SHIFT') ? SHIFT : 0;
		if (held.size === 0) return level;
		const names = [...held].sort().join(' ');
		return ['RALT', 'ALT CTRL', 'LALT LCTRL'].includes(names) ? level + ALTGR : null;
	}

	/**
	 * The place a key item names, « [SHIFT K_A] », « [RALT "'"] » or a
	 * character: its physical key and its level, or null.
	 */
	function keymanPlace(item) {
		if (item.is === 'text') return PLACES.get(item.text) || null;
		if (item.is !== 'key') return null;
		const quoted = /["'](.)["']\s*$/.exec(item.key);
		const words = item.key
			.slice(0, quoted ? quoted.index : undefined)
			.trim()
			.split(/\s+/)
			.filter(Boolean);
		const typed = quoted ? PLACES.get(quoted[1]) : null;
		const code = typed ? typed.code : keymanCode(words.pop() || '');
		const level = keymanLevel(words);
		if (!code || level === null) return null;
		return { code, level: typed && typed.level ? level | SHIFT : level };
	}

	/** What one element of a context, a key or an output may be: a store gives each of its own in turn. */
	function keymanChoices(token, stores) {
		if (token.is !== 'call' || token.name !== 'any') return [token];
		return stores.get(token.inside.toLowerCase()) || [];
	}

	/** The name of a dead key, if an element is one. */
	function keymanDead(token) {
		return token.is === 'call' && ['dk', 'deadkey'].includes(token.name)
			? token.inside.toLowerCase()
			: null;
	}

	/** The element of a store « index(store, place) » names, for the choice made at that place. */
	function keymanIndexed({ inside }, stores, picks) {
		const [name, place] = inside.split(',').map((part) => part.trim());
		return (stores.get(name.toLowerCase()) || [])[picks[Number(place) - 1]];
	}

	/**
	 * What a rule writes for the i-th choice of its stores: its text, then the
	 * dead key it leaves; null when it calls what no table can hold.
	 */
	function keymanOutput(tokens, before, stores, picks) {
		let text = '';
		let dead = null;
		for (const token of tokens) {
			const one = token.name === 'index' ? keymanIndexed(token, stores, picks) : token;
			if (!one) return null;
			const state = keymanDead(one);
			if (state !== null) dead = state;
			else if (one.is === 'text') text += one.text;
			else if (one.word === 'context') text += before;
			else if (!KEYMAN_SILENT.includes(one.word || one.name)) return null;
		}
		return { text, dead };
	}

	/** The name of a dead key in the layout: what it shows as it is typed is part of it. */
	const keymanState = (text, dead) => `keyman_${dead}${text === '' ? '' : `_${text}`}`;

	/** What a rule waits for before its last key: the signs shown and one dead key, or null for more than that. */
	function keymanBefore({ context, key }) {
		const before = (key ? context : context.slice(0, -1)).filter(({ name }) => name !== 'if');
		const deads = before.map(keymanDead).filter((state) => state !== null);
		const shown = before.filter(({ is }) => is === 'text').map(({ text }) => text);
		if (deads.length > 1 || shown.length > 1 || before.length > deads.length + shown.length)
			return null;
		// Signs without a dead key are a text already typed, which no layout looks at.
		return deads.length === 0 && (before.length > 0 || !key)
			? null
			: { dead: deads[0], shown: shown.join('') };
	}

	/** Gives a key what a rule writes with it. @returns {boolean} Whether a layout has that key. */
	function keymanTyped(result, item, made) {
		const place = keymanPlace(item);
		if (!place) return false;
		if (made.dead !== null) keymanAlone(result, made);
		const cell = made.dead === null ? made.text : { dead: keymanState(made.text, made.dead) };
		const row = result.layout.rows[place.code];
		if (cell !== '' && (!row || row[place.level] === null))
			put(result, place.code, place.level, cell);
		return true;
	}

	/**
	 * Applies one rule, for every choice its stores give: what a key types, or
	 * what a dead key makes of the character typed next.
	 * @returns {boolean} Whether the rule could be read.
	 */
	function keymanRule(result, rule, stores) {
		const { context, key, output } = rule;
		// « + key > … », « dead key + key > … » and « dead key, character > … ».
		const typed = key || context[context.length - 1];
		const before = typed && keymanBefore(rule);
		if (!before) return false;
		const place = context.length + (key ? 0 : -1);
		const read = keymanChoices(typed, stores).map((item, i) => {
			const made = keymanOutput(output, before.shown, stores, { [place]: i });
			if (!made) return false;
			if (before.dead === undefined) return keymanTyped(result, item, made);
			if (made.dead !== null || made.text === '') return false;
			rule.late.push({ state: keymanState(before.shown, before.dead), item, text: made.text });
			return true;
		});
		return read.includes(true);
	}

	/** A dead key that shows its sign types it when the space follows. */
	function keymanAlone(result, { text, dead }) {
		const state = keymanState(text, dead);
		const rules = result.layout.dead[state] || (result.layout.dead[state] = {});
		if (text !== '' && rules[' '] === undefined) rules[' '] = text;
	}

	/** Whether a condition holds as the keyboard starts: an option is what its store says. */
	function keymanHolds(condition, stores) {
		const parts = /^([^!=\s]+)\s*(!?=)\s*['"]?([^'"]*)['"]?$/.exec(condition);
		const store = parts && stores.get(parts[1].toLowerCase());
		if (!store) return false;
		return (store.map(({ text }) => text).join('') === parts[3]) === (parts[2] === '=');
	}

	/** One rule of a source, or null for a line that says nothing of the keys. */
	function keymanParsed(line, stores) {
		// What a touch keyboard adds is not the layout of the keys.
		if (/^(begin|group|platform|baselayout|match|nomatch)\b/i.test(line)) return null;
		const tokens = keymanTokens(line);
		const gives = tokens.findIndex(({ is }) => is === 'gives');
		if (gives < 0) return null;
		if (!tokens.every(({ name, inside }) => name !== 'if' || keymanHolds(inside, stores)))
			return null;
		const plus = tokens.slice(0, gives).findIndex(({ is }) => is === 'plus');
		return {
			line,
			context: tokens.slice(0, plus < 0 ? gives : plus),
			key: plus < 0 ? null : tokens[plus + 1],
			output: tokens.slice(gives + 1),
			late: []
		};
	}

	/** Reads the stores and the rules of a source. */
	function keymanSource(lines) {
		const stores = new Map();
		const rules = [];
		for (const line of lines) {
			const store = /^store\s*\(\s*([^)]+?)\s*\)\s*(.*)$/i.exec(line);
			const rule = store ? null : keymanParsed(line, stores);
			if (store) stores.set(store[1].toLowerCase(), keymanStore(keymanTokens(store[2]), stores));
			else if (rule) rules.push(rule);
		}
		const name = (stores.get('&name') || []).map(({ text }) => text).join('');
		return { name, stores, rules };
	}

	/** Reads a Keyman source (.kmn). */
	function fromKeyman(text, label) {
		const { name, stores, rules } = keymanSource(keymanLines(text));
		const title = name || label || 'Keyman';
		const result = start('keyman', slug(title), title);
		for (const rule of rules)
			if (!keymanRule(result, rule, stores) && !/\b[TU]_\w+|\bCAPS\b/.test(rule.line))
				result.unmapped.push({ what: 'rule', detail: rule.line });
		complete(result.layout.rows, true);
		// The composition waits for the whole layout: a rule may name the next key by its place.
		for (const { state, item, text: made } of rules.flatMap((rule) => rule.late)) {
			const place = item.is === 'key' ? keymanPlace(item) : null;
			const typed = place ? result.layout.rows[place.code][place.level] : item.text;
			const dead = result.layout.dead[state];
			if (dead && typeof typed === 'string' && (dead[typed] === undefined || typed === ' '))
				dead[typed] = made;
		}
		return result;
	}

	LAYOUT_FORMATS.add({
		id: 'keyman',
		extensions: ['kmn'],
		is: (text) => /^\s*begin\s+(unicode|ansi)?\s*>\s*use\s*\(/im.test(text),
		read: fromKeyman
	});
})();
