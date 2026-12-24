// tools/mutation/modules/svelte-site/app/page.svelte.js

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, In-page Runtime
 * DESCRIPTION:
 * The page's side of browser.mjs: `window.__site` mounts the component of the
 * bundle, changes its props and notes the calls its recorders receive.
 * ==============================================================================
 */

import { createRawSnippet, flushSync, mount, unmount } from 'svelte';

const host = globalThis.__siteHosts['0'];
let props = $state.raw({});
let mounted;

/** The props as the component reads them: live, and written back by bind:. */
const live = new Proxy(
	{},
	{
		get: (target, name) => props[name],
		has: (target, name) => name in props,
		ownKeys: () => Reflect.ownKeys(props),
		set(target, name, value) {
			props = { ...props, [name]: value };
			return true;
		},
		getOwnPropertyDescriptor: (target, name) =>
			name in props
				? {
						configurable: true,
						enumerable: true,
						get: () => props[name],
						set: (value) => (props = { ...props, [name]: value })
					}
				: undefined
	}
);

/** An argument as a test can read it: what cannot leave the page is named. */
function readable(value) {
	if (value instanceof Event) return `[Event ${value.type}]`;
	if (value instanceof Node) return `[Node ${value.nodeName.toLowerCase()}]`;
	if (typeof value === 'function') return '[Function]';
	if (Array.isArray(value)) return value.map(readable);
	if (value && Object.getPrototypeOf(value) === Object.prototype)
		return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, readable(item)]));
	return value;
}

globalThis.__site = {
	/** Set by the entry of the bundle once every module has run. */
	component: undefined,
	modules: undefined,
	flush: flushSync,
	snippet: (html) => createRawSnippet(() => ({ render: () => html })),
	recorder:
		(name, result) =>
		(...args) => {
			host.calls.push({ name, args: args.map(readable) });
			return result;
		},
	mount(target, given, context) {
		props = given;
		mounted = mount(this.component, {
			target: document.querySelector(target),
			props: live,
			...(context && { context: new Map(Object.entries(context)) })
		});
		flushSync();
	},
	update(changes) {
		props = { ...props, ...changes };
		flushSync();
	},
	props: () => readable(props),
	unmount() {
		const gone = unmount(mounted);
		flushSync();
		return gone;
	},
	setPage(page) {
		host.page = page;
		host.onPage?.(page);
		flushSync();
	},
	navigate(navigation, moment) {
		for (const listener of host.listeners?.[moment] ?? []) listener(navigation);
		flushSync();
	}
};
