/**
 * The casings of a trigger and of its output, as the desktop engines apply them
 * (utils_core.lua): one code point at a time, a character whose other case is
 * longer kept as it is.
 */

export const NBSP = ' ';
export const NNBSP = ' ';

/** Splits a string into code points. */
export function codePoints(text: string): string[] {
	return Array.from(text);
}

/** Lower-cases one code point, keeping it when lower-casing changes its length. */
function lowerPoint(cp: string): string {
	const lower = cp.toLowerCase();
	return lower.length === cp.length ? lower : cp;
}

/** Lower-cases a string code point by code point (Ergopti's trig_lower). */
export function lowerCase(text: string): string {
	return codePoints(text).map(lowerPoint).join('');
}

/** Folds one code point: lower case, final sigma read as sigma (trig_fold). */
export function foldPoint(cp: string): string {
	const lower = lowerPoint(cp);
	return lower === 'ς' ? 'σ' : lower;
}

/** Folds a string for case-insensitive comparison. */
export function foldCase(text: string): string {
	return codePoints(text).map(foldPoint).join('');
}

const PLACEHOLDER = /\{\{|\}\}|\{[^{}]*\}/g;

/**
 * Upper-cases one code point, keeping it when upper-casing changes its length:
 * ß stays ß, as in the desktop engines, never SS.
 */
function upperPoint(cp: string): string {
	const upper = cp.toUpperCase();
	return upper.length === cp.length ? upper : cp;
}

/** Upper-cases a string code point by code point. */
function upperCase(text: string): string {
	return codePoints(text).map(upperPoint).join('');
}

/** Upper-cases an output outside its placeholders (repl_upper). */
function upperOutput(output: string): string {
	let result = '';
	let last = 0;
	for (const match of output.matchAll(PLACEHOLDER)) {
		result += upperCase(output.slice(last, match.index)) + match[0];
		last = match.index + match[0].length;
	}
	return result + upperCase(output.slice(last));
}

/** Upper-cases an output's first code point (repl_title). */
function titleOutput(output: string): string {
	const first = codePoints(output)[0] ?? '';
	return upperPoint(first) + output.slice(first.length);
}

/**
 * The output for a typed casing of a lower-cased trigger (conform_replacement).
 * @returns The conformed output, or null when the casing is neither lower, Title nor UPPER.
 */
export function conform(output: string, typed: string, lower: string): string | null {
	if (typed === lower) return output;
	const points = codePoints(lower);
	const title = upperPoint(points[0]!) + points.slice(1).join('');
	if (typed === title) return titleOutput(output);
	if (typed === upperCase(lower)) return upperOutput(output);
	return null;
}

/**
 * What the French Shift level types for a sign, either no-break space accepted
 * (UPPER_TRIGGERS in utils_core.lua).
 */
const SHIFTED_SIGNS = new Map([
	["'", [`${NNBSP}?`, `${NBSP}?`]],
	[',', [`${NNBSP}:`, `${NNBSP};`, `${NBSP}:`, `${NBSP};`]],
	['.', [`${NNBSP}:`, `${NBSP}:`]]
]);

/**
 * The forms multiply with each sign: beyond this many, the signs of a trigger are
 * taken as they are only (trig_upper).
 */
const MAX_SHIFTED_SIGNS = 4;

/**
 * The Title and UPPER forms of a lower-cased trigger with a sign shifted, each with
 * its output. `conform` answers for the signs all typed as they are.
 */
export function shiftedForms(output: string, lower: string): Map<string, string> {
	const forms = new Map<string, string>();
	const points = codePoints(lower);
	const rest = points.slice(1).join('');
	for (const sign of SHIFTED_SIGNS.get(points[0]!) ?? [])
		forms.set(sign + rest, titleOutput(output));
	const signs = points.filter((point) => SHIFTED_SIGNS.has(point)).length;
	if (signs === 0 || signs > MAX_SHIFTED_SIGNS) return forms;
	let uppers = [''];
	for (const point of points) {
		const typed = [...(SHIFTED_SIGNS.get(point) ?? []), upperPoint(point)];
		uppers = uppers.flatMap((beginning) => typed.map((end) => beginning + end));
	}
	// The last form has every sign as it is.
	uppers.pop();
	const upper = upperOutput(output);
	for (const form of uppers) if (!forms.has(form)) forms.set(form, upper);
	return forms;
}
