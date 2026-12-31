// tools/lib/colors/widget-palettes.cjs

/**
 * ==============================================================================
 * MODULE: The Colors Of The Desktop Widgets
 * DESCRIPTION:
 * Derives the colors of a widget, for each appearance and each hue, from the theme of
 * the windows, and the least opacity its ground can take over an unknown wallpaper.
 * ==============================================================================
 */

'use strict';

const { contrast, veiled } = require('./oklch.cjs');

const PERCENT = 100;
const BLACK = '#000000';
const WHITE = '#ffffff';
/** The two worst grounds behind a widget. */
const WALLPAPERS = [WHITE, BLACK];

/**
 * The least part of a color over a ground that reads against every ground given.
 * @param {string} color The full color.
 * @param {string} ground What it covers.
 * @param {string[]} grounds What it must stand out from.
 * @param {number} least The contrast.
 * @returns {string} The color seen.
 */
function lightest(color, ground, grounds, least) {
	for (let share = 1; share <= PERCENT; share++) {
		const seen = veiled(color, ground, share / PERCENT);
		if (grounds.every((under) => contrast(seen, under) >= least)) return seen;
	}
	throw new Error(`widgets: ${color} never reaches ${least}:1 over ${grounds.join(', ')}`);
}

/**
 * The colors of a widget for one appearance and one hue.
 * @param {{ground: string, ink: string, muted: string, strong: string, vivid: string}} from The theme's.
 * @param {{track: number, wash: number, heat: number[], text_contrast: number, mark_contrast: number}} rules The shares.
 * @returns {Record<string, string>} A color for each role, on a full ground.
 */
function palette({ ground, ink, muted, strong, vivid }, rules) {
	const over = (share) => veiled(strong, ground, share);
	const colors = {
		ground,
		ink,
		muted,
		track: over(rules.track),
		wash: over(rules.wash),
		soft: lightest(strong, ground, [ground], rules.mark_contrast),
		series: strong,
		vivid,
		...Object.fromEntries(rules.heat.map((share, i) => [`heat${i + 1}`, over(share)]))
	};
	const needed = [
		['ink', rules.text_contrast],
		['muted', rules.text_contrast],
		['vivid', rules.mark_contrast]
	];
	for (const [role, limit] of needed)
		if (contrast(colors[role], ground) < limit)
			throw new Error(`widgets: ${role} is under ${limit}:1 on ${ground}`);
	if (contrast(ink, colors.track) < rules.text_contrast)
		throw new Error(`widgets: a letter is under ${rules.text_contrast}:1 on its key`);
	return colors;
}

/** What is seen of a ground of some opacity over the two worst wallpapers. */
const grounds = (ground, percent) =>
	WALLPAPERS.map((wall) => veiled(ground, wall, percent / PERCENT));

/**
 * The least opacity of a ground that keeps every text and mark over it readable.
 * @param {Record<string, string>[]} palettes Those of an appearance, one for each hue.
 * @param {{text_contrast: number, mark_contrast: number}} rules The contrasts.
 * @returns {number} In percent.
 */
function leastOpacity(palettes, rules) {
	const reads = (percent) =>
		palettes.every(({ ground, ink, series }) =>
			grounds(ground, percent).every(
				(under) =>
					contrast(ink, under) >= rules.text_contrast &&
					contrast(series, under) >= rules.mark_contrast
			)
		);
	let least = PERCENT;
	while (least > 1 && reads(least - 1)) least--;
	return least;
}

/**
 * The colors of a widget the wallpaper is seen through.
 * @param {Record<string, string>} solid Those on a full ground.
 * @param {number} least The least opacity of the ground, in percent.
 * @param {{mark_contrast: number}} rules The contrasts.
 * @returns {Record<string, string>} A color for each role.
 */
const glass = (solid, least, rules) => ({
	...solid,
	muted: solid.ink,
	vivid: solid.series,
	soft: lightest(solid.series, solid.ground, grounds(solid.ground, least), rules.mark_contrast)
});

/**
 * Every palette, by appearance, and the least opacity in each.
 * @param {object} rules The [palette] of the catalogue.
 * @param {object} theme The source of the windows' theme.
 * @param {Record<string, Record<string, string>>} scale Its colors, by theme and by role.
 * @returns {{hues: string[], appearances: {name: string, least: number, colors: Record<string, object>}[]}} The colors.
 */
function palettes(rules, theme, scale) {
	const hues = Object.keys(theme.categories.hue);
	const appearances = rules.appearance.map(({ name, theme: of, track, wash, is_black }) => {
		const roles = scale[of];
		const shares = { ...rules, track, wash };
		const solid = hues.map((hue) =>
			palette(
				{
					ground: is_black ? BLACK : roles.card,
					ink: is_black ? WHITE : roles.text,
					muted: is_black ? WHITE : roles.muted,
					strong: roles[`${hue}-ink`],
					vivid: roles[`${hue}-${is_black ? 'ink' : 'series'}`]
				},
				shares
			)
		);
		const least = leastOpacity(solid, rules);
		const colors = Object.fromEntries(
			hues.flatMap((hue, i) => [
				[`${hue} solid`, solid[i]],
				[`${hue} glass`, glass(solid[i], least, rules)]
			])
		);
		return { name, least, colors };
	});
	return { hues, appearances };
}

module.exports = { palettes };
