// tools/test/mutation/tools/build/import-count-tables-sources.test.js

/**
 * ==============================================================================
 * MODULE: Count Table Sources Behaviour Tests
 * DESCRIPTION:
 * How the count table import reads its archives (zip, tar, bzip2, plain),
 * repairs mis-decoded sentences and counts each kind of source, with a refusal
 * for every malformed input.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import zlib from 'node:zlib';
import loader from './lib/tool-loader.cjs';
import Analysis from '../../../../codegen/codegen-layout-analysis-data-js.cjs';

const { loadTool, memoryFs } = loader;
const TOOL = 'import-count-tables.cjs';
const { exports: Import, out } = loadTool(TOOL);
const engine = Analysis.loadEngine();
const plain = (value) => JSON.parse(JSON.stringify(value));
const BOM = String.fromCharCode(0xfeff);

/** An engine that records the texts it is given, one chunk per call. */
function recorder() {
	const chunks = [];
	const worded = [];
	return {
		chunks,
		worded,
		ngramsFromText(chunk) {
			chunks.push(chunk);
			return { chars: { a: 1 }, bigrams: { ab: 2 }, trigrams: { abc: 3 } };
		},
		countWords(chunk, times, into) {
			worded.push([chunk, times]);
			into.word = (into.word || 0) + times;
		}
	};
}

/** The sentences a counting function hands to the engine, as lines. */
function linesOf(count, ...args) {
	const fake = recorder();
	count(...args, fake);
	assert.deepEqual(
		fake.worded,
		fake.chunks.map((chunk) => [chunk, 1])
	);
	return fake.chunks.join('\n').split('\n');
}

// ===========================
// ======= 1/ Archives =======
// ===========================

/** A zip archive of { name, data, method, extra, comment } members. */
function zipOf(entries, tail = '') {
	const locals = [];
	const centrals = [];
	let offset = 0;
	for (const { name, data, method = 0, extra = '', comment = '' } of entries) {
		const body = method === 8 ? zlib.deflateRawSync(Buffer.from(data)) : Buffer.from(data);
		const local = Buffer.alloc(30);
		local.writeUInt16LE(name.length, 26);
		local.writeUInt16LE(extra.length, 28);
		const central = Buffer.alloc(46);
		central.writeUInt32LE(0x02014b50, 0);
		central.writeUInt16LE(method, 10);
		central.writeUInt32LE(body.length, 20);
		central.writeUInt16LE(name.length, 28);
		central.writeUInt16LE(extra.length, 30);
		central.writeUInt16LE(comment.length, 32);
		central.writeUInt32LE(offset, 42);
		locals.push(local, Buffer.from(name + extra), body);
		centrals.push(central, Buffer.from(name + extra + comment));
		offset += 30 + name.length + extra.length + body.length;
	}
	const end = Buffer.alloc(22);
	end.writeUInt32LE(0x06054b50, 0);
	end.writeUInt16LE(entries.length, 10);
	end.writeUInt32LE(offset, 16);
	return Buffer.concat([...locals, ...centrals, end, Buffer.from(tail)]);
}

test('a zip member is found past extra fields and comments, stored or deflated', () => {
	const zip = zipOf(
		[
			{ name: 'a.txt', data: 'first PK\x05\x06 inside', extra: 'xx', comment: 'note' },
			{ name: 'b.txt', data: 'second'.repeat(30), method: 8, extra: 'yyy' },
			{ name: 'c.txt', data: 'third', method: 5 }
		],
		'archive comment'
	);
	assert.equal(Import.zipMember(zip, 'a.txt').toString(), 'first PK\x05\x06 inside');
	assert.equal(Import.zipMember(zip, 'b.txt').toString(), 'second'.repeat(30));
	assert.throws(() => Import.zipMember(zip, 'c.txt'), { message: 'c.txt uses zip method 5' });
	assert.throws(() => Import.zipMember(zip, 'd.txt'), { message: 'the archive has no d.txt' });
});

test('a file that is no zip, an empty one and a broken one are told apart', () => {
	assert.throws(() => Import.zipMember(Buffer.from('plain text'), 'a'), {
		message: 'not a zip archive'
	});
	assert.throws(() => Import.zipMember(zipOf([]), 'a'), { message: 'the archive has no a' });
	const broken = zipOf([{ name: 'a', data: 'x' }]);
	broken[32] ^= 1;
	assert.throws(() => Import.zipMember(broken, 'a'), {
		message: 'broken zip central directory'
	});
});

