// _shared/ui/hotstring_template.js

/**
 * ==============================================================================
 * MODULE: Hotstring Template Engine (JavaScript port)
 * DESCRIPTION:
 * The JavaScript twin of the shared Lua engine in
 * _shared/hotstrings/engine/template/: it parses and renders the `output` of a
 * `template = true` personal hotstring so the editor can validate it, show the
 * refusal reason and preview the result with sample values. It is pinned to the
 * Lua engine by the shared corpus _shared/tests/corpus/hotstrings/
 * template_vectors.json, which both replay, so the two cannot drift. No DOM,
 * no fetch: the registry is passed in (the generated
 * _shared/ui/_generated/hotstring_template_registry.js in a page, the JSON file
 * in the Node tests).
 *
 * FEATURES & RATIONALE:
 * 1. Same grammar, same closed refusal vocabulary, same positions (1-based code
 *    points) as the Lua engine; same operation list.
 * 2. Providers are injected: `env.provider(name, argument)` returns the value
 *    text, or `{ reason }` when it is unavailable.
 * 3. A preview never reads the user's clipboard or screen: the editor passes
 *    sample values.
 *
 * 4. The text, number and date functions and the entries with several results are
 *    the sibling scripts hotstring_template_text.js, _numbers.js, _dates.js and
 *    _results.js, loaded before this one.
 *
 * Contract: packages/features/hotstrings/docs/hotstring-templates.md.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var HOTSTRING_TEMPLATE = (function () {
	'use strict';

	const WHITESPACE = ' \t\r\n\f\v';
	const PROTECTED = '{}|,:=~';
	const NAME_PATTERN = /^[A-Za-z0-9_]+$/;
	const WORKFLOW_ID_PATTERN = /^[A-Za-z0-9_-]+$/;
	const MILLISECONDS_PER_SECOND = 1000;
	const DECIMALS = 10;
	// A double holds this many digits faithfully: past them the decimals are noise.
	const SIGNIFICANT_DIGITS = 15;
	// From this magnitude on, a double holds no half to round with.
	const ROUNDING_CEILING = 2 ** 52;
	const EXPONENT_FLOOR = 1e21;
	const FILTERABLE_FAMILY = new Set(['text', 'time', 'generators']);
	const ACTIONS = new Set([
		'key',
		'enter',
		'tab',
		'wait',
		'sleep',
		'paste',
		'notify',
		'beep',
		'open',
		'workflow',
		'ask',
		'click'
	]);
	const RAW_ARGUMENT = new Set(['text', 'name_value', 'condition', 'choices_pipe', 'url']);
	const DURATION_UNITS = { ms: 1, s: MILLISECONDS_PER_SECOND };
	const PROVIDER_VARIABLES = new Set([
		'clipboard',
		'selection',
		'url',
		'title',
		'app',
		'user',
		'host',
		'locale',
		'lang',
		'battery'
	]);
	const CLOCK_FORMATS = {
		weekday: 'dddd',
		day: 'DD',
		month: 'MM',
		year: 'YYYY',
		hour: 'HH',
		minute: 'mm',
		second: 'ss',
		week: 'WW',
		quarter: 'Q',
		day_of_year: 'DDD'
	};
	const RANDOM_TEXTS = new Set(['password', 'short_id', 'hex_id']);
	const LANGUAGE_PATTERN = /^[A-Za-z]{2}-?[A-Za-z]*$/;
	const PROVIDER_REFUSALS = new Set([
		'permission_missing',
		'no_browser_url',
		'secure_field',
		'cancelled'
	]);
	const SCHEME = /^[A-Za-z][A-Za-z0-9+.-]*:\/\//;
	// The ASCII blanks alone, as in Lua and AutoHotkey: `\s` also takes Unicode ones.
	const WEB_ADDRESS = /^https?:\/\/[^ \t\r\n\f\v]+$/;
	const DIGIT = [[48, 57]];
	const WORD = [
		[48, 57],
		[65, 90],
		[97, 122],
		[95, 95]
	];
	const SPACE = [
		[32, 32],
		[9, 13]
	];
	const SHORTHAND = { d: DIGIT, w: WORD, s: SPACE };
	const CONTROL = { n: '\n', t: '\t', r: '\r' };
	const COMPLEX = { complex: true };

	// ====================================
	// ====================================
	// ======= 1/ Text helpers ============
	// ====================================
	// ====================================

	const chars = (text) => Array.from(text);
	const length = (text) => chars(text).length;
	const codepoint = (character) => character.codePointAt(0);
	const isWhitespace = (character) => WHITESPACE.includes(character);
	// A name every object inherits (`constructor`) is not an entry of a table.
	const own = (table, key) =>
		Object.prototype.hasOwnProperty.call(table, key) ? table[key] : undefined;

	function trim(text) {
		const list = chars(text);
		let first = 0;
		let last = list.length;
		while (first < last && isWhitespace(list[first])) first++;
		while (last > first && isWhitespace(list[last - 1])) last--;
		return list.slice(first, last).join('');
	}

	function lines(text) {
		return text.replace(/\r\n/g, '\n').replace(/\r/g, '\n').split('\n');
	}

	function squash(text) {
		return text.replace(/[ \t\r\n\f\v]+/g, ' ');
	}

	function replaceAll(text, from, to) {
		return text.split(from).join(to);
	}

	/** Splits at the separators a backslash does not protect (raw pieces). */
	function split(text, separator, limit) {
		const pieces = [];
		let start = 0;
		let index = 0;
		while (index < text.length) {
			const character = text[index];
			if (character === '\\') {
				index += 2;
			} else if (character === separator && (limit === undefined || pieces.length < limit - 1)) {
				pieces.push(text.slice(start, index));
				start = index + 1;
				index += 1;
			} else {
				index += 1;
			}
		}
		pieces.push(text.slice(start));
		return pieces;
	}

	/** Index of the first character of `set` no backslash protects, or -1. */
	function findUnescaped(text, set) {
		let index = 0;
		while (index < text.length) {
			const character = text[index];
			if (character === '\\') index += 2;
			else if (set.includes(character)) return index;
			else index += 1;
		}
		return -1;
	}

	function unescapeTag(text) {
		let out = '';
		let index = 0;
		while (index < text.length) {
			const character = text[index];
			const following = text[index + 1];
			if (character === '\\' && following !== undefined && PROTECTED.includes(following)) {
				out += following;
				index += 2;
			} else if (character === '\\' && following === '\\') {
				out += '\\\\';
				index += 2;
			} else {
				out += character;
				index += 1;
			}
		}
		return out;
	}

	function unescapeText(text) {
		let out = '';
		let index = 0;
		while (index < text.length) {
			const character = text[index];
			const following = text[index + 1];
			if (character === '\\' && following === '\\') {
				out += '\\';
				index += 2;
			} else if (character === '\\' && following === 'n') {
				out += '\n';
				index += 2;
			} else if (character === '\\' && following === 't') {
				out += '\t';
				index += 2;
			} else {
				out += character;
				index += 1;
			}
		}
		return out;
	}

	const literal = (text) => unescapeText(unescapeTag(text));

	// ====================================
	// ====================================
	// ======= 2/ Portable regex ==========
	// ====================================
	// ====================================

	function readNumber(list, index) {
		const first = index;
		while (index < list.length && /^[0-9]$/.test(list[index])) index++;
		if (index === first) return [null, index];
		return [Number(list.slice(first, index).join('')), index];
	}

	function braceQuantifier(list, index) {
		const [low, afterLow] = readNumber(list, index + 1);
		if (low === null) return null;
		let high = low;
		let cursor = afterLow;
		if (list[cursor] === ',') {
			const [parsed, afterHigh] = readNumber(list, cursor + 1);
			high = parsed === null ? Infinity : parsed;
			cursor = afterHigh;
		}
		if (list[cursor] !== '}') return null;
		return [low, high, cursor + 1];
	}

	function escapeNode(letter, inClass) {
		if (SHORTHAND[letter]) return { t: 'class', neg: false, items: SHORTHAND[letter] };
		if (!inClass && /^[DWS]$/.test(letter)) {
			return { t: 'class', neg: true, items: SHORTHAND[letter.toLowerCase()] };
		}
		if (CONTROL[letter]) return { t: 'char', c: CONTROL[letter] };
		if (/^[\x21-\x2f\x3a-\x40\x5b-\x60\x7b-\x7e ]$/.test(letter)) return { t: 'char', c: letter };
		return null;
	}

	function parseClass(list, start) {
		let index = start;
		let neg = false;
		if (list[index] === '^') {
			neg = true;
			index++;
		}
		const items = [];
		let first = true;
		for (;;) {
			const character = list[index];
			if (character === undefined) return null;
			if (character === ']' && !first) return [{ t: 'class', neg, items }, index + 1];
			first = false;
			let low = null;
			if (character === '\\') {
				const node = list[index + 1] === undefined ? null : escapeNode(list[index + 1], true);
				if (!node) return null;
				index += 2;
				if (node.t === 'class') items.push(...node.items);
				else low = codepoint(node.c);
			} else {
				low = codepoint(character);
				index++;
			}
			if (low !== null) {
				let high = low;
				if (list[index] === '-' && list[index + 1] !== undefined && list[index + 1] !== ']') {
					let upper = list[index + 1];
					if (upper === '\\') {
						const node = list[index + 2] === undefined ? null : escapeNode(list[index + 2], true);
						if (!node || node.t !== 'char') return null;
						upper = node.c;
						index += 3;
					} else {
						index += 2;
					}
					high = codepoint(upper);
					if (high < low) return null;
				}
				items.push([low, high]);
			}
		}
	}

	function compileRegex(pattern, quantifierMax) {
		const list = chars(pattern);
		let index = 0;
		let groups = 0;
		let failed = false;
		let parseAlternation;

		function parseAtom() {
			const character = list[index];
			index++;
			if (character === '(') {
				if (list[index] === '?') return null;
				groups++;
				const slot = groups;
				const body = parseAlternation();
				if (!body || list[index] !== ')') return null;
				index++;
				return { t: 'group', slot, node: body };
			}
			if (character === '[') {
				const parsed = parseClass(list, index);
				if (!parsed || parsed[0].items.length === 0) return null;
				index = parsed[1];
				return parsed[0];
			}
			if (character === '.') return { t: 'any' };
			if (character === '^') return { t: 'bol' };
			if (character === '$') return { t: 'eol' };
			if (character === '\\') {
				const node = list[index] === undefined ? null : escapeNode(list[index], false);
				if (!node) return null;
				index++;
				return node;
			}
			if (character === '*' || character === '+' || character === '?') return null;
			return { t: 'char', c: character };
		}

		function parseQuantified() {
			const atom = parseAtom();
			if (!atom) return null;
			let low = null;
			let high;
			let following;
			const character = list[index];
			if (character === '*') [low, high, following] = [0, Infinity, index + 1];
			else if (character === '+') [low, high, following] = [1, Infinity, index + 1];
			else if (character === '?') [low, high, following] = [0, 1, index + 1];
			else if (character === '{') {
				const parsed = braceQuantifier(list, index);
				if (parsed) [low, high, following] = parsed;
			}
			if (low === null) return atom;
			if (atom.t === 'bol' || atom.t === 'eol') return null;
			if (low > quantifierMax || (high !== Infinity && (high > quantifierMax || high < low)))
				return null;
			index = following;
			const after = list[index];
			if (after === '?' || after === '+' || after === '*') return null;
			if (after === '{' && braceQuantifier(list, index)) return null;
			return { t: 'rep', min: low, max: high, node: atom };
		}

		function parseSequence() {
			const items = [];
			while (list[index] !== undefined && list[index] !== '|' && list[index] !== ')') {
				const item = parseQuantified();
				if (!item) {
					failed = true;
					return null;
				}
				items.push(item);
			}
			return { t: 'seq', items };
		}

		parseAlternation = function () {
			const branches = [parseSequence()];
			if (failed) return null;
			while (list[index] === '|') {
				index++;
				branches.push(parseSequence());
				if (failed) return null;
			}
			if (branches.length === 1) return branches[0];
			return { t: 'alt', branches };
		};

		const root = parseAlternation();
		if (!root || failed || index < list.length) return null;
		return { root, groups };
	}

	function inClass(node, character) {
		const value = codepoint(character);
		let found = false;
		for (const item of node.items) {
			if (value >= item[0] && value <= item[1]) {
				found = true;
				break;
			}
		}
		return found !== node.neg;
	}

	function single(node, characters, index) {
		const character = characters[index - 1];
		if (character === undefined) return false;
		if (node.t === 'char') return character === node.c;
		if (node.t === 'any') return character !== '\n';
		return inClass(node, character);
	}

	/** Group 1 (or the whole match) of the first match; { reason } over budget. */
	function findRegex(program, text, maxSteps, maxDepth) {
		const characters = chars(text);
		const total = characters.length;
		let steps = 0;
		let depth = 0;
		let captures = [];

		function runNode(node, index, continuation) {
			steps++;
			if (steps > maxSteps) throw COMPLEX;
			const kind = node.t;
			if (kind === 'char' || kind === 'any' || kind === 'class') {
				if (single(node, characters, index)) return continuation(index + 1);
				return false;
			}
			if (kind === 'bol') return index === 1 && continuation(index);
			if (kind === 'eol') return index === total + 1 && continuation(index);
			if (kind === 'seq') {
				const step = (position, cursor) => {
					if (position >= node.items.length) return continuation(cursor);
					return run(node.items[position], cursor, (following) => step(position + 1, following));
				};
				return step(0, index);
			}
			if (kind === 'alt') {
				for (const branch of node.branches) {
					if (run(branch, index, continuation)) return true;
				}
				return false;
			}
			if (kind === 'group') {
				return run(node.node, index, (following) => {
					const previous = captures[node.slot];
					captures[node.slot] = [index, following];
					if (continuation(following)) return true;
					captures[node.slot] = previous;
					return false;
				});
			}
			const inner = node.node;
			if (inner.t === 'char' || inner.t === 'any' || inner.t === 'class') {
				let count = 0;
				while (count < node.max && single(inner, characters, index + count)) {
					count++;
					steps++;
					if (steps > maxSteps) throw COMPLEX;
				}
				for (let taken = count; taken >= node.min; taken--) {
					if (continuation(index + taken)) return true;
					steps++;
					if (steps > maxSteps) throw COMPLEX;
				}
				return false;
			}
			const repeatFrom = (count, cursor) => {
				if (count < node.max) {
					const matched = run(inner, cursor, (following) => {
						if (following === cursor && count >= node.min) return false;
						return repeatFrom(count + 1, following);
					});
					if (matched) return true;
				}
				return count >= node.min && continuation(cursor);
			};
			return repeatFrom(0, index);
		}

		function run(node, index, continuation) {
			depth++;
			if (depth > maxDepth) throw COMPLEX;
			const matched = runNode(node, index, continuation);
			depth--;
			return matched;
		}

		try {
			for (let start = 1; start <= total + 1; start++) {
				captures = [];
				let finish = 0;
				const matched = run(program.root, start, (following) => {
					finish = following;
					return true;
				});
				if (matched) {
					if (program.groups === 0)
						return { value: characters.slice(start - 1, finish - 1).join('') };
					if (captures[1])
						return { value: characters.slice(captures[1][0] - 1, captures[1][1] - 1).join('') };
					return { value: '' };
				}
			}
		} catch (failure) {
			if (failure === COMPLEX) return { reason: 'regex_too_complex' };
			throw failure;
		}
		return { value: '' };
	}

	// ====================================
	// ====================================
	// ======= 3/ Calculator ==============
	// ====================================
	// ====================================

	const CALC_FUNCTIONS = { round: 1, floor: 1, ceil: 1, abs: 1, sqrt: 1, min: 0, max: 0 };

	function parseCalc(source) {
		const text = source.replace(/[ \t\r\n\f\v]+/g, '');
		let index = 0;
		const peek = () => text[index] || '';
		let parseSum;
		let parseUnary;

		function parseAtom() {
			if (peek() === '(') {
				index++;
				const inner = parseSum();
				if (!inner || peek() !== ')') return null;
				index++;
				return inner;
			}
			const rest = text.slice(index);
			let number = /^\d+\.?\d*/.exec(rest) || /^\.\d+/.exec(rest);
			if (number && number[0].endsWith('.')) number = null;
			if (number) {
				index += number[0].length;
				return { t: 'number', value: Number(number[0]) };
			}
			const name = /^[A-Za-z]+/.exec(rest);
			if (
				name &&
				own(CALC_FUNCTIONS, name[0]) !== undefined &&
				text[index + name[0].length] === '('
			) {
				index += name[0].length + 1;
				const argumentsList = [];
				let separator;
				do {
					const argument = parseSum();
					if (!argument) return null;
					argumentsList.push(argument);
					separator = peek();
					index++;
					if (separator !== ',' && separator !== ')') return null;
				} while (separator !== ')');
				if (CALC_FUNCTIONS[name[0]] > 0 && argumentsList.length !== CALC_FUNCTIONS[name[0]])
					return null;
				return { t: 'call', name: name[0], arguments: argumentsList };
			}
			return null;
		}

		function parsePower() {
			const base = parseAtom();
			if (!base) return null;
			if (peek() === '^') {
				index++;
				const exponent = parseUnary();
				if (!exponent) return null;
				return { t: 'binary', op: '^', left: base, right: exponent };
			}
			return base;
		}

		parseUnary = function () {
			const character = peek();
			if (character === '-' || character === '+') {
				index++;
				const operand = parseUnary();
				if (!operand) return null;
				return character === '+' ? operand : { t: 'negate', operand };
			}
			return parsePower();
		};

		function parseProduct() {
			let left = parseUnary();
			while (left && (peek() === '*' || peek() === '/' || peek() === '%')) {
				const op = peek();
				index++;
				const right = parseUnary();
				if (!right) return null;
				left = { t: 'binary', op, left, right };
			}
			return left;
		}

		parseSum = function () {
			let left = parseProduct();
			while (left && (peek() === '+' || peek() === '-')) {
				const op = peek();
				index++;
				const right = parseProduct();
				if (!right) return null;
				left = { t: 'binary', op, left, right };
			}
			return left;
		};

		if (text === '') return null;
		const tree = parseSum();
		if (!tree || index < text.length) return null;
		return tree;
	}

	// Math.pow answers NaN where the C pow of Lua and AutoHotkey answers 1: a
	// base of 1, and -1 to an infinite power.
	const power = (base, exponent) =>
		base === 1 || (base === -1 && Math.abs(exponent) === Infinity) ? 1 : Math.pow(base, exponent);

	function evaluateCalc(node) {
		if (node.t === 'number') return node.value;
		if (node.t === 'negate') {
			const value = evaluateCalc(node.operand);
			return value === null ? null : -value;
		}
		if (node.t === 'call') {
			const values = [];
			for (const argument of node.arguments) {
				const value = evaluateCalc(argument);
				if (value === null) return null;
				values.push(value);
			}
			if (node.name === 'round') return Math.floor(values[0] + 0.5);
			if (node.name === 'floor') return Math.floor(values[0]);
			if (node.name === 'ceil') return Math.ceil(values[0]);
			if (node.name === 'abs') return Math.abs(values[0]);
			if (node.name === 'sqrt') return values[0] >= 0 ? Math.sqrt(values[0]) : null;
			let best = values[0];
			for (let position = 1; position < values.length; position++) {
				if (node.name === 'min' && values[position] < best) best = values[position];
				if (node.name === 'max' && values[position] > best) best = values[position];
			}
			return best;
		}
		const left = evaluateCalc(node.left);
		const right = evaluateCalc(node.right);
		if (left === null || right === null) return null;
		if (node.op === '+') return left + right;
		if (node.op === '-') return left - right;
		if (node.op === '*') return left * right;
		if (node.op === '^') return power(left, right);
		if (right === 0) return null;
		if (node.op === '/') return left / right;
		return left % right;
	}

	// From 1e21 on toFixed answers an exponent; a double that large is integral.
	const fixed = (value, decimals) =>
		Math.abs(value) < EXPONENT_FLOOR ? value.toFixed(decimals) : BigInt(value).toString();

	function roundAt(value, decimals) {
		if (decimals === 0) return Math.sign(value) * Math.floor(Math.abs(value) + 0.5);
		const scale = 10 ** decimals;
		return Math.floor(value * scale + 0.5) / scale;
	}

	function formatNumber(value, integerMax) {
		const digits = fixed(Math.floor(Math.abs(value)), 0).length;
		const decimals = Math.max(0, Math.min(DECIMALS, SIGNIFICANT_DIGITS - digits));
		// Half up at a decimal, half away from zero on the whole number, the same
		// text as AutoHotkey and Lua.
		const rounded = Math.abs(value) < ROUNDING_CEILING ? roundAt(value, decimals) : value;
		if (rounded === 0) return '0';
		if (rounded === Math.floor(rounded) && Math.abs(rounded) < integerMax) return fixed(rounded, 0);
		const text = fixed(rounded, decimals);
		return text.includes('.') ? text.replace(/0+$/, '').replace(/\.$/, '') : text;
	}

	function runCalc(tree, integerMax) {
		const value = evaluateCalc(tree);
		if (value === null || !Number.isFinite(value)) return null;
		return formatNumber(value, integerMax);
	}

	// ====================================
	// ====================================
	// ======= 4/ Engine ==================
	// ====================================
	// ====================================

	function create(data) {
		if (!data || data.version !== 1) throw new Error('template registry: version 1 expected');
		const limits = data.limits;
		const variables = new Map(data.variables.map((variable) => [variable.id, variable]));
		const filterTable = new Map(data.filters.map((filter) => [filter.id, filter]));
		const keySet = new Set(data.keys);
		const piFields = new Set(data.pi_fields);
		const texts = HOTSTRING_TEMPLATE_TEXT.create(data);
		const numbers = HOTSTRING_TEMPLATE_NUMBERS.create(data);

		function fail(reason, pos, name) {
			throw { refusal: { ok: false, reason, pos, name } };
		}

		function integer(text, low, high, pos, reason) {
			if (text === undefined || !/^\d+$/.test(text) || text.length > 9)
				fail(reason || 'bad_argument', pos);
			const value = Number(text);
			if (value < low || value > high) fail(reason || 'bad_argument', pos);
			return value;
		}

		function nameOf(text, pos) {
			if (text === undefined || !NAME_PATTERN.test(text) || text.length > limits.name_max_chars)
				fail('bad_argument', pos);
			return text;
		}

		// ---- Arguments ----

		function duration(text, pos) {
			const match = /^(\d+\.?\d*)([A-Za-z]*)$/.exec(text);
			if (!match || match[1].endsWith('.')) fail('bad_duration', pos);
			const unit = match[2] === '' ? 'ms' : match[2];
			if (!own(DURATION_UNITS, unit) || (unit === 'ms' && match[1].includes('.')))
				fail('bad_duration', pos);
			const value = Math.floor(Number(match[1]) * DURATION_UNITS[unit] + 0.5);
			if (value < 1) fail('bad_duration', pos);
			return value;
		}

		function chord(text, pos) {
			let body = text;
			let count = 1;
			const repeated = /^(.*?)\*(\d+)$/.exec(text);
			if (repeated) {
				body = repeated[1];
				count = integer(repeated[2], 1, limits.repeat_max, pos, 'bad_key');
			}
			const parts = split(body, '+');
			const last = parts[parts.length - 1];
			const key = own(data.key_aliases, last.toLowerCase()) || last.toLowerCase();
			if (!keySet.has(key)) fail('bad_key', pos, last);
			const modifiers = new Set();
			for (let index = 0; index < parts.length - 1; index++) {
				const modifier = own(data.modifiers, parts[index].toLowerCase());
				if (!modifier) fail('bad_key', pos, parts[index]);
				modifiers.add(modifier);
			}
			return { modifiers, key, count };
		}

		/** The weekday an offset such as `+mon` starts with (0 is Sunday), or -1. */
		const offsetWeekday = (text) =>
			/^[+-]/.test(text) ? data.offset_weekdays.findIndex((id) => text.startsWith(id, 1)) : -1;
		const startsOffset = (text) => /^[+-]\d/.test(text) || offsetWeekday(text) >= 0;

		/** The style of a whole format such as `long`; one the variable lacks is refused. */
		function dateStyle(name, format, pos) {
			if (!data.date_styles.date.includes(format)) return null;
			if (!data.date_styles[name].includes(format)) fail('bad_argument', pos, name);
			return format;
		}

		/** Reads one `+7d` or `+mon` offset; returns it and the text after it. */
		function readOffset(rest, pos) {
			const direction = rest[0] === '-' ? -1 : 1;
			const weekday = offsetWeekday(rest);
			if (weekday >= 0) {
				const width = data.offset_weekdays[weekday].length;
				return [{ amount: direction, weekday }, rest.slice(1 + width)];
			}
			const digits = /^\d+/.exec(rest.slice(1))[0];
			const unit = data.offset_units.find((id) => rest.startsWith(id, 1 + digits.length));
			if (!unit || digits.length > 6 || Number(digits) > limits.offset_amount_max)
				fail('bad_argument', pos);
			return [
				{ amount: direction * Number(digits), unit },
				rest.slice(1 + digits.length + unit.length)
			];
		}

		function dateFormat(name, text, pos) {
			const offsets = [];
			let format = text;
			if (startsOffset(text)) {
				let head = text;
				let tail;
				const comma = findUnescaped(text, ',');
				if (comma >= 0) {
					head = text.slice(0, comma);
					tail = text.slice(comma + 1);
				}
				let rest = head;
				while (rest !== '') {
					if (!startsOffset(rest)) fail('bad_argument', pos);
					const [offset, after] = readOffset(rest, pos);
					offsets.push(offset);
					rest = after;
				}
				format = tail;
			}
			if (format === undefined || format === '') return { offsets };
			const style = dateStyle(name, format, pos);
			if (style) return { offsets, style };
			return {
				offsets,
				tokens: HOTSTRING_TEMPLATE_DATES.parseFormat(unescapeTag(format), data)
			};
		}

		/** Which option of a number filter a text is: its slot and value, or null. */
		function numberOption(kind, option, pos) {
			if (data.number_marks.includes(option)) return ['mark', option];
			if (kind === 'number_format' && /^\d+$/.test(option))
				return ['decimals', integer(option, 0, limits.number_max_decimals, pos)];
			if (!LANGUAGE_PATTERN.test(option)) return null;
			const known = kind === 'number_format' ? numbers.locale(option) : numbers.wordsFor(option);
			return known ? ['language', option] : null;
		}

		/** Reads a language, a decimal mark and a decimal count into a filter node. */
		function numberOptions(node, kind, text, pos) {
			if (text === '') return;
			for (const option of split(text, ',')) {
				const read = numberOption(kind, option, pos);
				if (!read || node[read[0]] !== undefined) fail('bad_argument', pos, node.name);
				node[read[0]] = read[1];
			}
		}

		function relativePath(text, pos) {
			const clean = unescapeTag(text);
			if (
				clean === '' ||
				length(clean) > limits.relative_path_max_chars ||
				/[\x00-\x1f\x7f\\:]/.test(clean) ||
				clean[0] === '/' ||
				clean[0] === '~'
			)
				fail('bad_argument', pos);
			for (const segment of split(clean, '/')) {
				if (segment === '' || segment === '.' || segment === '..') fail('bad_argument', pos);
			}
			return clean;
		}

		function urlArgument(text, pos) {
			const clean = literal(text);
			if (!WEB_ADDRESS.test(clean)) fail('bad_argument', pos);
			return clean;
		}

		/** The `#category` of a draw: any text of one line after the `#`. */
		function categoryOf(text, name, pos) {
			const category = trim(text.slice(1));
			if (
				text[0] !== '#' ||
				category === '' ||
				/[\x00-\x1f\x7f]/.test(category) ||
				length(category) > limits.category_max_chars
			)
				fail('bad_argument', pos, name);
			return category;
		}

		/** The draw a whole output is; a draw with anything around it is refused. */
		function wholeDraw(nodes, found) {
			if (!found) return null;
			if (nodes.length !== 1 || nodes[0] !== found || found.filters.length > 0)
				fail('not_whole_output', found.pos, found.name);
			return { from: found.name, category: found.category };
		}

		function choices(text, separator, pos) {
			const options = split(text, separator).map(literal);
			if (options.length < 1) fail('bad_argument', pos);
			return options;
		}

		function parseFilter(segment, pos, state) {
			const colon = findUnescaped(segment, ':');
			const name = colon >= 0 ? segment.slice(0, colon) : segment;
			const filter = filterTable.get(name);
			if (!filter) fail('unknown_filter', pos, name);
			const argument = colon >= 0 ? segment.slice(colon + 1) : filter.arg_default;
			const kind = filter.arg;
			const node = { name, sink: filter.sink };
			if (kind === 'none') {
				if (argument !== undefined) fail('unexpected_argument', pos, name);
				return node;
			}
			if (argument === undefined) fail('missing_argument', pos, name);
			const ranged = /^int_(\d+)_(\d+)$/.exec(kind);
			if (ranged) {
				node.n = integer(argument, Number(ranged[1]), Number(ranged[2]), pos);
			} else if (kind === 'replace' || kind === 'between') {
				const pieces = split(argument, ',');
				if (pieces.length !== 2 || (kind === 'replace' && pieces[0] === ''))
					fail('bad_argument', pos, name);
				node.first = literal(pieces[0]);
				node.second = literal(pieces[1]);
			} else if (kind === 'regex') {
				node.program = compileRegex(unescapeTag(argument), limits.regex_quantifier_max);
				if (!node.program || argument === '') fail('bad_regex', pos, name);
			} else if (kind === 'text') {
				node.text = literal(argument);
			} else if (kind === 'choice') {
				if (!filter.values.includes(argument)) fail('bad_argument', pos, name);
				node.text = argument;
			} else if (kind === 'number_format' || kind === 'number_words') {
				numberOptions(node, kind, argument, pos);
			} else if (kind === 'pad') {
				const pieces = split(argument, ',');
				node.n = integer(pieces[0], 1, 999, pos);
				node.text = '0';
				if (pieces.length > 2) fail('bad_argument', pos, name);
				if (pieces[1] !== undefined) {
					node.text = literal(pieces[1]);
					if (length(node.text) !== 1) fail('bad_argument', pos, name);
				}
			} else if (kind === 'name') {
				node.nameArg = nameOf(argument, pos);
				state.locals.add(node.nameArg);
			}
			return node;
		}

		function parseVariable(body, pos, state) {
			const limit = findUnescaped(body, ':|');
			const name = limit >= 0 ? body.slice(0, limit) : body;
			if (name === '') fail('empty_tag', pos);
			const variable = variables.get(name);
			if (!variable || !/^[a-z_]+$/.test(name)) fail('unknown_variable', pos, name);
			if (state.os && variable.os[state.os] === 'no') fail('unavailable_on_os', pos, name);
			const separator = limit >= 0 ? body[limit] : null;
			const rest = limit >= 0 ? body.slice(limit + 1) : null;
			let argument;
			let filters = [];
			if (separator === ':') {
				if (RAW_ARGUMENT.has(variable.arg)) argument = rest;
				else {
					const pieces = split(rest, '|');
					argument = pieces[0];
					filters = pieces.slice(1);
				}
			} else if (separator === '|') {
				filters = split(rest, '|');
			}
			if (variable.secret) state.secret = true;
			if (argument === undefined) argument = variable.arg_default;
			const kind = variable.arg;
			const node = { t: 'var', name, pos, filters: [] };
			if (kind === 'none') {
				if (argument !== undefined) fail('unexpected_argument', pos, name);
			} else if (argument === undefined) {
				if (variable.required) fail('missing_argument', pos, name);
			} else if (argument === '' && kind !== 'text') {
				fail(variable.required ? 'missing_argument' : 'bad_argument', pos, name);
			}
			if (argument !== undefined && kind !== 'none') {
				const ranged = /^int_(\d+)_(\d+)$/.exec(kind);
				if (ranged) {
					node.n = integer(argument, Number(ranged[1]), Number(ranged[2]), pos);
				} else if (kind === 'int_repeat') {
					node.n = integer(argument, 1, limits.repeat_max, pos);
				} else if (kind === 'pi_field') {
					node.field = unescapeTag(argument);
					if (!piFields.has(node.field)) fail('bad_argument', pos, name);
				} else if (kind === 'relpath') node.path = relativePath(argument, pos);
				else if (kind === 'date_format') node.date = dateFormat(name, argument, pos);
				else if (kind === 'category' || (kind === 'random_range' && argument[0] === '#'))
					node.category = categoryOf(unescapeTag(argument), name, pos);
				else if (kind === 'random_range') {
					const range = /^(\d+)-(\d+)$/.exec(argument);
					if (!range) fail('bad_argument', pos, name);
					node.min = integer(range[1], 0, 2147483647, pos);
					node.max = integer(range[2], node.min, 2147483647, pos);
				} else if (kind === 'name') node.nameArg = nameOf(argument, pos);
				else if (kind === 'expression') {
					const clean = unescapeTag(argument);
					if (length(clean) > limits.calc_max_chars) fail('bad_expression', pos, name);
					node.expression = parseCalc(clean);
					if (!node.expression) fail('bad_expression', pos, name);
				} else if (kind === 'choices_pipe') node.options = choices(argument, '|', pos);
				else if (kind === 'choices_comma') node.options = choices(argument, ',', pos);
				else if (kind === 'chord') node.chord = chord(unescapeTag(argument), pos);
				else if (kind === 'text') node.text = literal(argument);
				else if (kind === 'duration') node.ms = duration(unescapeTag(argument), pos);
				else if (kind === 'workflow_id') {
					node.workflow = unescapeTag(argument);
					if (
						!WORKFLOW_ID_PATTERN.test(node.workflow) ||
						node.workflow.length > limits.workflow_id_max_chars
					) {
						fail('bad_argument', pos, name);
					}
				} else if (kind === 'url') node.url = urlArgument(argument, pos);
				else if (kind === 'name_value') {
					const equals = findUnescaped(argument, '=');
					if (equals < 0) fail('bad_argument', pos, name);
					node.nameArg = nameOf(argument.slice(0, equals), pos);
					node.text = literal(argument.slice(equals + 1));
					state.locals.add(node.nameArg);
				}
				if (name === 'sleep') node.ms = node.n * MILLISECONDS_PER_SECOND;
			}
			if (filters.length > 0) {
				if (!(FILTERABLE_FAMILY.has(variable.family) || name === 'get') || name === 'choose') {
					fail('unexpected_argument', pos, name);
				}
				filters.forEach((segment, index) => {
					const filter = parseFilter(segment, pos, state);
					if (filter.sink && index !== filters.length - 1) fail('bad_argument', pos, filter.name);
					node.filters.push(filter);
				});
			}
			return node;
		}

		function parseCondition(text, pos, state) {
			const operatorAt = findUnescaped(text, '=~');
			let left = text;
			let operator = null;
			let value = null;
			if (operatorAt >= 0) {
				operator = text[operatorAt];
				left = text.slice(0, operatorAt);
				if (operator === '=' && left.endsWith('!')) {
					operator = '!=';
					left = left.slice(0, -1);
				}
				value = literal(text.slice(operatorAt + 1));
			}
			const subject = parseVariable(left, pos, state);
			if (subject.category !== undefined) fail('not_whole_output', pos, subject.name);
			const variable = variables.get(subject.name);
			if (!(FILTERABLE_FAMILY.has(variable.family) || subject.name === 'get'))
				fail('bad_condition', pos, subject.name);
			for (const filter of subject.filters) {
				if (filter.sink) fail('bad_condition', pos, filter.name);
			}
			return { subject, operator, value };
		}

		const isAction = (node) =>
			node.t === 'var' && (ACTIONS.has(node.name) || node.filters.some((filter) => filter.sink));

		function compile(template, options) {
			if (typeof template !== 'string') throw new Error('template output must be a string');
			const state = { os: options && options.os, locals: new Set(), secret: false };
			try {
				if (length(template) > limits.template_max_chars) fail('template_too_long', 1);
				const root = [];
				const stack = [{ kind: 'root', list: root }];
				let cursorPosition = null;
				let buffer = '';
				let index = 0;
				const size = template.length;
				const positionOf = (at) => length(template.slice(0, at)) + 1;
				const emit = (node) => {
					if (cursorPosition !== null && isAction(node))
						fail('cursor_not_last', node.pos, node.name);
					stack[stack.length - 1].list.push(node);
				};
				const flush = () => {
					if (buffer !== '') {
						stack[stack.length - 1].list.push({ t: 'text', s: buffer });
						buffer = '';
					}
				};
				while (index < size) {
					const character = template[index];
					const following = template[index + 1];
					if (character === '{' && following === '{') {
						buffer += '{';
						index += 2;
					} else if (character === '}' && following === '}') {
						buffer += '}';
						index += 2;
					} else if (character === '}') {
						fail('unbalanced_brace', positionOf(index));
					} else if (character === '{') {
						const pos = positionOf(index);
						let scan = index + 1;
						let closing = -1;
						while (scan < size) {
							const current = template[scan];
							if (current === '\\') scan += 2;
							else if (current === '}') {
								closing = scan;
								break;
							} else if (current === '{') break;
							else scan += 1;
						}
						if (closing < 0) fail('unbalanced_brace', pos);
						flush();
						const body = template.slice(index + 1, closing);
						index = closing + 1;
						if (body === '') fail('empty_tag', pos);
						const frame = stack[stack.length - 1];
						const head = /^[a-z_/]*/.exec(body)[0];
						const after = body.slice(head.length);
						if (head === '/repeat' || head === '/if') {
							if (after !== '') fail('unexpected_argument', pos, head);
							if (frame.kind !== head.slice(1)) fail('unexpected_block_end', pos, head);
							stack.pop();
						} else if (head === 'else') {
							if (after !== '') fail('unexpected_argument', pos, head);
							if (frame.kind !== 'if' || frame.inElse) fail('unexpected_block_end', pos, head);
							frame.inElse = true;
							frame.list = frame.node.no;
						} else if (head === 'repeat' || head === 'if') {
							if (stack.length - 1 >= limits.nesting_max) fail('nesting_too_deep', pos, head);
							const node = { t: head, pos };
							if (after[0] !== ':') fail('missing_argument', pos, head);
							if (head === 'repeat') {
								node.n = integer(unescapeTag(after.slice(1)), 1, limits.repeat_max, pos);
								node.body = [];
								emit(node);
								stack.push({ kind: 'repeat', node, list: node.body, pos });
							} else {
								if (state.os && variables.get('if').os[state.os] === 'no')
									fail('unavailable_on_os', pos, head);
								node.condition = parseCondition(after.slice(1), pos, state);
								node.yes = [];
								node.no = [];
								emit(node);
								stack.push({ kind: 'if', node, list: node.yes, pos });
							}
						} else {
							const node = parseVariable(body, pos, state);
							if (node.category !== undefined && !state.draw) state.draw = node;
							if (node.name === 'cursor') {
								if (cursorPosition !== null) fail('duplicate_cursor', pos);
								for (const open of stack) {
									if (open.kind === 'repeat') fail('cursor_not_last', pos, 'cursor');
								}
								cursorPosition = pos;
							}
							emit(node);
						}
					} else {
						let stop = index;
						while (stop < size && template[stop] !== '{' && template[stop] !== '}') stop++;
						buffer += template.slice(index, stop);
						index = stop;
					}
				}
				flush();
				if (stack.length > 1) {
					const open = stack[stack.length - 1];
					fail('unclosed_block', open.pos, open.kind);
				}
				if (state.locals.size > limits.locals_max) fail('too_many_locals', 1);
				return { ok: true, nodes: root, secret: state.secret, draw: wholeDraw(root, state.draw) };
			} catch (failure) {
				if (failure && failure.refusal) return failure.refusal;
				throw failure;
			}
		}

		// ---- Filters ----

		function titleCase(value) {
			let out = '';
			let atStart = true;
			for (const character of chars(value)) {
				if (isWhitespace(character) || character === '-') {
					out += character;
					atStart = true;
				} else if (atStart) {
					out += character.toUpperCase();
					atStart = false;
				} else {
					out += character.toLowerCase();
				}
			}
			return out;
		}

		function urlEncode(value) {
			let out = '';
			for (const byte of new TextEncoder().encode(value)) {
				const character = String.fromCharCode(byte);
				if (byte < 128 && /^[A-Za-z0-9\-_.~]$/.test(character)) out += character;
				else out += '%' + byte.toString(16).toUpperCase().padStart(2, '0');
			}
			return out;
		}

		function urlDecode(value) {
			const bytes = [];
			const encoded = new TextEncoder().encode(value);
			for (let index = 0; index < encoded.length; index++) {
				const hex = String.fromCharCode(encoded[index + 1] || 0, encoded[index + 2] || 0);
				if (encoded[index] === 37 && /^[0-9A-Fa-f]{2}$/.test(hex)) {
					bytes.push(parseInt(hex, 16));
					index += 2;
				} else bytes.push(encoded[index]);
			}
			return new TextDecoder().decode(new Uint8Array(bytes));
		}

		function slug(value) {
			return texts
				.unaccent(value.toLowerCase())
				.replace(/[^a-z0-9]+/g, '-')
				.replace(/^-+/, '')
				.replace(/-+$/, '');
		}

		function between(value, first, last) {
			let start = 0;
			if (first !== '') {
				const at = value.indexOf(first);
				if (at < 0) return '';
				start = at + first.length;
			}
			let rest = value.slice(start);
			if (last !== '') {
				const stop = rest.indexOf(last);
				if (stop >= 0) rest = rest.slice(0, stop);
			}
			return rest;
		}

		function applyFilter(filter, value, context) {
			const name = filter.name;
			const shared = texts.filters[name] || numbers.filters[name];
			if (shared) {
				const result = shared(filter, value, context);
				return typeof result === 'string' ? { value: result } : result;
			}
			if (name === 'upper') return { value: value.toUpperCase() };
			if (name === 'lower') return { value: value.toLowerCase() };
			if (name === 'title') return { value: titleCase(value) };
			if (name === 'capitalize') {
				const list = chars(value);
				if (list.length > 0) list[0] = list[0].toUpperCase();
				return { value: list.join('') };
			}
			if (name === 'trim') return { value: trim(value) };
			if (name === 'squash') return { value: squash(value) };
			if (name === 'first_line') return { value: lines(value)[0] };
			if (name === 'line') return { value: lines(value)[filter.n - 1] || '' };
			if (name === 'lines') return { value: lines(value).slice(0, filter.n).join('\n') };
			if (name === 'word') {
				const words = value.match(/[^ \t\r\n\f\v]+/g) || [];
				return { value: words[filter.n - 1] || '' };
			}
			if (name === 'urlencode') return { value: urlEncode(value) };
			if (name === 'urldecode') return { value: urlDecode(value) };
			if (name === 'slug') return { value: slug(value) };
			if (name === 'reverse') return { value: chars(value).reverse().join('') };
			if (name === 'length') return { value: String(length(value)) };
			if (name === 'replace') return { value: replaceAll(value, filter.first, filter.second) };
			if (name === 'regex')
				return findRegex(filter.program, value, limits.regex_max_steps, limits.regex_max_depth);
			if (name === 'between') return { value: between(value, filter.first, filter.second) };
			if (name === 'truncate') return { value: chars(value).slice(0, filter.n).join('') };
			if (name === 'pad') {
				const missing = filter.n - length(value);
				return { value: missing > 0 ? filter.text.repeat(missing) + value : value };
			}
			if (name === 'prefix') return { value: value !== '' ? filter.text + value : value };
			if (name === 'suffix') return { value: value !== '' ? value + filter.text : value };
			throw new Error('template filter without implementation: ' + name);
		}

		// ---- Render ----

		function refuse(reason, name) {
			throw { refusal: { ok: false, reason, name } };
		}

		function domainOf(address) {
			const rest = address.replace(SCHEME, '');
			const host = /^[^/?#]*/.exec(rest)[0];
			return host.replace(/^.*@/, '').replace(/:\d+$/, '');
		}

		function chordText(parsed, os) {
			const resolution = data.chord_modifiers[os].resolve;
			const resolved = new Set();
			for (const modifier of parsed.modifiers) resolved.add(resolution[modifier] || modifier);
			const parts = data.modifier_order.filter((modifier) => resolved.has(modifier));
			parts.push(parsed.key);
			return parts.join('+');
		}

		function render(compiled, env) {
			if (!env || typeof env.os !== 'string' || typeof env.provider !== 'function') {
				throw new Error('template env needs os and provider');
			}
			const context = {
				ops: [],
				pending: [],
				chars: 0,
				locals: new Map(),
				counters: new Map(),
				commits: [],
				waited: 0,
				cursor: false,
				after: []
			};
			const flushText = () => {
				if (context.pending.length === 0) return;
				context.ops.push({ text: context.pending.join('') });
				context.pending = [];
				if (context.ops.length > limits.max_operations) refuse('too_many_operations');
			};
			const push = (operation) => {
				flushText();
				context.ops.push(operation);
				if (context.ops.length > limits.max_operations) refuse('too_many_operations');
			};
			const emitText = (text) => {
				if (text === '') return;
				context.chars += length(text);
				if (context.chars > limits.output_max_chars) refuse('output_too_long');
				context.pending.push(text);
				if (context.cursor) context.after.push(text);
			};
			const provider = (name, argument) => {
				const answer = env.provider(name, argument);
				if (answer === null || answer === undefined || typeof answer === 'object') {
					const reason = answer && answer.reason;
					refuse(PROVIDER_REFUSALS.has(reason) ? reason : 'provider_unavailable', name);
				}
				if (typeof answer !== 'string')
					throw new Error('template provider ' + name + ' returned a ' + typeof answer);
				if (length(answer) > limits.value_max_chars) refuse('value_too_long', name);
				return answer;
			};
			const language = env.lang || data.default_language;
			const styleFormat = (locale, name, style) => {
				if (name === 'time') return locale.time[style];
				return name === 'date' ? locale.date[style] : `${locale.date[style]} ${locale.time.short}`;
			};
			const clock = (node, tokenText) => {
				if (!env.now) throw new Error('template env.now is required for date and time variables');
				const locale = data.locales[language];
				if (!locale) throw new Error('template env.lang names no driver language: ' + language);
				const { offsets, style, tokens } = node.date || {};
				const format = style
					? styleFormat(locale, node.name, style)
					: tokenText || data.default_formats[node.name];
				return HOTSTRING_TEMPLATE_DATES.format(
					HOTSTRING_TEMPLATE_DATES.shift(env.now, offsets),
					tokens || HOTSTRING_TEMPLATE_DATES.parseFormat(format, data),
					locale
				);
			};
			const drawn = (name, count) => {
				const draw = (low, high) => {
					const value = env.secureRandom(low, high);
					if (value === null || value === undefined) refuse('provider_unavailable', name);
					return value;
				};
				const classes = data.alphabets[name].map(chars);
				const out = [];
				for (let index = 0; index < count; index++) {
					const source = (classes.length > 1 && classes[index]) || classes.flat();
					out.push(source[draw(1, source.length) - 1]);
				}
				for (let index = count; classes.length > 1 && index > 1; index--) {
					const other = draw(1, index);
					[out[index - 1], out[other - 1]] = [out[other - 1], out[index - 1]];
				}
				return out.join('');
			};
			const lorem = (count) => {
				const out = [];
				for (let index = 0; index < count; index++)
					out.push(data.lorem_words[index % data.lorem_words.length]);
				const text = out.join(' ');
				return text.charAt(0).toUpperCase() + text.slice(1) + '.';
			};
			const rawValue = (node) => {
				const name = node.name;
				if (node.category !== undefined) throw new Error('a draw is resolved by the driver');
				if (PROVIDER_VARIABLES.has(name)) return provider(name);
				if (name === 'domain') return domainOf(provider('url'));
				if (name === 'clipboard_history') return provider(name, String(node.n));
				if (name === 'pi') return provider(name, node.field);
				if (name === 'file') return provider(name, node.path);
				if (name === 'os') return env.os;
				if (name === 'date' || name === 'time' || name === 'datetime') return clock(node);
				if (CLOCK_FORMATS[name]) return clock(node, CLOCK_FORMATS[name]);
				if (name === 'timestamp') return String(env.timestamp);
				if (name === 'uuid') return env.uuid();
				if (RANDOM_TEXTS.has(name)) return drawn(name, node.n);
				if (name === 'random') return String(env.random(node.min, node.max));
				if (name === 'counter') {
					let value = context.counters.get(node.nameArg);
					if (value === undefined) {
						value = env.counter(node.nameArg);
						if (value === null || value === undefined) refuse('counter_unavailable', node.nameArg);
						context.counters.set(node.nameArg, value);
						context.commits.push({ counter: node.nameArg, value });
					}
					return String(value);
				}
				if (name === 'lorem') return lorem(node.n);
				if (name === 'calc') {
					const result = runCalc(node.expression, data.limits.calc_integer_max);
					if (result === null) refuse('calc_error', name);
					return result;
				}
				if (name === 'choose' || name === 'random_choice')
					return node.options[env.random(1, node.options.length) - 1];
				if (name === 'get') {
					if (!context.locals.has(node.nameArg)) refuse('unset_variable', node.nameArg);
					return context.locals.get(node.nameArg);
				}
				return refuse('provider_unavailable', name);
			};
			const evaluate = (node, lenient) => {
				const variable = variables.get(node.name);
				// A preview names what it must not read or draw.
				if (env.preview && variable.preview === 'name')
					return { value: `‹${node.name}›`, sink: null };
				const raw = rawValue(node);
				let value = raw;
				let sink = null;
				// A calculation writes its decimals with a dot until a function rewrites it.
				const filterContext = { lang: language, mark: node.name === 'calc' ? 'dot' : null };
				const hasDefault = node.filters.some((filter) => filter.name === 'default');
				const hasHide = node.filters.some((filter) => filter.name === 'hide');
				if (variable.text && raw === '' && !hasDefault && !lenient)
					refuse('empty_value', node.name);
				for (const filter of node.filters) {
					const name = filter.name;
					if (filter.sink) sink = filter;
					else if (name === 'default') {
						if (value === '') value = filter.text;
					} else if (name === 'or_raw') {
						if (value === '') value = raw;
					} else if (name === 'hide') value = '';
					else if (name === 'store') context.locals.set(filter.nameArg, value);
					else {
						const result = applyFilter(filter, value, filterContext);
						if (result.value === undefined)
							refuse(result.reason || 'provider_unavailable', node.name);
						value = result.value;
						filterContext.mark = null;
					}
				}
				if (variable.text && value === '' && !hasDefault && !hasHide && !lenient)
					refuse('empty_value', node.name);
				return { value, sink };
			};
			const conditionHolds = (condition) => {
				const { value } = evaluate(condition.subject, true);
				if (condition.operator === null) return value !== '';
				if (condition.operator === '=') return value === condition.value;
				if (condition.operator === '!=') return value !== condition.value;
				return condition.value === '' || value.includes(condition.value);
			};
			const execute = (node) => {
				const name = node.name;
				if (name === 'key') {
					const text = chordText(node.chord, env.os);
					for (let count = 0; count < node.chord.count; count++) push({ key: text });
				} else if (name === 'enter') push({ key: name, line_break: true });
				else if (name === 'tab') push({ key: name });
				else if (name === 'space') emitText(' ');
				else if (name === 'type') emitText(node.text);
				else if (name === 'paste') push({ paste: node.text });
				else if (name === 'wait' || name === 'sleep') {
					context.waited += node.ms;
					if (context.waited > limits.max_wait_total_ms) refuse('wait_too_long');
					push({ wait: node.ms });
				} else if (name === 'notify') push({ notify: node.text });
				else if (name === 'beep') push({ beep: true });
				else if (name === 'open') push({ open: node.url });
				else if (name === 'workflow') push({ workflow: node.workflow });
				else if (name === 'cursor') context.cursor = true;
				else if (name === 'set') context.locals.set(node.nameArg, node.text);
				else {
					const { value, sink } = evaluate(node, false);
					if (sink && sink.name === 'paste') {
						if (value !== '') push({ paste: value });
					} else if (sink) {
						if (!WEB_ADDRESS.test(value)) refuse('bad_url', node.name);
						push({ open: value });
					} else emitText(value);
				}
			};
			const renderList = (list) => {
				for (const node of list) {
					if (node.t === 'text') emitText(node.s);
					else if (node.t === 'repeat') {
						for (let count = 0; count < node.n; count++) renderList(node.body);
					} else if (node.t === 'if')
						renderList(conditionHolds(node.condition) ? node.yes : node.no);
					else execute(node);
				}
			};
			try {
				renderList(compiled.nodes);
				flushText();
				if (context.cursor) push({ cursor: true, after: context.after.join('') });
				return { ok: true, ops: context.ops, commits: context.commits };
			} catch (failure) {
				if (failure && failure.refusal) return failure.refusal;
				throw failure;
			}
		}

		function requirements(compiled, preview) {
			const seen = new Set();
			const list = [];
			let acts = false;
			const need = (name, argument) => {
				const key = name + ':' + (argument || '');
				if (!seen.has(key)) {
					seen.add(key);
					list.push({ name, argument: argument === undefined ? null : argument });
				}
			};
			const visitVariable = (node) => {
				const name = node.name;
				if (preview && variables.get(name).preview === 'name') return;
				if (PROVIDER_VARIABLES.has(name)) need(name);
				else if (name === 'domain') need('url');
				else if (name === 'clipboard_history') need(name, String(node.n));
				else if (name === 'pi') need(name, node.field);
				else if (name === 'file') need(name, node.path);
				if (['key', 'enter', 'tab', 'paste', 'open', 'workflow', 'notify', 'beep'].includes(name))
					acts = true;
				if (node.filters.some((filter) => filter.sink)) acts = true;
			};
			const visit = (nodes) => {
				for (const node of nodes) {
					if (node.t === 'var') visitVariable(node);
					else if (node.t === 'repeat') visit(node.body);
					else if (node.t === 'if') {
						visitVariable(node.condition.subject);
						visit(node.yes);
						visit(node.no);
					}
				}
			};
			visit(compiled.nodes);
			return { providers: list, acts };
		}

		/** One line that shows what a template would type now, or its refusal. */
		function preview(compiled, env) {
			const result = render(compiled, { ...env, preview: true });
			return result.ok
				? { ok: true, text: HOTSTRING_TEMPLATE_RESULTS.describe(result.ops) }
				: result;
		}

		return Object.freeze({
			registry: data,
			limits,
			compile,
			render,
			preview,
			requirements: (compiled) => requirements(compiled, false),
			previewRequirements: (compiled) => requirements(compiled, true).providers
		});
	}

	return Object.freeze({ create, providerKey: (name, argument) => name + ':' + (argument || '') });
})();

// Node (tests, codegen) reads the module through a vm context or require().
if (typeof module !== 'undefined' && module.exports) module.exports = HOTSTRING_TEMPLATE;
