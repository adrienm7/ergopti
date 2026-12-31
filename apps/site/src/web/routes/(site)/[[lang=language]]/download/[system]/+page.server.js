// apps/site/src/web/routes/(site)/[[lang=language]]/download/[system]/+page.server.js

import { error } from '@sveltejs/kit';
import { android as SHOWN } from '../../../../../content/data/catalog/shown_features.json';
import {
	BREW_COMMAND,
	DOWNLOADS,
	INSTALL_COMMAND,
	OS_COMMAND,
	UNINSTALL_COMMAND,
	distributionStyle,
	latestRelease,
	linuxMethods,
	stageWord
} from '#lib/server/downloads.server.js';
import { shownFeatures } from '#lib/server/features.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { LANGUAGES, TRANSLATIONS } from '#lib/i18n/languages.js';
import { DOWNLOAD_PAGES } from '#lib/navigation.js';

const PROMISE = 'download.systems.android.features.items.private';

/** What the keyboard promises, told among its features. */
const kept = (t) => ({
	id: 'private',
	name: t(`${PROMISE}.title`),
	summary: t(`${PROMISE}.text`, { internet: t('phone.privacy.internet') })
});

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
	const status = stageWord(system, params.lang);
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
		status,
		// The latest release may not carry this file: its number would promise it.
		kicker: optional ? t('app.download.kicker') : null,
		file: { id: system, href, files, optional, stage: status },
		hasLayout: layout !== null,
		features: system === 'android' ? [...shownFeatures(SHOWN, system, params.lang), kept(t)] : null,
		commands: COMMANDS,
		methods,
		style: methods && distributionStyle(methods),
		find: OS_COMMAND
	};
}
