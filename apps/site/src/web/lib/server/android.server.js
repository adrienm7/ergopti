// apps/site/src/web/lib/server/android.server.js

/**
 * ==============================================================================
 * MODULE: Android Keyboard Facts
 * DESCRIPTION:
 * What more than one page says of the Android keyboard: its file, its release
 * stage and how many layouts it carries.
 * ==============================================================================
 */

import { analyzer } from './analyzer.server.js';
import { DOWNLOADS, stageWord } from './downloads.server.js';

/** « More than 800 layouts »: the library grows, so a page only says its hundreds. */
const ROUND = 100;

/** The number of layouts of the library, rounded down to its hundreds. */
export function libraryHundreds() {
	return Math.floor(analyzer.engine.libraryLayouts().length / ROUND) * ROUND;
}

/**
 * The file of the keyboard, as AppFile.svelte takes it, and its release stage.
 * @param {string} [language] The language of the stage.
 * @returns {{file: object, status: string|null}}
 */
export function androidDownload(language) {
	const { app: href, appFiles: files, optional } = DOWNLOADS.android;
	const status = stageWord('android', language);
	return { file: { id: 'android', href, files, optional, stage: status }, status };
}
