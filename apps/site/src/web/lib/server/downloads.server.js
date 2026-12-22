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
import { appText } from './driver-files.server.js';

const file = (name) => `${LATEST_RELEASE}/download/${name}`;
const app = content.products.app.asset_stem;
const layout = content.products.layout.asset_stem;

/**
 * Per system, the app's file and the layout's: the link that works for every
 * release, then the files js/downloads.js looks for in the latest one, by how
 * their name ends. The macOS app has had two names, so its link opens the
 * release page, which always lists the right file.
 */
export const DOWNLOADS = Object.freeze({
	windows: {
		app: file(`${app}.exe`),
		appFiles: [`${app}.exe`],
		layout: file(`${layout}_windows.exe`)
	},
	macos: {
		app: LATEST_RELEASE,
		appFiles: ['.app.zip'],
		layout: file(`${layout}_macOS.zip`)
	},
	linux: {
		app: file(`${app}-x86_64.AppImage`),
		appFiles: [`${app}-x86_64.AppImage`],
		layout: file(`${layout}_xkb.zip`)
	}
});

/**
 * The app's downloads as the pages list them, with what each system lacks.
 * @param {string} [language] The language of the reasons.
 * @returns {{id: string, app: string, files: string[], status: string|null, gaps: string[]}[]}
 */
export function appDownloads(language) {
	return Object.entries(DOWNLOADS).map(([id, { app, appFiles }]) => {
		const { status, gaps } = content.platforms[id];
		return {
			id,
			app,
			files: appFiles,
			status,
			gaps: status ? gaps.map(({ reason }) => appText(reason, language)) : []
		};
	});
}
