// apps/site/src/web/routes/(site)/[[lang=language]]/download/[system]/+page.server.js

import { error } from '@sveltejs/kit';
import {
	BREW_COMMAND,
	DOWNLOADS,
	INSTALL_COMMAND,
	OS_COMMAND,
	UNINSTALL_COMMAND,
	distributionStyle,
	latestRelease,
	linuxMethods
} from '#lib/server/downloads.server.js';
import { analyzer } from '#lib/server/analyzer.server.js';
import { content } from '#lib/server/data.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { LANGUAGES, TRANSLATIONS } from '#lib/i18n/languages.js';
import { DOWNLOAD_PAGES } from '#lib/navigation.js';

/** What to type, by the problem it answers. The Mac app of the 1.2 releases still has its former name. */
const COMMANDS = {
	unverified: 'xattr -dr com.apple.quarantine /Applications/Ergopti*.app',
	appimage: `chmod +x ${DOWNLOADS.linux.appFiles[0]}`,
	keyboard: 'sudo usermod -aG input "$USER"',
	homebrew: BREW_COMMAND,
	command: INSTALL_COMMAND,
	uninstall: UNINSTALL_COMMAND,
	diagnose: `${INSTALL_COMMAND} -s -- --diagnose`
};

/** What the Android keyboard does, in the order of the page. */
const ANDROID_FEATURES = [
	'layouts',
	'hotstrings',
	'split',
	'shapes',
	'themes',
	'copied',
	'dictation',
	'private'
];
/** « More than 800 layouts »: the library grows, so the page only says its hundreds. */
const ROUND = 100;
const hundreds = (count) => Math.floor(count / ROUND) * ROUND;

/** One page per system and language. */
export function entries() {
	return Object.keys(DOWNLOAD_PAGES).flatMap((system) =>
		LANGUAGES.map((language) => ({
			system,
			lang: TRANSLATIONS.includes(language) ? language : undefined
		}))
	);
}

/** One system: its file, or its way to install the app by distribution. */
export function load({ params }) {
	const { system } = params;
	if (!Object.hasOwn(DOWNLOAD_PAGES, system)) error(404);
	const { t } = translator(params.lang);
	const { app: href, appFiles: files, optional, layout } = DOWNLOADS[system];
	const methods = system === 'linux' ? linuxMethods() : null;
	return {
		head: pageHead({
			language: params.lang,
			path: DOWNLOAD_PAGES[system],
			title: t(`download.systems.${system}.title`),
			description: t(`download.systems.${system}.description`)
		}),
		...latestRelease(),
		system,
		status: content.platforms[system].status,
		// The latest release may not carry this file: its number would promise it.
		kicker: optional ? t('app.download.kicker') : null,
		file: { id: system, href, files, optional },
		hasLayout: layout !== null,
		features:
			system === 'android'
				? {
						ids: ANDROID_FEATURES,
						values: { count: hundreds(analyzer.engine.libraryLayouts().length) }
					}
				: null,
		commands: COMMANDS,
		methods,
		style: methods && distributionStyle(methods),
		find: OS_COMMAND
	};
}
