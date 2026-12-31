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
 * 2. The sentence counts and names the uses found in the code, never those of the
 *    registry: one that is gone, or not there yet, is not told.
 * 3. A use may be named before its version is here (« since »): it then waits.
 * 4. A view of a page is a door too, unless it is « sealed »: it gives every file
 *    itself. That is read in its source (SEALS) and in the policy of the pages,
 *    so a lock that goes makes it a door again.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');

/** How Java opens a connection, whatever the class. */
const OPENS = /\bopenConnection\b|\bopenStream\b|\bWebView\b|\bSocket\b|\bDownloadManager\b/;
/** How Swift does. */
const SWIFT_OPENS = /\bURLSession\b|\bURLRequest\b|\bNWConnection\b|\bWKWebView\b/;
/** What shows a page: it may reach the network, unless every lock below stands in the same class. */
const VIEW = /\bWebView\b/g;
/** The locks of a sealed view, by what is lost without them. */
const SEALS = Object.freeze({
	'answers every request itself':
		/WebResourceResponse shouldInterceptRequest\((?:(?!return null|super\.)[\s\S])*?^\t\t\}/m,
	'keeps the page from going elsewhere':
		/boolean shouldOverrideUrlLoading\([^)]*\) \{\s*return true;\s*\}/,
	'gives no file of the phone': /setAllowFileAccess\(false\)/,
	'gives no content of another application': /setAllowContentAccess\(false\)/,
	'sends the policy of the pages': /"Content-Security-Policy", Shared\.AppPages\.POLICY/
});
/** The same on iOS, where a page has an address of its own scheme, which no network answers. */
const SWIFT_SEALS = Object.freeze({
	'answers every request itself':
		/setURLSchemeHandler\(PageFiles\([^\n]*forURLScheme: AppPages\.scheme\)/,
	'opens the page of the application alone': /\.load\(URLRequest\(url: rules\.address\(/,
	'keeps the page from going elsewhere':
		/decisionHandler\(rules\.file\(page, address\) == nil \? \.cancel : \.allow\)/,
	'sends the policy of the pages': /"Content-Security-Policy": rules\.policy/
});
/** What a sealed view of iOS is made of: the view, and the one address it opens. */
const SWIFT_VIEW = /\bWKWebView\b|\.load\(URLRequest\(url: rules\.address\(/g;
/** What the policy of the pages may let in: their own files, and pictures written in them. */
const SEALED_SOURCES = ["'none'", "'self'", 'data:'];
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

/**
 * The source of both keyboards, as far as the network goes.
 * @returns {{android: Map<string, string>, downloads: string, ios: Map<string, string>,
 *   policy: string, version: string}} The classes by name, the text that names where files are
 *   downloaded from, the policy of the pages, and the version of the Android keyboard.
 */
function readPhoneSources() {
	const android = (...parts) => repoPaths.abs('ergoptia.android', ...parts);
	const assets = fs.readFileSync(android('tools', 'make-assets.mjs'), 'utf8');
	// The address of the downloads is written into the assets, from the paths of the repository.
	const releases = assets.includes(RELEASES) ? `"${repoPaths.manifest[RELEASES]}"` : '';
	const pages = repoPaths.abs('packages', 'features/touch-keyboard/catalog/common/app_pages.json');
	return {
		policy: JSON.parse(fs.readFileSync(pages, 'utf8')).policy,
		android: new Map(files(android('src'), '.java')),
		downloads: `${assets}\n${releases}`,
		ios: new Map(files(repoPaths.abs('ergoptia.ios', 'src'), '.swift')),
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

/**
 * What is wrong with the classes said to be sealed.
 * @param {string[]} sealed Their names.
 * @param {Map<string, string>} classes The classes by name.
 * @param {string} policy The policy of the pages.
 * @returns {string[]} One sentence for each lock that is gone.
 */
function unsealed(sealed, classes, policy) {
	const open = policy
		.split(';')
		.flatMap((rule) => rule.trim().split(/\s+/).slice(1))
		.filter((source) => !SEALED_SOURCES.includes(source));
	return [
		...(sealed.length > 0 && !/^default-src 'none'(;|$)/.test(policy)
			? ["the policy of the pages lets in what it does not name: start it with default-src 'none'"]
			: []),
		...open.map((source) => `the policy of the pages lets ${source} in`),
		...sealed.flatMap((name) => {
			if (!classes.has(name)) return [`« internet.sealed » names ${name}, which is gone`];
			return Object.entries(SEALS)
				.filter(([, lock]) => !lock.test(classes.get(name)))
				.map(([what]) => `${name}.java is sealed no more: nothing ${what}`);
		})
	];
}

/** One sentence for each lock that is gone from the classes of iOS said to be sealed. */
function unsealedOnIos(sealed, classes) {
	return sealed.flatMap((name) => {
		if (!classes.has(name)) return [`« internet.sealed_ios » names ${name}, which is gone`];
		return Object.entries(SWIFT_SEALS)
			.filter(([, lock]) => !lock.test(classes.get(name)))
			.map(([what]) => `${name}.swift is sealed no more: nothing ${what}`);
	});
}

/** Whether a version is reached: « 0.47.1 » has what came with « 0.47.0 ». */
const reached = (version, since) => version.localeCompare(since, 'en', { numeric: true }) >= 0;

/**
 * What reaches the network, read in the code against the registry.
 * @param {object} internet « internet » of the registry.
 * @param {object} sources What readPhoneSources() gives.
 * @returns {{uses: object[], problems: string[]}} The uses the code has, in the order of the
 *   registry, and what the registry does not know or still promises.
 */
function phoneNetwork(internet, { android, downloads, ios, policy = '', version }) {
	const { doors, sealed = [], sealed_ios: sealedIos = [], sites, uses } = internet;
	// A sealed view opens nothing; anything else that would, in the same class, still counts.
	const opens = ([name, source]) =>
		OPENS.test(sealed.includes(name) ? source.replace(VIEW, '') : source);
	const found = usersOf(android, doors);
	const here = uses.filter((use) => found.includes(use.class));
	const named = new Set(here.flatMap((use) => use.sites));
	const told = new Set([...android.values(), downloads].flatMap(sitesIn));
	const problems = [
		...unsealed(sealed, android, policy),
		...unsealedOnIos(sealedIos, ios),
		...[...android]
			.filter((entry) => opens(entry) && !doors.includes(entry[0]))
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
		...[...ios]
			.filter(([name, source]) =>
				SWIFT_OPENS.test(sealedIos.includes(name) ? source.replace(SWIFT_VIEW, '') : source)
			)
			.map(([name]) => `${name}.swift uses the Internet, and the iOS keyboard says it never does`)
	];
	return { uses: here, problems };
}

/** A list in a sentence. */
const listed = (items, language) =>
	new Intl.ListFormat(language)
		.format(items)
		.replace(`, ${LAST[language]} `, ` ${LAST[language]} `);

/**
 * What the Internet is used for: how many things, then one short sentence for each, since
 * one sentence for all of them would be too long to read.
 * @param {object} internet « internet » of the registry.
 * @param {object[]} uses The uses the code has.
 * @param {Map<string, object>} rows The settings of the phones, for what is off at first.
 * @param {(count: number, language: string) => string} inLetters How a small number is written.
 * @returns {Record<string, string>} The text by language.
 */
function internetFact(internet, uses, rows, inLetters) {
	const isOff = (use) => use.switch && rows.get(use.switch)?.default === false;
	// What works without being asked for comes first.
	const ordered = [...uses.filter((use) => !isOff(use)), ...uses.filter(isOff)];
	return Object.fromEntries(
		Object.entries(internet.sentence).map(([language, sentence]) => {
			const items = ordered.map((use) => {
				const sites = listed(
					use.sites.map((site) => internet.sites[site]),
					language
				);
				return `${use[language].replace('{sites}', sites)}${isOff(use) ? internet.off[language] : ''}.`;
			});
			return [
				language,
				[sentence.replace('{count}', inLetters(uses.length, language)), ...items].join(' ')
			];
		})
	);
}

module.exports = Object.freeze({ internetFact, phoneNetwork, readPhoneSources, unsealed });
