// tools/test/test-corpus-office-files.cjs

/**
 * ==============================================================================
 * MODULE: Corpus Office Files Test
 * DESCRIPTION:
 * Reads a written .docx and a written .odt end to end through
 * static/ergopti_plus/_shared/ui/layout_analysis/corpus_files.js, the module
 * the Comparer and the editor's analysis panel pick a file with: a real
 * archive on disk, the page's reader, the paragraphs of the office XML part.
 *
 * ROOT CAUSE ENCODED: the reader sliced an entry of the central directory on
 * its UNCOMPRESSED size (offset + 20) instead of its compressed one (offset +
 * 24). A part stored without compression was unaffected, so the tests passed,
 * but a real .docx or .odt - whose part is always deflated, and whose
 * uncompressed size is larger than the bytes the archive holds - could never
 * be read: the slice ran past the entry and inflating it failed. This gate
 * writes both formats as Word and LibreOffice do, with a deflated part whose
 * two sizes differ, so the two offsets cannot be swapped again unnoticed.
 *
 * FEATURES & RATIONALE:
 * 1. A real archive on disk, built here (local headers, a central directory
 *    with an extra field, an end of central directory record with a comment),
 *    never a hand-carved buffer the reader is told to trust.
 * 2. The two sizes are asserted to differ before the read, so a fixture edit
 *    that happened to hide the bug fails loudly instead of passing quietly.
 * 3. The reader runs as the page loads it - a classic script that defines the
 *    global LAYOUT_ANALYSIS_FILES - with only a DOMParser and the document a
 *    page has: what is checked is the text a user gets back, not an internal.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const zlib = require('node:zlib');
const { REPO_ROOT } = require('../lib/paths.cjs');

const SOURCE = path.join(
	REPO_ROOT,
	'static',
	'ergopti_plus',
	'_shared',
	'ui',
	'layout_analysis',
	'corpus_files.js'
);
const LOCAL_SIGNATURE = 0x04034b50;
const CENTRAL_SIGNATURE = 0x02014b50;
const EOCD_SIGNATURE = 0x06054b50;
const STORED = 0;
const DEFLATED = 8;
const UTF8_NAMES = 0x0800;
// A field an archiving tool writes and a reader must skip: nothing may pass by
// assuming a local header is its name followed by its data.
const EXTRA = Buffer.from([0x55, 0x54, 0x05, 0x00, 0x01, 0x00, 0x00, 0x00]);
const DOCX_PARAGRAPHS = [
	'Le Comparer lit un document Word,',
	'puis le deuxième paragraphe, accents compris : éàü.',
	'Un dernier paragraphe.'
];
const ODT_PARAGRAPHS = ['Titre du document', 'Un paragraphe écrit dans LibreOffice.'];
let checks = 0;

/**
 * An XML tree as the page's DOMParser builds the part the reader reads: a
 * prefixed name keeps its local part, text gathers into its element.
 * @param {string} markup - An office XML part.
 * @returns {{getElementsByTagName: function(string): object[], documentElement: object}}
 */
