// tools/test/mutation/tools/diagnostics/phone-trace-report.test.js

/**
 * ==============================================================================
 * MODULE: Phone Trace Report Tests
 * DESCRIPTION:
 * An invented trace of a phone keyboard, typed by a finger whose slips are
 * known: the report must find them, and what else the file tells.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import zlib from 'node:zlib';

import repoPaths from '../../../../lib/repo-paths.cjs';
import trace from '../../../../lib/phone-trace.cjs';
import page from '../../../../lib/phone-trace-page.cjs';
import report from '../../../../diagnostics/phone-trace-report.cjs';

const HEADER = {
	k: 'header',
	format: 1,
	made: '2026-03-02 09:00:00:000',
	system: 'android',
	release: '15',
	version: '0.1 (1)',
	device: 'Invented Phone',
	screen: [1000, 2000, 400],
	settings: { sounds: true }
};
const ROWS = ['azertyuiop', 'qsdfghjklm', 'wxcvbn'];
const [UNIT, ROW, TOP] = [100, 150, 50];
const KEYS = ROWS.flatMap((row, y) => [...row].map((sign, x) => [`Key${sign}`, sign, x, y, 1, 1]));
const BOARD = {
	k: 'board',
	board: 1,
	id: 'invented/full',
	frame: [1000, 600, 0, TOP, UNIT, ROW],
	keys: [...KEYS, ['space', '', 2, 3, 6, 1]]
};

/** A finger that types an invented text, and the lines its keyboard writes. */
class Typist {
	lines = [HEADER];
	ms = 1000;
	n = 0;

	field(run = 1, at = '2026-03-01 10:00:00:000') {
		if (run !== this.run) this.n = 0;
		this.run = run;
		this.lines.push({ k: 'session', ms: this.ms, at, run }, BOARD);
		return this;
	}

	/** Hits the key of `sign`, so many hundredths of a key from its middle. */
	hit(sign, { right = 0, down = 0, us = [900, 2000], late = 2 } = {}) {
		const key = KEYS.find(([, one]) => one === sign) ?? BOARD.keys.at(-1);
		const [, , x, y, w] = key;
		const place = [
			0,
			(x + w / 2) * UNIT + (right * UNIT) / 100,
			TOP + (y + 0.5) * ROW + (down * ROW) / 100,
			0.5,
			0.1
		];
		const n = ++this.n;
		this.ms += 100;
		this.lines.push(
			{ k: 'write', ms: this.ms, touch: n, by: 'key', gone: 0, text: sign },
			{
				k: 'touch',
				n,
				ms: this.ms,
				up: 60,
				late,
				board: 1,
				key: key[0],
				level: 0,
				did: 'key',
				us,
				path: [place]
			}
		);
		return this;
	}

	type(text, how) {
		for (const sign of text) this.hit(sign, how);
		return this;
	}

	erase(times = 1) {
		for (let i = 0; i < times; i++) {
			this.n++;
			this.lines.push(
				{ k: 'erase', ms: ++this.ms },
				{
					k: 'touch',
					n: this.n,
					ms: this.ms,
					up: 60,
					late: 1,
					board: 1,
					key: 'back',
					level: 0,
					did: 'key'
				}
			);
		}
		return this;
	}

	/** The keyboard changes the word that a space has just ended. */
	mend(typed, good) {
		this.lines.push(
			{ k: 'mend', ms: this.ms, typed, good },
			{ k: 'write', ms: this.ms, by: 'correction', gone: typed.length + 1, text: `${good} ` }
		);
		return this;
	}

	refuse(typed, good) {
		this.lines.push(
			{ k: 'refuse', ms: this.ms, typed, good },
			{ k: 'write', ms: this.ms, by: 'undo', gone: good.length + 1, text: `${typed} ` }
		);
		return this;
	}

	add(...lines) {
		this.lines.push(...lines);
		return this;
	}

