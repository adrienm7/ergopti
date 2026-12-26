// tools/test/mutation/tools/site-seo/lib/fake-world.js

/**
 * ==============================================================================
 * MODULE: Site SEO Command Line Fakes
 * DESCRIPTION:
 * Preloaded in the command line's child process (--import): `playwright`
 * resolves to a browser that loads nothing, and `fetch` records its request
 * instead of sending it. SEO_FAKE_FCP, SEO_FAKE_LCP and SEO_FAKE_STATUS set the answers.
 * ==============================================================================
 */

import { registerHooks } from 'node:module';
import process from 'node:process';

const FAKE = `
const page = (answer) => ({
	route: async () => {},
	addInitScript: async () => {},
	goto: async () => {},
	evaluate: async (callback) => (String(callback).includes('first-contentful-paint') ? answer : 1e9),
	waitForTimeout: async () => {}
});
export const chromium = {
	launch: async () => ({
		newContext: async () => ({
			newPage: async () =>
				page({
					fcp: Number(process.env.SEO_FAKE_FCP ?? 0),
					lcp: Number(process.env.SEO_FAKE_LCP ?? 0),
					cls: 0,
					tbt: 0
				}),
			newCDPSession: async () => ({ send: async () => {}, on: () => {} }),
			close: async () => {}
		}),
		close: async () => {}
	})
};`;

registerHooks({
	resolve(specifier, context, next) {
		if (specifier === 'playwright')
			return { url: 'data:text/javascript,' + encodeURIComponent(FAKE), shortCircuit: true };
		return next(specifier, context);
	}
});

globalThis.fetch = async (url, request) => {
	console.log(`FETCH ${url} ${request.method} ${JSON.parse(request.body).urlList.join(',')}`);
	return { status: Number(process.env.SEO_FAKE_STATUS ?? 200) };
};
