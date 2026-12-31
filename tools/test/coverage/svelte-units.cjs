// tools/test/coverage/svelte-units.cjs

/**
 * ==============================================================================
 * MODULE: Units of a Component
 * DESCRIPTION:
 * Lists what of a Svelte component, or of a script with runes, a check can execute,
 * and the JavaScript the site's test harness makes of it, with the map from one to the other.
 *
 * FEATURES & RATIONALE:
 * 1. The script of a component is counted like any other one. In its markup, a
 *    value it shows or gives counts as a line, and each side of an `{#if}`, an
 *    `{#each}`, an `{#await}` or a `{#key}` as a branch.
 * 2. A place counts only when the compiler's map tells it: a side made of fixed
 *    text alone leaves no trace, and could never be said to be executed.
 * ==============================================================================
 */

'use strict';

const { scriptUnits, treeOf, UnitCollector } = require('./script-units.cjs');
const { segmentsOf } = require('./source-map.cjs');

const SHOWN =
	/^(?:ExpressionTag|HtmlTag|RenderTag|AttachTag|IfBlock|EachBlock|KeyBlock|AwaitBlock|SpreadAttribute|(?:Bind|Class|Style|Use|Transition|Animate|On)Directive)$/;
const SIDES = [
	'consequent',
	'alternate',
	'body',
	'fallback',
	'pending',
	'then',
	'catch',
	'fragment'
];
const BLOCK = /Block$/;
/** What the harness compiles for: a render first, then a page. */
const SIDES_RUN = ['server', 'client'];
/** The harness gives the plain image in place of the optimizer's element. */
const OPTIMIZED = /<(\/?)enhanced:img\b/g;

/** A text of the same length holding only one part of a source, so its offsets hold. */
function only(source, { start, end }) {
	const blank = (text) => text.replace(/[^\n]/g, ' ');
	return blank(source.slice(0, start)) + source.slice(start, end) + blank(source.slice(end));
}

/** The extension of a script's language. */
function languageOf({ attributes }) {
	const lang = attributes.find(({ name }) => name === 'lang');
	return lang ? lang.value[0].data : 'mjs';
}

/** The nodes of the markup, in order. */
function* markupNodes(node) {
	if (!node || typeof node !== 'object') return;
	if (typeof node.type === 'string') yield node;
	for (const [name, value] of Object.entries(node))
		if (name !== 'metadata' && name !== 'loc' && name !== 'parent')
			for (const child of [value].flat()) yield* markupNodes(child);
}

/** Counts one node of the markup. */
function countMarkup(collector, node) {
	const value = node.expression || node.test;
	if (SHOWN.test(node.type) && typeof value?.start === 'number') {
		collector.addLine(value);
		collector.visit(value);
	}
	if (node.type === 'ConstTag') collector.visit(node.declaration);
	if (!BLOCK.test(node.type) || node.type === 'SnippetBlock') return;
	for (const side of SIDES) {
		const nodes = node[side]?.nodes;
		if (!nodes?.length) continue;
		const place = collector.place({ start: nodes[0].start, end: nodes.at(-1).end });
		collector.addBranch(collector.lineAt(node.start), place);
	}
}

/** The offsets of the component's own text for those of the text the harness compiles. */
function shifts(source) {
	const cuts = [...source.matchAll(OPTIMIZED)].map(({ index, 0: { length }, 1: slash }) => {
		const removed = length - `<${slash}img`.length;
		return { from: index + 1 + slash.length, removed };
	});
	return (offset) => {
		let own = offset;
		for (const { from, removed } of cuts) if (own > from) own += removed;
		return own;
	};
}

/**
 * Reads a component.
 * @param {string} source Its text.
 * @param {string} file Its repository path, which the harness names it by.
 * @returns {{units: object, compiled: {code: string, segments: [number, number][]}[]}}
 */
function readComponent(source, file) {
	const { compile, parse } = require('svelte/compiler');
	const tree = parse(source, { modern: true });
	const collector = new UnitCollector(source);
	for (const script of [tree.module, tree.instance].filter(Boolean))
		collector.visit(treeOf(only(source, script.content), `${file}.${languageOf(script)}`));
	for (const node of markupNodes(tree.fragment)) countMarkup(collector, node);
	const own = shifts(source);
	const text = source.replace(OPTIMIZED, '<$1img');
	const compiled = SIDES_RUN.map((generate) => {
		const { js } = compile(text, {
			filename: file,
			generate,
			dev: false,
			css: generate === 'client' ? 'injected' : 'external',
			cssHash: ({ filename }) => `svelte-${sha(filename).slice(0, 8)}`
		});
		return mapped(js, text, own);
	});
	return { units: told(collector.units(), compiled), compiled };
}

/**
 * Reads a script with runes, which runs compiled too.
 * @param {string} source Its text.
 * @param {string} file Its repository path, which the harness names it by.
 * @returns {{units: object, compiled: {code: string, segments: [number, number][]}[]}}
 */
function readRunes(source, file) {
	const { compileModule } = require('svelte/compiler');
	const compiled = SIDES_RUN.map((generate) =>
		mapped(compileModule(source, { filename: file, generate, dev: false }).js, source)
	);
	return { units: told(scriptUnits(source, file), compiled), compiled };
}

/** A compiled text, and where each of its segments comes from. */
function mapped({ code, map }, text, own = (offset) => offset) {
	return {
		code,
		segments: segmentsOf(map, code, [text]).map(({ at, from }) => [at, own(from)])
	};
}

/** The units the map of a compiled text can tell. */
function told(units, compiled) {
	const known = compiled.flatMap(({ segments }) => segments.map(([, from]) => from));
	const places = Uint32Array.from(known).sort();
	const tells = (offset) => {
		const end = units.ends.get(offset);
		let [low, high] = [0, places.length];
		while (low < high) {
			const middle = (low + high) >> 1;
			if (places[middle] < offset) low = middle + 1;
			else high = middle;
		}
		return low < places.length && places[low] < end;
	};
	return {
		ends: units.ends,
		lines: units.lines
			.map(([line, offsets]) => [line, offsets.filter(tells)])
			.filter(([, offsets]) => offsets.length > 0),
		functions: units.functions.filter(([, offset]) => tells(offset)),
		branches: units.branches.filter(([, way]) => tells(way.past ?? way) && tells(way.of ?? way))
	};
}

const sha = (text) => require('node:crypto').createHash('sha256').update(text).digest('hex');

module.exports = { readComponent, readRunes };
