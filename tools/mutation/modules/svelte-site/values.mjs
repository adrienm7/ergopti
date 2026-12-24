// tools/mutation/modules/svelte-site/values.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Values
 * DESCRIPTION:
 * What a test hands to a component or puts in place of a module: snippets, call
 * recorders and stub components, and their form as source text for a page,
 * where a value of the test's own process cannot go.
 * ==============================================================================
 */

const KIND = Symbol.for('svelte-site-mutation.kind');

/**
 * A snippet prop (`children` and the like) from its markup.
 * @param {string} html One element.
 * @returns {object} To give as a prop.
 */
export const snippet = (html) => ({ [KIND]: 'snippet', html });

/**
 * A function that notes its calls under a name (`site.calls`, `view.calls()`).
 * @param {string} name The name to note.
 * @param {unknown} [result] What each call returns: plain data.
 * @returns {object} To give as a prop, or as an export of a stub.
 */
export const recorder = (name, result) => ({ [KIND]: 'recorder', name, result });

/**
 * A stub module written in Svelte.
 * @param {string} source The component.
 * @returns {object} To give as a stub.
 */
export const svelteStub = (source) => ({ [KIND]: 'svelte', source });

/**
 * A component that stands for another: it writes the props it is given as JSON
 * and renders its children, so a test of a parent sees what it passes down.
 * @param {string} name The value of its data-stub attribute.
 * @returns {object} To give as a stub of a .svelte file.
 */
export const componentStub = (name) =>
	svelteStub(
		`<script>let { children, ...props } = $props();</script>` +
			`<site-stub data-stub=${JSON.stringify(name)} data-props={JSON.stringify(props)}>` +
			`{@render children?.()}</site-stub>`
	);

/**
 * What a value of this module is.
 * @param {unknown} value Any value.
 * @returns {string | undefined} `snippet`, `recorder`, `svelte`, or undefined.
 */
export const kindOf = (value) =>
	value !== null && typeof value === 'object' ? value[KIND] : undefined;

/** The source of a function, which a method written in short form lacks. */
function functionSource(value) {
	const text = String(value);
	for (const candidate of [`(${text})`, `(function ${text})`, `(async function ${text.slice(5)})`])
		try {
			new Function(`return ${candidate};`);
			return candidate;
		} catch {
			// The next form is tried, and an unknown one refused below.
		}
	throw new TypeError(`This function cannot be sent to a page: ${text}`);
}

/**
 * The source text that rebuilds a value in a page. A function is sent as its
 * source: it must use nothing of the test around it.
 * @param {unknown} value Plain data, functions, snippets, recorders, URL, Date, Map, Set.
 * @returns {string} A JavaScript expression.
 */
export function toSource(value) {
	if (typeof value === 'function') return functionSource(value);
	if (typeof value === 'bigint') return `${value}n`;
	if (typeof value === 'symbol') throw new TypeError('A symbol cannot be sent to a page');
	if (typeof value === 'number') return Object.is(value, -0) ? '-0' : String(value);
	if (value === undefined) return 'undefined';
	if (value === null || typeof value !== 'object') return JSON.stringify(value);
	if (kindOf(value) === 'snippet') return `__site.snippet(${JSON.stringify(value.html)})`;
	if (kindOf(value) === 'recorder')
		return `__site.recorder(${JSON.stringify(value.name)}, ${toSource(value.result)})`;
	if (Array.isArray(value)) return `[${value.map(toSource).join(', ')}]`;
	if (value instanceof URL) return `new URL(${JSON.stringify(value.href)})`;
	if (value instanceof Date) return `new Date(${value.getTime()})`;
	if (value instanceof Map) return `new Map(${toSource([...value])})`;
	if (value instanceof Set) return `new Set(${toSource([...value])})`;
	const entries = Object.entries(value).map(
		([key, item]) => `[${JSON.stringify(key)}]: ${toSource(item)}`
	);
	return `({ ${entries.join(', ')} })`;
}
