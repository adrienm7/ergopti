// tools/mutation/modules/svelte-site/instrumenter.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Template Code Stryker Misreads
 * DESCRIPTION:
 * Stryker 9 reads the expression of a Svelte tag as a statement, so the object
 * of `items={{ a: 1 }}` is a block to it: seven components of the site either
 * stop the whole run with a parse error or no longer compile. This writes each
 * such object as `(0, { a: 1 })`, the same value, before Stryker parses the
 * file: parentheses alone are left out of the range Svelte reports. The columns
 * a report gives after one are shifted by it. A `{@const { a, b } = x}` is a
 * block to it too, and stops the run: it becomes one declaration per name.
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

/** The object literals that are a whole tag, written as the end of a sequence. */
function objectEdits(source, nodes) {
	return nodes
		.filter((node) => node.type === 'ExpressionTag' && node.expression.type === 'ObjectExpression')
		.map(({ expression: { start, end } }) => ({
			start,
			end,
			text: `(0, ${source.slice(start, end)})`
		}));
}

/** Whether a pattern is `{ a, b }`: plain names, without a rename, a default or a rest. */
const isPlainPattern = (pattern) =>
	pattern.type === 'ObjectPattern' &&
	pattern.properties.every(
		(property) => property.shorthand && property.value.type === 'Identifier'
	);

/** `{@const { a, b } = x}`, which the parser cannot read, as one declaration per name. */
function patternEdits(source, nodes) {
	return nodes
		.filter((node) => node.type === 'ConstTag')
		.filter(({ declaration }) => isPlainPattern(declaration.declarations[0].id))
		.map(({ start, end, declaration }, index) => {
			const { id, init } = declaration.declarations[0];
			const whole = `__pattern${index}`;
			const names = id.properties.map(({ key }) => `{@const ${key.name} = ${whole}.${key.name}}`);
			const first = `{@const ${whole} = ${source.slice(init.start, init.end)}}`;
			return { start, end, text: first + names.join('') };
		});
}

/**
 * Writes the template code Stryker's parser misreads in a form it reads.
 * @param {string} source A component.
 * @returns {string} The same component to Svelte.
 */
export function wrapObjects(source) {
	const nodes = [...walk(parse(source, { modern: true }).fragment)];
	const edits = [...objectEdits(source, nodes), ...patternEdits(source, nodes)];
	let result = source;
	// From the last to the first, so the earlier positions stay right; none holds another.
	for (const { start, end, text } of edits.sort((a, b) => b.start - a.start))
		result = `${result.slice(0, start)}${text}${result.slice(end)}`;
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