	/** What each touch meant, « hit>meant », when it slipped. */
	slips() {
		return trace
			.replay(this.lines)
			.touches.filter(({ meant }) => meant)
			.map((touch) => `${trace.signOf(touch)}>${touch.meant}`);
	}
}

const typist = () => new Typist().field();
const packed = (lines) => zlib.gzipSync(lines.map((line) => `${JSON.stringify(line)}\n`).join(''));

test('a letter typed again after Backspace tells which key the finger aimed at', () => {
	assert.deepEqual(typist().type('mer').erase().type('t ').slips(), ['r>t']);
	assert.deepEqual(typist().type('mrt').erase(2).type('et ').slips(), ['r>e']);
	assert.deepEqual(typist().type('mer').erase().type('r ').slips(), [], 'the same letter again');
	assert.deepEqual(
		typist().type('mer').erase().type('t').slips(),
		['r>t'],
		'a word that does not end'
	);
});

test('what was no slip of a finger is not taken for one', () => {
	assert.deepEqual(typist().type('mre').erase(2).type('er ').slips(), [], 'swapped');
	assert.deepEqual(typist().type('mr').erase().type('er ').slips(), [], 'a letter was missing');
	assert.deepEqual(typist().type('azer').erase(3).type('sdt ').slips(), [], 'another word');
	const far = trace.replay(typist().type('ma').erase().type('o ').lines).touches;
	assert.deepEqual(
		far.map(({ meant, spelled }) => [meant, spelled]).filter(([, spelled]) => spelled),
		[[undefined, 'o']],
		'a key far away'
	);
});

test('a correction tells it too, unless the user takes it back', () => {
	assert.deepEqual(typist().type('mrr ').mend('mrr', 'mer').slips(), ['r>e']);
	assert.deepEqual(typist().type('mrr ').mend('mrr', 'mer').refuse('mrr', 'mer').slips(), []);
	assert.deepEqual(typist().type('mre ').mend('mre', 'mer').slips(), [], 'swapped letters');
	assert.deepEqual(typist().refuse('ab', 'ac').slips(), [], 'a refusal of an older file');
});

test('a text that was only counted, a slide and a word of the bar are the work of no key', () => {
	const t = typist().type('ab');
	t.add(
		{ k: 'write', ms: 1, by: 'hotstring', gone: 2, length: 7 },
		{ k: 'write', ms: 2, by: 'slide', gone: 0, text: 'tour ' },
		{ k: 'write', ms: 3, by: 'bar', gone: 0, text: 'vert' }
	);
	const { counts, words } = trace.replay(t.erase().type('z ').lines);
	assert.deepEqual(t.slips(), []);
	assert.deepEqual(words, [
		{ text: 'tour', by: 'slide' },
		{ text: 'verz', by: 'key' }
	]);
	assert.deepEqual([counts.counted, counts.slides, counts.bar, counts.erased], [7, 1, 1, 1]);
});

test('the touches of another process are not those of the first', () => {
	const t = typist().type('me').field(2).type('ab ');
	const { touches } = trace.replay(t.lines);
	assert.deepEqual(
		touches.map(({ n, key }) => `${n}${key}`),
		['1Keym', '2Keye', '1Keya', '2Keyb', '3space']
	);
});

test('the word of a letter tells whether the one typed in its place is the same', () => {
	const typed = (first, second) => {
		const t = typist();
		const write = (sign, word) => {
			t.hit(sign);
			t.lines.at(-2).word = word;
		};
		write('r', first);
		t.erase();
		write('t', second);
		return t.slips();
	};
	assert.deepEqual(typed(1, 1), ['r>t']);
	assert.deepEqual(typed(1, 2), []);
});

test('the slips are told by kind of field', () => {
	const t = typist().type('ab ');
	Object.assign(t.lines[1], { field: 'message', enter: 'send' });
	t.type('mr').erase().type('t');
	assert.deepEqual(report.reportOf(t.lines).fields, [
		{ name: 'message, send', count: 5, slips: 1, rate: 1 / 5 }
	]);
	assert.deepEqual(
		report.reportOf(typist().type('a').lines).fields,
		[],
		'a file that does not say'
	);
});

