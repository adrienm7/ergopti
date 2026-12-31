// tools/test/mutation/tools/build/phone_store_pictures.test.js

/**
 * ==============================================================================
 * MODULE: Pictures Of The Store Page Tests
 * DESCRIPTION:
 * Runs store-pictures.cjs ({ergoptia.android}/tools) on small pictures and holds what it
 * draws: the colors against those of the browser's own rule, and the place of each part
 * against the margins and the edges it must keep.
 *
 * ROOT CAUSE ENCODED:
 * Google Play refuses a picture of another size, and nobody looks at the sixteen others:
 * a keyboard that does not stand at the bottom, or words over it, would be published.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import sharp from 'sharp';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';
import { askedOf, watchedSharp } from './lib/watched_sharp.js';

const ANDROID = 'ergoptia.android';
const MARGIN = 60;
const LANGUAGE = 'fr-FR';

const plain = (width, height, background = '#123456') =>
	sharp({ create: { width, height, channels: 3, background } })
		.png()
		.toBuffer();

/** The color a browser gives to a hue, a saturation and a lightness, as librsvg paints it. */
async function css(hue, saturation, lightness) {
	const fill = `hsl(${hue}, ${saturation}%, ${lightness}%)`;
	const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"><rect width="4" height="4" fill="${fill}"/></svg>`;
	const { data } = await sharp(Buffer.from(svg)).removeAlpha().raw().toBuffer({
		resolveWithObject: true
	});
	return `#${[...data.subarray(0, 3)].map((part) => part.toString(16).padStart(2, '0')).join('')}`;
}

/** The tool over a small repository, its theme of these hues. */
async function store(t, { hues = [210, 40], shot = [540, 700], main = false } = {}) {
	const box = sandbox(t);
	const look = path.join('packages', 'features/touch-keyboard/catalog/common/look.json');
	box.plant(look, { hues: [hues, [1, 2]] });
	box.plant(`${ANDROID}/data/store-pictures.json`, {
		pictures: [],
		banner: { [LANGUAGE]: 'Une phrase' }
	});
	for (const name of ['star-light', 'star-dark'])
		box.plant(`site_img/phone/${name}.png`, await plain(...shot));
	box.plant('site_img/logo/logo_simple_square.svg', logo());
	const { sharp: watched, images } = watchedSharp();
	const abs = (id, ...parts) =>
		id === 'lab.ui' ? repoPaths.abs(id, ...parts) : box.at(id, ...parts);
	const { exports, console: said } = load(toolOf('android', 'store-pictures.cjs'), {
		main,
		fakes: {
			...{ fs, sharp: watched, '#paths': { abs } },
			[box.at('tools.lib', 'app-logo.cjs')]: {
				LOGO: box.at('site_img', 'logo', 'logo_simple_square.svg')
			},
			'#products': { manifest: { products: { app: { current: { display: 'Shown' } } } } }
		}
	});
	return { ...exports, images, said, box };
}
const logo = () =>
	'<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="10" height="10" fill="#f00"/></svg>';

/** The layers of the last picture, each with its size, and the color behind. */
async function layersOf(images) {
	const canvas = images.findLast(({ input }) => input?.create);
	const [[layers]] = askedOf([canvas], 'composite');
	const placed = [];
	for (const { input, left, top } of layers) {
		const { width, height } = await sharp(input).metadata();
		placed.push({ left, top, width, height, input });
	}
	return { ...canvas.input.create, placed };
}
/** The words asked, with their color, their size and the room they have. */
const wordsOf = (images) =>
	images
		.filter(({ input }) => input?.text)
		.map(({ input: { text } }) => {
			const [, ink, points, said] = /^<span foreground="(.*)" size="(.*)pt">(.*)<\/span>$/.exec(
				text.text
			);
			const { font, fontfile, width, align, rgba, dpi } = text;
			return { said, ink, points: Number(points), width, align, rgba, dpi, font, fontfile };
		});

const PICTURE = { scene: 'star', look: 'light', [LANGUAGE]: 'Un titre' };

test('the sizes are those Google Play asks', async (t) => {
	const { PHONE, BANNER, ICON } = await store(t);
	assert.deepEqual(PHONE, { width: 1080, height: 1920 });
	assert.deepEqual(BANNER, { width: 1024, height: 500 });
	assert.equal(ICON, 512);
});

test('each look has the colors of the first theme of the keyboard, whatever its hue', async (t) => {
	for (const hues of [
		[0, 45],
		[75, 130],
		[165, 200],
		[239, 275],
		[310, 350]
	]) {
		const [hue, accent] = hues;
		const { phone, wide, images } = await store(t, { hues });
		for (const [look, [back, ink, card, mark]] of Object.entries({
			light: [await css(hue, 35, 86), await css(hue, 60, 10), '#ffffff', await css(accent, 75, 40)],
			dark: [
				...[await css(hue, 60, 13), '#ffffff', await css(hue, 40, 24)],
				await css(accent, 90, 72)
			]
		})) {
			images.length = 0;
			await phone({ ...PICTURE, look, written: 'bjr' }, LANGUAGE);
			const { background } = await layersOf(images);
			const field = String(images.find(({ input }) => Buffer.isBuffer(input))?.input);
			const fills = [...field.matchAll(/fill="(#\w+)"/g)].map(([, fill]) => fill);
			assert.deepEqual(
				[background, wordsOf(images)[0].ink, wordsOf(images)[1].ink, ...fills],
				[back, ink, ink, card, mark],
				`${look} of ${hues}`
			);
		}
		images.length = 0;
		await wide(LANGUAGE);
		assert.equal((await layersOf(images)).background, await css(hue, 60, 13));
	}
});

