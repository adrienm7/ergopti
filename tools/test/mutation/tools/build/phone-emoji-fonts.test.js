// tools/test/mutation/tools/build/phone-emoji-fonts.test.js

/**
 * ==============================================================================
 * MODULE: Emoji Fonts Of The Phone Keyboards Tests
 * DESCRIPTION:
 * Runs make-emoji-fonts.mjs ({ergoptia.android}/tools) with scripted programs and four
 * small sets: how each kind of source becomes a font, and what the app is told of it.
 *
 * ROOT CAUSE ENCODED:
 * A phone downloads these fonts and holds them to the digest of styles.json. The
 * check that publishes them must refuse any other font, and must write nothing.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import sharp from 'sharp';

import { runModule, sandbox, toolOf } from './lib/phone-tools.js';

const DATA = path.join('packages', 'features/touch-keyboard/catalog/common/emoji');
const SHOWN = ['1f600', '1f60d', '1f44d', '2764', '1f431', '1f389'];
const LIST = '# People\n😀\tgrin\n😍\tlove\n👍\tthumb\t👍🏼 👍🏽\n❤️\theart\n🐱\tcat\n🎉\tparty\n\n';
const sha512 = (text) => `sha512-${crypto.createHash('sha512').update(text).digest('base64')}`;
const source = (name, more) => ({
	url: `https://host.example/${name}`,
	hash: sha512(name),
	...more
});
const set = (id, more) => ({ id, name: `Set ${id}`, credit: 'Someone', license: 'OFL', ...more });
/** How the sets of these tests are drawn, by the names they give (« drawing » of styles.json). */
const DRAWING = {
	side: { usual: 96, small: 48, shown: 64 },
	quality: { usual: 60, poor: 30 }
};
const SETS = [
	set('light', {
		archive: source('n.tgz'),
		folder: 'package/assets',
		side: 'small',
		quality: 'poor'
	}),
	set('font', { fonts: [source('a.ttf', { base64: true }), source('b.ttf')] }),
	set('swapped', { archive: source('s.tgz'), folder: 'package/assets', swapped: true }),
	set('lines', { archive: source('l.tgz'), trimmed: true })
];

const square = (side, color) =>
	sharp({ create: { width: side, height: side, channels: 4, background: color } })
		.png()
		.toBuffer();
/** A drawing in lines, small in a wide margin. */
const SVG =
	'<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40"><rect x="16" y="16" width="8" height="8" fill="#f00"/></svg>';

/** The programs: each leaves the drawings or the font the real one would. */
async function programs(added = {}) {
	const drawing = await square(24, '#0f0');
	const other = await square(24, '#00f');
	const calls = [];
	const draw = (folder, more = {}) => {
		fs.mkdirSync(folder, { recursive: true });
		for (const name of SHOWN) fs.writeFileSync(path.join(folder, `${name}.png`), drawing);
		for (const [name, bytes] of Object.entries(more))
			fs.writeFileSync(path.join(folder, name), bytes);
	};
	const python = ([command, ...args]) => {
		if (command === 'coverage') return '6\n';
		if (command === 'extract') draw(args[0]);
		if (command === 'assemble')
			fs.writeFileSync(args[1], `font of ${fs.readdirSync(args[0]).join()}`);
		return '';
	};
	const execFileSync = (program, args) => {
		calls.push([program, ...args]);
		if (program === 'curl') {
			const name = path.basename(args.at(-1));
			const text = name === 'a.ttf' ? Buffer.from(name).toString('base64') : name;
			fs.writeFileSync(args.at(-2), text);
		} else if (program === 'tar') {
			const isSvg = args[3].includes('lines');
			const folder = isSvg ? args[3] : path.join(args[3], 'package/assets');
			const pair = { '1f44d-1f3fc.webp': drawing, '1f44d-1f3fd.webp': other };
			// A name that says no more than « draw it » is no emoji, and a text is no drawing.
			draw(folder, {
				...(isSvg ? { '2764-fe0f.svg': SVG } : { ...pair, ...added }),
				...{ 'fe0f.png': '', 'read.md': '' }
			});
			if (isSvg) fs.rmSync(path.join(folder, '2764.png'));
		} else return python(args.slice(1));
		return '';
	};
	return { calls, execFileSync };
}

