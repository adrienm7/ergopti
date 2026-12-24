// tools/lib/quality/css.cjs

/**
 * ==============================================================================
 * MODULE: CSS Quality Scanner
 * DESCRIPTION:
 * Counts, per stylesheet, the departures from the styling rules of skill
 * quality-bar: hard-coded colours, px lengths, !important, ID selectors,
 * selectors above the flat specificity ceiling and style rules outside an
 * explicit @layer. It reads .css files and the <style> blocks of .html and
 * .svelte files, so every UI surface is measured by one definition.
 *
 * FEATURES & RATIONALE:
 * 1. One parser: postcss, the parser prettier and the site's tooling already
 *    rely on, so a selector or a value is never guessed by a regular expression
 *    that a comment or a string can fool.
 * 2. A colour is hard-coded when a value spells it: a hex literal, a colour
 *    function of literal channels (`rgb(0 0 0 / 50%)`) or a named colour in a
 *    colour-bearing property. A function that reads a token (`hsl(var(--hue)
 *    40% 30%)`), relative colour syntax (`oklch(from var(--base) …)`) and
 *    color-mix() of tokens derive from a base hue and do not count.
 *    `transparent`, `currentColor` and the CSS-wide keywords are not colours.
 * 3. Specificity follows Selectors Level 4: :where() weighs nothing, :is(),
 *    :not() and :has() weigh their heaviest argument. The ceiling is (0,2,1):
 *    a component class, one state and one element; anything heavier fights
 *    the cascade the layers are meant to order.
 * 4. Pure: `scanCss()` takes text and returns counts, so the ratchet's
 *    self-test plants each kind and proves it is seen.
 * ==============================================================================
 */

'use strict';

const postcss = require('postcss');

/** The kinds the scanner reports, in report order. */
const KINDS = ['colour', 'px', 'important', 'id_selector', 'specificity', 'unlayered'];

/** Selectors heavier than this tuple count as high specificity. */
const SPECIFICITY_CEILING = [0, 2, 1];

/** Extensions whose text is a stylesheet, and those that embed <style> blocks. */
const STYLESHEET_EXTENSIONS = new Set(['.css']);
const EMBEDDING_EXTENSIONS = new Set(['.html', '.htm', '.svelte']);

// The CSS Color Module Level 4 named colours (transparent and currentColor are
// keywords that never hard-code a hue, so they are absent on purpose).
const NAMED_COLOURS = new Set(
	(
		'aliceblue antiquewhite aqua aquamarine azure beige bisque black blanchedalmond blue ' +
		'blueviolet brown burlywood cadetblue chartreuse chocolate coral cornflowerblue cornsilk ' +
		'crimson cyan darkblue darkcyan darkgoldenrod darkgray darkgreen darkgrey darkkhaki ' +
		'darkmagenta darkolivegreen darkorange darkorchid darkred darksalmon darkseagreen ' +
		'darkslateblue darkslategray darkslategrey darkturquoise darkviolet deeppink deepskyblue ' +
		'dimgray dimgrey dodgerblue firebrick floralwhite forestgreen fuchsia gainsboro ghostwhite ' +
		'gold goldenrod gray green greenyellow grey honeydew hotpink indianred indigo ivory khaki ' +
		'lavender lavenderblush lawngreen lemonchiffon lightblue lightcoral lightcyan ' +
		'lightgoldenrodyellow lightgray lightgreen lightgrey lightpink lightsalmon lightseagreen ' +
		'lightskyblue lightslategray lightslategrey lightsteelblue lightyellow lime limegreen linen ' +
		'magenta maroon mediumaquamarine mediumblue mediumorchid mediumpurple mediumseagreen ' +
		'mediumslateblue mediumspringgreen mediumturquoise mediumvioletred midnightblue mintcream ' +
		'mistyrose moccasin navajowhite navy oldlace olive olivedrab orange orangered orchid ' +
		'palegoldenrod palegreen paleturquoise palevioletred papayawhip peachpuff peru pink plum ' +
		'powderblue purple rebeccapurple red rosybrown royalblue saddlebrown salmon sandybrown ' +
		'seagreen seashell sienna silver skyblue slateblue slategray slategrey snow springgreen ' +
		'steelblue tan teal thistle tomato turquoise violet wheat white whitesmoke yellow yellowgreen'
	).split(' ')
);

/** Properties whose value can name a colour by keyword. */
const COLOUR_PROPERTY =
	/color|background|border|outline|fill|stroke|shadow|caret|text-decoration|column-rule|^--/;

