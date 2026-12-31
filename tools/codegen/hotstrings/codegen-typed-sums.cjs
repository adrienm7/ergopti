// tools/codegen/hotstrings/codegen-typed-sums.cjs

/**
 * ==============================================================================
 * MODULE: Random Typed Sums Codegen
 * DESCRIPTION:
 * Writes typed_sum_random.cases.json: sums drawn from a fixed seed, each with the
 * result an exact calculator gives, for every port of the typed sums rule to
 * replay (Lua, AutoHotkey, Java and Swift).
 *
 * FEATURES & RATIONALE:
 * 1. The calculator shares nothing with the ports: it builds the tree of the sum
 *    first, computes it in exact fractions of big integers, then writes the text.
 *    A port that reads the order of the signs wrongly cannot agree by luck.
 * 2. One drawn file rather than a random draw in each port: a red names the same
 *    sum everywhere, and it stays red until it is repaired.
 * 3. A result the twelve digits kept cannot settle (its thirteenth digit and the
 *    next ones close to a half) or longer than what is written is drawn again: the
 *    hand-written cases hold those limits.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { drawer } = require('../../lib/hotstrings/seeded-draws.cjs');

const OUT_PATH = repoPaths.abs(
	'packages',
	'features',
	'hotstrings',
	'tests',
	'common',
	'unit',
	'typed_sum_random.cases.json'
);
const SEED = 20261231;
const COUNT = 400;
const DEEPEST = 3;
// As DIGITS in every port, and the digits read past them to see a near half.
const DIGITS = 12;
const GUARD = 4;
const LONGEST = 2 * DIGITS;
const LARGEST = 10n ** 30n;
// What is typed around a sign: nothing, a space, a no-break or a thin one.
const SPACES = ['', '', ' ', ' ', '\u00a0', '\u202f'];

const size = (value) => (value < 0n ? -value : value);
const divisor = (a, b) => (b === 0n ? a : divisor(b, a % b));

/** The fraction top / bottom in its lowest terms, or null past what is drawn. */
function fraction(top, bottom) {
	if (bottom === 0n) return null;
	const common = divisor(size(top), size(bottom)) || 1n;
	const sign = bottom < 0n ? -1n : 1n;
	const value = { top: (sign * top) / common, bottom: (sign * bottom) / common };
	return size(value.top) > LARGEST || value.bottom > LARGEST ? null : value;
}

const add = (a, b) => fraction(a.top * b.bottom + b.top * a.bottom, a.bottom * b.bottom);
const minus = (a) => ({ top: -a.top, bottom: a.bottom });
const times = (a, b) => fraction(a.top * b.top, a.bottom * b.bottom);
const over = (a, b) => fraction(a.top * b.bottom, a.bottom * b.top);
const isLess = (a, b) => a.top * b.bottom < b.top * a.bottom;

function raise(a, exponent) {
	let value = { top: 1n, bottom: 1n };
	for (let i = 0; value && i < exponent; i++) value = times(value, a);
	return value;
}

/** The whole number nearest to a fraction, a half away from zero. */
function nearest(a) {
	const whole = (2n * size(a.top) + a.bottom) / (2n * a.bottom);
	return { top: a.top < 0n ? -whole : whole, bottom: 1n };
}

/** Draws the text and the value of sums; every part is { text, value }, or null past what is drawn. */
class SumWriter {
	/**
	 * @param {function(number): number} draw - A draw below its argument.
	 * @param {string} mark - The decimal mark of the numbers.
	 */
	constructor(draw, mark) {
		this.draw = draw;
		this.mark = mark;
		this.isMarked = false;
	}

	gap() {
		return SPACES[this.draw(SPACES.length)];
	}

	spaced(sign) {
		return `${this.gap()}${sign}${this.gap()}`;
	}

	pick(list) {
		return list[this.draw(list.length)];
	}

