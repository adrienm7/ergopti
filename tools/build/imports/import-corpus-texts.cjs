// tools/build/imports/import-corpus-texts.cjs

/**
 * ==============================================================================
 * MODULE: Corpus Text Import
 * DESCRIPTION:
 * Writes the Project Gutenberg and Wikisource texts of the corpus original folders
 * from the pinned sources of the corpus text_sources.json: an ebook between
 * its START and END markers, without the Project Gutenberg header, licence
 * footer or name; a Wikisource work as the paragraphs of its listed page
 * revisions. The layout analysis codegen counts them like any built-in text.
 * USAGE: node tools/build/imports/import-corpus-texts.cjs [--only <output>] [--archive-dir <dir>]
 *
 * FEATURES & RATIONALE:
 * 1. Pinned input: a download whose SHA-256 is not the pin's is refused before
 *    it is read; --archive-dir takes files already downloaded (pg<id>.txt),
 *    otherwise curl downloads them (the maintainer's tool, never run by CI,
 *    which has no network).
 * 2. One stripping rule (gutenbergText) for every book, the committed ones
 *    included: line ends become LF, blank lines around the text and a closing
 *    « End of (the) Project Gutenberg… » line go, trailing spaces go, and the
 *    indentation of each line is kept.
 * 3. The register (the corpus register.json) owns licences: a text is
 *    written only for an ebook or work the register already lists by its
 *    page URL.
 * 4. Wikisource works (wikisource_texts) are read page revision by page
 *    revision (action=parse&oldid, one request per WIKISOURCE_PAUSE_MS, as
 *    Wikimedia's API etiquette asks); --archive-dir takes the parse outputs
 *    already downloaded (<revid>.json). The parser's HTML carries render ids
 *    and follows MediaWiki's markup changes, so the pin is the SHA-256 of the
 *    text written: a text that differs from it is refused, never written.
 * 5. One extraction rule (wikisourceText): only the work's paragraphs (<p>)
 *    are kept, so the header and navigation templates, image captions and
 *    footnotes go; footnote calls, page-number anchors, soft hyphens and zero-width characters
 *    go; entities are decoded, runs of spaces and line breaks become one
 *    space, and non-breaking spaces stay, as French typography types them.
 * 6. A Wikisource work ships only under the maintainer's rule (2026-11-21,
 *    confirmed 2026-11-24): a public-domain work Project Gutenberg lacks,
 *    under CC BY-SA 4.0 with « Wikisource contributors » credited, its
 *    register note naming every page and revision read (wikisourceRefusal).
 *    The public-domain years are judged at the year the Gutenberg absence was
 *    checked, so a pass stays a pass as the cut-offs only move forward.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO_ROOT } = require('../../lib/paths.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { stripHtmlBlocks, stripTags } = require('../../lib/text/html-strip.cjs');

const CORPUS_DIR = repoPaths.abs('corpus');
const REGISTER_REL = repoPaths.rel('corpus.common', 'register.json');
const SOURCES_PATH = repoPaths.abs('corpus.common', 'text_sources.json');
const REGISTER_PATH = repoPaths.abs('corpus.common', 'register.json');
const START_MARKER = '*** START OF';
const END_MARKER = '*** END OF';
const CLOSING_LINE = /^End of (?:the )?Project Gutenberg/i;
// The pause between two Wikisource API requests: its servers answer HTTP 429
// to a client that asks faster.
const WIKISOURCE_PAUSE_MS = 1500;
const WIKISOURCE_WIKI = 'fr.wikisource.org';
// The named entities MediaWiki's parser writes in running text; it writes
// every other character as itself or as a numeric reference.
const NAMED_ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: '\u00a0' };
// Wikisource's page licence and credit, the register's spelling of both.
const WIKISOURCE_LICENCE = 'CC BY-SA 4.0';
const WIKISOURCE_CREDIT = 'Wikisource contributors';
// United States: a work published 95 years before a year's 1 January is in
// the public domain that year. European Union: 70 years after the end of the
// year the author died.
const US_TERM_YEARS = 95;
const EU_TERM_YEARS = 70;

/** Exits with a reason. */
function fail(message) {
	console.error(`import-corpus-texts: ${message}`);
	process.exit(1);
}

const sha256 = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

/** The value after --name, or undefined. */
function option(name) {
	const index = process.argv.indexOf(`--${name}`);
	if (index === -1) return undefined;
	const value = process.argv[index + 1];
	if (!value || value.startsWith('--')) fail(`--${name} needs a value`);
	return value;
}

/** The ebook page the register names, and the plain-text file it serves. */
const ebookPage = (id) => `https://www.gutenberg.org/ebooks/${id}`;
const ebookText = (id) => `https://www.gutenberg.org/cache/epub/${id}/pg${id}.txt`;

/**
 * The text of a Project Gutenberg ebook, without its header and footer.
 * @param {string} ebook - The plain-text ebook.
 * @returns {string} The work, LF line ends, one final newline.
 * @throws {Error} When a marker is missing or the text is empty.
 */