test('the keyboard stands at the bottom, under its words, in the middle', async (t) => {
	for (const shot of [
		[540, 700],
		[200, 900]
	]) {
		const { phone, images } = await store(t, { shot });
		const made = await phone(PICTURE, LANGUAGE);
		const { placed, width, height, channels } = await layersOf(images);
		assert.deepEqual([width, height, channels], [1080, 1920, 3]);
		const [title, keyboard, ...more] = placed;
		assert.deepEqual(more, [], 'no field without a text');
		assert.equal(title.top, 2 * MARGIN);
		assert.equal(title.left, Math.round((1080 - title.width) / 2));
		assert.equal(keyboard.left, Math.round((1080 - keyboard.width) / 2));
		assert.equal(keyboard.top + keyboard.height, 1920);
		const room = 1920 - (title.top + title.height + MARGIN);
		// As large as the width allows, or as the room under the words does.
		assert.ok(keyboard.width === 1080 || keyboard.height === room, String([keyboard, room]));
		assert.ok(keyboard.height <= room);
		const { width: across } = await sharp(made).metadata();
		assert.equal(across, 1080);
	}
});

test('a text in a field stands over the keyboard, with a cursor after it', async (t) => {
	const { phone, images } = await store(t);
	await phone({ ...PICTURE, written: 'bjr' }, LANGUAGE);
	const { placed } = await layersOf(images);
	const [, keyboard, field] = placed;
	assert.deepEqual([field.left, field.width], [MARGIN, 1080 - 2 * MARGIN]);
	assert.equal(field.top + field.height + MARGIN, keyboard.top);
	const drawing = images.find(({ input }) => Buffer.isBuffer(input));
	const [[[words]]] = askedOf([drawing], 'composite');
	const said = await sharp(words.input).metadata();
	assert.deepEqual([words.left, words.top], [30, 30]);
	assert.equal(field.height, said.height + 2 * 30, 'as much room above as below');
	const [card, cursor] = [...String(drawing.input).matchAll(/<rect ([^>]*)\/>/g)].map(([, text]) =>
		Object.fromEntries(
			[...text.matchAll(/(\w+)="([^"]*)"/g)].map(([, name, value]) => [name, value])
		)
	);
	assert.deepEqual(
		[Number(card.width), Number(card.height), Number(card.rx)],
		[field.width, field.height, 30]
	);
	assert.deepEqual(
		[Number(cursor.x), Number(cursor.y), Number(cursor.height)],
		[30 + said.width + 8, 30, said.height]
	);
});

test('the words are in our font, each at its size, within the margins', async (t) => {
	const { phone, wide, images } = await store(t);
	await phone({ ...PICTURE, written: 'bjr' }, LANGUAGE);
	await wide(LANGUAGE);
	const words = wordsOf(images);
	assert.deepEqual(
		words.map(({ said, points, width, align }) => [said, points, width, align]),
		[
			['Un titre', 76, 960, 'centre'],
			['bjr', 60, 960, 'left'],
			// The banner: what the logo and three margins leave, less one more.
			['Shown', 84, 1024 - (3 * MARGIN + 260) - MARGIN, 'left'],
			['Une phrase', 38, 1024 - (3 * MARGIN + 260) - MARGIN, 'left']
		]
	);
	for (const { font, fontfile, rgba, dpi } of words) {
		assert.deepEqual([font, rgba, dpi], ['Atkinson Hyperlegible', true, 72]);
		assert.ok(fs.statSync(fontfile).isFile(), 'without its file another font is drawn');
	}
});

test('the banner has its logo on the left and its words in the middle of the height', async (t) => {
	const { wide, images } = await store(t);
	await wide(LANGUAGE);
	const { placed, width, height } = await layersOf(images);
	assert.deepEqual([width, height], [1024, 500]);
	const [sign, name, line] = placed;
	assert.deepEqual([sign.left, sign.top, sign.width, sign.height], [90, 120, 260, 260]);
	assert.deepEqual([name.left, line.left], [440, 440]);
	assert.equal(line.top, Math.round(name.top + name.height + 30));
	const below = 500 - (line.top + line.height);
	assert.ok(Math.abs(name.top - below) <= 1, `${name.top} above, ${below} below`);
});

test('the pictures of the phone are asked as small as a palette allows', async (t) => {
	const { phone, images } = await store(t);
	await phone(PICTURE, LANGUAGE);
	const canvas = images.filter(({ input }) => input?.create);
	assert.deepEqual(askedOf(canvas, 'png'), [
		[{ palette: true, colours: 256, effort: 10, compressionLevel: 9 }]
	]);
});

test('each language has its own folder of the store', async (t) => {
	const { box, said } = await store(t, { main: true });
	for (let i = 0; i < 2000 && said.lines.length === 0; i++)
		await new Promise((resolve) => setTimeout(resolve, 5));
	assert.deepEqual(said.err, []);
	const folder = box.at(ANDROID, 'out', 'store', LANGUAGE);
	assert.deepEqual(fs.readdirSync(folder).sort(), ['banner.png', 'icon.png']);
});

test('read by another tool, it draws nothing', async (t) => {
	const { said, box } = await store(t);
	await new Promise(setImmediate);
	assert.deepEqual(said.lines, []);
	assert.ok(!fs.existsSync(box.at(ANDROID, 'out')));
});
