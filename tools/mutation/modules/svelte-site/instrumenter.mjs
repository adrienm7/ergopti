// tools/mutation/modules/svelte-site/instrumenter.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Object Literals of a Template
 * DESCRIPTION:
 * Stryker 9 reads the expression of a Svelte tag as a statement, so the object
 * of `items={{ a: 1 }}` is a block to it: seven components of the site either
 * stop the whole run with a parse error or no longer compile. This writes each
 * such object as `(0, { a: 1 })`, the same value, before Stryker parses the
 * file: parentheses alone are left out of the range Svelte reports. The columns
 * a report gives after one are shifted by it.
 * ==============================================================================
 */

import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';
import { parse } from 'svelte/compiler';

/** Every node of a Svelte tree. */
function* walk(node) {
	if (Array.isArray(node)) {
		for (const child of node) yield* walk(child);
	} else if (node && typeof node === 'object') {
		if (typeof node.type === 'string') yield node;
		for (const child of Object.values(node))
			if (child && typeof child === 'object') yield* walk(child);
	}
}

/**
 * Writes the object literals that are a whole tag as the end of a sequence.
 * @param {string} source A component.
 * @returns {string} The same component to Svelte.
 */
export function wrapObjects(source) {
	const objects = [...walk(parse(source, { modern: true }).fragment)]
		.filter((node) => node.type === 'ExpressionTag' && node.expression.type === 'ObjectExpression')
		.map(({ expression }) => expression)
		.sort((a, b) => b.start - a.start);
	let result = source;
	// From the last to the first, so the earlier positions stay right; none holds another.
	for (const { start, end } of objects)
		result = `${result.slice(0, start)}(0, ${result.slice(start, end)})${result.slice(end)}`;
	return result;
}

/** Makes the instrumenter of this process read components through wrapObjects(). */
export async function prepareInstrumenter() {
	// The one Stryker itself loads: it belongs to its core, not to this repository.
	const core = createRequire(import.meta.url).resolve('@stryker-mutator/core/package.json');
	const file = createRequire(core).resolve('@stryker-mutator/instrumenter');
	const { Instrumenter } = await import(pathToFileURL(file).href);
	const { instrument } = Instrumenter.prototype;
	Instrumenter.prototype.instrument = function (files, options) {
		const ready = files.map((file) =>
			file.name.endsWith('.svelte') ? { ...file, content: wrapObjects(file.content) } : file
		);
		return instrument.call(this, ready, options);
	};
}
