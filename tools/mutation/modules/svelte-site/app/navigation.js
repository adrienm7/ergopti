// tools/mutation/modules/svelte-site/app/navigation.js

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, $app/navigation
 * DESCRIPTION:
 * Notes what the site asks of the router, and lets a test play a navigation:
 * the callbacks run on arrival, as SvelteKit runs them, then on every
 * `navigate()` of the test.
 * ==============================================================================
 */

import { onMount } from 'svelte';
import { hostOf } from './host.js';

const host = hostOf(import.meta.url);
const listeners = { afterNavigate: new Set(), beforeNavigate: new Set(), onNavigate: new Set() };
host.listeners = listeners;

const noted =
	(name, result) =>
	(...args) => {
		host.calls.push({ name, args });
		return result;
	};
const during = (name) => (callback) =>
	onMount(() => {
		listeners[name].add(callback);
		if (name === 'afterNavigate')
			callback({ type: 'enter', from: null, to: { ...host.page }, willUnload: false });
		return () => listeners[name].delete(callback);
	});

export const goto = noted('goto', Promise.resolve());
export const invalidate = noted('invalidate', Promise.resolve());
export const invalidateAll = noted('invalidateAll', Promise.resolve());
export const preloadCode = noted('preloadCode', Promise.resolve());
export const preloadData = noted('preloadData', Promise.resolve());
export const pushState = noted('pushState');
export const replaceState = noted('replaceState');
export const disableScrollHandling = noted('disableScrollHandling');
export const afterNavigate = during('afterNavigate');
export const beforeNavigate = during('beforeNavigate');
export const onNavigate = during('onNavigate');
