// tools/test/lib/chromium-executable.cjs

/** The Chromium a check starts: the one named, the one Playwright installed, or the host's own. */
'use strict';

const fs = require('node:fs');
const path = require('node:path');

/** Where a Linux machine keeps its own browser: the hosted runners have the first one. */
const OWN_BROWSERS = ['/usr/bin/google-chrome', '/usr/bin/chromium'];

/**
 * Finds a Chromium on this host.
 * @param {{executablePath: () => string}} chromium Playwright's Chromium type.
 * @param {{env?: object, exists?: (file: string) => boolean}} [ports] Test seams.
 * @returns {string|null} Its path, or null when the host has none.
 */
function chromiumExecutable(chromium, { env = process.env, exists = fs.existsSync } = {}) {
	if (env.CHROMIUM_EXECUTABLE) return env.CHROMIUM_EXECUTABLE;
	const installed = chromium.executablePath();
	if (exists(installed)) return installed;
	// A cloud host keeps one browser for every version of Playwright.
	const shared =
		env.PLAYWRIGHT_BROWSERS_PATH &&
		path.join(env.PLAYWRIGHT_BROWSERS_PATH, 'chromium_headless_shell');
	if (shared && exists(shared)) return shared;
	return OWN_BROWSERS.find((file) => exists(file)) ?? null;
}

module.exports = { chromiumExecutable };
