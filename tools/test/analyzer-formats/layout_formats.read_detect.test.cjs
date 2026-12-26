// tools/test/analyzer-formats/layout_formats.read_detect.test.cjs

/**
 * ==============================================================================
 * MODULE: Recognising a Layout
 * DESCRIPTION:
 * How a file or a pasted text is routed to its reader, and the refusals.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const F = load('layout_formats.js', 'LAYOUT_FORMATS');
const { parse: parseToml } = require('smol-toml');

const SIGNATURE = 'KbdEdit export file';

/** A .kbe: its header, then `rest` bytes, starting `offset` bytes into its buffer. */
function kbe({ version = 7, rest = 4, declared = rest, offset = 3, size } = {}) {
	const length = size ?? 2 + SIGNATURE.length + 10 + rest;
	const bytes = new Uint8Array(new ArrayBuffer(offset + length), offset, length);
	bytes.set([SIGNATURE.length, 0, ...Buffer.from(SIGNATURE)].slice(0, length));
	if (length >= 2 + SIGNATURE.length + 10) {
		const view = new DataView(bytes.buffer, offset);
		view.setUint32(2 + SIGNATURE.length, version, true);
		view.setUint16(2 + SIGNATURE.length + 8, declared, true);
	}
	return bytes;
}
const KBE_TEXT = `\u0013\u0000${SIGNATURE}xx`;

const bytes = (...parts) => Uint8Array.from(parts.flat());
const utf16 = (text, big) => {
	const le = Buffer.from(text, 'utf16le');
	return [...(big ? le.swap16() : le)];
};

// A composer and an engine of the real modules' shape, recording what they got.
const calls = [];
const tools = (extra) => ({
	parseToml,
	scancodes: { 10: 'KeyQ' },
	table: { table: true },
	composer: {
		parseSource(id, text, convention, table) {
			calls.push({ id, convention, table });
			if (text.includes('broken')) throw Object.assign(new Error('bad action'), { code: 'c_bad' });
			if (text.includes('crash')) throw new Error('boom');
			return { id, name: text.includes('named') ? 'Named' : '' };
		}
	},
	analysis: {
		layoutFromComposerSource(source, codes) {
			calls[calls.length - 1].codes = codes;
			return {
				id: source.id,
				rows: { KeyQ: ['k', null, null, null] },
				dead: { d: {} },
				command: { KeyQ: 'c' }
			};
		}
	},
	...extra
});

const KLC = 'KBD x "K"\nSHIFTSTATE\n0\nLAYOUT\n10 Q 0 q';
const XKB = 'xkb_symbols  "b" {\n key <AD01> { [ q ] };\n};';
const TOML = 'name = "T"\nbase = """\n```\n```\n"""\n';
const GENKEY = 'G\nq w\na s\nz x\n0 1\n0 1\n0 1';
const CMINI = '{"keys":{"q":{"row":0,"col":0}}}';
const KLA = '{"keyboardType":"standard","keys":[{"primary":113,"keyboardKey":16}]}';

const thirtyThree = 'abcdefghijklmnopqrstuvwxyz0123456';

const paste = (text) => F.readText(text, tools());

// ====================================
// ======= 1/ Keylayout ===============
// ====================================

/** .keylayout files and their refusals. */
function keylayoutRoute() {
	// .keylayout: by its extension or its content, in the convention asked.
	const layout = F.read('a.b.KEYLAYOUT', 'named', tools());
	assert.equal(layout.format, 'keylayout');
	assert.equal(layout.layout.name, 'Named');
	assert.equal(layout.layout.id, 'a_b');
	assert.deepStrictEqual(layout.layout.rows, { KeyQ: ['k', null, null, null] });
	assert.deepStrictEqual(layout.layout.dead, { d: {} });
	assert.deepStrictEqual(layout.layout.command, { KeyQ: 'c' });
	assert.equal(calls[0].convention, 'iso');
	assert.deepStrictEqual(calls[0].table, { table: true });
	const codes = calls[0].codes;
	assert.equal(new Set(codes).size, codes.length, 'each physical key is asked once');
	for (const code of ['KeyQ', 'Backquote', 'IntlRo', 'Space'])
		assert.ok(codes.includes(code), code);
	const bare = F.read('My.layout.bin', '<keyboard\tid="1">', tools({ convention: 'ansi' }));
	assert.equal(bare.format, 'keylayout');
	assert.equal(bare.layout.name, 'My.layout');
	assert.equal(calls[1].convention, 'ansi');
	for (const missing of ['composer', 'table', 'analysis'])
		assert.throws(() => F.read('x.keylayout', '', tools({ [missing]: undefined })), {
			code: 'format_unknown',
			detail: 'keylayout'
		});
	assert.throws(() => F.read('x.keylayout', 'broken', tools()), {
		code: 'format_invalid',
		detail: 'c_bad bad action'
	});
	assert.throws(() => F.read('x.keylayout', 'crash', tools()), {
		code: 'format_invalid',
		detail: 'keylayout boom'
	});
}

