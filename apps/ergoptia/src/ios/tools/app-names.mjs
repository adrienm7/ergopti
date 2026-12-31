/**
 * ==============================================================================
 * MODULE: iOS Keyboard Names
 * DESCRIPTION:
 * The names of the app, of its keyboard and of the group they share, from the
 * product manifest, and its version from data/release.json: what the project is
 * written with, and what a built app is held to.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import repoPaths from '#paths';
import productNames from '#products';

const { manifest: products } = productNames;
const release = JSON.parse(
	fs.readFileSync(path.join(repoPaths.abs('ergoptia.ios'), 'data', 'release.json'), 'utf8')
);

export const APP_ID = `${products.reverse_dns.current}.clavier`;
export const KEYBOARD_ID = `${APP_ID}.keyboard`;
/** The programs iOS starts beside the app, in PlugIns: each is signed, and takes an App ID of its own. */
export const EXTENSIONS = [
	{ name: 'Keyboard', id: KEYBOARD_ID, point: 'com.apple.keyboard-service' },
	{ name: 'Widgets', id: `${APP_ID}.widgets`, point: 'com.apple.widgetkit-extension' }
];
export const APP_GROUP = `group.${APP_ID}`;
export const APP_NAME = products.products.app.current.display;
export const APP_ASSET = products.products.app.current.asset_stem;
export const APP_VERSION = release.name;
/** The code of the release, then the number of the run that built it: who tries an app can say which one. */
export const APP_BUILD = [release.code, process.env.GITHUB_RUN_NUMBER].filter(Boolean).join('.');