	number() {
		const whole = BigInt(this.draw(this.pick([10, 100, 100000])));
		if (this.draw(3) > 0) return { text: String(whole), value: { top: whole, bottom: 1n } };
		this.isMarked = true;
		const places = 1 + this.draw(3);
		const scale = 10n ** BigInt(places);
		const part = BigInt(this.draw(Number(scale)));
		const text = `${whole}${this.mark}${String(part).padStart(places, '0')}`;
		return { text, value: fraction(whole * scale + part, scale) };
	}

	factorial() {
		const n = this.draw(10);
		let value = 1n;
		for (let i = 2n; i <= BigInt(n); i++) value *= i;
		return { text: `${n}!`, value: { top: value, bottom: 1n } };
	}

	root() {
		const root = this.draw(1000);
		const text = this.pick([`sqrt(${root * root})`, `√${root * root}`, `RACINE(${root * root})`]);
		return { text, value: { top: BigInt(root), bottom: 1n } };
	}

	/** abs or round of a drawn sum. */
	callOfOne(depth) {
		const a = this.terms(depth + 1);
		if (!a) return null;
		if (this.draw(2)) {
			const value = { top: size(a.value.top), bottom: a.value.bottom };
			return { text: `abs(${a.text})`, value };
		}
		return { text: `${this.pick(['round', 'Arrondi'])}(${a.text})`, value: nearest(a.value) };
	}

	/** min or max of two drawn sums. */
	callOfTwo(depth) {
		const a = this.terms(depth + 1);
		const b = a && this.terms(depth + 1);
		if (!b) return null;
		const isLeast = this.draw(2) === 1;
		const value = isLess(a.value, b.value) === isLeast ? a.value : b.value;
		const text = `${isLeast ? 'min' : 'MAX'}(${a.text}${this.gap()};${this.gap()}${b.text})`;
		return { text, value };
	}

	/** A value that a sign may touch: a number, parentheses, a call, a factorial. */
	one(depth) {
		const kind = depth >= DEEPEST ? 0 : this.draw(12);
		if (kind < 6) return this.number();
		if (kind < 8) {
			const inner = this.terms(depth + 1);
			return inner && { text: `(${this.gap()}${inner.text}${this.gap()})`, value: inner.value };
		}
		if (kind === 8) return this.factorial();
		if (kind === 9) return this.root();
		return kind === 10 ? this.callOfOne(depth) : this.callOfTwo(depth);
	}

	raised(depth) {
		const base = this.one(depth);
		if (!base || this.draw(5)) return base;
		// A factorial and a root are followed by no superscript: « √9² » reads in two ways.
		if (/[!√]/.test(base.text[0] + base.text[base.text.length - 1])) return base;
		const exponent = 1 + this.draw(5);
		if (base.value.top === 0n) return base;
		const value = raise(base.value, exponent);
		const text = this.pick([
			`${this.spaced('^')}${exponent}`,
			`${this.spaced('**')}${exponent}`,
			'¹²³⁴⁵'[exponent - 1]
		]);
		return value && { text: base.text + text, value };
	}

	factors(depth) {
		let left = this.raised(depth);
		let isDivided = false;
		for (let more = this.draw(3); left && more > 0; more--) {
			const right = this.raised(depth);
			if (!right) return null;
			const kind = this.draw(5);
			let value, sign;
			if (kind === 0 && !isDivided && right.text.startsWith('(') && /[\d)]$/.test(left.text)) {
				[value, sign] = [times(left.value, right.value), ''];
			} else if (kind < 3) {
				// « xsqrt » would be one word.
				const signs = /^[a-z]/i.test(right.text) ? ['*', '×'] : ['*', '×', 'x'];
				[value, sign] = [times(left.value, right.value), this.spaced(this.pick(signs))];
			} else {
				isDivided = true;
				// « 12/5/20 » is a date: a drawn quotient keeps its spaces.
				[value, sign] = [over(left.value, right.value), ` ${this.pick(['/', '÷', ':'])} `];
			}
			left = value && { text: left.text + sign + right.text, value };
		}
		return left;
	}

	/** What a percent alone adds to the left: « 80 + 10 % ». */
	change(left, isPlus) {
		const part = 1 + this.draw(99);
		const change = times(left.value, { top: BigInt(isPlus ? part : -part), bottom: 100n });
		const value = change && add(left.value, change);
		return value && { text: `${part}${this.gap()}%`, value };
	}

	terms(depth) {
		let left = this.factors(depth);
		for (let more = this.draw(3); left && more > 0; more--) {
			const isPlus = this.draw(2) === 1;
			const sign = isPlus ? this.spaced('+') : ` ${this.pick(['-', '−', '–'])} `;
			const isChange = this.draw(6) === 0;
			const right = isChange ? this.change(left, isPlus) : this.factors(depth);
			const value =
				right &&
				(isChange ? right.value : add(left.value, isPlus ? right.value : minus(right.value)));
			left = value && { text: left.text + sign + right.text, value };
		}
		return left;
	}
}