/** Runs the tool in a sandbox, whose `styles` is what the app knows. */
async function made(t, { args = (box) => [box.at('fonts')], styles, sets = SETS, more } = {}) {
	const box = sandbox(t);
	box.plant(path.join(DATA, 'list.txt'), LIST);
	const known = styles ?? { drawing: DRAWING, release: 'emoji-1', sets: [] };
	const before = typeof known === 'string' ? known : `${JSON.stringify(known, null, '\t')}\n`;
	box.plant(path.join(DATA, 'styles.json'), before);
	fs.mkdirSync(box.at('scratch'));
	const { calls, execFileSync } = await programs(more);
	const drawn = {};
	// The drawings go with their folder: they are read as the font is made of them.
	const watched = (program, argv) => {
		if (argv[1] === 'assemble')
			drawn[path.basename(argv[2])] = Object.fromEntries(
				fs.readdirSync(argv[2]).map((name) => [name, fs.readFileSync(path.join(argv[2], name))])
			);
		return execFileSync(program, argv);
	};
	const said = await runModule(t, toolOf('android', 'make-emoji-fonts.mjs'), {
		argv: args(box),
		fakes: {
			'node:child_process': { execFileSync: watched },
			'node:os': { default: { tmpdir: () => box.at('scratch'), availableParallelism: () => 2 } },
			'#paths': { default: box.paths },
			'./emoji-font-sources.mjs': { SETS: sets }
		}
	});
	assert.deepEqual(fs.readdirSync(box.at('scratch')), [], 'the drawings are removed');
	return { ...said, box, calls, drawn, before, styles: box.read(path.join(DATA, 'styles.json')) };
}

test('each set becomes a font, and the app is told its size, its digest and its share', async (t) => {
	const { error, box, styles, out, calls } = await made(t);
	assert.equal(error, undefined);
	const { release, sets } = JSON.parse(styles);
	assert.equal(release, 'emoji-1', 'what the tool does not make is kept');
	const files = SETS.map(({ id }) => `emojis-${id}.ttf`);
	assert.deepEqual(
		sets.map(({ file }) => file),
		files
	);
	for (const { file, bytes, sha256, share, credit } of sets) {
		const font = fs.readFileSync(box.at('fonts', file));
		assert.equal(bytes, font.length);
		assert.equal(sha256, crypto.createHash('sha256').update(font).digest('hex'));
		// Six of the eight.
		assert.deepEqual([share, credit], [75, 'Someone']);
	}
	assert.equal(out[0], 'Set light: 0.0 MB, 75 % of the emojis');
	const picture = await sharp(box.at(DATA, 'styles.webp')).metadata();
	assert.deepEqual([picture.width, picture.height], [64 * 6, 64 * 4]);
	const python = calls.filter(([program]) => program === 'python3').map((call) => call.slice(2));
	assert.deepEqual(
		python.map(([command]) => command),
		[
			...['assemble', 'coverage', 'extract', 'assemble', 'coverage'],
			...['assemble', 'coverage', 'assemble', 'coverage']
		]
	);
	assert.equal(python[2].length, 5, 'both fonts of one set are read together');
	assert.match(python[3][3], /^Set font \(.+\)$/);
	assert.equal(python[3][4], 'OFL');
});

