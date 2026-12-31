// tools/lib/features/phone-network.cjs

/**
 * ==============================================================================
 * MODULE: What The Phone Keyboards Ask Of The Internet
 * DESCRIPTION:
 * Reads in the source of the keyboards who reaches the network and which sites it
 * names, and writes the sentence of the stores and the pages from that alone.
 *
 * ROOT CAUSE:
 * The sentence said « two things only » by hand. The next version downloads the
 * styles of the emojis too: the text would have become a false promise, in a
 * store, with every check green.
 *
 * FEATURES & RATIONALE:
 * 1. A door is a class that opens a connection, or that carries files for others.
 *    Any other class that goes through a door is a use of the network, and must be
 *    named in « internet.uses » of the registry with its words.
 * 2. The sentence names the uses found in the code, never those of the registry: one
 *    that is gone, or not there yet, is not told. It speaks of the application everybody
 *    gets: a use of the light one alone (« light ») is said on the page about it.
 * 3. A use may be named before its version is here (« since »): it then waits.
 * 4. On iOS the keyboard never opens a connection, and the texts say so: one file of the
 *    application does, « ios_door » of the registry.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Catalog = require('../language-file-catalog.cjs');
const repoPaths = require('../repo-paths.cjs');

/** How Java opens a connection, whatever the class. */
const OPENS = /\bopenConnection\b|\bopenStream\b|\bWebView\b|\bSocket\b|\bDownloadManager\b/;
/** How Swift does. */
const SWIFT_OPENS = /\bURLSession\b|\bURLRequest\b|\bNWConnection\b|\bWKWebView\b/;
/** A method of a class, up to its closing brace at the same depth. */
const METHOD = /^\t(?:[\w<>[\], .]+ )?(\w+)\([^\n]*\{\n([\s\S]*?)^\t\}/gm;
/** The object of a door that reads an address. */
const READER = 'net';
const ADDRESS = /"https:\/\/([\w.-]+)/g;
/** The names of a site that owns another: « api.klipy.com » is klipy.com. */
const OWNER_LABELS = 2;
/** Where the files of a release are, in the paths of the repository. */
const RELEASES = 'release_download';
const LAST = { en: 'and', fr: 'et' };

const files = (folder, ending) =>
	fs
		.readdirSync(folder, { recursive: true })
		.filter((file) => file.endsWith(ending))
		.map((file) => [path.basename(file, ending), fs.readFileSync(path.join(folder, file), 'utf8')]);

/** The files of iOS by their place, « app/WebSite »: the application and its keyboard are two programs. */
const swiftFiles = (folder) =>
	new Map(
		fs
			.readdirSync(folder, { recursive: true })
			.filter((file) => file.endsWith('.swift'))
			.map((file) => [
				file.slice(0, -'.swift'.length).split(path.sep).join('/'),
				fs.readFileSync(path.join(folder, file), 'utf8')
			])
	);

/**
 * The source of both keyboards, as far as the network goes.
 * @returns {{android: Map<string, string>, downloads: string, ios: Map<string, string>,
 *   version: string}} The classes by name, the text that names where files are downloaded
 *   from, and the version of the Android keyboard.
 */
function readPhoneSources() {
	const android = (...parts) => repoPaths.abs('ergoptia.android', ...parts);
	const assets = fs.readFileSync(android('tools', 'make-assets.mjs'), 'utf8');
	// The address of the downloads is written into the assets, from the paths of the repository.
	const releases = assets.includes(RELEASES) ? `"${repoPaths.manifest[RELEASES]}"` : '';
	// That of the list of the files of the languages comes from their rules.
	const list = `"${Catalog.addressOf(Catalog.loadPolicy())}"`;
	return {
		android: new Map(files(android('src'), '.java')),
		downloads: [assets, releases, list].join('\n'),
		ios: swiftFiles(repoPaths.abs('ergoptia.ios', 'src')),
		version: JSON.parse(fs.readFileSync(android('data', 'release.json'), 'utf8')).name
	};
}

/** The names by which another class goes through a door: its reader, and the methods that use it. */
function passages(source) {
	const through = [...source.matchAll(METHOD)]
		.filter(([, , body]) => new RegExp(`\\b${READER}\\.`).test(body))
		.map(([, name]) => name);
	return [READER, ...through];
}

/** The classes that reach the network through a door. */
function usersOf(classes, doors) {
	const ways = doors
		.filter((door) => classes.has(door))
		.map((door) => {
			const names = passages(classes.get(door)).join('|');
			// A carrier is used by making one, a subclass included.
			return `\\b${door}\\.(?:${names})\\b|\\bnew ${door}\\(|\\bextends ${door}\\b`;
		});
	const used = new RegExp(ways.join('|'));
	return [...classes]
		.filter(([name, source]) => !doors.includes(name) && used.test(source))
		.map(([name]) => name)
		.sort();
}

/** The sites a source names, by their owner. */
const sitesIn = (source) =>
	[...source.matchAll(ADDRESS)].map(([, host]) => host.split('.').slice(-OWNER_LABELS).join('.'));

/** The classes of a use: the main one, then those that serve the same purpose (« also »). */
const classesOf = (use) => [use.class, ...(use.also ?? [])];

/** Whether a version is reached: « 0.47.1 » has what came with « 0.47.0 ». */
const reached = (version, since) => version.localeCompare(since, 'en', { numeric: true }) >= 0;

/**
 * What reaches the network, read in the code against the registry.
 * @param {object} internet « internet » of the registry.
 * @param {object} sources What readPhoneSources() gives.
 * @returns {{uses: object[], problems: string[]}} The uses the code has, in the order of the
 *   registry, and what the registry does not know or still promises.
 */
function phoneNetwork(internet, { android, downloads, ios, version }) {
	const { doors, ios_door: iosDoor, sites, uses } = internet;
	const iosFound = [...ios].filter(([, source]) => SWIFT_OPENS.test(source)).map(([name]) => name);
	const found = usersOf(android, doors);
	const here = uses.filter((use) => found.includes(use.class));
	const named = new Set(here.flatMap((use) => use.sites));
	const told = new Set([...android.values(), downloads].flatMap(sitesIn));
	const problems = [
		...[...android]
			.filter(([name, source]) => OPENS.test(source) && !doors.includes(name))
			.map(
				([name]) =>
					`${name}.java opens a connection of its own: go through ${doors[0]}, or make it a door`
			),
		...found
			.filter((name) => !uses.some((use) => classesOf(use).includes(name)))
			.map(
				(name) =>
					`${name}.java uses the Internet, and no text says so: name it in « internet.uses »`
			),
		...uses
			.filter((use) => !here.includes(use) && !(use.since && !reached(version, use.since)))
			.map(
				(use) => `« internet.uses » still tells ${use.class}, which no longer uses the Internet`
			),
		...uses
			.filter((use) => !use.light && !use.unless)
			.map(
				(use) =>
					`« internet.uses » does not say when ${use.class} asks for the Internet: « unless »`
			),
		...uses
			.flatMap((use) => use.also ?? [])
			.filter((name) => !found.includes(name))
			.map((name) => `« internet.uses » still names ${name}, which no longer uses the Internet`),
		...[...told]
			.filter((site) => !named.has(site))
			.map((site) => `the keyboard names the site ${site}, which no use of the Internet has`),
		...[...named]
			.filter((site) => !told.has(site))
			.map((site) => `« internet » tells the site ${site}, which the keyboard does not name`),
		...[...named]
			.filter((site) => !Object.hasOwn(sites, site))
			.map((site) => `« internet.sites » has no name for ${site}`),
		...iosFound
			.filter((name) => name !== iosDoor)
			.map(
				(name) => `${name}.swift uses the Internet, and the texts say that only ${iosDoor} does`
			),
		...(iosFound.includes(iosDoor)
			? []
			: [`« internet.ios_door » still names ${iosDoor}, which no longer uses the Internet`])
	];
	return { uses: here, problems };
}

/** A list in a sentence. */
const listed = (items, language) =>
	new Intl.ListFormat(language)
		.format(items)
		.replace(`, ${LAST[language]} `, ` ${LAST[language]} `);

/**
 * What the application everybody gets asks of the Internet: that it never uses it, unless one of its uses is asked for,
 * then one short sentence for each, since one sentence for all of them would be too long to read. What only the light
 * application downloads (« light ») is inside this one, and the last sentence says so.
 * @param {object} internet « internet » of the registry.
 * @param {object[]} uses The uses the code has.
 * @param {Map<string, object>} rows The settings of the phones, for what is off at first.
 * @returns {Record<string, string>} The text by language.
 */
function internetFact(internet, uses, rows) {
	const asked = uses.filter((use) => !use.light);
	return Object.fromEntries(
		Object.keys(internet.never).map((language) => {
			const unless = asked.map((use) => `, ${use.unless[language]}`);
			const items = asked.map((use) => {
				// Two addresses may be one company, which is what a reader knows.
				const names = new Set(use.sites.map((site) => internet.sites[site]));
				const isOff = use.switch && rows.get(use.switch)?.default === false;
				const sites = listed([...names], language);
				return `${use[language].replace('{sites}', sites)}${isOff ? internet.off[language] : ''}.`;
			});
			const first = `${internet.never[language]}${unless.join('')}.`;
			return [language, [first, ...items, internet.inside[language]].join(' ')];
		})
	);
}

module.exports = Object.freeze({ internetFact, phoneNetwork, readPhoneSources });