/** One tar entry: its header block and its padded data. */
function tarEntry(name, data = '', { type = '0', prefix = '', magic = 'ustar\0', size } = {}) {
	const header = Buffer.alloc(512);
	header.write(name, 0, 100);
	header.write(size ?? `${data.length.toString(8).padStart(11, '0')}\0`, 124, 12);
	header.write(type, 156, 1);
	header.write(magic, 257, 6);
	header.write(prefix, 345, 155);
	return Buffer.concat([
		header,
		Buffer.from(data),
		Buffer.alloc((512 - (data.length % 512)) % 512)
	]);
}
const tarText = (tar, name) => Import.tarMember(tar, name).toString();

test('a tar member is found by its whole name, whatever stands before it', () => {
	const long = `d/${'x'.repeat(110)}`;
	const full = 'n'.repeat(100);
	const tar = Buffer.concat([
		tarEntry('dir', '', { type: '5', size: '            ' }),
		tarEntry('exact', 'e'.repeat(512), { prefix: 'p' }),
		tarEntry('more', 'm'.repeat(513), { prefix: 'p/q', magic: 'ustar ' }),
		tarEntry('old', 'v7', { type: '\0', magic: '', prefix: 'ignored' }),
		tarEntry('././@LongLink', `${long}\0\0`, { type: 'L' }),
		tarEntry('cut name', 'long'),
		tarEntry('short', 'after a long one'),
		tarEntry(full, 'full'),
		tarEntry('empty', '')
	]);
	assert.equal(tarText(tar, 'p/exact'), 'e'.repeat(512));
	assert.equal(tarText(tar, 'p/q/more'), 'm'.repeat(513));
	assert.equal(tarText(tar, 'old'), 'v7');
	assert.equal(tarText(tar, long), 'long');
	assert.equal(tarText(tar, 'short'), 'after a long one');
	assert.equal(tarText(tar, full), 'full');
	assert.equal(tarText(tar, 'empty'), '', 'the last header ends the archive');
	for (const name of ['dir', 'exact', 'cut name', '././@LongLink', 'absent'])
		assert.throws(() => Import.tarMember(tar, name), { message: `the archive has no ${name}` });
});

test('a tar ends at its empty block or at a cut header', () => {
	const cut = tarEntry('cut', 'x').subarray(0, 200);
	assert.throws(() => Import.tarMember(Buffer.concat([tarEntry('a'), cut]), 'cut'), {
		message: 'the archive has no cut'
	});
	const ended = Buffer.concat([tarEntry('a'), Buffer.alloc(512), tarEntry('late', 'x')]);
	assert.throws(() => Import.tarMember(ended, 'late'), { message: 'the archive has no late' });
});

/** The tool whose bzip2 is a fake answering `result`. */
function withBzip2(result, files) {
	const calls = [];
	const tool = loadTool(TOOL, {
		stubs: {
			'node:fs': memoryFs(files),
			'node:child_process': {
				spawnSync(...call) {
					calls.push(call);
					return result;
				}
			}
		}
	});
	return { ...tool.exports, calls };
}

test('bzip2 unpacks its standard input, and its failure is told', () => {
	const good = withBzip2({ status: 0, stdout: Buffer.from('text') });
	const input = Buffer.from('packed');
	assert.equal(good.bunzip2(input).toString(), 'text');
	assert.deepEqual(good.calls, [['bzip2', ['-dc'], { input, maxBuffer: 1073741824 }]]);
	assert.throws(() => withBzip2({ status: 2, stderr: Buffer.from('bad data') }).bunzip2(input), {
		message: 'bzip2 failed: bad data'
	});
	assert.throws(() => withBzip2({ status: 0, error: new Error('ENOENT') }).bunzip2(input), {
		message: 'bzip2 failed: ENOENT'
	});
});

test('a source’s text comes from its member, its bzip2 file or the file itself', () => {
	const zip = zipOf([{ name: 'm', data: 'zipped é' }]);
	const files = {
		'/a.zip': zip,
		'/a.tar.gz': zlib.gzipSync(tarEntry('m', 'tarred')),
		'/a.bz2': 'packed',
		'/a.gz': 'not a tar é',
		'/a.zip.txt': 'plain'
	};
	const { memberText } = withBzip2({ status: 0, stdout: Buffer.from('unpacked é') }, files);
	const member = { output: 'o', member: 'm' };
	assert.equal(memberText(member, '/a.zip'), 'zipped é');
	assert.equal(memberText(member, '/a.tar.gz'), 'tarred');
	assert.equal(memberText({ output: 'o' }, '/a.bz2'), 'unpacked é');
	assert.equal(memberText({ output: 'o' }, '/a.gz'), 'not a tar é');
	assert.equal(memberText({ output: 'o' }, '/a.zip.txt'), 'plain');
	const refused = { message: 'o: a member is named for an archive, and only for one' };
	for (const archive of ['/a.zip', '/a.tar.gz'])
		assert.throws(() => memberText({ output: 'o' }, archive), refused);
	for (const file of ['/a.bz2', '/a.gz']) assert.throws(() => memberText(member, file), refused);
});

