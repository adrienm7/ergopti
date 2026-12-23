// tools/lib/quality/engine-floor.cjs

/**
 * ==============================================================================
 * MODULE: Oldest WebView Engine Scanner
 * DESCRIPTION:
 * Finds, in a script an app window loads, the JavaScript the oldest supported
 * WebView does not have. The window runs in the system's own engine, whose
 * floors are WebView2 87 (WEBVIEW_MIN_RUNTIME_VERSION), macOS 11's WebKit
 * (Safari 14) and WebKitGTK 2.32: a missing function throws where it is
 * called, and a regular expression the engine cannot read refuses the whole
 * file, so the page stays empty.
 *
 * FEATURES & RATIONALE:
 * 1. Parsed, never matched as text: a comment or a string names no function.
 * 2. Each entry states the first engines that have it, so raising a floor is
 *    deleting the entries it covers.
 * 3. A page feature an engine without it only ignores (inert, a CSS
 *    declaration) is not listed: the page still works there. An @layer block
 *    is: the engine drops every rule in it.
 * ==============================================================================
 */

'use strict';

const { parse } = require('@babel/parser');
const postcss = require('postcss');

/** Functions read from a global object: « Object.hasOwn ». */
const STATIC_FUNCTIONS = Object.freeze({
	'Object.hasOwn': 'Chromium 93, Safari 15.4',
	'Object.groupBy': 'Chromium 117, Safari 17.4',
	'Map.groupBy': 'Chromium 117, Safari 17.4',
	'Array.fromAsync': 'Chromium 121, Safari 16.4',
	'Promise.withResolvers': 'Chromium 119, Safari 17.4',
	'AbortSignal.timeout': 'Chromium 103, Safari 16',
	'AbortSignal.any': 'Chromium 116, Safari 17.4',
	'crypto.randomUUID': 'Chromium 92, Safari 15.4'
});

/** Global functions. */
const GLOBAL_FUNCTIONS = Object.freeze({ structuredClone: 'Chromium 98, Safari 15.4' });

/** Methods of an array, a string or an element, whatever object they are called on. */
const METHODS = Object.freeze({
	at: 'Chromium 92, Safari 15.4',
	findLast: 'Chromium 97, Safari 15.4',
	findLastIndex: 'Chromium 97, Safari 15.4',
	toReversed: 'Chromium 110, Safari 16',
	toSorted: 'Chromium 110, Safari 16',
	toSpliced: 'Chromium 110, Safari 16',
	showPopover: 'Chromium 114, Safari 17',
	hidePopover: 'Chromium 114, Safari 17',
	togglePopover: 'Chromium 114, Safari 17'
});

/** Regular expression syntax. */
const PATTERNS = Object.freeze([
	{ name: 'regular expression lookbehind', test: /\(\?<[=!]/, since: 'Chromium 62, Safari 16.4' }
]);
const FLAGS = Object.freeze({
	d: 'Chromium 90, Safari 15',
	v: 'Chromium 112, Safari 17'
});

/** Every node of a syntax tree. */
function* nodes(node) {
	if (!node || typeof node.type !== 'string') return;
	yield node;
	for (const value of Object.values(node)) {
		for (const child of Array.isArray(value) ? value : [value])
			if (child && typeof child.type === 'string') yield* nodes(child);
	}
}

/** The function a call reaches that the floor lacks, or null. */
function lateCall({ callee }) {
	if (callee.type === 'Identifier')
		return Object.hasOwn(GLOBAL_FUNCTIONS, callee.name)
			? { name: callee.name, since: GLOBAL_FUNCTIONS[callee.name] }
			: null;
	if (!/^(Optional)?MemberExpression$/.test(callee.type) || callee.computed) return null;
	const method = callee.property.name;
	const owner = callee.object.type === 'Identifier' ? `${callee.object.name}.${method}` : '';
	if (Object.hasOwn(STATIC_FUNCTIONS, owner))
		return { name: owner, since: STATIC_FUNCTIONS[owner] };
	if (Object.hasOwn(METHODS, method)) return { name: `.${method}()`, since: METHODS[method] };
	return null;
}

/** The syntax of a regular expression the floor lacks. */
function latePatterns({ pattern, flags }) {
	const found = PATTERNS.filter(({ test }) => test.test(pattern));
	for (const [flag, since] of Object.entries(FLAGS))
		if (flags.includes(flag)) found.push({ name: `regular expression flag ${flag}`, since });
	return found;
}

/**
 * Lists what a script uses that the oldest supported WebView lacks.
 * @param {string} source JavaScript text, a classic script or a module.
 * @returns {{line: number, name: string, since: string}[]}
 */
function scanEngineFloor(source) {
	const ast = parse(source, { sourceType: 'unambiguous', errorRecovery: true });
	const found = [];
	for (const node of nodes(ast.program)) {
		let late = [];
		if (node.type === 'CallExpression' || node.type === 'OptionalCallExpression')
			late = [lateCall(node)].filter(Boolean);
		else if (node.type === 'RegExpLiteral') late = latePatterns(node);
		for (const { name, since } of late) found.push({ line: node.loc.start.line, name, since });
	}
	return found;
}

/** An inline script a page holds: no src, and not data (JSON, a template). */
const INLINE_SCRIPT =
	/<script\b(?![^>]*\b(?:src|type="(?!module"|text\/javascript"))[^>]*)[^>]*>/gi;

/**
 * Lists what the scripts written in a page use that the oldest WebView lacks.
 * @param {string} html Page text.
 * @returns {{line: number, name: string, since: string}[]} Lines of the page.
 */
function scanPage(html) {
	const text = html.replace(/<!--[\s\S]*?-->/g, (comment) => comment.replace(/[^\n]/g, ' '));
	const found = [];
	for (const tag of text.matchAll(INLINE_SCRIPT)) {
		const start = tag.index + tag[0].length;
		const above = text.slice(0, start).split('\n').length - 1;
		const script = text.slice(start, text.indexOf('</script>', start));
		for (const late of scanEngineFloor(script)) found.push({ ...late, line: late.line + above });
	}
	return found;
}

/**
 * Lists the @layer rules of a stylesheet.
 * @param {string} css Stylesheet text.
 * @returns {{line: number, name: string, since: string}[]}
 */
function scanSheet(css) {
	const found = [];
	postcss.parse(css).walkAtRules('layer', (rule) => {
		found.push({
			line: rule.source.start.line,
			name: '@layer',
			since: 'Chromium 99, Safari 15.4'
		});
	});
	return found;
}

module.exports = { scanEngineFloor, scanPage, scanSheet };
