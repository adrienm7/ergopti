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

const Module = require('node:module');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const root = process.env.ANDROID_SANDBOX;
const standIn = (name) => ({
	url: pathToFileURL(path.join(root, name)).href,
	shortCircuit: true
});

// A CommonJS module imported by an ES module requires without the resolve hooks as soon
// as another hook gives its source (the mutation lane's does): the names are answered
// here too, or make-data.cjs would read the real repository.
const STAND_INS = { '#paths': 'fake-paths.cjs', '#products': 'fake-products.cjs' };
const resolveFilename = Module._resolveFilename;
Module._resolveFilename = function (request, ...rest) {
	if (Object.hasOwn(STAND_INS, request)) return path.join(root, STAND_INS[request]);
	return resolveFilename.call(this, request, ...rest);
};

Module.registerHooks({
	resolve(specifier, context, nextResolve) {
		if (Object.hasOwn(STAND_INS, specifier)) return standIn(STAND_INS[specifier]);
		if (specifier === './libraries.cjs' && context.parentURL?.endsWith('/tools/build-apk.cjs'))
			return standIn('fake-libraries.cjs');
		return nextResolve(specifier, context);
	}
});
