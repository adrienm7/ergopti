// packages/analysis/analyzer/src/common/readers/layout_formats_firmware.js

/**
 * ==============================================================================
 * MODULE: Layouts Kept In A Keyboard Or A Remapper
 * DESCRIPTION:
 * Reads the letters of a programmable keyboard, QMK (its Configurator's JSON
 * and keymap.c) and ZMK (.keymap), and of the remappers Kanata and KMonad
 * (.kbd). Each reader joins the ones of layout_formats.js, which this file is
 * loaded after.
 *
 * FEATURES & RATIONALE:
 * 1. Only the letters: these files also hold layers, shortcuts and combos,
 *    which are not a layout. The first layer is read, the others are named as
 *    left aside.
 * 2. Their keys are those of a computer set to US QWERTY, which is what their
 *    names say (KC_Q); a key with two roles gives the letter of its tap.
 * 3. A keyboard file lists keys without their places. The shapes most used are
 *    known by how many keys they have (BOARDS); another one is refused with
 *    its count rather than read askew.
 * ==============================================================================
 */

(function () {
	'use strict';

	const { fail, start, put, slug, ROW_CODES } = LAYOUT_FORMATS.BUILD;

	// ===================================
	// ======= 1/ Keys and boards ========
	// ===================================

	/** What each key types on a US keyboard, alone and with Shift, by the names of the three families. */
	const NAMES = (() => {
		const out = new Map();
		const say = (names, base, shift) =>
			names.split(' ').forEach((name) => out.set(name, [base, shift]));
		for (const letter of 'ABCDEFGHIJKLMNOPQRSTUVWXYZ') say(letter, letter.toLowerCase(), letter);
		Array.from('1234567890').forEach((digit, i) =>
			say(`${digit} N${digit} NUMBER_${digit}`, digit, '!@#$%^&*()'[i])
		);
		say('MINS MINUS -', '-', '_');
		say('EQL EQUAL =', '=', '+');
		say('LBRC LEFT_BRACKET LBKT [', '[', '{');
		say('RBRC RIGHT_BRACKET RBKT ]', ']', '}');
		say('BSLS BACKSLASH BSLH \\', '\\', '|');
		say('SCLN SEMICOLON SEMI ;', ';', ':');
		say("QUOT QUOTE SQT SINGLE_QUOTE APOSTROPHE APOS '", "'", '"');
		say('GRV GRAVE GRAVE_ACCENT_AND_TILDE `', '`', '~');
		say('COMM COMMA ,', ',', '<');
		say('DOT PERIOD .', '.', '>');
		say('SLSH SLASH FSLH /', '/', '?');
		say('NUBS NONUS_BACKSLASH NON_US_BACKSLASH NON_US_BSLH LSGT <', '<', '>');
		say('SPC SPACE', ' ', ' ');
		// The signs Shift gives have names of their own.
		const signs = {
			'EXLM EXCLAIM EXCL': '!',
			'AT AT_SIGN': '@',
			HASH: '#',
			'DLR DOLLAR DLLR': '$',
			'PERC PERCENT PRCNT': '%',
			'CIRC CIRCUMFLEX CARET': '^',
			'AMPR AMPERSAND AMPS': '&',
			'ASTR ASTERISK ASTRK STAR': '*',
			'LPRN LEFT_PAREN LPAR LEFT_PARENTHESIS': '(',
			'RPRN RIGHT_PAREN RPAR RIGHT_PARENTHESIS': ')',
			'UNDS UNDERSCORE UNDER': '_',
			PLUS: '+',
			'LCBR LEFT_CURLY_BRACE LEFT_BRACE': '{',
			'RCBR RIGHT_CURLY_BRACE RIGHT_BRACE': '}',
			PIPE: '|',
			'COLN COLON': ':',
			'DQUO DOUBLE_QUOTE DQT DOUBLE_QUOTES': '"',
			'TILD TILDE': '~',
			'LABK LEFT_ANGLE_BRACKET LT LESS_THAN': '<',
			'RABK RIGHT_ANGLE_BRACKET GT GREATER_THAN': '>',
			'QUES QUESTION QMARK': '?'
		};
		for (const [names, sign] of Object.entries(signs)) say(names, sign, null);
		return out;
	})();

	// The keys a computer keyboard has around its letters, which are no part of a layout.
	const AROUND =
		/^(&kp )?(KC_)?(BSPC|BACKSPACE|BKSP|DEL|DELETE|ENT|ENTER|RET|RETURN|TAB|ESC|ESCAPE|CAPS|CAPSLOCK|CLCK|[LR](CTL|CTRL|SFT|SHFT|SHIFT|ALT|GUI|CMD|WIN|MET))$/i;
	const [TOP, HOME, BOTTOM] = ROW_CODES;
	const DIGITS = 'Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0'.split(' ');
	/** So many keys that write nothing on a computer: a modifier, a thumb, Enter. */
	const none = (count) => Array.from({ length: count }, () => null);
	const TEN = [TOP, HOME, BOTTOM].map((row) => row.slice(0, 10));
	const TWELVE = [
		[null, ...TOP.slice(0, 11)],
		[null, ...HOME.slice(0, 11)],
		[null, ...BOTTOM, null]
	];
	const NUMBERS = ['Backquote', ...DIGITS, 'Minus'];

	/**
	 * How many keys a keyboard has → what each of them is, in the order of its
	 * file. The outer columns hold the modifiers of a computer, as the default
	 * keymaps of these keyboards do.
	 */
	const BOARDS = Object.freeze({
		// Three rows of ten, then the thumbs: Ferris, Corne of five columns, Piantor…
		30: TEN.flat(),
		32: [...TEN.flat(), ...none(2)],
		34: [...TEN.flat(), ...none(4)],
		36: [...TEN.flat(), ...none(6)],
		// Corne, and the split keyboards of six columns.
		40: [...TWELVE.flat(), ...none(4)],
		42: [...TWELVE.flat(), ...none(6)],
		// Planck, and any grid of four by twelve.
		47: [...TWELVE.flat(), ...none(11)],
		48: [...TWELVE.flat(), ...none(12)],
		// Lily58 and Sofle: a row of digits, and a key inside each half of the bottom row.
		58: [NUMBERS, ...TWELVE.slice(0, 2), split(TWELVE[2]), none(8)].flat(),
		60: [NUMBERS, ...TWELVE.slice(0, 2), split(TWELVE[2]), none(10)].flat(),
		// The computers' own: 60 % ANSI and ISO.
		61: [
			['Backquote', ...DIGITS, 'Minus', 'Equal', null],
			[null, ...TOP, 'Backslash'],
			[null, ...HOME.slice(0, 11), null],
			[null, ...BOTTOM, null],
			none(8)
		].flat(),
		62: [
			['Backquote', ...DIGITS, 'Minus', 'Equal', null],
			[null, ...TOP],
			[null, ...HOME, null],
			[null, 'IntlBackslash', ...BOTTOM, null],
			none(8)
		].flat()
	});

	/** A bottom row with the two keys a split keyboard has between its halves. */
	function split(row) {
		return [...row.slice(0, 6), ...none(2), ...row.slice(6)];
	}

	/**
	 * Lays the keys of a first layer on their places.
	 * @param {string} format - The format's name.
	 * @param {string} name - The layout's.
	 * @param {(string[]|string|null)[]} keys - What each key types, a name it cannot read, or nothing.
	 * @param {string[]} codes - Their places.
	 * @param {string[]} layers - The layers left aside.
	 */
	function laid(format, name, keys, codes, layers) {
		const result = start(format, slug(name), name);
		keys.forEach((key, i) => {
			if (key === null) return;
			if (typeof key === 'string') {
				if (codes[i] && !AROUND.test(key)) result.unmapped.push({ what: 'special', detail: key });
				return;
			}
			const [base, shift] = key;
			if (base === ' ') return;
			if (!codes[i]) {
				result.unmapped.push({ what: 'key', detail: base });
				return;
			}
			put(result, codes[i], 0, base);
			if (shift) put(result, codes[i], 1, shift);
		});
		put(result, 'Space', 0, ' ');
		result.unmapped.push(...layers.map((detail) => ({ what: 'layer', detail })));
		return result;
	}

	/** The places of a keyboard of so many keys, or the refusal that names their count. */
	function board(count) {
		return BOARDS[count] || fail('format_unsupported_board', String(count));
	}

	// ======================
	// ======= 2/ QMK =======
	// ======================

	// A key that does nothing, or gives what the layer below does.
	const QMK_NOTHING = ['NO', 'TRNS', 'TRANSPARENT', 'XXXXXXX', '_______'];
	// The countries' names of the keys (FR_A, DE_Z) follow the same words, for another computer.
	const QMK_BASIC = /^KC_(\w+)$/;

	/** What a keycode of QMK types: a key with two roles gives its tap, its last argument. */
	function qmkKey(raw) {
		const code = raw.trim();
		const roles = /^(\w+)\s*\((.*)\)$/s.exec(code);
		if (roles) {
			const inside = parts(roles[2]);
			const last = inside[inside.length - 1];
			if (/^(LT|MT|\w+_T)$/.test(roles[1])) return qmkKey(last);
			const shifted = /^(S|LSFT|RSFT)$/.test(roles[1]) ? qmkKey(last) : null;
			if (Array.isArray(shifted) && shifted[1]) return [shifted[1], null];
			return code;
		}
		const basic = QMK_BASIC.exec(code);
		const name = basic ? basic[1] : code;
		if (QMK_NOTHING.includes(name)) return null;
		return (basic && NAMES.get(name)) || code;
	}

	/** Splits a list at its commas, those inside parentheses left alone. */
	function parts(list) {
		const out = [];
		let depth = 0;
		let part = '';
		for (const char of list) {
			if (char === '(') depth++;
			if (char === ')') depth--;
			if (char === ',' && depth === 0) {
				out.push(part.trim());
				part = '';
			} else part += char;
		}
		if (part.trim() !== '') out.push(part.trim());
		return out;
	}

	/** Reads the keys of QMK's layers. */
	function qmk(name, layers) {
		const [first, ...others] = layers;
		return laid(
			'qmk',
			name,
			first.keys.map(qmkKey),
			board(first.keys.length),
			others.map((layer) => layer.name)
		);
	}

	LAYOUT_FORMATS.add({
		id: 'qmk',
		extensions: ['json', 'c'],
		is: (text) =>
			/\bkeymaps\s*\[\s*\]\s*\[/.test(text) ||
			(/^\s*\{/.test(text) &&
				/"layers"\s*:\s*\[\s*\[\s*"/.test(text) &&
				/"(KC_\w+|[A-Z_]+\([^"]*)"/.test(text)),
		read: (text, label) => {
			if (/^\s*\{/.test(text)) {
				const json = JSON.parse(text);
				const name =
					[json.keyboard, json.keymap].filter(Boolean).join(' ') || json.name || label || 'QMK';
				return qmk(
					name,
					json.layers.map((keys, i) => ({ name: String(i), keys }))
				);
			}
			const plain = text.replace(/\/\*[^]*?\*\//g, '').replace(/\/\/.*$/gm, '');
			const body = plain.slice(plain.search(/\bkeymaps\s*\[/));
			const layers = [];
			const head = /\[\s*(\w+)\s*\]\s*=\s*LAYOUT\w*\s*\(/g;
			for (let found = head.exec(body); found; found = head.exec(body)) {
				const from = head.lastIndex;
				let depth = 1;
				let to = from;
				while (depth > 0 && to < body.length) depth += { '(': 1, ')': -1 }[body[to++]] || 0;
				layers.push({ name: found[1], keys: parts(body.slice(from, to - 1)) });
				head.lastIndex = to;
			}
			if (layers.length === 0) fail('format_invalid', 'qmk LAYOUT');
			return qmk(label || 'QMK', layers);
		}
	});

	// ======================
	// ======= 3/ ZMK =======
	// ======================

	/** What a binding of ZMK types: « &kp Q », or the tap of a key with two roles (« &mt LSHIFT Q »). */
	function zmkKey(binding) {
		const [behavior, ...words] = binding.split(/\s+/);
		if (['trans', 'none'].includes(behavior)) return null;
		const last = words[words.length - 1] || '';
		const shifted = /^[LR]S\((\w+)\)$/.exec(last);
		const typed = NAMES.get(shifted ? shifted[1] : last);
		// A layer or a Bluetooth profile has a number too, which is no digit.
		const types = behavior === 'kp' || words.length > 1;
		if (!typed || !types || /^\d$/.test(last)) return `&${binding}`;
		return shifted ? [typed[1], null] : typed;
	}

	LAYOUT_FORMATS.add({
		id: 'zmk',
		extensions: ['keymap'],
		is: (text) => /compatible\s*=\s*"zmk,keymap"/.test(text),
		read: (text, label) => {
			const plain = text.replace(/\/\*[^]*?\*\//g, '').replace(/\/\/.*$/gm, '');
			const body = plain.slice(plain.search(/compatible\s*=\s*"zmk,keymap"/));
			const layers = [];
			for (const [, name, inside] of body.matchAll(/(\w+)\s*\{([^{}]*)\}/g)) {
				const bindings = /(?:^|[\s;])bindings\s*=\s*<([^>]*)>/.exec(inside);
				if (!bindings) continue;
				const said = /(?:display-name|label)\s*=\s*"([^"]*)"/.exec(inside);
				const keys = bindings[1]
					.split('&')
					.map((key) => key.trim())
					.filter(Boolean);
				layers.push({ name: said ? said[1] : name, keys });
			}
			if (layers.length === 0) fail('format_invalid', 'zmk bindings');
			const [first, ...others] = layers;
			return laid(
				'zmk',
				label || first.name,
				first.keys.map(zmkKey),
				board(first.keys.length),
				others.map(({ name }) => name)
			);
		}
	});

	// =================================
	// ======= 4/ Kanata, KMonad =======
	// =================================

	/** The lists of a .kbd, as nested arrays of words. */
	function kbdLists(text) {
		const plain = text.replace(/#\|[^]*?\|#/g, '');
		const stack = [[]];
		const token = /\s+|;;.*|"[^"\n]*"|[()"]|(?:\\.|[^\s()"])+/gy;
		for (const [word] of plain.matchAll(token)) {
			if (/^\s/.test(word) || word.startsWith(';;')) continue;
			if (word === '(') stack.push([]);
			else if (word !== ')') stack[stack.length - 1].push(word);
			else if (stack.length > 1) {
				const list = stack.pop();
				stack[stack.length - 1].push(list);
			} else fail('format_invalid', 'kbd )');
		}
		if (stack.length > 1) fail('format_invalid', 'kbd (');
		return stack[0];
	}

	/** What a word of a .kbd types on a US keyboard, or null for a key that writes nothing. */
	function kbdWord(word) {
		const plain = word.replace(/^\\(.)$/, '$1');
		const shifted = /^S-(.+)$/.exec(plain);
		const typed = NAMES.get((shifted ? shifted[1] : plain).toUpperCase());
		if (!typed)
			return Array.from(plain).length === 1 && /[^\w]/u.test(plain) ? [plain, null] : null;
		if (shifted) return typed[1] ? [typed[1], null] : null;
		// A capital is the letter with Shift.
		return /^[A-Z]$/.test(plain) ? [plain, null] : typed;
	}

	/** What an action types when its key is tapped: a word, an alias, or the tap of two roles. */
	function kbdTap(action, aliases, seen = []) {
		if (Array.isArray(action)) {
			const [head, ...rest] = action;
			if (!/^(tap-hold|tap-next|layer-tap|around-next)/.test(head)) return null;
			// The tap comes before the hold, after the delays: a number of one figure is a key.
			const tap = rest.find((one) => Array.isArray(one) || !/^(\d{2,}|\$.*)$/.test(one));
			return tap === undefined ? null : kbdTap(tap, aliases, seen);
		}
		if (action.length > 1 && action.startsWith('@')) {
			const name = action.slice(1);
			return !aliases.has(name) || seen.includes(name)
				? null
				: kbdTap(aliases.get(name), aliases, [...seen, name]);
		}
		if (action.length > 1 && /^🔣/u.test(action))
			return [Array.from(action).slice(1).join(''), null];
		return kbdWord(action);
	}

	// The names « defsrc » gives the key left of Z on a European keyboard.
	const KBD_ISO = ['102D', 'NUBS', 'LSGT'];

	/** The place of a word of « defsrc »: the key that types its sign, or the one of its name, on a US keyboard. */
	function kbdPlace(word) {
		const plain = word.replace(/^\\(.)$/, '$1').toUpperCase();
		if (KBD_ISO.includes(plain)) return 'IntlBackslash';
		const typed = NAMES.get(plain) || [plain];
		const place = LAYOUT_US_KEYS.PLACES.get(typed[0]);
		return place && place.code !== 'Space' ? place.code : null;
	}

	LAYOUT_FORMATS.add({
		id: 'kanata',
		extensions: ['kbd'],
		is: (text) => /\(\s*defsrc\b/.test(text) && /\(\s*deflayer\b/.test(text),
		read: (text, label) => {
			const lists = kbdLists(text).filter(Array.isArray);
			const places = lists.find(([head]) => head === 'defsrc').slice(1);
			const layers = lists.filter(([head]) => head === 'deflayer');
			const aliases = new Map();
			for (const [, ...pairs] of lists.filter(([head]) => head === 'defalias'))
				for (let i = 0; i + 1 < pairs.length; i += 2) aliases.set(pairs[i], pairs[i + 1]);
			const nameOf = (layer) => String([layer[1]].flat()[0]);
			// The first layer rules at the start; one that changes no key is no layout.
			const [first, ...others] = layers;
			const actions = first.slice(2);
			if (actions.length !== places.length)
				fail('format_invalid', `deflayer ${nameOf(first)} ${actions.length}/${places.length}`);
			const codes = places.map((word) => (Array.isArray(word) ? null : kbdPlace(word)));
			const keys = actions.map((action, i) => {
				if (!codes[i]) return null;
				if (action === '_') return kbdWord(String(places[i]));
				return (
					kbdTap(action, aliases) || (action === 'XX' ? null : [action].flat(Infinity).join(' '))
				);
			});
			return laid('kanata', label || nameOf(first), keys, codes, others.map(nameOf));
		}
	});
})();