function parseXml(markup) {
	let at = 0;
	const malformed = () => {
		throw new Error(`malformed XML at ${at}: ${markup.slice(at, at + 40)}`);
	};
	const skip = () => {
		const closing = { '<!--': '-->', '<?': '?>', '<![CDATA[': ']]>' };
		for (;;) {
			const found = markup.slice(at).search(/<!--|<\?|<!\[CDATA\[|<[a-zA-Z]/);
			if (found < 0) return;
			at += found;
			const opener = Object.keys(closing).find((token) => markup.startsWith(token, at));
			if (!opener) return;
			const end = markup.indexOf(closing[opener], at);
			if (end < 0) malformed();
			at = end + closing[opener].length;
		}
	};
	const element = () => {
		skip();
		const end = markup.startsWith('<', at) ? markup.indexOf('>', at) : -1;
		if (end < 0) malformed();
		const tag = markup.slice(at + 1, end);
		at = end + 1;
		const name = tag.replace(/\/$/, '').split(/\s/)[0];
		const node = { localName: name.slice(name.indexOf(':') + 1), texts: [], children: [] };
		if (tag.endsWith('/')) return node;
		const closing = `</${name}>`;
		for (;;) {
			if (markup.startsWith(closing, at)) {
				at += closing.length;
				return node;
			}
			if (at >= markup.length) malformed();
			if (markup[at] === '<') node.children.push(element());
			else {
				const next = markup.indexOf('<', at);
				if (next < 0) malformed();
				node.texts.push(markup.slice(at, next));
				at = next;
			}
		}
	};
	const root = element();
	skip();
	if (at !== markup.length) malformed();
	const text = (node) => node.texts.join('') + node.children.map(text).join('');
	const withText = (node) => {
		Object.defineProperty(node, 'textContent', { get: () => text(node) });
		for (const child of node.children) withText(child);
	};
	withText(root);
	return { documentElement: root, getElementsByTagName: () => [] };
}

/**
 * A ZIP archive whose entries are stored or deflated, with the extra field and
 * the archive comment the formats really write.
 * @param {Array<{name: string, text: string, stored?: boolean}>} entries
 * @param {string} comment - The archive comment.
 * @returns {Buffer} The archive.
 */
function zipArchive(entries, comment) {
	const locals = [];
	const centrals = [];
	let offset = 0;
	for (const entry of entries) {
		const name = Buffer.from(entry.name, 'utf8');
		const raw = Buffer.from(entry.text, 'utf8');
		const method = entry.stored ? STORED : DEFLATED;
		const data = entry.stored ? raw : zlib.deflateRawSync(raw);
		const crc = zlib.crc32(raw);
		const local = Buffer.alloc(30);
		local.writeUInt32LE(LOCAL_SIGNATURE, 0);
		local.writeUInt16LE(20, 4);
		local.writeUInt16LE(UTF8_NAMES, 6);
		local.writeUInt16LE(method, 8);
		local.writeUInt32LE(0, 10);
		local.writeUInt32LE(crc, 14);
		local.writeUInt32LE(data.length, 18);
		local.writeUInt32LE(raw.length, 22);
		local.writeUInt16LE(name.length, 26);
		local.writeUInt16LE(EXTRA.length, 28);
		locals.push(local, name, EXTRA, data);
		const central = Buffer.alloc(46);
		central.writeUInt32LE(CENTRAL_SIGNATURE, 0);
		central.writeUInt16LE(20, 4);
		central.writeUInt16LE(20, 6);
		central.writeUInt16LE(UTF8_NAMES, 8);
		central.writeUInt16LE(method, 10);
		central.writeUInt32LE(0, 12);
		central.writeUInt32LE(crc, 16);
		central.writeUInt32LE(data.length, 20);
		central.writeUInt32LE(raw.length, 24);
		central.writeUInt16LE(name.length, 28);
		central.writeUInt16LE(EXTRA.length, 30);
		central.writeUInt16LE(0, 32);
		central.writeUInt16LE(0, 34);
		central.writeUInt16LE(0, 36);
		central.writeUInt32LE(0, 38);
		central.writeUInt32LE(offset, 42);
		centrals.push(central, name, EXTRA);
		offset += local.length + name.length + EXTRA.length + data.length;
		entry.archived = data.length;
		entry.plain = raw.length;
	}
	const directory = Buffer.concat(centrals);
	const trailer = Buffer.from(comment, 'utf8');
	const eocd = Buffer.alloc(22);
	eocd.writeUInt32LE(EOCD_SIGNATURE, 0);
	eocd.writeUInt16LE(entries.length, 8);
	eocd.writeUInt16LE(entries.length, 10);
	eocd.writeUInt32LE(directory.length, 12);
	eocd.writeUInt32LE(offset, 16);
	eocd.writeUInt16LE(trailer.length, 20);
	return Buffer.concat([...locals, directory, eocd, trailer]);
}

/** A paragraph of a Word document, the way Word writes it. */
function wordParagraph(text) {
	return `<w:p><w:pPr><w:spacing w:after="160"/></w:pPr><w:r><w:t xml:space="preserve">${text}</w:t></w:r></w:p>`;
}

/** The part the reader reads of one written archive, and its bytes. */
function officeFile(file, entries) {
	const archive = zipArchive(entries, 'ergopti office gate');
	const written = path.join(directory, file);
	fs.writeFileSync(written, archive);
	assert.deepEqual(fs.readFileSync(written), archive, `${file} keeps its bytes on disk`);
	const part = entries.find(
		(entry) => entry.name === 'word/document.xml' || entry.name === 'content.xml'
	);
	// The regression's precondition: the part is deflated, so the two sizes the
	// central directory records differ.
	assert.equal(part.stored, undefined, `${file}: its text part is deflated`);
	assert(
		part.archived < part.plain,
		`${file}: the part is compressed (${part.archived} of ${part.plain} bytes)`
	);
	return new File([archive], file);
}

/** The module as the page loads it: a classic script whose global the page reads. */
function loadReader() {
	const source = fs.readFileSync(SOURCE, 'utf8');
	const previous = globalThis.document;
	globalThis.document = {
		currentScript: { src: 'https://ergopti.test/ui/layout_analysis/corpus_files.js' }
	};
	try {
		return new Function('DOMParser', `${source}\nreturn LAYOUT_ANALYSIS_FILES;`)(
			class {
				parseFromString(markup) {
					return parseXml(markup);
				}
			}
		);
	} finally {
		if (previous === undefined) delete globalThis.document;
		else globalThis.document = previous;
	}
}

const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-office-files-'));
let word;
let open;
try {
	word = officeFile('compte-rendu.docx', [
		{ name: '[Content_Types].xml', text: '<?xml version="1.0"?><Types/>', stored: true },
		{
			name: 'word/document.xml',
			text: [
				'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
				'<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>',
				...DOCX_PARAGRAPHS.map(wordParagraph),
				'<w:sectPr><w:pgSz w:w="11906" w:h="16838"/></w:sectPr>',
				'</w:body></w:document>'
			].join('\r\n')
		},
		{ name: 'word/styles.xml', text: '<?xml version="1.0"?><w:styles/>' }
	]);
	open = officeFile('notes.odt', [
		{ name: 'mimetype', text: 'application/vnd.oasis.opendocument.text', stored: true },
		{
			name: 'content.xml',
			text: [
				'<?xml version="1.0" encoding="UTF-8"?>',
				'<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"><office:body><office:text>',
				`<text:h text:outline-level="1">${ODT_PARAGRAPHS[0]}</text:h>`,
				`<text:p text:style-name="Standard">${ODT_PARAGRAPHS[1]}</text:p>`,
				'</office:text></office:body></office:document-content>'
			].join('\n')
		},
		{ name: 'META-INF/manifest.xml', text: '<?xml version="1.0"?><manifest/>' }
	]);
	checks++;
} finally {
	// The reader is given the files before the directory goes.
	fs.rmSync(directory, { recursive: true, force: true });
}
assert.equal(fs.existsSync(directory), false, 'the written archives are cleaned up');

async function main() {
	const reader = loadReader();
	assert.deepEqual(
		[...reader.FILE_EXTENSIONS],
		['txt', 'md', 'csv', 'tsv', 'json', 'tex', 'html', 'htm', 'docx', 'odt', 'pdf'],
		'the file pickers accept both office formats'
	);
	assert.equal(
		await reader.readText(word),
		DOCX_PARAGRAPHS.join('\n'),
		'the Word document reads as its paragraphs'
	);
	checks++;
	assert.equal(
		await reader.readText(open),
		ODT_PARAGRAPHS.join('\n'),
		'the OpenDocument text reads as its heading and paragraph'
	);
	checks++;
	// A part the archive lacks is refused with the page's own code, never read
	// from whatever bytes follow the last entry.
	const withoutPart = zipArchive(
		[{ name: 'word/styles.xml', text: '<?xml version="1.0"?><w:styles/>' }],
		''
	);
	await assert.rejects(
		reader.readText(new File([withoutPart], 'sans-texte.docx')),
		(error) => error.code === 'file_unreadable',
		'a Word document without its text part is refused'
	);
	checks++;
	console.log(
		`[OK] corpus office files: ${checks} checks (a written .docx and .odt read end to end, a deflated part whose two sizes differ, a missing part refused)`
	);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
