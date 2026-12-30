// tools/test/test-site-unused-files.cjs

/**
 * ==============================================================================
 * MODULE: Site Unused Files Gate
 * DESCRIPTION:
 * Refuses a file of the site that nothing uses. The first site's keyboard
 * pictures, icon font and animations stayed published for months after its pages
 * had gone: 30 MB that no page asked for.
 *
 * WHAT IS CHECKED:
 * 1. Every file of the site's static folder and of its library is named by a
 *    source of a product: a page, a script, an application, a build or codegen
 *    step. A test, a document of the repository or a baseline is not a use, so a
 *    picture only a README shows lives with the documentation.
 * 2. A family of files a page names by a pattern (a flag per language) declares
 *    that pattern here, and the pattern still has a file and a user.
 * 3. A document kept without a page of its own is listed with its reason, and a
 *    listed document that is gone or is used again is refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const SITE = repoPaths.rel('site');
const STATIC = repoPaths.rel('site.assets');
const LIBRARY = `${SITE}/lib`;

const ENGLISH = `${SITE}/lib/i18n/locales/en.json`;
/**
 * Files a page names by a pattern: the pattern, whose group is the member's own
 * name, and the source that must still write that name between quotes.
 */
const FAMILIES = Object.freeze([
	// PhonePictures.svelte: a scene in the light and in the dark theme.
	{ pattern: /\/img\/phone\/([\w-]+)-(?:light|dark)\.png$/, user: ENGLISH },
	// The flag of an application's language: its menus and the site's language choice.
	{
		pattern: /\/img\/flags\/(\w+)\.(?:png|bmp)$/,
		user: repoPaths.rel('tools', 'locale', 'generate_flags.py')
	}
]);

/** Files the host or a tool reads by their name alone. */
const SERVED_BY_NAME = Object.freeze(['CNAME', 'favicon.ico', 'version.json']);

/** Documents of others that no page links to, kept until the maintainer decides. */
const KEPT = Object.freeze({
	[`${STATIC}/documents/archives/Idees_Kinesis_Advantage360.pdf`]: 'an archive of the first ideas',
	[`${STATIC}/documents/archives/Layout_Optim7.pdf`]: 'an archive, read by the layout tests',
	[`${STATIC}/documents/documentation/Keyboard layouts doc (2nd edition).pdf`]: 'a reference book',
	[`${STATIC}/documents/documentation/The search for the world’s best keyboard layout – Paul Guerin.pdf`]:
		'a reference article'
});

const TEXT =
	/\.(?:svelte|js|mjs|cjs|ts|tsx|css|html|json|toml|lua|ahk|sh|ps1|py|java|swift|xml|yml|md)$/;
/** What names a file without using it. */
const NO_USE =
	/(?:^|\/)(?:tests?|fixtures|baselines|mutation)\/|^docs\/|^(?:apps\/(?!site\/)|packages\/).*\/docs\/|^tools\/data\/|CHANGELOG|README|TODO|module-template-ledger|_baseline|check-scans/;

/**
 * The files no source names.
 * @param {string[]} files The site's files, repository-relative.
 * @param {{file: string, text: string}[]} sources The texts that can use them.
 * @param {{pattern: RegExp, user: string}[]} [families] The declared families.
 * @returns {string[]}
 */
function unusedFiles(files, sources, families = FAMILIES) {
	// Every file name a source writes, with one source that writes it (two are enough to
	// know a file is named by another than itself).
	const namers = new Map();
	for (const { file, text } of sources)
		for (const name of text.split(/[^\w@.+-]+/)) {
			if (!name.includes('.')) continue;
			const known = namers.get(name);
			if (!known) namers.set(name, new Set([file]));
			else if (known.size < 2) known.add(file);
		}
	const named = (file) => {
		const name = path.posix.basename(file);
		if (!/^[\w@.+-]+$/.test(name))
			return sources.some((source) => source.file !== file && source.text.includes(name));
		return [...(namers.get(name) ?? [])].some((source) => source !== file);
	};
	return files.filter((file) => {
		const family = families.find(({ pattern }) => pattern.test(file));
		if (!family) return !named(file);
		const user = sources.find((source) => source.file === family.user);
		if (!user) throw new Error(`${family.user}, which names ${family.pattern}, is gone`);
		return !new RegExp(`['"]${family.pattern.exec(file)[1]}['"]`).test(user.text);
	});
}

function main() {
	const tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']).filter((file) =>
		fs.existsSync(path.join(repoPaths.REPO_ROOT, file))
	);
	const sources = tracked
		.filter((file) => TEXT.test(file) && !NO_USE.test(file))
		.map((file) => ({
			file,
			text: fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8')
		}));
	const files = tracked.filter(
		(file) =>
			(file.startsWith(`${STATIC}/`) || file.startsWith(`${LIBRARY}/`)) &&
			!SERVED_BY_NAME.includes(path.posix.relative(STATIC, file))
	);
	assert.ok(
		files.length > 100,
		`the site's files are where this check reads them: ${files.length}`
	);

	for (const { pattern } of FAMILIES)
		assert.ok(
			files.some((file) => pattern.test(file)),
			`the family ${pattern} has no file left`
		);
	const unused = unusedFiles(files, sources);
	assert.deepEqual(
		unused.filter((file) => !Object.hasOwn(KEPT, file)),
		[],
		'the site holds files nothing uses: delete them, or move what only a document shows beside the documentation'
	);
	assert.deepEqual(
		Object.keys(KEPT).filter((file) => !unused.includes(file)),
		[],
		'a document listed as kept without a page is gone or used again'
	);

	// The check refuses a forgotten picture, and takes a named one.
	const picture = `${STATIC}/img/old.jpg`;
	const page = (text) => [{ file: `${SITE}/routes/+page.svelte`, text }];
	assert.deepEqual(unusedFiles([picture], page('<img src="/img/new.jpg" />'), []), [picture]);
	assert.deepEqual(unusedFiles([picture], page('<img src="/img/old.jpg" />'), []), []);
	const family = [{ pattern: /\/(\w+)-dark\.png$/, user: `${SITE}/routes/+page.svelte` }];
	const [gone, shown] = ['gone', 'shown'].map((scene) => `${STATIC}/img/${scene}-dark.png`);
	assert.deepEqual(unusedFiles([gone, shown], page('scenes: ["shown"]'), family), [gone]);
	console.log(`test-site-unused-files: OK (${files.length} files, ${sources.length} sources)`);
}

main();