test('the drawings of a set are of one size, and its skin tones in their order', async (t) => {
	const { drawn } = await made(t);
	const named = (set) => Object.keys(drawn[`${set}-drawn`]).sort();
	const plain = SHOWN.map((name) => `${name}.png`);
	assert.deepEqual(named('font'), [...plain].sort());
	const tones = ['1f44d-1f3fc.png', '1f44d-1f3fd.png'];
	assert.deepEqual(named('swapped'), [...plain, ...tones].sort());
	const color = async (set, name) => {
		const image = sharp(drawn[`${set}-drawn`][name]).ensureAlpha();
		const { data, info } = await image.raw().toBuffer({ resolveWithObject: true });
		assert.deepEqual([info.width, info.height], [96, 96]);
		// Not the very corner, which is the blend of an edge.
		return [...data.subarray(4 * (96 * 6 + 6)).subarray(0, 4)];
	};
	// The package gives the second tone the name of the third.
	assert.deepEqual(await color('swapped', tones[0]), [0, 0, 255, 255]);
	assert.deepEqual(await color('swapped', tones[1]), [0, 255, 0, 255]);
	// The margin of a drawing is taken away: its color comes this near to the corner.
	assert.deepEqual(await color('lines', '2764.png'), [255, 0, 0, 255]);
	const { width } = await sharp(drawn['light-drawn']['1f600.png']).metadata();
	assert.equal(width, 48, 'a set may ask for smaller drawings');
});

test('an emoji a set holds twice is drawn once, and one the app does not know never', async (t) => {
	const twice = {
		'1f600-fe0f.png': await square(24, '#f00'),
		'1f47d.png': await square(24, '#f00')
	};
	const { drawn } = await made(t, { more: twice });
	assert.deepEqual(Object.keys(drawn['light-drawn']).sort(), [
		...[...SHOWN, '1f44d-1f3fc', '1f44d-1f3fd'].map((name) => `${name}.png`).sort()
	]);
});

test('--carried makes the fonts of a build, whatever their digest, but none that draws less', async (t) => {
	const { styles } = await made(t);
	const carried = { args: (box) => [box.at('fonts'), '--carried'] };
	const other = styles.replaceAll(/"sha256": "\w+"/g, '"sha256": "other"');
	const built = await made(t, { ...carried, styles: other });
	assert.equal(built.error, undefined);
	assert.equal(built.styles, other, 'it writes nothing the repository keeps');
	assert.equal(fs.readdirSync(built.box.at('fonts')).length, SETS.length);
	const less = await made(t, { ...carried, styles: styles.replace('"share": 75', '"share": 76') });
	assert.equal(less.error.message, 'these fonts draw less than styles.json says: light');
	const fewer = await made(t, { ...carried, styles, sets: SETS.slice(1) });
	assert.match(fewer.error.message, /^these fonts draw less/);
});

test('--check passes for the fonts the app expects, and writes nothing in either case', async (t) => {
	const { styles } = await made(t);
	const check = { args: (box) => [box.at('fonts'), '--check'] };
	const same = await made(t, { ...check, styles });
	assert.equal(same.error, undefined);
	assert.equal(same.styles, styles);
	assert.ok(!fs.existsSync(same.box.at(DATA, 'styles.webp')));
	const other = await made(t, { ...check, styles: styles.replace('"share": 75', '"share": 74') });
	assert.match(other.error.message, /no longer those the app expects/);
	assert.equal(other.styles, other.before);
});

test('a source that changed makes no font, and a wrong use starts nothing', async (t) => {
	const moved = [set('moved', { fonts: [source('m.ttf', { hash: 'sha512-other' })] })];
	const changed = await made(t, { sets: moved });
	assert.equal(changed.error.message, `https://host.example/m.ttf changed: ${sha512('m.ttf')}`);
	assert.deepEqual(fs.readdirSync(changed.box.at('fonts')), []);
	assert.equal(changed.styles, changed.before);
	for (const wrong of [[], ['x', '--other'], ['x', '--check', 'y']]) {
		const { error, calls } = await made(t, { args: () => wrong });
		assert.equal(error.message, 'usage: make-emoji-fonts.mjs <folder> [--check | --carried]');
		assert.deepEqual(calls, []);
	}
});
