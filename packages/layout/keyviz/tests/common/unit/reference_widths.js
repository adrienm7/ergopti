// packages/layout/keyviz/tests/common/unit/reference_widths.js

/**
 * The widths of the row-staggered boards, in key units, copied from a published
 * source and never from the geometries they check. Rows go from the top; each
 * is the widths from left to right, the ISO Enter by its lower part, and `n` in
 * « 13x1 » repeats a width. `edge` is where every row ends.
 */

const QMK = 'https://github.com/qmk/qmk_firmware/blob/master/keyboards';
const FRAMEWORK =
	'https://github.com/FrameworkComputer/qmk_firmware/blob/v0.3.1/keyboards/framework';
const APPLE = 'measured on Apple product photographs taken from above';

const DESKTOP_BOTTOM = '3x1.25 6.25 4x1.25';
const COMPACT_BOTTOM = '3x1.25 6.25 6x1';
// The up and down arrows share one column, each half a row high.
const APPLE_BOTTOM = '3x1 1.25 5 1.25 4x1';
const KEYPAD_BOTTOM = '1.5 1.25 1.5 6 1.5 1.25 1.5';
const LAPTOP_BOTTOM = '1.2 3x1 5 2x1 3x1.2';

export const REFERENCE = Object.freeze({
	iso: {
		source: `${QMK}/dz60/keyboard.json (LAYOUT_60_iso)`,
		edge: 15,
		rows: ['13x1 2', '1.5 12x1', '1.75 12x1 1.25', '1.25 11x1 2.75', DESKTOP_BOTTOM]
	},
	ansi: {
		source: `${QMK}/dz60/keyboard.json (LAYOUT_60_ansi)`,
		edge: 15,
		rows: ['13x1 2', '1.5 12x1 1.5', '1.75 11x1 2.25', '2.25 10x1 2.75', DESKTOP_BOTTOM]
	},
	abnt: {
		source: `${QMK}/dz60/keyboard.json (LAYOUT_60_abnt2)`,
		edge: 15,
		rows: ['13x1 2', '1.5 12x1', '1.75 12x1 1.25', '1.25 12x1 1.75', DESKTOP_BOTTOM]
	},
	jis: {
		source: `${QMK}/keychron/q3/jis/keyboard.json (LAYOUT_jis_91)`,
		edge: 15,
		rows: [
			'15x1',
			'1.5 12x1',
			'1.75 12x1 1.25',
			'2.25 11x1 1.75',
			'1.25 1 1.25 1 4.5 3x1.25 1 1.25'
		]
	},
	iso_laptop: {
		source: `${FRAMEWORK}/iso/info.json (drawn sizes plus their gap of 0.25, over a pitch of 1.25)`,
		edge: 14.8,
		rows: ['13x1 1.8', '1.4 12x1', '1.6 12x1 1.2', '1.2 11x1 2.6', LAPTOP_BOTTOM]
	},
	ansi_laptop: {
		source: `${FRAMEWORK}/ansi/info.json (drawn sizes plus their gap of 0.25, over a pitch of 1.25)`,
		edge: 14.8,
		rows: ['13x1 1.8', '1.4 12x1 1.4', '1.6 11x1 2.2', '2.2 10x1 2.6', LAPTOP_BOTTOM]
	},
	iso_75: {
		source: `${QMK}/kbdfans/kbd75/rev1/keyboard.json (LAYOUT_75_iso)`,
		edge: 16,
		rows: ['13x1 2 1', '1.5 13x1', '1.75 12x1 1.25 1', '1.25 11x1 1.75 2x1', COMPACT_BOTTOM]
	},
	ansi_75: {
		source: `${QMK}/kbdfans/kbd75/rev1/keyboard.json (LAYOUT_75_ansi)`,
		edge: 16,
		rows: ['13x1 2 1', '1.5 12x1 1.5 1', '1.75 11x1 2.25 1', '2.25 10x1 1.75 2x1', COMPACT_BOTTOM]
	},
	apple_iso: {
		source: `${APPLE}: MXCL3F/A (Magic Keyboard, French)`,
		edge: 14.5,
		rows: ['13x1 1.5', '1.5 12x1', '1.75 12x1 0.75', '1.25 11x1 2.25', APPLE_BOTTOM]
	},
	apple_ansi: {
		source: `${APPLE}: MXCL3 (Magic Keyboard, American)`,
		edge: 14.5,
		rows: ['13x1 1.5', '1.5 13x1', '1.75 11x1 1.75', '2.25 10x1 2.25', APPLE_BOTTOM]
	},
	apple_iso_keypad: {
		source: `${APPLE}: MK2C3F/A (Magic Keyboard with keypad, French)`,
		edge: 14.5,
		rows: ['13x1 1.5', '1.5 12x1', '1.75 12x1 0.75', '1.25 11x1 2.25', KEYPAD_BOTTOM]
	},
	apple_ansi_keypad: {
		source: `${APPLE}: MK2C3 (Magic Keyboard with keypad, American)`,
		edge: 14.5,
		rows: ['13x1 1.5', '1.5 13x1', '1.75 11x1 1.75', '2.25 10x1 2.25', KEYPAD_BOTTOM]
	}
});

/** The widths of a written row. */
export function widthsOf(text) {
	return text.split(' ').flatMap((part) => {
		const [count, width] = part.includes('x') ? part.split('x').map(Number) : [1, Number(part)];
		return Array(count).fill(width);
	});
}
