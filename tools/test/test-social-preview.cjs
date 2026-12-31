// tools/test/test-social-preview.cjs

/**
 * ==============================================================================
 * MODULE: Social Preview Gate
 * DESCRIPTION:
 * The social preview picture lives in one place, and is the one its source
 * draws. It carries the digest of the page it was taken of, so a change of its
 * words, its look, its font, the logo, a product name or the layout's letters
 * asks for a new render, on any machine. The pages that show it say its words
 * and name that very file; a second copy in the repository, or a name of
 * another file, is refused, and each refusal is planted here. Whether the words
 * fit needs a browser: browser/social-preview.playwright.cjs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const paths = require('#paths');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { publicUrl } = require(paths.abs('tools.build', 'site/build-site-static.cjs'));

const source = (file) => require(paths.abs('tools', 'social-preview', file));
const { DEFAULT_LANGUAGE, LANGUAGES, contentIn } = source('languages.cjs');
const { pageHtml, sourceDigest } = source('page.cjs');
const { readPicture, withDigest } = source('pictures.cjs');
const { PICTURE, PICTURES, SOURCE, altText, pages, withPicture } = source('published.cjs');

const RENDER = 'run npm run render:social-preview';
const NAME = path.posix.basename(SOURCE);
/** The picture's name before it had one place. */
const FORMER = ['og', 'image'].join('_');

/** The picture's file in each language. */
const SOURCES = PICTURES.map(({ source: file }) => file);

/** What may name the picture: its path, its address on the site, the video app's link to its folder. */
const ADDRESSES = SOURCES.flatMap((file) => [
	file,
	publicUrl(file),
	`${path.posix.basename(path.posix.dirname(file))}/${path.posix.basename(file)}`
]);

/** The files that can show a picture; the word lists and the layouts cannot. */
const NAMING_TYPES = [
	...['md', 'html', 'svelte', 'css', 'svg', 'xml'],
	...['js', 'cjs', 'mjs', 'ts', 'tsx', 'json', 'yml', 'yaml', 'py']
];

const read = (file) => fs.readFileSync(path.join(paths.REPO_ROOT, file));
const sha256 = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const isPng = (file) => file.toLowerCase().endsWith('.png');

/** The languages the site has a file of words for, the default first. */
const siteLanguages = () =>
	fs
		.readdirSync(paths.abs('site', 'lib', 'i18n', 'locales'))
		.map((file) => path.parse(file).name)
		.sort((a, b) => (b === DEFAULT_LANGUAGE) - (a === DEFAULT_LANGUAGE) || a.localeCompare(b));

/** The other pictures that are this one, whole, rendered at another time or by name. */
function copies(images, readBytes) {
	const own = SOURCES.map((file) => sha256(read(file)));
	const stem = path.posix.parse(NAME).name;
	return images.filter((file) => {
		if (SOURCES.includes(file)) return false;
		if ([stem, FORMER].includes(path.posix.parse(file).name)) return true;
		const bytes = readBytes(file);
		return own.includes(sha256(bytes)) || (isPng(file) && readPicture(bytes).digest !== null);
	});
}

