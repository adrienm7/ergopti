// _shared/ui/hotstring_template_numbers.js

/**
 * ==============================================================================
 * MODULE: Hotstring Template Numbers (JavaScript port)
 * DESCRIPTION:
 * The JavaScript twin of numbers.lua and number_words.lua in
 * _shared/hotstrings/engine/template/: reads one number written by a person,
 * writes it with the separators of a language, or in words, or as an amount in
 * euros. The shared corpus holds the three engines to one result.
 *
 * FEATURES & RATIONALE:
 * 1. Never a guess: `1,234` alone is refused as `ambiguous_number` until the
 *    pipeline names the decimal mark.
 * 2. Digits stay text, so no binary rounding changes an amount.
 * 3. The separators and the words are data of the registry.
 * ==============================================================================
 */

'use strict';

// A classic script's top-level var is a global of the page (and of a vm context);
// the block keeps the rest of the file out of it.
// eslint-disable-next-line no-unused-vars
var HOTSTRING_TEMPLATE_NUMBERS;
{
	const GROUP_SPACES = " \u00a0\u202f\u2009'’";
	const MARKS = { dot: '.', comma: ',' };
	const GROUP_DIGITS = 3;
	const CENT_DIGITS = 2;
	const SPOKEN_DECIMALS = 3;
	const EURO_NAMES = ['€', 'EUR'];
	const refusal = (reason) => ({ reason });
	const trim = (text) => text.replace(/^[ \t\r\n\f\v]+/, '').replace(/[ \t\r\n\f\v]+$/, '');
	const languageOf = (tag) => tag.split('-')[0];

	// ====================================
	// ====================================
	// ======= 1/ Reading =================
	// ====================================
	// ====================================

	/** Splits a text into digit runs and the separators between them, or null. */
	function tokensOf(text) {
		const runs = [''];
		const separators = [];
		for (const character of text) {
			if (character >= '0' && character <= '9') runs[runs.length - 1] += character;
			else {
				if (GROUP_SPACES.includes(character)) separators.push(' ');
				else if (character === '.' || character === ',') separators.push(character);
				else return null;
				runs.push('');
			}
		}
		return { runs, separators };
	}

	/** Whether digit runs are groups: by three, or the Indian two-two-three. */
	function areGroups(runs) {
		const last = runs.length - 1;
		if (runs[0].length < 1 || runs[0].length > GROUP_DIGITS || runs[last].length !== GROUP_DIGITS)
			return false;
		const width = runs[1].length;
		if (width !== GROUP_DIGITS && width !== GROUP_DIGITS - 1) return false;
		if (!runs.slice(1, last).every((run) => run.length === width)) return false;
		return last > 1 || width === GROUP_DIGITS;
	}

	/** The decimal mark, '' when there is none, null when two readings hold. */
	function decimalMark(runs, separators, hint) {
		if (separators.length === 0) return '';
		const last = separators[separators.length - 1];
		if (hint) return last === hint ? last : '';
		if (last === ' ') return '';
		if (separators.length > 1) return separators[0] === last ? '' : last;
		return runs[1].length === GROUP_DIGITS && /^[1-9]\d{0,2}$/.test(runs[0]) ? null : last;
	}

	/** The digits before the decimal mark, or null when their groups are irregular. */
	function wholePart(runs, separators) {
		if (runs.length === 1) return runs[0];
		const regular = separators
			.slice(0, runs.length - 1)
			.every((separator) => separator === separators[0]);
		return regular && areGroups(runs) ? runs.join('') : null;
	}

	/** The digits on both sides of the decimal mark, or null when they are no number. */
	function partsOf({ runs, separators }, decimal) {
		if (decimal === '') {
			const digits = wholePart(runs, separators);
			return digits ? { digits, decimals: '' } : null;
		}
		const wholeRuns = runs.slice(0, -1);
		const decimals = runs[runs.length - 1];
		// The same mark cannot group the digits and write the decimals.
		if (decimals === '' || (wholeRuns.length > 1 && separators[0] === decimal)) return null;
		const digits = wholePart(wholeRuns, separators);
		return digits === null ? null : { digits, decimals };
	}

	/**
	 * Reads a number.
	 * @param {string} value The text, which must hold the number and nothing else.
	 * @param {object} limits The registry limits.
	 * @param {string|null} mark `dot` or `comma`: the mark that writes the decimals.
	 * @returns {{negative: boolean, whole: string, decimals: string}|{reason: string}}
	 */
	function read(value, limits, mark) {
		const signed = /^([-−+]?)([\s\S]*)$/.exec(trim(value));
		const negative = signed[1] === '-' || signed[1] === '−';
		const tokens = tokensOf(trim(signed[2]));
		if (!tokens) return refusal('bad_number');
		const decimal = decimalMark(tokens.runs, tokens.separators, MARKS[mark]);
		if (decimal === null) return refusal('ambiguous_number');
		const parts = partsOf(tokens, decimal);
		if (!parts) return refusal('bad_number');
		const { digits, decimals } = parts;
		const whole = digits.replace(/^0+/, '') || '0';
		if (whole.length > limits.number_max_digits || decimals.length > limits.number_max_decimals)
			return refusal('number_out_of_range');
		return { negative: negative && /[1-9]/.test(whole + decimals), whole, decimals };
	}

	// ====================================
	// ====================================
	// ======= 2/ Writing =================
	// ====================================
	// ====================================

	/** Rounds half away from zero to a number of decimals; pads with zeros. */
	function round(number, count) {
		if (count >= number.decimals.length)
			return { ...number, decimals: number.decimals.padEnd(count, '0') };
		let kept = number.whole + number.decimals.slice(0, count);
		if (number.decimals[count] >= '5')
			kept = (BigInt(kept) + 1n).toString().padStart(kept.length, '0');
		return {
			negative: number.negative && /[1-9]/.test(kept),
			whole: kept.slice(0, kept.length - count),
			decimals: kept.slice(kept.length - count)
		};
	}

	function grouped(whole, format) {
		if (whole.length < GROUP_DIGITS + format.min_leading) return whole;
		const out = [whole.slice(-GROUP_DIGITS)];
		let rest = whole.slice(0, -GROUP_DIGITS);
		while (rest !== '') {
			out.unshift(rest.slice(-format.secondary));
			rest = rest.slice(0, -format.secondary);
		}
		return out.join(format.group);
	}

	function write(number, format) {
		const decimals = number.decimals === '' ? '' : format.decimal + number.decimals;
		return (number.negative ? '-' : '') + grouped(number.whole, format) + decimals;
	}

	// ====================================
	// ====================================
	// ======= 3/ Words ===================
	// ====================================
	// ====================================

	/** French below one hundred. `ends` is true when a noun or nothing follows. */
	function frenchTens(words, number, ends) {
		if (number < words.units.length) return words.units[number];
		const ten = Math.floor(number / 10);
		const unit = number % 10;
		let name = words.tens[ten];
		if (name === '' && ten >= 8) {
			const stem = `${words.units[4]}-${words.tens[2]}`;
			const rest = number - 80;
			if (rest === 0) return stem + (ends ? 's' : '');
			return `${stem}-${frenchTens(words, rest, ends)}`;
		}
		let rest = unit;
		if (name === '') {
			name = words.tens[ten - 1];
			rest = unit + 10;
		}
		if (rest === 0) return name;
		const joint = unit === 1 && ten > 1 ? ` ${words.and} ` : '-';
		return name + joint + frenchTens(words, rest, ends);
	}

	function frenchHundreds(words, number, ends) {
		const hundreds = Math.floor(number / 100);
		const rest = number % 100;
		if (hundreds === 0) return frenchTens(words, rest, ends);
		const text = hundreds === 1 ? words.hundred : `${words.units[hundreds]} ${words.hundred}`;
		if (rest === 0) return text + (hundreds > 1 && ends ? 's' : '');
		return `${text} ${frenchTens(words, rest, ends)}`;
	}

	function frenchGroup(words, number, scale) {
		if (scale === 0) return frenchHundreds(words, number, true);
		const name = words.scales[scale - 1];
		if (scale === 1) return number === 1 ? name : `${frenchHundreds(words, number, false)} ${name}`;
		return `${frenchHundreds(words, number, true)} ${name}${number > 1 ? 's' : ''}`;
	}

	function englishTens(words, number) {
		if (number < words.units.length) return words.units[number];
		const name = words.tens[Math.floor(number / 10)];
		return number % 10 === 0 ? name : `${name}-${words.units[number % 10]}`;
	}

	function englishHundreds(words, number) {
		const hundreds = Math.floor(number / 100);
		const rest = number % 100;
		if (hundreds === 0) return englishTens(words, rest);
		const text = `${words.units[hundreds]} ${words.hundred}`;
		if (rest === 0) return text;
		return `${text}${words.hundred_and ? ` ${words.and}` : ''} ${englishTens(words, rest)}`;
	}

	function englishGroup(words, number, scale, follows) {
		const text = englishHundreds(words, number);
		if (scale > 0) return `${text} ${words.scales[scale - 1]}`;
		return follows && words.hundred_and && number < 100 ? `${words.and} ${text}` : text;
	}

	const GROUP_RULES = { fr: frenchGroup, en: englishGroup };

	/** A whole number in words, and whether it ends with a noun such as `million`. */
	function wholeWords(words, digits) {
		if (digits === '0') return { text: words.units[0], scaleEnds: false };
		const rule = GROUP_RULES[words.rules];
		const parts = [];
		let scaleEnds = false;
		for (let scale = Math.ceil(digits.length / 3) - 1; scale >= 0; scale--) {
			const last = digits.length - 3 * scale;
			const number = Number(digits.slice(Math.max(0, last - 3), last));
			if (number > 0) {
				parts.push(rule(words, number, scale, parts.length > 0));
				scaleEnds = scale > 1;
			}
		}
		return { text: parts.join(' '), scaleEnds };
	}

	function decimalWords(words, decimals) {
		if (words.rules !== 'fr' || decimals.length > SPOKEN_DECIMALS)
			return Array.from(decimals, (digit) => words.units[Number(digit)]).join(' ');
		const [, zeros, rest] = /^(0*)(\d*)$/.exec(decimals);
		const out = Array.from(zeros, () => words.units[0]);
		if (rest !== '') out.push(wholeWords(words, rest).text);
		return out.join(' ');
	}

	const noun = (words, forms, digits) =>
		digits === '1' || (words.rules === 'fr' && digits === '0') ? forms[0] : forms[1];
	const signOf = (words, number) => (number.negative ? `${words.minus} ` : '');

	function numberInWords(words, number) {
		const decimals =
			number.decimals === '' ? '' : ` ${words.point} ${decimalWords(words, number.decimals)}`;
		return signOf(words, number) + wholeWords(words, number.whole).text + decimals;
	}

	function amountInWords(words, number) {
		const cents = number.decimals.replace(/^0+/, '') || '0';
		const parts = [];
		if (number.whole !== '0' || cents === '0') {
			const { text, scaleEnds } = wholeWords(words, number.whole);
			const unit = scaleEnds
				? words.currency.unit_after_scale
				: noun(words, words.currency.unit, number.whole);
			parts.push(`${text} ${unit}`);
		}
		if (cents !== '0')
			parts.push(`${wholeWords(words, cents).text} ${noun(words, words.currency.cent, cents)}`);
		return signOf(words, number) + parts.join(` ${words.and} `);
	}

	/** The amount without its euro sign or `EUR`; another currency stays and is refused. */
	function withoutEuro(value) {
		const text = trim(value);
		for (const name of EURO_NAMES) {
			if (text.startsWith(name)) return text.slice(name.length);
			if (text.endsWith(name)) return text.slice(0, -name.length);
		}
		return text;
	}

	/**
	 * The number functions over a registry.
	 * @param {object} registry The template registry.
	 * @returns {{locale: (tag: string) => object|null, wordsFor: (tag: string) => object|null,
	 *   filters: Record<string, (filter: object, value: string, context: object) =>
	 *   string|{reason: string}>}}
	 */
	function create(registry) {
		const own = (table, key) =>
			Object.prototype.hasOwnProperty.call(table, key) ? table[key] : null;
		const locale = (tag) => own(registry.locales, tag) || own(registry.locales, languageOf(tag));

		function wordsFor(tag) {
			const variant = own(registry.number_words_variants, tag) || {};
			const base = own(registry.number_words, variant.language || languageOf(tag));
			if (!base) return null;
			const tens = base.tens.map((word, digit) => own(variant.tens || {}, digit) || word);
			return { ...base, tens, hundred_and: variant.hundred_and === true };
		}

		function inWords(filter, value, context, writer) {
			const words = wordsFor(filter.language || context.lang);
			if (!words) return refusal('unsupported_language');
			const number = read(value, registry.limits, filter.mark || context.mark);
			return number.reason ? number : writer(words, number);
		}

		return Object.freeze({
			locale,
			wordsFor,
			filters: Object.freeze({
				number: (filter, value, context) => {
					const number = read(value, registry.limits, filter.mark || context.mark);
					if (number.reason) return number;
					const shown = filter.decimals === undefined ? number : round(number, filter.decimals);
					return write(shown, locale(filter.language || context.lang).number);
				},
				number_words: (filter, value, context) => inWords(filter, value, context, numberInWords),
				amount_words: (filter, value, context) =>
					inWords(filter, withoutEuro(value), context, (words, number) =>
						/[1-9]/.test(number.decimals.slice(CENT_DIGITS))
							? refusal('number_out_of_range')
							: amountInWords(words, round(number, CENT_DIGITS))
					)
			})
		});
	}

	HOTSTRING_TEMPLATE_NUMBERS = Object.freeze({ create });
}

// Node (tests) reads the module through a vm context or require().
if (typeof module !== 'undefined' && module.exports) module.exports = HOTSTRING_TEMPLATE_NUMBERS;
