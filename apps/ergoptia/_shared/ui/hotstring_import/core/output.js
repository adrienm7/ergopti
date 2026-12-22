// _shared/ui/hotstring_import/core/output.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Output Builder
 * DESCRIPTION:
 * The output a reader builds piece by piece: text, Ergoptia variables, keys
 * and the cursor.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/**
	 * Starts an output. Readers append text, variables, keys and the cursor;
	 * build() chooses the plain or the template form and validates it.
	 * @returns {Object} The builder.
	 */
	function output() {
		const pieces = [];
		const lookalikes = new Set();
		const builder = {
			/** Appends literal text. */
			text(value) {
				if (value) pieces.push({ kind: 'text', value: String(value) });
				return builder;
			},
			/** Appends an Ergoptia template variable, {name} or {name:argument}. */
			variable(name, argument, raw) {
				const tail =
					argument === undefined || argument === null
						? ''
						: ':' + (raw ? argument : parts.escapeArgument(argument));
				pieces.push({ kind: 'variable', value: `{${name}${tail}}` });
				return builder;
			},
			/** Appends a key press, repeated count times. */
			key(name, count) {
				if (!parts.PLAIN_KEY_NAMES[name]) throw new Error(`hotstring import: unknown key ${name}`);
				pieces.push({ kind: 'key', name, count: count || 1 });
				return builder;
			},
			/** Appends a chord such as ctrl+a (template only). */
			chord(chord) {
				pieces.push({ kind: 'variable', value: `{key:${chord}}` });
				return builder;
			},
			/**
			 * Appends a date or time in another tool's pattern, translated.
			 * @param {string} name - 'date', 'time' or 'datetime'.
			 * @param {string} pattern - The source pattern.
			 * @param {string} dialect - See translateDate().
			 * @param {string} [offset] - A shift such as +1d.
			 */
			date(name, pattern, dialect, offset) {
				const translated = parts.translateDate(pattern, dialect);
				translated.lookalikes.forEach((code) => lookalikes.add(code));
				// A comma could read as the offset separator: protect it like the
				// other tag characters; the colon of a time stays readable.
				const format = translated.format.replace(/[\\{}|,=~]/g, (character) => '\\' + character);
				return builder.variable(name, offset ? `${offset},${format}` : format, true);
			},
			/** Places the caret here once the text is typed. */
			cursor() {
				pieces.push({ kind: 'variable', value: '{cursor}' });
				return builder;
			},
			/** Flags a look-alike translation. */
			lookalike(code) {
				lookalikes.add(code);
				return builder;
			},
			/** Whether anything was appended. */
			get empty() {
				return pieces.length === 0;
			},
			/**
			 * Builds the output.
			 * @returns {{output: string, template: boolean, lookalikes: string[], refusal: ?Object}}
			 */
			build() {
				return Object.assign(parts.outputText(pieces), { lookalikes: [...lookalikes] });
			}
		};
		return builder;
	}

	Object.assign(parts, { output });
})(HOTSTRING_IMPORT_PARTS);