/** The names of the picture in a text that lead to another file. */
function wrongNames(file, text) {
	const stem = path.posix.parse(NAME).name;
	const names = text.match(
		new RegExp(`[\\w./@-]*(?:${stem}|${FORMER})(?:\\.[a-z]{2})?\\.(?:png|jpe?g|webp|svg)`, 'g')
	);
	return (names ?? []).filter((name) => {
		const beside = path.posix.join(path.posix.dirname(file), name);
		return !SOURCES.includes(beside) && !ADDRESSES.includes(name.replace(/^\//, ''));
	});
}

function checkOnePlace() {
	const images = gitPaths(paths.REPO_ROOT, [
		...['ls-files', '-z', '--'],
		...['png', 'jpg', 'jpeg', 'webp'].map((type) => `:(icase)*.${type}`)
	]).filter((file) => fs.existsSync(path.join(paths.REPO_ROOT, file)));
	assert.deepEqual(copies(images, read), [], `the picture lives only in ${SOURCES}`);
	const naming = gitPaths(paths.REPO_ROOT, [
		...['grep', '-l', '-z', '-I', '-E'],
		`(${path.posix.parse(NAME).name}|${FORMER})(\\.[a-z]{2})?\\.(png|jpe?g|webp|svg)`,
		'--',
		...NAMING_TYPES.map((type) => `*.${type}`)
	]);
	assert.ok(naming.includes('README.md'), 'the main README shows the picture');
	assert.deepEqual(
		naming.flatMap((file) => wrongNames(file, read(file).toString()).map((name) => [file, name])),
		[],
		`the picture is named by the path of ${SOURCE}`
	);

	// Planted: each kind of copy, and names that lead elsewhere.
	const own = read(SOURCE);
	const older = withDigest(read(`${paths.rel('site.assets')}/img/logo/logo_simple.png`), 'older');
	assert.deepEqual(
		copies([SOURCE, 'zz/b.png'], () => own),
		['zz/b.png'],
		'a whole copy is seen'
	);
	assert.deepEqual(
		copies(['zz/b.png'], () => older),
		['zz/b.png'],
		'an older render is seen'
	);
	assert.deepEqual(
		copies([`zz/${NAME}`], () => older),
		[`zz/${NAME}`],
		'its name is seen'
	);
	assert.deepEqual(wrongNames('README.md', `<img src="${SOURCE}">`), []);
	assert.deepEqual(wrongNames('zz/a.md', `![](../${SOURCE})`), []);
	assert.deepEqual(wrongNames('zz/a.md', `![](${NAME})`), [NAME], 'a file beside is seen');
	assert.deepEqual(wrongNames('README.md', `![](zz/${NAME})`), [`zz/${NAME}`]);
	assert.deepEqual(wrongNames('a.html', `/img/${FORMER}.jpg`), [`/img/${FORMER}.jpg`]);
}

/** The picture of a language is the one its source draws, and its alternative text says it. */
async function checkPicture({ language, file, size, maxBytes }) {
	const html = await pageHtml(language);
	const digest = sourceDigest(html);
	assert.notEqual(
		digest,
		sourceDigest(html.replace('</h1>', '!</h1>')),
		'one more character in the title asks for a new picture'
	);
	const bytes = fs.readFileSync(file);
	const { width, height, digest: drawn } = readPicture(bytes);
	assert.deepEqual({ width, height }, { ...size }, 'the picture has its size');
	assert.ok(bytes.length <= maxBytes, `the picture weighs ${bytes.length} bytes`);
	assert.equal(drawn, digest, `${file} is older than its source: ${RENDER}`);
	assert.doesNotMatch(
		html.replace(/url\(data:[^)]*\)|src="data:[^"]*"/g, ''),
		/https?:|url\(|src=/,
		'the page reads nothing outside itself'
	);
	const { CARDS, FOOTER } = contentIn(language);
	const said = altText(language);
	for (const { name, promise, groups } of CARDS)
		for (const words of [
			...[name, promise],
			...groups.flatMap(({ title, features }) => [title, ...features.map(([, words]) => words)])
		])
			assert.ok(said.includes(words), `the alternative text says « ${words} »`);
	for (const words of [FOOTER.promise, ...FOOTER.systems, FOOTER.address])
		assert.ok(said.includes(words), `the alternative text says « ${words} »`);
}

(async () => {
	assert.deepEqual(LANGUAGES, siteLanguages(), 'a picture for each language of the site');
	assert.equal(PICTURE.language, DEFAULT_LANGUAGE);
	for (const picture of PICTURES) await checkPicture(picture);
	checkOnePlace();
	for (const { file, text } of pages())
		assert.equal(
			fs.readFileSync(file, 'utf8'),
			text,
			`${file} says other words than its picture: ${RENDER}`
		);
	assert.throws(() => withPicture('a readme without markers'), /needs the marker/);
	assert.throws(() => readPicture(Buffer.from('a text')), /not a PNG file/);
	console.log('[OK] Social preview: one picture, in one place, the one its source draws.');
})().catch((error) => {
	console.error(error.message);
	process.exit(1);
});
