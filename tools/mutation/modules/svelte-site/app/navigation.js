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
const listeners = { afterNavigate: new Set() };
host.listeners = listeners;

const noted =
	(name, result) =>
	(...args) => {
		host.calls.push({ name, args });
		return result;
	};

// Only what the site imports stands here: another import of the router fails to link.
export const goto = noted('goto', Promise.resolve());
export const replaceState = noted('replaceState');
export const afterNavigate = (callback) =>
	onMount(() => {
		listeners.afterNavigate.add(callback);
		callback({ type: 'enter', from: null, to: { ...host.page }, willUnload: false });
		return () => listeners.afterNavigate.delete(callback);
	});
