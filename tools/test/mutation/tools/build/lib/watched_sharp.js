// tools/test/mutation/tools/build/lib/watched_sharp.js

/**
 * ==============================================================================
 * MODULE: Watched Image Library
 * DESCRIPTION:
 * The real sharp, which draws as it does, with a note of each step a tool asks of it.
 * What a picture is made of, or how small a file is asked to be, shows in no pixel.
 * ==============================================================================
 */

import sharp from 'sharp';

const STEPS = ['resize', 'composite', 'png', 'webp', 'trim', 'removeAlpha'];

/**
 * A sharp that notes what it is asked.
 * @returns {{sharp: Function, images: {input: any, options: any, steps: [string, any[]][]}[]}}
 *   `images` holds one entry for each image, in the order they were opened.
 */
export function watchedSharp() {
	const images = [];
	const watched = (input, options) => {
		const image = sharp(input, options);
		const steps = [];
		images.push({ input, options, steps });
		for (const name of STEPS) {
			const real = image[name].bind(image);
			image[name] = (...given) => {
				steps.push([name, given]);
				return real(...given);
			};
		}
		return image;
	};
	return { sharp: watched, images };
}

/** What each image was asked at one step. */
export const askedOf = (images, step) =>
	images.flatMap(({ steps }) => steps.filter(([name]) => name === step).map(([, given]) => given));