// ===============================
// ======= 2/ The mojibake =======
// ===============================

/** The characters CP1252 decodes these bytes to. */
const cp1252 = (...bytes) => new TextDecoder('windows-1252').decode(Uint8Array.from(bytes));
/** Whether a character's UTF-8, decoded as CP1252, is repaired. */
const repaired = (code) => {
	const char = String.fromCodePoint(code);
	const line = `a${cp1252(...Buffer.from(char))}\u00bbz`;
	const result = Import.repairMojibake(line);
	assert.ok(result === line || result === `a${char}\u00bbz`, `U+${code.toString(16)}`);
	return result !== line;
};

test('each byte CP1252 defines above 0x7f is read back', () => {
	const defined = [];
	for (let byte = 0x80; byte < 0xa0; byte++) {
		// « Ã » and that byte are the UTF-8 of U+00C0 and on.
		const char = cp1252(byte);
		if (char.charCodeAt(0) < 0xa0) {
			assert.equal(Import.repairMojibake(`\u00c3${char}`), `\u00c3${char}`);
			continue;
		}
		defined.push(byte);
		assert.equal(
			Import.repairMojibake(`\u00c3${char}`),
			String.fromCharCode(0xc0 + byte - 0x80),
			byte.toString(16)
		);
	}
	assert.equal(defined.length, 27);
	assert.equal(Import.repairMojibake('\u00c3\0'), '\u00c3\0', 'an undefined byte has no character');
});

test('only a character of the repaired blocks replaces its run', () => {
	const inside = [0x00c0, 0x0152, 0x02c0, 0x02c6, 0x1d00, 0x1d40, 0x2000, 0x2019, 0x2020];
	for (const code of [...inside, 0x203f, 0x2122, 0x2bc0, 0x2bda])
		assert.equal(repaired(code), true, `U+${code.toString(16)}`);
	const outside = [0x0180, 0x01d2, 0x0280, 0x0300, 0x07c0, 0x0400, 0x1cc0, 0x1dc0, 0x1fc0];
	for (const code of [...outside, 0x2c00, 0x4e00, 0x1f600])
		assert.equal(repaired(code), false, `U+${code.toString(16)}`);
});

test('a run without a CP1252-only byte, or cut short, stays as written', () => {
	for (const line of [
		'\u00c3\u00a9',
		'\u00c3\u00a0',
		'\u00c2\u00bb',
		'\u00e2\u20ac',
		'\u00e2\u20acx',
		'\u00c3',
		'\u20ac\u2122',
		'\u00bf\u20ac',
		'\u00ff\u20ac\u20ac\u20ac',
		'plain text'
	])
		assert.equal(Import.repairMojibake(line), line, JSON.stringify(line));
	assert.equal(
		Import.repairMojibake('l\u00e2\u20ac\u2122\u00c3\u20acge \u00e2\u20ac\u00a6'),
		'l\u2019\u00c0ge \u2026'
	);
	assert.equal(Import.repairMojibake(''), '');
});

// ===========================
// ======= 3/ The text =======
// ===========================

test('sentences are counted twenty thousand lines at a time, and the counts add up', () => {
	const sizes = (length) => {
		const fake = recorder();
		const counts = Import.sentenceCounts(
			Array.from({ length }, (_, i) => String(i)),
			fake
		);
		return [fake.chunks.map((chunk) => chunk.split('\n')), counts];
	};
	const [exact] = sizes(20000);
	assert.deepEqual([exact.length, exact[0].length], [1, 20000]);
	const [chunks, counts] = sizes(20001);
	assert.deepEqual([chunks.length, chunks[0].length, chunks[1]], [2, 20000, ['20000']]);
	assert.deepEqual(counts, {
		chars: { a: 2 },
		bigrams: { ab: 4 },
		trigrams: { abc: 6 },
		words: { word: 2 }
	});
	assert.deepEqual(sizes(0), [[], { chars: {}, bigrams: {}, trigrams: {}, words: {} }]);
});

test('counts add up by own keys', () => {
	const into = { a: 1 };
	Import.addCounts(into, { a: 2, constructor: 3 });
	Import.addCounts(into, { constructor: 4 });
	assert.deepEqual(into, { a: 3, constructor: 7 });
});

