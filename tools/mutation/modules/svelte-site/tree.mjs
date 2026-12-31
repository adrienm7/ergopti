// tools/mutation/modules/svelte-site/tree.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Syntax Trees
 * DESCRIPTION:
 * Goes through what a parser gives, be it the one of Babel or the one of Svelte.
 * ==============================================================================
 */

/**
 * Every object of a tree, parents first.
 * @param {unknown} value A node, a list of nodes or anything a node holds.
 * @returns {Generator<any>}
 */
export function* walk(value) {
	if (value === null || typeof value !== 'object') return;
	yield value;
	for (const child of Object.values(value)) yield* walk(child);
}
