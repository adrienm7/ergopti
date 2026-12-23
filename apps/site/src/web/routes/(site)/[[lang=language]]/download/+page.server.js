// apps/site/src/web/routes/(site)/[[lang=language]]/download/+page.server.js

import history from '../../../../content/data/_history/site_history.json';
import { appDownloads, DOWNLOADS } from '#lib/server/downloads.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { IS_COPY } from '#lib/server/build.server.js';
import { repoPaths } from '#lib/server/driver-files.server.js';

/** The branch whose installer the page names: the development site is ahead of the released one. */
const BRANCH = IS_COPY ? 'dev' : 'main';
const INSTALLER = `https://raw.githubusercontent.com/adrienm7/ergopti/${BRANCH}/${repoPaths.rel('ergopti.linux.xkb_installation')}/install.sh`;
// Written so that it also works in fish.
const INSTALL = `curl -fsSL "${INSTALLER}" | env BRANCH="${BRANCH}" bash`;
/** What to type, by the problem it answers. The Mac app of the 1.2 releases still has its former name. */
const COMMANDS = {
	unverified: 'xattr -dr com.apple.quarantine /Applications/Ergopti*.app',
	appimage: `chmod +x ${DOWNLOADS.linux.appFiles[0]}`,
	keyboard: 'sudo usermod -aG input "$USER"',
	command: INSTALL,
	diagnose: `${INSTALL} -s -- --diagnose`
};

/** The files of the latest stable release, per system. */
export function load({ params }) {
	const { t } = translator(params.lang);
	const [latest] = history.releases;
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.download,
			title: t('download.title'),
			description: t('download.description')
		}),
		version: latest.version,
		day: latest.date.slice(0, 10),
		commands: COMMANDS,
		systems: appDownloads(params.lang).map((system) => ({
			...system,
			layout: DOWNLOADS[system.id].layout
		}))
	};
}