function gutenbergText(ebook) {
	const text = ebook.replace(/\r\n/g, '\n');
	const start = text.indexOf(START_MARKER);
	const end = text.indexOf(END_MARKER);
	if (start < 0 || end < start) throw new Error('the ebook has no START and END markers');
	const lines = text.slice(text.indexOf('\n', start) + 1, end).split('\n');
	while (lines.length > 0 && lines[0].trim() === '') lines.shift();
	while (
		lines.length > 0 &&
		(lines[lines.length - 1].trim() === '' || CLOSING_LINE.test(lines[lines.length - 1].trim()))
	)
		lines.pop();
	if (lines.length === 0) throw new Error('the ebook has no text between its markers');
	return `${lines.map((line) => line.trimEnd()).join('\n')}\n`;
}

/** The page URL the register names for a Wikisource work. */
const workPage = (work) =>
	`https://${WIKISOURCE_WIKI}/wiki/${encodeURIComponent(work.replace(/ /g, '_')).replace(/%2F/g, '/')}`;
/** The parse output of one page revision. */
const revisionParse = (revid) =>
	`https://${WIKISOURCE_WIKI}/w/api.php?action=parse&oldid=${revid}&prop=text&format=json&formatversion=2`;

/** Decodes the character references of HTML text. */
function decodeEntities(text) {
	return text.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (whole, name) => {
		if (name[0] !== '#') {
			if (!(name in NAMED_ENTITIES)) throw new Error(`unknown entity ${whole}`);
			return NAMED_ENTITIES[name];
		}
		const code =
			name[1] === 'x' || name[1] === 'X' ? parseInt(name.slice(2), 16) : Number(name.slice(1));
		return String.fromCodePoint(code);
	});
}

/**
 * Whether an element of a Wikisource paragraph shows no text of the work: a
 * footnote call or a hidden verse indent.
 * @param {string} name - Lower-case element name.
 * @param {string} tag - The element's start tag.
 * @returns {boolean}
 */
function notShown(name, tag) {
	return name === 'sup'
		? /\sclass="[^"]*\breference\b[^"]*"/.test(tag)
		: /visibility:\s*hidden/.test(tag);
}

/**
 * The paragraphs of a Wikisource page's parse output.
 * @param {string} html - The parser's HTML.
 * @returns {string[]} Each paragraph's text, on one line, empty ones left out.
 */
function wikisourceText(html) {
	const paragraphs = [];
	// Template styles sit inside paragraphs: their CSS is no text of the work.
	const body = stripHtmlBlocks(html, ['style', 'script']);
	for (const match of body.matchAll(/<p(?:\s[^>]*)?>([\s\S]*?)<\/p>/g)) {
		// Footnote calls are no text of the work, and verse indents are hidden
		// underscores (« ____ »), no text either.
		const shown = stripHtmlBlocks(match[1], notShown, { names: ['sup', 'span'] });
		const text = decodeEntities(stripTags(shown.replace(/<br\s*\/?>/g, ' ')))
			.replace(/[\u200b-\u200d\u00ad\ufeff]/g, '')
			.replace(/[ \t\r\n]+/g, ' ')
			.trim();
		if (text) paragraphs.push(text);
	}
	return paragraphs;
}

/** Waits, without a timer, between two requests to the same API. */
const pause = (ms) => Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);

/** The parse output of one revision: given in --archive-dir, else downloaded. */
function revisionHtml(revid, archiveDir, scratch) {
	const file = path.join(archiveDir || scratch, `${revid}.json`);
	if (!archiveDir) {
		pause(WIKISOURCE_PAUSE_MS);
		const run = spawnSync(
			'curl',
			[
				'-sSfL',
				'--retry',
				'6',
				'--retry-delay',
				'30',
				'-A',
				'corpus-import/1.0',
				'-o',
				file,
				revisionParse(revid)
			],
			{ encoding: 'utf8' }
		);
		if (run.error || run.status !== 0)
			throw new Error(`download of revision ${revid} failed: ${run.stderr}`);
	}
	const parse = JSON.parse(fs.readFileSync(file, 'utf8')).parse;
	if (!parse || parse.revid !== revid || typeof parse.text !== 'string')
		throw new Error(`${file} is not the parse output of revision ${revid}`);
	return parse.text;
}

/**
 * The text of a Wikisource work: its pages' paragraphs in the listed order,
 * one per line, checked against its pin.
 * @throws {Error} When a page has no paragraph or the text is not its pin.
 */
function wikisourceWork(source, archiveDir, scratch) {
	const lines = [];
	for (const page of source.pages) {
		const paragraphs = wikisourceText(revisionHtml(page.revid, archiveDir, scratch));
		if (paragraphs.length === 0) throw new Error(`${page.title} (${page.revid}) has no paragraph`);
		lines.push(...paragraphs);
	}
	const text = `${lines.join('\n')}\n`;
	if (sha256(Buffer.from(text, 'utf8')) !== source.sha256)
		throw new Error(`${source.output}: the text read is not its pin (SHA-256 differs)`);
	return text;
}

/** How the register note names one page read: its title, then its revision. */
const pageCitation = (page) => `${page.title} (revision ${page.revid})`;