const HEX_COLOUR = /#(?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3,4})(?![0-9a-zA-Z_-])/g;
const COLOUR_FUNCTION = /\b(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color)\(/gi;
const PX_LENGTH = /(?<![\w.-])-?(?:\d+\.?\d*|\.\d+)px\b/gi;

/**
 * The text inside the parenthesis that opens at `open`, nesting included.
 * @param {string} text
 * @param {number} open Index of the opening parenthesis.
 * @returns {string}
 */
function balancedArguments(text, open) {
	let depth = 0;
	for (let i = open; i < text.length; i++) {
		if (text[i] === '(') depth++;
		else if (text[i] === ')' && --depth === 0) return text.slice(open + 1, i);
	}
	return text.slice(open + 1);
}

/**
 * Removes quoted strings and url() payloads, which can hold `#` or `px`
 * without being a colour or a length.
 * @param {string} value
 * @returns {string}
 */
function stripOpaque(value) {
	return value
		.replace(/url\((?:[^()'"]|'[^']*'|"[^"]*")*\)/gi, 'url()')
		.replace(/'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*"/g, '""');
}

/**
 * Counts the hard-coded colours of one declaration.
 * @param {string} prop Property name (lower-cased).
 * @param {string} rawValue Declaration value.
 * @returns {number}
 */
function countColours(prop, rawValue) {
	const value = stripOpaque(rawValue);
	let n = (value.match(HEX_COLOUR) || []).length;
	for (const m of value.matchAll(COLOUR_FUNCTION)) {
		const args = balancedArguments(value, m.index + m[0].length - 1);
		// A channel read from a token, or relative colour syntax, derives the colour.
		if (/var\(|\bfrom\b/i.test(args)) continue;
		n++;
	}
	if (COLOUR_PROPERTY.test(prop)) {
		const words = value.replace(/\b[\w-]+\(/g, ' ').match(/(?<![\w-])[a-zA-Z][\w-]*/g) || [];
		for (const word of words) if (NAMED_COLOURS.has(word.toLowerCase())) n++;
	}
	return n;
}

/**
 * Splits a selector list at its top-level commas.
 * @param {string} list
 * @returns {string[]}
 */
function splitSelectors(list) {
	const out = [];
	let depth = 0;
	let start = 0;
	for (let i = 0; i < list.length; i++) {
		const c = list[i];
		if (c === '(' || c === '[') depth++;
		else if (c === ')' || c === ']') depth--;
		else if (c === ',' && depth === 0) {
			out.push(list.slice(start, i).trim());
			start = i + 1;
		}
	}
	out.push(list.slice(start).trim());
	return out.filter(Boolean);
}

const addSpecificity = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
const heavier = (a, b) => (a[0] - b[0] || a[1] - b[1] || a[2] - b[2]) > 0;

const LEGACY_PSEUDO_ELEMENTS = new Set(['before', 'after', 'first-line', 'first-letter']);
const ARGUMENT_WEIGHTED = new Set(['is', 'not', 'has', 'matches']);

function skipIdent(s, i) {
	while (i < s.length && (/[\w-]/.test(s[i]) || s.charCodeAt(i) > 127 || s[i] === '\\')) {
		i += s[i] === '\\' ? 2 : 1;
	}
	return i;
}

/** The weight of the heaviest selector of a list. */
function heaviestOf(list) {
	let max = [0, 0, 0];
	for (const part of splitSelectors(list)) {
		const w = specificity(part);
		if (heavier(w, max)) max = w;
	}
	return max;
}

/**
 * The weight of a pseudo-class or pseudo-element.
 * @param {string} name Lower-cased name.
 * @param {boolean} element Written with `::`.
 * @param {string|null} args Its argument, or null.
 * @returns {[number, number, number]}
 */
function pseudoWeight(name, element, args) {
	if (element || LEGACY_PSEUDO_ELEMENTS.has(name)) return [0, 0, 1];
	if (name === 'where') return [0, 0, 0];
	if (args === null) return [0, 1, 0];
	if (ARGUMENT_WEIGHTED.has(name)) return heaviestOf(args);
	// Svelte's :global() and :local() scope nothing; their argument carries the weight.
	if (name === 'global' || name === 'local') return specificity(args);
	return [0, 1, 0];
}

/** Reads the pseudo at index i: its weight and the index after it. */
function readPseudo(s, i) {
	const element = s[i + 1] === ':';
	const nameStart = i + (element ? 2 : 1);
	const nameEnd = skipIdent(s, nameStart);
	const name = s.slice(nameStart, nameEnd).toLowerCase();
	const args = s[nameEnd] === '(' ? balancedArguments(s, nameEnd) : null;
	const next = args === null ? nameEnd : nameEnd + args.length + 2;
	return { weight: pseudoWeight(name, element, args), next };
}

/** Reads the simple selector at index i: its weight and the index after it. */
function readSimple(s, i) {
	const c = s[i];
	if (c === '#') return { weight: [1, 0, 0], next: skipIdent(s, i + 1) };
	if (c === '.') return { weight: [0, 1, 0], next: skipIdent(s, i + 1) };
	if (c === '[') return { weight: [0, 1, 0], next: s.indexOf(']', i) + 1 || s.length };
	if (c === ':') return readPseudo(s, i);
	if (/[a-zA-Z_-]/.test(c) || c.charCodeAt(0) > 127)
		return { weight: [0, 0, 1], next: skipIdent(s, i) };
	return { weight: [0, 0, 0], next: i + 1 };
}

/**
 * Computes the specificity of one complex selector (Selectors Level 4).
 * @param {string} selector
 * @returns {[number, number, number]} (ids, classes/attributes/pseudo-classes, types/pseudo-elements)
 */
function specificity(selector) {
	const s = selector.replace(/'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*"/g, '""');
	let total = [0, 0, 0];
	for (let i = 0; i < s.length; ) {
		const { weight, next } = readSimple(s, i);
		total = addSpecificity(total, weight);
		i = next;
	}
	return total;
}

/**
 * Counts one stylesheet.
 * @param {string} css Stylesheet text.
 * @returns {Record<string, number>} Non-zero counts per kind.
 */
function scanCss(css) {
	const counts = Object.fromEntries(KINDS.map((k) => [k, 0]));
	const root = postcss.parse(css);
	root.walk((node) => {
		if (node.type === 'decl') {
			const prop = node.prop.toLowerCase();
			counts.colour += countColours(prop, node.value);
			counts.px += (stripOpaque(node.value).match(PX_LENGTH) || []).length;
			if (node.important) counts.important++;
		} else if (node.type === 'atrule') {
			counts.px += (stripOpaque(node.params).match(PX_LENGTH) || []).length;
		} else if (node.type === 'rule') {
			if (isKeyframeStep(node)) return;
			for (const selector of splitSelectors(node.selector)) {
				const w = specificity(selector);
				if (w[0] > 0) counts.id_selector++;
				else if (heavier(w, SPECIFICITY_CEILING)) counts.specificity++;
			}
			if (!insideLayer(node) && hasDeclarations(node)) counts.unlayered++;
		}
	});
	return Object.fromEntries(Object.entries(counts).filter(([, n]) => n > 0));
}

function isKeyframeStep(rule) {
	for (let p = rule.parent; p; p = p.parent)
		if (p.type === 'atrule' && /keyframes$/i.test(p.name)) return true;
	return false;
}

function insideLayer(node) {
	for (let p = node.parent; p; p = p.parent)
		if (p.type === 'atrule' && p.name === 'layer') return true;
	return false;
}

function hasDeclarations(rule) {
	return (rule.nodes || []).some((n) => n.type === 'decl');
}

/**
 * Extracts the <style> blocks of an HTML or Svelte file.
 * @param {string} text
 * @returns {string[]}
 */
function styleBlocks(text) {
	const out = [];
	const withoutComments = text.replace(/<!--[\s\S]*?-->/g, '');
	for (const m of withoutComments.matchAll(/<style\b[^>]*>([\s\S]*?)<\/style>/gi)) out.push(m[1]);
	return out;
}

/**
 * Counts every stylesheet a file holds, by extension.
 * @param {string} rel Repository-relative path.
 * @param {string} text File text.
 * @returns {Record<string, number>}
 */
function scanFile(rel, text) {
	const ext = rel.slice(rel.lastIndexOf('.')).toLowerCase();
	let sheets;
	if (STYLESHEET_EXTENSIONS.has(ext)) sheets = [text];
	else if (EMBEDDING_EXTENSIONS.has(ext)) sheets = styleBlocks(text);
	else return {};
	const total = {};
	for (const sheet of sheets) {
		let counts;
		try {
			counts = scanCss(sheet);
		} catch (error) {
			throw new Error(`${rel}: stylesheet does not parse: ${error.message}`);
		}
		for (const [k, n] of Object.entries(counts)) total[k] = (total[k] || 0) + n;
	}
	return total;
}

module.exports = { scanCss, scanFile, specificity };
