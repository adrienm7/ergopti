// apps/site/src/web/lib/server/downloads.server.js

/**
 * ==============================================================================
 * MODULE: Downloads
 * DESCRIPTION:
 * The address of each published file, in the latest stable release. GitHub
 * answers these addresses itself, so a release needs no change here.
 * ==============================================================================
 */

import history from '../../content/data/_history/site_history.json' with { type: 'json' };
import linux from '../../content/downloads/linux.json' with { type: 'json' };
import statuses from '../../content/learn/statuses.json' with { type: 'json' };
import { DEFAULT_LANGUAGE } from '../i18n/languages.js';
import { LATEST_RELEASE, RELEASES, REPOSITORY } from '../navigation.js';
import { IS_COPY } from './build.server.js';
import { content } from './data.server.js';
import { appText, repoPaths } from './driver-files.server.js';

const file = (name) => `${LATEST_RELEASE}/download/${name}`;
const app = content.products.app.asset_stem;
const layout = content.products.layout.asset_stem;

/** The branch whose installer the page names: the development site is ahead of the released one. */
const BRANCH = IS_COPY ? 'dev' : 'main';
const INSTALLER = `https://raw.githubusercontent.com/adrienm7/ergopti/${BRANCH}/${repoPaths.rel('ergopti.linux.xkb_installation')}/install.sh`;
/** What installs the layout alone on Linux. Written so that it also works in fish. */
export const INSTALL_COMMAND = `curl -fsSL "${INSTALLER}" | env BRANCH="${BRANCH}" bash`;
/** What removes it: the installer finds how it was installed, and undoes that alone. */
export const UNINSTALL_COMMAND = `${INSTALL_COMMAND} -s -- --uninstall --yes`;
/** The layout to print: its letters, then every character. */
export const PRINTABLES = Object.freeze({
	letters: 'documents/printable_layout_v2.2.pdf',
	full: 'documents/printable_layout_v2.2_full.pdf'
});
/** What tells the name of a Linux distribution. */
export const OS_COMMAND = 'grep PRETTY_NAME /etc/os-release';

/**
 * The latest stable release.
 * @returns {{version: string, day: string}} Its version and its day, as YYYY-MM-DD.
 */
export function latestRelease() {
	const [latest] = history.releases;
	return { version: latest.version, day: latest.date.slice(0, 10) };
}

/**
 * Per system, the app's file and the layout's: the link that works for every
 * release, then the files js/downloads.js looks for in the latest one, by how
 * their name ends. The macOS app has had two names, so its link opens the
 * release page, which always lists the right file. The files of the phones
 * are `optional`: their link opens the list of the releases, since the stable one may
 * not carry them when a prerelease does, or none may have them yet. A system without a layout file installs no layout on its own.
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
	},
	android: {
		app: RELEASES,
		appFiles: [`${app}-android.apk`],
		optional: true,
		layout: null
	},
	ios: {
		app: RELEASES,
		// The usual file, then the one that holds the words of every language.
		appFiles: [`${app}-ios.ipa`, '-offline.ipa'],
		optional: true,
		layout: null
	}
});

/** What is known of a system whose app no release carries yet: it has no stage to show. */
const UNRELEASED = Object.freeze({ status: null, gaps: Object.freeze([]) });
const platform = (id) => content.platforms[id] ?? UNRELEASED;

/**
 * The release stage of the app on a system, as the site says it.
 * @param {string} id The system.
 * @param {string} [language] The language of the word.
 * @returns {string|null} Such as « beta », null once stable.
 */
export function stageWord(id, language) {
	const { status } = platform(id);
	return status && statuses[language ?? DEFAULT_LANGUAGE][status];
}

/**
 * The app's downloads as the pages list them, with what each system lacks.
 * @param {string} [language] The language of the status and of the reasons.
 * @returns {{id: string, app: string, files: string[], optional: boolean, status: string|null,
 *   gaps: string[]}[]}
 */
export function appDownloads(language) {
	return Object.entries(DOWNLOADS).map(([id, { app, appFiles, optional = false }]) => {
		const { status, gaps } = platform(id);
		return {
			id,
			app,
			files: appFiles,
			optional,
			status: stageWord(id, language),
			gaps: status ? gaps.map(({ reason }) => appText(reason, language)) : []
		};
	});
}

/**
 * What the first button of a page offers: the file of Windows, and the stage of the Android app
 * in brackets after its name, nothing once stable.
 * @param {string} [language] The language of the stage.
 * @returns {{windows: string, stage: string}} The properties of MainDownload.svelte.
 */
export function mainDownload(language) {
	const stage = stageWord('android', language);
	return { windows: DOWNLOADS.windows.app, stage: stage ? ` (${stage})` : '' };
}

const folder = app.toLowerCase();
/** What installs the app on macOS through Homebrew, which then updates it. */
export const BREW_COMMAND = `brew tap adrienm7/ergopti && brew install --cask ${folder}`;
/** The name of a published file, from the names of the app. */
const named = (pattern) => pattern.replace('{app}', app).replace('{archive}', folder);

/** The command that installs a Linux file, by the way it is installed: every name comes from the table. */
const COMMANDS = Object.freeze({
	deb: ([name]) => `sudo apt install ./${name}`,
	rpm: ([name]) => `sudo dnf install ./${name}`,
	arch: (names) =>
		`mkdir ${folder} && cd ${folder} && curl -fL --remote-name-all ${names.map(file).join(' ')} && makepkg -si`,
	archive: ([name]) =>
		`mkdir ${folder} && curl -fL ${file(name)} | tar -xz -C ${folder} && bash ${folder}/install.sh`,
	appimage: ([name]) => `chmod +x ${name} && ./${name}`
});
/** The ways whose file is opened from the browser; the others start with their command. */
const DOWNLOADED = Object.freeze(['deb', 'rpm', 'appimage']);
/** The choice of a visitor whose distribution is not in the list. */
const OTHER = 'other';
const NIX_GUIDE = `${REPOSITORY}/tree/main/${repoPaths.rel('tools.build')}/nix`;

/**
 * Every way to install the app on Linux, with the distributions it is for.
 * @returns {{id: string, names: string[], href: string|null, command: string|null,
 *   answers: string[], distributions: {id: string, name: string}[]}[]} `href` is the file to download,
 *   or the guide of NixOS; `answers` are the choices that lead to this way.
 */
export function linuxMethods() {
	return linux.methods.map(({ id, files, distributions }) => {
		const names = files.map(named);
		return {
			id,
			names,
			href: id === 'nix' ? NIX_GUIDE : DOWNLOADED.includes(id) ? file(names[0]) : null,
			command: COMMANDS[id]?.(names) ?? null,
			answers: distributions.length ? distributions.map((one) => one.id) : [OTHER],
			distributions
		};
	});
}

/**
 * The stylesheet that leaves the way of a known distribution alone on the page, from the first paint.
 * @param {ReturnType<typeof linuxMethods>} methods Every way.
 * @returns {string} One style element, a rule per answer.
 */
export function distributionStyle(methods) {
	const rules = methods
		.flatMap(({ answers }) => answers)
		.map(
			(id) =>
				`[data-distribution="${id}"] .methods>article:not([data-distributions~="${id}"]){display:none}`
		);
	return `<style>${rules.join('')}</style>`;
}
