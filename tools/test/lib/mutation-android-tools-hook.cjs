// tools/test/lib/mutation-android-tools-hook.cjs

/**
 * ==============================================================================
 * MODULE: Android Tools Sandbox Hook
 * DESCRIPTION:
 * Preloaded in the child that runs an Android tool: the repository's paths, its
 * product names and the library downloader are answered by the stand-ins of the
 * sandbox, so the real tool reads and writes the sandbox only.
 * ==============================================================================
 */

'use strict';

const { registerHooks } = require('node:module');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const root = process.env.ANDROID_SANDBOX;
const standIn = (name) => ({
	url: pathToFileURL(path.join(root, name)).href,
	shortCircuit: true
});

registerHooks({
	resolve(specifier, context, nextResolve) {
		if (specifier === '#paths') return standIn('fake-paths.cjs');
		if (specifier === '#products') return standIn('fake-products.cjs');
		if (specifier === './libraries.cjs' && context.parentURL?.endsWith('/tools/build-apk.cjs'))
			return standIn('fake-libraries.cjs');
		return nextResolve(specifier, context);
	}
});