// ====================================
// ======= 2/ Routes ==================
// ====================================

/** Which reader each file reaches, and the empty layout. */
function readerRoutes() {
	// Each file goes to its reader, by extension or content.
	const routes = [
		['x.KLC', `// c\n${KLC}`, 'klc'],
		['x.bin', `; head\n${KLC}`, 'klc'],
		['x.bin', XKB, 'xkb'],
		['x.toml', TOML.replace('```\n```', 'q'), null],
		['x.JSON', `  ${KLA}`, 'kla'],
		['x.dof', CMINI, 'cmini'],
		['x.bin', ` \n ${CMINI}`, 'cmini'],
		['x.json', '{"board":"ortho","layers":{"main":["a"]}}', 'dof'],
		['noext', GENKEY, 'genkey'],
		['x.txt', GENKEY, 'genkey'],
		['x.txt', 'qw\nas', 'rows'],
		['x.kb', GENKEY, 'rows']
	];
	for (const [name, text, format] of routes)
		if (format) assert.equal(F.read(name, text, tools()).format, format, `${name} ${format}`);
	assert.equal(F.read('My.cm.json', CMINI, tools()).layout.name, 'My.cm');
	assert.equal(F.read('My.r.txt', 'qw', tools()).layout.name, 'My.r');
	const seen = [];
	const stubToml = (text) => {
		seen.push(text);
		throw new Error('stop');
	};
	for (const name of ['x.toml', 'x.yaml']) {
		assert.throws(() => F.read(name, 'a: 1', tools({ parseToml: stubToml })), {
			code: 'format_syntax'
		});
		assert.throws(() => F.read(name, 'a', tools({ parseToml: undefined })), {
			code: 'format_unknown',
			detail: name
		});
	}
	assert.equal(seen.length, 2);
	for (const [name, text] of [
		['x.bin', 'x {"keys":[]}'],
		['noext', 'just words'],
		['x.pdf', 'qw'],
		['x.bin', ' KBD x'],
		['x.bin', GENKEY]
	])
		assert.throws(() => F.read(name, text, tools()), { code: 'format_unknown', detail: name });
	for (const text of ['null', '3'])
		assert.throws(() => F.read('x.json', text, tools()), {
			code: 'format_invalid',
			detail: 'json'
		});

	// A layout typing nothing but the space bar is refused; a Shift alone types.
	assert.throws(() => F.read('x.txt', '~ ~', tools()), {
		code: 'format_invalid',
		detail: 'no key'
	});
	const shiftOnly = '{"board":"ortho","layers":{"main":["~"],"shift":["A"]}}';
	assert.equal(F.read('x.dof', shiftOnly, tools()).format, 'dof');
}

// ====================================
// ======= 3/ KbdEdit =================
// ====================================

/** KbdEdit files, recognised and refused. */
function kbdEdit() {
	// KbdEdit: recognised by name or header, then refused; a damaged header says so.
	const refused = (run, code, detail) => assert.throws(run, { code, detail }, detail);
	refused(() => F.fromKbe(kbe()), 'format_kbe_encrypted', 'kbe version 7');
	refused(() => F.fromKbe(kbe({ rest: 0 })), 'format_kbe_encrypted', 'kbe version 7');
	refused(() => F.fromKbe(kbe({ rest: 300 })), 'format_kbe_encrypted', 'kbe version 7');
	refused(() => F.fromKbe(kbe({ declared: 3 })), 'format_invalid', 'kbe length');
	refused(() => F.fromKbe(kbe({ size: 30 })), 'format_invalid', 'kbe header');
	refused(() => F.fromKbe(KBE_TEXT), 'format_kbe_encrypted', 'kbe');
	refused(() => F.fromKbe('{}'), 'format_invalid', 'kbe signature');
	refused(() => F.fromKbe(bytes([1, 2, 3])), 'format_invalid', 'kbe signature');
	refused(() => F.read('x.kbe', 'abc', tools()), 'format_invalid', 'kbe signature');
	refused(() => F.read('x.json', KBE_TEXT, tools()), 'format_kbe_encrypted', 'kbe');
	refused(() => F.readBytes('A.KBE', bytes([1]), tools()), 'format_invalid', 'kbe signature');
	refused(() => F.readBytes('a.txt', kbe(), tools()), 'format_kbe_encrypted', 'kbe version 7');
	const notLast = F.readBytes('a.kbe.txt', bytes([...Buffer.from('qw')]), tools());
	assert.equal(notLast.format, 'rows');
}

// ====================================
// ======= 4/ Bytes ===================
// ====================================

