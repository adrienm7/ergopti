// tools/mutation/modules/svelte-site/app/host.js

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Host of the $app Stand-ins
 * DESCRIPTION:
 * What a test set for the `$app` modules it imports, read from the table the
 * harness fills in its own process or in the page.
 * ==============================================================================
 */

/**
 * The settings of the site instance a stand-in belongs to.
 * @param {string} address The import.meta.url of the stand-in.
 * @returns {{base: string, page: object, env: Record<string, string>, calls: object[]}}
 */
export function hostOf(address) {
	const id = new URL(address).searchParams.get('site') ?? '0';
	return globalThis.__siteHosts[id];
}
