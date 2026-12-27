// apps/site/src/web/lib/server/phone-pictures.server.js

/**
 * ==============================================================================
 * MODULE: Pictures Of The Phone Keyboard
 * DESCRIPTION:
 * The pictures `npm run pictures:android` drew, with the size each file has, so
 * that a page keeps their place before they load.
 * ==============================================================================
 */

import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { repoPaths } from './driver-files.server.js';

const FOLDER = repoPaths.abs('site_img', 'phone');
/** Where a PNG file writes its width, then its height. */
const WIDTH_AT = 16;
const HEIGHT_AT = 20;

/** The size of a PNG file, in pixels. */
function sizeOf(name) {
	const file = readFileSync(resolve(FOLDER, name));
	return { width: file.readUInt32BE(WIDTH_AT), height: file.readUInt32BE(HEIGHT_AT) };
}

/**
 * Some scenes of the phone keyboard.
 * @param {readonly string[]} scenes Their names, as Pictures.java draws them.
 * @returns {Record<string, {scene: string, width: number, height: number}>} By name.
 * @throws {Error} When a picture is missing, or when its two looks have two sizes.
 */
export function phonePictures(scenes) {
	return Object.fromEntries(
		scenes.map((scene) => {
			const [light, dark] = ['light', 'dark'].map((look) => sizeOf(`${scene}-${look}.png`));
			if (light.width !== dark.width || light.height !== dark.height)
				throw new Error(`phone pictures: ${scene} has two sizes`);
			return [scene, { scene, ...light }];
		})
	);
}