test('the page shows a text as it is, and asks nothing of the network', () => {
	const html = page.pageOf([
		{ title: 'A <phone>', lines: ['"one" & two'] },
		{ title: 'Times', columns: ['key', 'ms'], rows: [['<b>', '1.50']] },
		{ title: 'Words', columns: ['word'], rows: [] }
	]);
	assert.match(html, /<h1>A &lt;phone&gt;<\/h1>\n<p>&quot;one&quot; &amp; two<\/p>/);
	assert.match(html, /<td>&lt;b&gt;<\/td><td class="number">1\.50<\/td>/);
	assert.match(html, /<h2>Words<\/h2>\n<p>None<\/p>/);
	assert.match(html, /default-src 'none'/);
	assert.doesNotMatch(html, /https?:|<script/);
});

test('an edit has a kind', () => {
	const kinds = {
		'ab ac': 'wrong',
		'ab ba': 'swapped',
		'abc ac': 'extra',
		'ac abc': 'missing',
		'a bcd': 'other',
		'abcd xyz': 'other'
	};
	for (const [words, kind] of Object.entries(kinds))
		assert.equal(trace.editOf(...words.split(' ')).kind, kind, words);
});

test('a file is read whole, compressed or not, with a batch cut at its end', () => {
	const { lines } = typist().type('ab ');
	const bytes = Buffer.concat([packed(lines.slice(0, 3)), packed(lines.slice(3))]);
	assert.deepEqual(trace.readLines(bytes), lines);
	assert.deepEqual(
		trace.readLines(Buffer.from(lines.map((l) => JSON.stringify(l)).join('\n'))),
		lines
	);
	const cut = trace.readLines(bytes.subarray(0, bytes.length - 20));
	assert.deepEqual(cut, lines.slice(0, cut.length));
	assert.ok(cut.length > 3 && cut.length <= lines.length);
});

test('another file is refused, with the reason', () => {
	assert.throws(() => trace.readLines(Buffer.from('{"k":"touch"}\n')), /no header/);
	assert.throws(() => trace.readLines(packed([{ ...HEADER, format: 99 }])), /format 99 is unknown/);
	assert.throws(
		() => trace.readLines(Buffer.from('{"k":"header","format":1}\n{\n{}\n')),
		/line 2 is no JSON/
	);
});

test('the report finds what the invented finger did', () => {
	const t = typist().type('mer mer ', { right: 10, down: -20 });
	t.type('mr', { us: [30_000, 1000], late: 40 })
		.erase()
		.type('er ')
		.type('merr ')
		.mend('merr', 'mere');
	t.type('mzr ')
		.mend('mzr', 'mer')
		.refuse('mzr', 'mer')
		.field(2, '2026-03-02 08:00:00:000')
		.type('zzxq ');
	t.add(
		{ k: 'log', line: '2026-03-02 08:00:00:000 [WARNING] [clips] Clips not read' },
		{ k: 'log', line: '2026-03-02 08:00:00:000 [INFO] [process] Process started' },
		{ k: 'phase', name: 'created', from: 0, us: 12_000 },
		{ k: 'frames', ms: 1, n: 90, slow: 3, mean: 4000, worst: 31_000 },
		{ k: 'memory', ms: 1, java: 5000, native: 9000 }
	);
	const dictionaries = [{ has: (word) => ['mer', 'mere'].includes(word) }];
	const told = report.reportOf(t.lines, { dictionaries, top: 3 });
	assert.deepEqual(told.log, [{ name: '[WARNING] [clips] Clips not read', count: 1 }]);
	assert.deepEqual(told.confusion.pairs, [{ name: 'e → r', count: 1 }]);
	assert.equal(told.confusion.keys[0].letter, 'e');
	assert.equal(told.confusion.keys[0].missed, 1);
	assert.deepEqual(told.corrections, {
		kept: [{ name: 'merr → mere', count: 1 }],
		refused: [{ name: 'mzr → mer', count: 1 }]
	});
	assert.deepEqual(told.unknown, [
		{ name: 'mzr', count: 1 },
		{ name: 'zzxq', count: 1 }
	]);
	assert.equal(told.counts.words, 6, 'a word corrected counts once');

	assert.deepEqual([...new Set(told.times.map(({ day }) => day))], ['2026-03-01', '2026-03-02']);
	assert.deepEqual(
		told.slowest.slice(0, 2).map(({ late, text }) => [late, text]),
		[
			[40, 30],
			[40, 30]
		]
	);
	assert.equal(told.slowest.length, 3);
	assert.deepEqual(told.frames, { count: 90, slow: 3, worst: 31 });
	assert.deepEqual(told.memory, { java: 5000, native: 9000 });
	assert.deepEqual(told.opening[0], {
		name: 'created',
		count: 1,
		p50: 12,
		p95: 12,
		p99: 12,
		worst: 12
	});
	assert.deepEqual(told.offsets.hands.map(({ half }) => half).toSorted(), ['left', 'right']);
	assert.equal(told.per100.slips, 100 / told.counts.letters);

	const text = report.format(told, { top: 3 });
	assert.match(text, /merr → mere {2}1/);
	assert.match(text, /1 kept, 1 refused/);
	const without = report.format(told, { hasWords: false });
	assert.doesNotMatch(without, /merr|zzxq|mzr/);
	assert.match(without, /Words no dictionary knows: \d/);
});