test('a Leipzig line loses its number and byte-order marks, and is repaired', () => {
	assert.deepEqual(
		linesOf(
			Import.leipzigCounts,
			`${BOM}12\tab 3\tc\n${BOM}7\td\u00e2\u20ac\u2122un\nx1\ty\nno number`
		),
		['ab 3\tc', 'd\u2019un', 'x1\ty', 'no number']
	);
});

test('a Tatoeba line is an id, a language and a sentence', () => {
	const sentences = (text) => linesOf(Import.tatoebaCounts, text);
	assert.deepEqual(sentences(`${BOM}1\tfra\tun\r\n\n23\tfra\tde\rux\n${BOM}4\tfra\t\n`), [
		'un',
		'de\rux',
		''
	]);
	const long = `x\t${'y'.repeat(100)}`;
	assert.throws(() => sentences(long), {
		message: `not a Tatoeba sentence line: ${JSON.stringify(long.slice(0, 80))}`
	});
	for (const line of ['1\tfra', '1\tfra\ta\tb', 'x1\tfra\ta', '1x\tfra\ta', '\tfra\ta', ' '])
		assert.throws(() => sentences(line), /^Error: not a Tatoeba sentence line: /, line);
});

test('a Taskmaster utterance is one line, and each part of a dialog is needed', () => {
	const utterances = (dialogs) => linesOf(Import.taskmasterCounts, JSON.stringify(dialogs));
	assert.deepEqual(
		utterances([
			{ utterances: [{ text: 'a  \r\n\n  b\nc  d' }, { text: '' }] },
			{ utterances: [] },
			{ utterances: [{ text: 'e' }] }
		]),
		['a b c  d', '', 'e']
	);
	assert.throws(() => utterances({}), { message: 'a Taskmaster file is an array of dialogs' });
	for (const dialog of [null, {}, { utterances: 'text' }])
		assert.throws(() => utterances([dialog]), {
			message: 'a Taskmaster dialog has no utterances'
		});
	for (const utterance of [null, {}, { text: 3 }])
		assert.throws(() => utterances([{ conversation_id: 'd1', utterances: [utterance] }]), {
			message: 'an utterance of d1 has no text'
		});
});

test('a CoMeRe post is one line of typed text', () => {
	const posts = (tei) => linesOf(Import.comereCounts, tei);
	assert.deepEqual(
		posts(
			[
				'<poster>no</poster><post>yes</post>',
				'<post xml:id="a" type="sms"><p> one\n\n  two </p>\n</post>',
				'<post><p> </p></post>',
				'<post>&amp;&lt;&gt;&quot;&apos;&#65;&#x42;&#x1F600;&#233;&amp;lt; & </post>',
				'<post>a<fs type="anonymisation">[_x_]</fs>b<fs \n type="anonymisation" \n>[_y]</fs>c</post>',
				'<post>[ok] <fs type="other">kept</fs> <distinct>:p</distinct></post>',
				`<post><fs a='<fs type="anonymisation">quoted</fs></post>`,
				'<post><fs type="anonymisation" n="1">more</fs></post>'
			].join('')
		),
		['yes', 'one two', '&<>"\'AB\u{1f600}é&lt; &', 'abc', '[ok] kept :p', 'quoted', 'more']
	);
});

test('a CoMeRe file without text, an unknown entity or a placeholder left is refused', () => {
	const count = (tei) => () => Import.comereCounts(tei, recorder());
	for (const tei of ['<TEI/>', '<post> </post>'])
		assert.throws(count(tei), { message: 'a CoMeRe TEI file without posts' });
	for (const name of ['nbsp', 'constructor'])
		assert.throws(count(`<post>a&${name};</post>`), { message: `unknown XML entity &${name};` });
	for (const left of ['[_forename_]', '[_ab]'])
		assert.throws(count(`<post>Salut ${left}</post>`), {
			message: `a CoMeRe anonymisation placeholder is left: "Salut ${left}"`
		});
});

// ============================
// ======= 4/ The lists =======
// ============================

/** The tables the word-list rule gives a list. */
const listed = (list) => ({
	...plain(Analysis.wordListCounts(list, 'o')),
	words: plain(Analysis.wordListWords(engine, list))
});

test('a word count list is counted by the word-list rule', () => {
	out.length = 0;
	const text = `${BOM}the\t30\r\n  \nof\t105\n${BOM}l'\t1\n`;
	const counts = plain(Import.wordCountCounts(text, { output: 'o' }, engine));
	assert.deepEqual(counts, listed("the 30\nof 105\nl' 1"));
	assert.deepEqual(counts.words, { the: 30, of: 105 });
	assert.deepEqual(out, ['import-count-tables: o: 3 words']);
});