/**
 * The fraction with DIGITS significant digits, written without an exponent.
 * @returns {string|null} Null when it is too long, or too close to a half to be settled.
 */
function written({ top, bottom }, mark) {
	if (top === 0n) return '0';
	let exponent = 0;
	const reach = 10n ** BigInt(DIGITS + GUARD);
	let digits = (size(top) * 10n ** 60n) / bottom;
	while (digits >= reach) {
		digits /= 10n;
		exponent++;
	}
	const guard = 10n ** BigInt(GUARD);
	const left = digits % guard;
	if (size(left - guard / 2n) <= 10n) return null;
	let kept = String(digits / guard + (left > guard / 2n ? 1n : 0n));
	const point = kept.length + exponent + GUARD - 60;
	if (point <= 0) kept = `0.${'0'.repeat(-point)}${kept}`;
	else if (point >= kept.length) kept += '0'.repeat(point - kept.length);
	else kept = `${kept.slice(0, point)}.${kept.slice(point)}`;
	if (kept.includes('.')) kept = kept.replace(/0+$/, '').replace(/\.$/, '');
	const text = (top < 0n ? '-' : '') + kept.replace('.', mark);
	return text.length > LONGEST ? null : text;
}

/** @returns {object} The corpus. */
function buildCorpus() {
	const draw = drawer(SEED);
	const vectors = [];
	while (vectors.length < COUNT) {
		const mark = draw(3) === 0 ? '.' : ',';
		const writer = new SumWriter(draw, mark);
		const drawn = writer.terms(0);
		// A lone number is no sum: every other sign asks for work.
		if (!drawn || !/[^\d., \u00a0\u202f()]|\d\(|\)\(/.test(drawn.text)) continue;
		// The language's own mark, when the sum holds none.
		const isComma = writer.isMarked ? mark === ',' : draw(2) === 1;
		const expected = written(drawn.value, isComma ? ',' : '.');
		// « 5! = », never « 5!= », which compares.
		const last = draw(2) || drawn.text.endsWith('!') ? ' ' : '';
		if (expected !== null)
			vectors.push({ typed: `${drawn.text}${last}=`, decimal_comma: isComma, expected });
	}
	return {
		$schema: 'https://ergopti.com/schema/corpus/hotstrings.v1.json',
		description:
			'Random sums and the results of an exact calculator, replayed by every port of the typed sums rule. AUTO-GENERATED by npm run codegen:typed-sums (tools/codegen/hotstrings/codegen-typed-sums.cjs): do not edit; a case written by hand goes in typed_sum.cases.json.',
		vectors
	};
}

/** Writes the generated file. */
function main() {
	const corpus = buildCorpus();
	const lines = corpus.vectors.map((vector) => `\t\t${JSON.stringify(vector)}`).join(',\n');
	const head = JSON.stringify(
		{ $schema: corpus.$schema, description: corpus.description },
		null,
		'\t'
	);
	fs.writeFileSync(OUT_PATH, `${head.slice(0, -2)},\n\t"vectors": [\n${lines}\n\t]\n}\n`);
	console.log(`codegen:typed-sums — ${corpus.vectors.length} sums in ${OUT_PATH}`);
}

main();