test('the place of a finger is told in hundredths of a key, against the key it aimed at', () => {
	const t = typist();
	for (let i = 0; i < 5; i++) t.type('e ', { right: i % 2 === 0 ? 10 : 20, down: -20 });
	t.type('r', { right: -60 }).erase().type('e ', { right: 14, down: 0 });
	const row = report.reportOf(t.lines).offsets.keys.find(({ letter }) => letter === 'e');
	assert.equal(row.count, 7);
	assert.equal(Math.round(row.x), Math.round((10 * 3 + 20 * 2 + 40 + 14) / 7));
	assert.ok(row.spreadX > 5 && row.y < -10);
});

test('a percentile is a value that was measured', () => {
	const values = Array.from({ length: 100 }, (_, i) => 100 - i);
	assert.deepEqual(report.spread(values), { count: 100, p50: 50, p95: 95, p99: 99, worst: 100 });
	assert.deepEqual(report.spread([7]), { count: 1, p50: 7, p95: 7, p99: 7, worst: 7 });
});

test('the command reads a file, and writes nothing but the page asked for', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'phone-trace-'));
	t.after(() => fs.rmSync(folder, { recursive: true }));
	const file = path.join(folder, 'logs.jsonl.gz');
	fs.writeFileSync(file, packed(typist().type('mer zzxqj ').lines));
	const run = (...options) =>
		execFileSync(
			process.execPath,
			[
				path.join(repoPaths.abs('tools'), 'diagnostics/phone-trace-report.cjs'),
				file,
				'--languages=fr',
				...options
			],
			{ encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }
		);
	assert.match(run(), /zzxqj {2}1/);
	assert.doesNotMatch(run('--no-words'), /zzxqj/);
	assert.deepEqual(JSON.parse(run('--json')).unknown, [{ name: 'zzxqj', count: 1 }]);
	assert.throws(() => run('--json', '--no-words'), /--json holds the words/);
	assert.throws(() => run('--top=0'), /whole number/);
	assert.throws(() => run('--json', '--html=a.html'), /choose --json or --html/);
	const inside = path.join(repoPaths.abs('tools'), 'logs.html');
	assert.throws(() => run(`--html=${inside}`), /outside this repository/);
	assert.ok(!fs.existsSync(inside));
	assert.deepEqual(fs.readdirSync(folder), ['logs.jsonl.gz']);
	const out = path.join(folder, 'logs.html');
	assert.equal(run(`--html=${out}`), '');
	assert.match(fs.readFileSync(out, 'utf8'), /<td>zzxqj<\/td>/);
});
