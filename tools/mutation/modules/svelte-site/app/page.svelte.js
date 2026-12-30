// tools/mutation/modules/svelte-site/app/page.svelte.js

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, In-page Runtime
 * DESCRIPTION:
 * The page's side of browser.mjs: `window.__site` mounts the component of the
 * bundle, changes its props and notes the calls its recorders receive.
 * ==============================================================================
 */

import { createRawSnippet, mount, unmount } from 'svelte';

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
		// Svelte asks it of the props a component binds, for the way to write them back.
		getOwnPropertyDescriptor: (target, name) => ({
			configurable: true,
			enumerable: true,
			set: (value) => (props = { ...props, [name]: value })
		})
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
	},
	update(changes) {
		props = { ...props, ...changes };
	},
	props: () => readable(props),
	unmount() {
		unmount(mounted);
	},
	setPage(page) {
		host.page = page;
		host.onPage?.(page);
	},
	navigate(navigation, moment) {
		for (const listener of host.listeners?.[moment] ?? []) listener(navigation);
	}
};