/** The text a file's bytes hold. */
function byteDecoding() {
	// A file's bytes: UTF-16 by its mark, else UTF-8, without any mark.
	const mark = [0xef, 0xbb, 0xbf];
	for (const [given, text] of [
		[bytes([0xff, 0xfe], utf16('é1')), 'é1'],
		[bytes([0xfe, 0xff], utf16('é1', true)), 'é1'],
		[bytes([0xff, 0xfe, 0xff, 0xfe], utf16('a')), 'a'],
		[bytes([0xfe, 0xff, 0xfe, 0xff], utf16('a', true)), 'a'],
		[bytes(mark, mark, [0x61]), 'a'],
		[bytes([0x61, 0xef, 0xbb, 0xbf]), 'a\ufeff'],
		[bytes([0xff, 0x41]), '\ufffdA'],
		[bytes([0x41, 0xfe]), 'A\ufffd'],
		[bytes([0xfe, 0x41]), '\ufffdA'],
		[bytes([0x41, 0xff]), 'A\ufffd']
	])
		assert.equal(F.decode(given), text, String(given));
}

// ====================================
// ======= 5/ Detection ===============
// ====================================

/** The format a pasted text is named. */
function pasteDetection() {
	// A pasted text is named from its content alone.
	const detections = [
		['', null],
		[' \ufeff ', null],
		[` ${KBE_TEXT}`, 'kbe'],
		['x\n  format="ergopti-layout"', 'ergopti'],
		['format   =   "ergopti-layout"', 'ergopti'],
		['# format = "ergopti-layout"', null],
		['<keyboard\nid="1">', 'keylayout'],
		[`; head\n${KLC}`, 'klc'],
		['xKBD y', null],
		['KB\ufeffD y', null],
		[XKB, 'xkb'],
		['{ broken', 'kla'],
		['{"keys":[]}', 'kla'],
		['{"keymap":{}}', 'kalamine_json'],
		['{"layers":{}}', 'dof'],
		['{"keys":{}}', 'cmini'],
		['{"other":1}', null],
		['see ?layout=abc', 'cyanophage'],
		[GENKEY, 'genkey'],
		['name="x"', 'kalamine_toml'],
		['a\n  base   = 1', 'kalamine_toml'],
		['full=1', 'kalamine_toml'],
		['altgr =1', 'kalamine_toml'],
		['geometry = "iso"', 'kalamine_toml'],
		['my name = x', null],
		[thirtyThree, 'cyanophage'],
		[Array.from(thirtyThree).join(' '), 'cyanophage'],
		['abcdefghijklmnopqrstuvwxyz0123', 'rows'],
		['a b c d e f g h i j', 'rows'],
		['  a  b c d e f g h i  ', null],
		['a\nb', 'rows'],
		['a\n\n  \nb\n\nc\nd', 'rows'],
		['a\r\nb\r\nc\r\nd\r\ne', null]
	];
	for (const [text, format] of detections)
		assert.equal(F.detect(text), format, JSON.stringify(text));
}

// ====================================
// ======= 6/ Pasting =================
// ====================================

/** How a pasted text is read. */
function pasteReading() {
	// A pasted text is read by the reader of what it was named.
	assert.equal(paste(`\ufeff${CMINI}`).layout.name, 'pasted');
	assert.equal(paste('qw\nas').layout.name, 'pasted');
	assert.equal(paste('<keyboard id="1">').layout.id, 'pasted');
	for (const [text, format] of [
		[KLC, 'klc'],
		[XKB, 'xkb'],
		[KLA, 'kla'],
		[GENKEY, 'genkey'],
		[`  ${thirtyThree}`, 'cyanophage']
	])
		assert.equal(paste(text).format, format);
	// A Kalamine TOML reaches the TOML codec.
	assert.throws(() => F.readText('name = x', tools()), { code: 'format_syntax' });
	// Only a mark that leads the text is dropped.
	assert.equal(paste('q\ufeffw\nas').layout.rows.KeyW[0], '\ufeff');
	assert.throws(() => paste(KBE_TEXT), { code: 'format_kbe_encrypted' });
	assert.throws(() => paste('format = "ergopti-layout"'), {
		code: 'format_unknown',
		detail: 'ergopti-layout'
	});
	assert.throws(() => paste('a\nb\nc\nd\ne'), {
		code: 'format_unrecognised',
		detail: '5 lines'
	});
	assert.throws(() => paste('^'.repeat(33)), { code: 'format_invalid', detail: 'no key' });

	// The extension alone names a KLC without its header, and a damaged DOF.
	assert.equal(F.read('x.klc', 'SHIFTSTATE\n0\nLAYOUT\n10 Q 0 q', tools()).format, 'klc');
	assert.throws(() => F.read('x.dof', 'oops', tools()), { code: 'format_syntax' });
	assert.equal(F.detect('\ufeff{"keys":[]}'), 'kla');
	assert.equal(paste(`\n\n${GENKEY}`).format, 'genkey');
	// Keys whose every level is empty type nothing.
	const mute = tools({
		analysis: {
			layoutFromComposerSource: () => ({
				id: 'm',
				rows: { KeyQ: [null, null, null, null] },
				dead: {},
				command: {}
			})
		}
	});
	assert.throws(() => F.read('m.keylayout', '', mute), {
		code: 'format_invalid',
		detail: 'no key'
	});
}

module.exports = async () => {
	keylayoutRoute();
	readerRoutes();
	kbdEdit();
	byteDecoding();
	pasteDetection();
	pasteReading();
};
