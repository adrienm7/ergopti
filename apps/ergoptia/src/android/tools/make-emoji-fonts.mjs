// apps/ergoptia/src/android/tools/make-emoji-fonts.mjs

/**
 * ==============================================================================
 * MODULE: Fonts Of The Styles Of Emojis
 *
 * DESCRIPTION:
 * Makes one color font of each free set of emojis (emoji-font-sources.mjs), then
 * writes what the app knows of them: the size, the SHA-256 and the share of the
 * emojis each draws, and one picture of six emojis of each. Run by hand when a set
 * has a new version; the fonts are published once, in a release of their own.
 *
 * FEATURES & RATIONALE:
 * 1. Bitmaps of 96 pixels with few colors: as sharp as a cell of the page of emojis on
 *    the finest screens. The eight sets weigh 59 MB together, for one of up to 226: every
 *    phone carries them all, so a drawing keeps only the colors whose loss would show.
 * 2. The same sources give the same bytes: --check makes them again and refuses the
 *    least difference with what the light app expects, before anything is published.
 * 3. --carried makes them for the complete app, which holds the fonts themselves and
 *    asks for no digest: no more is refused than a font that draws less than before.
 *
 * USAGE:
 *   node make-emoji-fonts.mjs <folder>           makes the fonts and the committed files
 *   node make-emoji-fonts.mjs <folder> --check   makes them, and compares
 *   node make-emoji-fonts.mjs <folder> --carried makes them for a build
 *   needs the Python packages fonttools 4.69.1 and uharfbuzz 0.57.0
 * ==============================================================================
 */

import { execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import repoPaths from '#paths';
import sharp from 'sharp';
import { SETS } from './emoji-font-sources.mjs';

const DATA = repoPaths.abs('packages', 'features', 'touch-keyboard', 'catalog', 'common', 'emoji');
const PYTHON = path.join(import.meta.dirname, 'emoji_font.py');
const STYLES = path.join(DATA, 'styles.json');
/** What the application says of these sets, and how they are drawn. */
const known = JSON.parse(fs.readFileSync(STYLES, 'utf8'));
const { side: sides, quality: qualities } = known.drawing;
/** The six emojis of that picture, that EmojiStyles.java writes with the font of the phone. */
const SHOWN = ['1f600', '1f60d', '1f44d', '2764', '1f431', '1f389'];
const DRAWN = 0xfe0f;
const PICTURES = /^[0-9a-f]+(?:-[0-9a-f]+)*\.?(?:svg|webp|png)$/i;
const PARALLEL = os.availableParallelism();

const sha = (kind, data, encoding) => crypto.createHash(kind).update(data).digest(encoding);
const python = (...args) => execFileSync('python3', [PYTHON, ...args], { encoding: 'utf8' });

/** Downloads a source with curl, which follows the proxy settings, and checks it. */
function fetched({ url, hash, base64 }, folder) {
	const file = path.join(folder, sha('sha256', url, 'hex'));
	execFileSync('curl', ['--fail', '--silent', '--show-error', '--location', '--output', file, url]);
	if (base64) fs.writeFileSync(file, Buffer.from(fs.readFileSync(file, 'latin1'), 'base64'));
	const got = `sha512-${sha('sha512', fs.readFileSync(file), 'base64')}`;
	if (got !== hash) throw new Error(`${url} changed: ${got}`);
	return file;
}

/** The code points of an emoji as a name of file, without the sign that asks for the drawing. */
const nameOf = (points) =>
	points
		.filter((point) => point !== DRAWN)
		.map((point) => point.toString(16))
		.join('-');

/** Every emoji the app knows, its skin tones included, as names. */
function sequences() {
	return fs
		.readFileSync(path.join(DATA, 'list.txt'), 'utf8')
		.split('\n')
		.filter((line) => line && !line.startsWith('# '))
		.map((line) => line.split('\t'))
		.flatMap(([emoji, , ...tones]) => [emoji, ...tones.flatMap((list) => list.split(' '))])
		.filter(Boolean)
		.map((emoji) => nameOf([...emoji].map((sign) => sign.codePointAt(0))));
}

/** The second and the third skin tones, each in place of the other. */
const swapped = (name) =>
	name.replace(/1f3f[cd]/g, (tone) => (tone === '1f3fc' ? '1f3fd' : '1f3fc'));

/**
 * The pictures of a folder that the app can show, by the name of their emoji. A set may hold one twice, with and without
 * the sign that asks for the drawing: the first one serves, and nothing writes the same file twice at once.
 */
function drawings(from, known, tones) {
	const found = new Map();
	for (const file of fs.readdirSync(from).sort()) {
		if (!PICTURES.test(file)) continue;
		const points = file.replace(/\.?(?:svg|webp|png)$/i, '').split('-');
		const name = nameOf(points.map((point) => parseInt(point, 16)));
		const shown = tones ? swapped(name) : name;
		if (known.has(shown) && !found.has(shown)) found.set(shown, file);
	}
	return [...found];
}

/** Draws the pictures of a folder again, all of one size and with few colors. */
async function draw(from, to, shown, set) {
	const { swapped: tones, trimmed } = set;
	const [side, quality] = [sides[set.side ?? 'usual'], qualities[set.quality ?? 'usual']];
	const waiting = drawings(from, shown, tones);
	const one = async ([name, file]) => {
		const source = path.join(from, file);
		// A drawing in lines is enlarged before it becomes points.
		const { width } = await sharp(source).metadata();
		const density = file.endsWith('svg') ? Math.max(72, (72 * 2 * side) / width) : undefined;
		let image = sharp(source, density ? { density } : {});
		if (trimmed) image = sharp(await image.png().toBuffer()).trim();
		await image
			.resize(side, side, { fit: 'contain', background: '#0000' })
			.png({ palette: true, quality, effort: 10, compressionLevel: 9 })
			.toFile(path.join(to, `${name}.png`));
	};
	while (waiting.length > 0) await Promise.all(waiting.splice(0, PARALLEL).map(one));
}

/** Makes the font of a set; the folder of its drawings, for the picture that shows it. */
async function make(set, list, folder, target) {
	const pictures = path.join(folder, `${set.id}-drawn`);
	fs.mkdirSync(pictures);
	const from = path.join(folder, `${set.id}-from`);
	fs.mkdirSync(from);
	if (set.fonts)
		python('extract', from, list, ...set.fonts.map((source) => fetched(source, folder)));
	else execFileSync('tar', ['-xzf', fetched(set.archive, folder), '-C', from]);
	const shown = new Set(fs.readFileSync(list, 'utf8').split('\n'));
	await draw(path.join(from, set.folder ?? ''), pictures, shown, set);
	python('assemble', pictures, target, `${set.name} (Ergopti)`, set.license);
	return pictures;
}

/** One line of six emojis for each set, one under the other. */
async function sheet(folders) {
	const parts = folders.flatMap((folder, row) =>
		SHOWN.map(async (name, column) => ({
			input: await sharp(path.join(folder, `${name}.png`))
				.resize(sides.shown, sides.shown, { fit: 'contain', background: '#0000' })
				.png()
				.toBuffer(),
			...{ left: column * sides.shown, top: row * sides.shown }
		}))
	);
	return sharp({
		create: {
			...{ width: SHOWN.length * sides.shown, height: folders.length * sides.shown },
			...{ channels: 4, background: '#0000' }
		}
	})
		.composite(await Promise.all(parts))
		.webp({ quality: 50, alphaQuality: 40, effort: 6, smartSubsample: true })
		.toBuffer();
}

/** Stops at a font that draws fewer emojis than the app says of it. */
function refuseLess(sets, known) {
	const less = sets.filter(({ id, share }) => share < known.find((one) => one.id === id)?.share);
	if (sets.length !== known.length || less.length > 0)
		throw new Error(`these fonts draw less than styles.json says: ${less.map(({ id }) => id)}`);
}

async function main() {
	const [out, option, ...rest] = process.argv.slice(2);
	if (!out || rest.length > 0 || ![undefined, '--check', '--carried'].includes(option))
		throw new Error('usage: make-emoji-fonts.mjs <folder> [--check | --carried]');
	fs.mkdirSync(out, { recursive: true });
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'emoji-fonts-'));
	try {
		const all = sequences();
		const list = path.join(folder, 'sequences.txt');
		fs.writeFileSync(list, all.join('\n'));
		const sets = [];
		const drawn = [];
		for (const set of SETS) {
			const file = `emojis-${set.id}.ttf`;
			const target = path.join(out, file);
			drawn.push(await make(set, list, folder, target));
			const font = fs.readFileSync(target);
			const share = Math.floor((100 * Number(python('coverage', list, target))) / all.length);
			const { id, name, credit, license } = set;
			const made = { file, bytes: font.length, sha256: sha('sha256', font, 'hex'), share };
			sets.push({ id, name, credit, license, ...made });
			console.log(`${name}: ${(font.length / 1e6).toFixed(1)} MB, ${share} % of the emojis`);
		}
		if (option === '--carried') {
			refuseLess(sets, known.sets);
			return;
		}
		const text = `${JSON.stringify({ ...known, sets }, null, '\t')}\n`;
		if (option) {
			if (text !== fs.readFileSync(STYLES, 'utf8'))
				throw new Error('The fonts are no longer those the app expects: styles.json differs');
			return;
		}
		fs.writeFileSync(STYLES, text);
		fs.writeFileSync(path.join(DATA, 'styles.webp'), await sheet(drawn));
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

await main();
