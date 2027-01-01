// tools/test/test-pdf-text.cjs

/**
 * ==============================================================================
 * MODULE: PDF Text Reader Gate
 * DESCRIPTION:
 * common/ui/layout_analysis/readers/pdf_text.js reads a PDF's text in the page so the
 * Comparer can analyse a layout on it. This gate holds it to the real PDFs
 * the repository already ships, two browser prints, and to a page written the
 * way Google Docs exports one.
 *
 * WHAT IS CHECKED:
 * 1. Chrome's Skia (Layout_Optim7.pdf), Firefox's cairo with the page in a
 *    Form XObject (Keyboard Layout Analyzers.pdf) and Google Docs (one text
 *    object per word, each glyph shown alone and no space written): words whole,
 *    separated by single spaces, lines kept, accents and ligatures read as letters.
 * 2. Refusals: a file that is not a PDF (file_unreadable), a locked PDF
 *    (pdf_encrypted) and one without text (pdf_no_text); a simple font
 *    without a character map reads its bytes.
 * ==============================================================================
 */

'use strict';

const { rel: repoRel } = require('#paths');

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const { REPO_ROOT, shared } = require('../lib/paths.cjs');

const context = vm.createContext({ Blob, Response, DecompressionStream });
vm.runInContext(
	`${fs.readFileSync(shared('ui', 'layout_analysis', 'readers', 'pdf_text.js'), 'utf8')}\nthis.PDF = LAYOUT_ANALYSIS_PDF;`,
	context
);
const PDF = context.PDF;
const DOCUMENTS = path.join(REPO_ROOT, repoRel('site_documents'));

/** The text the reader gives for a file's bytes. */
const read = (bytes) =>
	PDF.read(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.length));
/** The code a read is refused with. */
const refusal = (bytes) =>
	read(bytes).then(
		() => null,
		(error) => error.code
	);

/**
 * A page as Google Docs' renderer writes one: a font with a character map and
 * widths, a text object per word placed by its matrix, each glyph shown alone
 * after a move of the last one's width, and no space anywhere.
 * @param {string[]} lines - Their characters are all given the same width.
 * @returns {Buffer}
 */
function googleDocsPage(lines) {
	const SIZE = 14.666667;
	const WIDTH = 500;
	const LINE = 20;
	const step = (SIZE * WIDTH) / 1000;
	const characters = [...new Set(lines.join('').replaceAll(' ', ''))];
	const hex = (number) => number.toString(16).toUpperCase().padStart(4, '0');
	const code = (character) => hex(characters.indexOf(character) + 0x24);
	const words = lines.flatMap((line, row) =>
		[...line.matchAll(/\S+/g)].map(({ 0: word, index }) =>
			[
				`BT\n/F4 ${SIZE} Tf\n1 0 0 -1 ${index * step} ${row * LINE} Tm`,
				...[...word].map(
					(character, at) => `${at ? `${step} 0` : '0 -15.6764326'} Td <${code(character)}> Tj`
				),
				'ET'
			].join('\n')
		)
	);
	const map = [
		'1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange',
		`${characters.length} beginbfchar`,
		...characters.map((character) => `<${code(character)}> <${hex(character.codePointAt(0))}>`),
		'endbfchar'
	].join('\n');
	const stream = (text) => `<< /Length ${text.length} >>\nstream\n${text}\nendstream`;
	const objects = [
		'<< /Type /Pages /Kids [2 0 R] /Count 1 >>',
		'<< /Type /Page /Parent 1 0 R /Resources << /Font << /F4 4 0 R >> >> /Contents 3 0 R >>',
		stream(`1 0 0 -1 0 842 cm\nq\n.75 0 0 .75 63.36 43.2 cm\n${words.join('\n')}\nQ`),
		'<< /Type /Font /Subtype /Type0 /Encoding /Identity-H /DescendantFonts [5 0 R] /ToUnicode 6 0 R >>',
		`<< /Type /Font /Subtype /CIDFontType2 /CIDToGIDMap /Identity /DW ${WIDTH} >>`,
		stream(map)
	];
	const body = objects.map((object, at) => `${at + 1} 0 obj\n${object}\nendobj`).join('\n');
	return Buffer.from(`%PDF-1.4\n${body}\n%%EOF`, 'latin1');
}

(async () => {
	// 1/ Browser prints and a page as Google Docs exports it.
	const skia = await read(fs.readFileSync(path.join(DOCUMENTS, 'archives', 'Layout_Optim7.pdf')));
	for (const line of [
		'Notes sur Optim7',
		'Exposants en AltGr E, Indices en AltGr I, Tréma en AltGr T.',
		'Le confort dépend du clavier : une touche facile sur un clavier à touches alignées peut'
	])
		assert.ok(skia.split('\n').includes(line), `Skia: the line « ${line} »`);
	const cairo = await read(
		fs.readFileSync(
			path.join(
				REPO_ROOT,
				repoRel('analyzer'),
				'docs',
				'layout-analysers',
				'benchmarks',
				'Keyboard Layout Analyzers.pdf'
			)
		)
	);
	assert.ok(
		cairo.includes('AdNW Andreas Wettstein 2009 AdNW Command line'),
		'cairo: the text inside its Form XObject'
	);
	assert.equal(
		await read(
			googleDocsPage(['Each word is placed alone,', 'o\ufb04ine or in a \ufb01le déjà read.'])
		),
		'Each word is placed alone,\noffline or in a file déjà read.',
		'Google Docs: words whole and spaced, lines kept, ligatures as letters'
	);

	// 2/ Refusals, and a simple font without a character map.
	assert.equal(await refusal(Buffer.from('hello')), 'file_unreadable');
	const minimal = (extra, content) =>
		Buffer.from(
			[
				'%PDF-1.4',
				'1 0 obj << /Type /Pages /Kids [2 0 R] /Count 1 >> endobj',
				'2 0 obj << /Type /Page /Parent 1 0 R /Contents 3 0 R >> endobj',
				`3 0 obj << /Length ${content.length} >>`,
				'stream',
				content,
				'endstream',
				'endobj',
				// The reader finds the page tree by its type, not through the trailer.
				`trailer << ${extra} >>`,
				'%%EOF'
			].join('\n'),
			'latin1'
		);
	assert.equal(await refusal(minimal('/Encrypt 5 0 R', 'BT (secret) Tj ET')), 'pdf_encrypted');
	assert.equal(await refusal(minimal('', '0 0 10 10 re f')), 'pdf_no_text');
	assert.equal(
		await read(minimal('', 'BT (plain caf\\351) Tj ET')),
		'plain café',
		'a simple font reads its bytes as Windows-1252'
	);

	console.log('[OK] PDF text: Skia and cairo prints and a Google Docs page read, three refusals');
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
