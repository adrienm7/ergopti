// apps/site/src/web/lib/server/downloads.server.js

/**
 * ==============================================================================
 * MODULE: Downloads
 * DESCRIPTION:
 * The address of each published file, in the latest stable release. GitHub
 * answers these addresses itself, so a release needs no change here.
 * ==============================================================================
 */

import { LATEST_RELEASE } from '../navigation.js';
import { content } from './data.server.js';

const file = (name) => `${LATEST_RELEASE}/download/${name}`;
const app = content.products.app.asset_stem;
const layout = content.products.layout.asset_stem;

/**
 * Per system, the app's file and the layout's. The macOS app has had two file
 * names, so its link opens the release page, which always lists the right one.
 */
export const DOWNLOADS = Object.freeze({
	windows: { app: file(`${app}.exe`), layout: file(`${layout}_windows.exe`) },
	macos: { app: LATEST_RELEASE, layout: file(`${layout}_macOS.zip`) },
	linux: { app: file(`${app}-x86_64.AppImage`), layout: file(`${layout}_xkb.zip`) }
});
