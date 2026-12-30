// apps/ergoptia/src/ios/tools/sound-row.mjs

/** Whether a row of the settings is one that the app can draw and read. */

import fs from 'node:fs';
import repoPaths from '#paths';

/** What an action may forget: the cases of the type that reads them, or the app would refuse its own pages. */
const KEPT = new Set(
	fs
		.readFileSync(repoPaths.abs('ergoptia.ios', 'src', 'core', 'Settings.swift'), 'utf8')
		.match(/enum Kept: String[^{]*\{\s*case ([^\n]+)/)[1]
		.split(', ')
);

/** Put before a row of keys, it gives them one width, as both phones do until the user says otherwise. */
export const EVEN = 'even,';

/**
 * Whether the default, the choices and the limits of a row are those of its type.
 * @param {object} row - A row written out.
 * @param {Set<string>} ids - The settings that iOS has.
 * @returns {boolean}
 */
export function isSound(row, ids) {
	return Boolean(
		{
			slot: () => row.id.startsWith('slot:'),
			color: () => row.default === '',
			switch: () => typeof row.default === 'boolean',
			text: () => typeof row.default === 'string',
			row: () => row.default.startsWith(EVEN),
			choice: () => row.values.includes(row.default) && row.values.length === row.names.length,
			action: () =>
				row.default === undefined &&
				(row.restores ? row.restores.every((id) => ids.has(id)) : KEPT.has(row.forgets)),
			slider: () => row.default >= row.min && row.default <= row.max && row.step > 0
		}[row.type]?.()
	);
}
