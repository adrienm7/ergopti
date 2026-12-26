// tools/mutation/modules/svelte-site/app/state.svelte.js

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, $app/state
 * DESCRIPTION:
 * The current page a test sets, reactive in a browser.
 * ==============================================================================
 */

import { hostOf } from './host.js';

const host = hostOf(import.meta.url);
let current = $state.raw(host.page);
host.onPage = (page) => (current = page);

export const page = {
	get data() {
		return current.data;
	},
	get error() {
		return current.error;
	},
	get form() {
		return current.form;
	},
	get params() {
		return current.params;
	},
	get route() {
		return current.route;
	},
	get state() {
		return current.state;
	},
	get status() {
		return current.status;
	},
	get url() {
		return current.url;
	}
};
export const navigating = { from: null, to: null, type: null, willUnload: null, delta: null };
export const updated = { current: false, check: async () => false };