/**
 * Why a Wikisource work may not ship, or '' when it may: the maintainer's rule
 * of feature 6, checked on its text_sources.json entry and register entry.
 * @param {object} source - Its wikisource_texts entry.
 * @param {object|undefined} entry - Its corpus register.json entry.
 * @returns {string} The first refusal, or ''.
 */
function wikisourceRefusal(source, entry) {
	if (!entry || entry.url !== workPage(source.work))
		return `${REGISTER_REL} must list it with url ${workPage(source.work)}`;
	if (entry.licence !== WIKISOURCE_LICENCE) return `its licence must be ${WIKISOURCE_LICENCE}`;
	if (!String(entry.attribution || '').includes(WIKISOURCE_CREDIT))
		return `its attribution must credit « ${WIKISOURCE_CREDIT} »`;
	if (!Array.isArray(source.pages) || source.pages.length === 0) return 'its pages are not listed';
	for (const page of source.pages) {
		if (typeof page.title !== 'string' || !page.title.startsWith(`${source.work}/`))
			return `${page.title} is not a page of ${source.work}`;
		if (!Number.isSafeInteger(page.revid) || page.revid <= 0) return `${page.title}: no revision`;
		if (!String(entry.note || '').includes(pageCitation(page)))
			return `its register note must name « ${pageCitation(page)} »`;
	}
	const absent = source.gutenberg_absent;
	const checked = /^(\d{4})-\d{2}-\d{2}$/.exec(absent?.checked_on || '');
	if (!checked || typeof absent.evidence !== 'string' || absent.evidence.trim() === '')
		return 'gutenberg_absent must record when (checked_on) and how (evidence) Project Gutenberg was found to lack it';
	const year = Number(checked[1]);
	const domain = source.public_domain || {};
	if (!Number.isSafeInteger(domain.published) || domain.published >= year - US_TERM_YEARS)
		return `public_domain.published must be before ${year - US_TERM_YEARS} (US term in ${year})`;
	if (!Number.isSafeInteger(domain.author_died) || domain.author_died >= year - EU_TERM_YEARS)
		return `public_domain.author_died must be before ${year - EU_TERM_YEARS} (EU term in ${year})`;
	return '';
}

/** The ebook of a source: given in --archive-dir, else downloaded; checked. */
function ebookOf(source, archiveDir, scratch) {
	const name = `pg${source.gutenberg_id}.txt`;
	const file = path.join(archiveDir || scratch, name);
	if (!archiveDir) {
		const run = spawnSync('curl', ['-sSfL', '-o', file, ebookText(source.gutenberg_id)], {
			encoding: 'utf8'
		});
		if (run.error || run.status !== 0)
			throw new Error(`download of ebook ${source.gutenberg_id} failed: ${run.stderr}`);
	}
	const bytes = fs.readFileSync(file);
	if (sha256(bytes) !== source.sha256)
		throw new Error(`${file} is not the pinned ebook ${source.gutenberg_id} (SHA-256 differs)`);
	return bytes.toString('utf8');
}

function main() {
	const sources = JSON.parse(fs.readFileSync(SOURCES_PATH, 'utf8'));
	if (
		sources.schema_version !== 1 ||
		!Array.isArray(sources.texts) ||
		!Array.isArray(sources.wikisource_texts)
	)
		fail('text_sources.json is refused');
	const register = JSON.parse(fs.readFileSync(REGISTER_PATH, 'utf8')).files;
	const only = option('only');
	const archiveDir = option('archive-dir');
	const listed = [...sources.texts, ...sources.wikisource_texts];
	if (only && !listed.some((source) => source.output === only))
		fail(`--only ${only}: text_sources.json lists no such output`);
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-corpus-texts-'));
	try {
		for (const source of sources.texts) {
			if (only && source.output !== only) continue;
			const entry = register[source.output];
			if (!entry || entry.url !== ebookPage(source.gutenberg_id))
				fail(
					`${source.output}: ${REGISTER_REL} must list it with url ${ebookPage(source.gutenberg_id)}`
				);
			const text = gutenbergText(ebookOf(source, archiveDir, scratch));
			const target = path.join(CORPUS_DIR, source.output);
			fs.mkdirSync(path.dirname(target), { recursive: true });
			fs.writeFileSync(target, text);
			console.log(`import-corpus-texts: wrote ${source.output} (${text.length} characters)`);
		}
		for (const source of sources.wikisource_texts) {
			if (only && source.output !== only) continue;
			const refusal = wikisourceRefusal(source, register[source.output]);
			if (refusal) fail(`${source.output}: ${refusal}`);
			const text = wikisourceWork(source, archiveDir, scratch);
			const target = path.join(CORPUS_DIR, source.output);
			fs.mkdirSync(path.dirname(target), { recursive: true });
			fs.writeFileSync(target, text);
			console.log(`import-corpus-texts: wrote ${source.output} (${text.length} characters)`);
		}
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}

if (require.main === module) main();

module.exports = {
	gutenbergText,
	ebookPage,
	ebookText,
	wikisourceText,
	workPage,
	revisionParse,
	pageCitation,
	wikisourceRefusal,
	WIKISOURCE_LICENCE,
	WIKISOURCE_CREDIT
};