test('a word count line is one word and one positive integer', () => {
	const count = (line) => () => Import.wordCountCounts(line, { output: 'o' }, engine);
	for (const line of [
		'the',
		'\t3',
		'a b\t3',
		'the\t3\t',
		'the\t0',
		'the\t03',
		'the\t3x',
		'the\tx3',
		'the\t3\r4',
		'the\t-3',
		'the\t'
	])
		assert.throws(count(line), {
			message: `not a « word<TAB>count » line: ${JSON.stringify(line)}`
		});
	const long = 'y'.repeat(100);
	assert.throws(count(long), {
		message: `not a « word<TAB>count » line: ${JSON.stringify(long.slice(0, 80))}`
	});
});

const LEXIQUE = { output: 'o', word_column: 'w', frequency_column: 'f', scale: 10 };

test('a Lexique form weighs the sum of its rows, rounded, without the multi-word ones', () => {
	out.length = 0;
	const rows = [
		`${BOM}w\tx\tf\r`,
		'le\t\t1.2\r',
		'  ',
		'le\t\t0.33',
		'ça va\t\t9',
		'à peu près\t\t9',
		'un\t\t0.05',
		'rare\t\t0.04',
		'nul\t\t0',
		`${BOM}de\t\t2`
	];
	const counts = plain(Import.lexiqueCounts(rows.join('\n'), LEXIQUE, engine));
	assert.deepEqual(counts, listed('le 15\nun 1\nde 20'));
	assert.deepEqual(counts.words, { le: 15, un: 1, de: 20 });
	assert.deepEqual(out, ['import-count-tables: o: 3 forms, 2 multi-word rows left out']);
	// The columns are found by name, in either order; a scale of one is one.
	const swapped = Import.lexiqueCounts('f\tw\n3\tle', { ...LEXIQUE, scale: 1 }, engine);
	assert.deepEqual(plain(swapped.words), { le: 3 });
});

test('a Lexique table without its columns, scale or values is refused', () => {
	const count = (text, more) => () => Import.lexiqueCounts(text, { ...LEXIQUE, ...more }, engine);
	for (const header of ['w', 'f', 'x\ty'])
		assert.throws(count(header), { message: 'the table has no w or f column' });
	for (const scale of [0, -1, 1.5, undefined])
		assert.throws(count('w\tf', { scale }), { message: 'scale must be a positive integer' });
	for (const [word, frequency] of [
		['', '1'],
		['le', 'x'],
		['le', '-1'],
		['le', 'Infinity']
	])
		assert.throws(count(`w\tf\ty\tz\n${word}\t${frequency}\ty\tz`), {
			message: `a row has no word or no frequency: ${JSON.stringify([word, frequency, 'y'])}`
		});
	assert.throws(count('w\tf\nle\t1\r2'), /a row has no word or no frequency/);
	assert.throws(count('w\rx\tf\nle\t1'), { message: 'the table has no w or f column' });
});

test('each kind of source is counted by its own rule', () => {
	assert.deepEqual(Import.KINDS, [
		'leipzig_sentences',
		'lexique_words',
		'google_books_1grams',
		'tatoeba_sentences',
		'taskmaster_dialogs',
		'comere_tei_posts',
		'word_counts'
	]);
	assert.deepEqual(Import.TEXT_KINDS, [
		'leipzig_sentences',
		'tatoeba_sentences',
		'taskmaster_dialogs',
		'comere_tei_posts'
	]);
	const words = {
		leipzig_sentences: ['1\tun mot', { un: 1, mot: 1 }],
		tatoeba_sentences: ['1\tfra\tdeux', { deux: 1 }],
		taskmaster_dialogs: ['[{"utterances":[{"text":"trois"}]}]', { trois: 1 }],
		comere_tei_posts: ['<post>quatre</post>', { quatre: 1 }],
		word_counts: ['cinq\t5', { cinq: 5 }],
		lexique_words: ['w\tf\nsix\t0.6', { six: 6 }]
	};
	for (const [kind, [text, expected]] of Object.entries(words)) {
		const files = { '/list.txt': text };
		const tool = loadTool(TOOL, {
			expose: ['archiveCounts'],
			stubs: { 'node:fs': memoryFs(files) }
		});
		const counts = tool.internals.archiveCounts({ ...LEXIQUE, kind }, '/list.txt', engine);
		assert.deepEqual(plain(counts.words), expected, kind);
	}
});
