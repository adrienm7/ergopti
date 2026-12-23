// _shared/ui/hotstring_import/plan/toml.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — TOML Rendering
 * DESCRIPTION:
 * Renders a hotstring as the drivers' writer renders it.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/**
	 * Escapes a TOML basic string body, as the drivers' writer does, with the
	 * line breaks and tabs of an output turned into its key tokens.
	 * @param {string} value - The text.
	 * @param {boolean} [asOutput] - Whether the value is a hotstring output.
	 * @param {boolean} [template] - Whether that output is a template.
	 * @returns {string} The escaped body.
	 */
	function tomlEscape(value, asOutput, template) {
		let text = String(value);
		if (asOutput) {
			const enter = template ? '{enter}' : '{Enter}';
			text = text.replace(/\r\n|\r|\n/g, enter).replace(/\t/g, template ? '{tab}' : '{Tab}');
		}
		return text.replace(/[\\"\u0000-\u001f\u007f]/g, (character) => {
			const named = {
				'\\': '\\\\',
				'"': '\\"',
				'\b': '\\b',
				'\t': '\\t',
				'\n': '\\n',
				'\f': '\\f',
				'\r': '\\r'
			};
			return (
				named[character] ||
				'\\u' + character.charCodeAt(0).toString(16).toUpperCase().padStart(4, '0')
			);
		});
	}

	/**
	 * Renders one entry as the drivers' writer renders it.
	 * @param {Object} entry - The entry.
	 * @returns {string} Its TOML line.
	 */
	function renderEntry(entry) {
		let line =
			`"${tomlEscape(entry.trigger)}" = { output = "${tomlEscape(entry.output, true, entry.template === true)}"` +
			parts.FLAGS.map((flag) => `, ${flag} = ${entry[flag] === true}`).join('');
		if (entry.is_case_sensitive_strict === true) line += ', is_case_sensitive_strict = true';
		if (entry.template === true) line += ', template = true';
		if (entry.enabled === false) line += ', enabled = false';
		if (entry.alternatives) {
			const texts = entry.alternatives.map((text) => `"${tomlEscape(text, true, true)}"`);
			line += `, alternatives = [${texts.join(', ')}]`;
		}
		if (entry.pick) line += `, pick = "${tomlEscape(entry.pick)}"`;
		if (Number.isInteger(entry.priority)) line += `, priority = ${entry.priority}`;
		return line + ' }';
	}

	Object.assign(parts, { tomlEscape, renderEntry });
})(HOTSTRING_IMPORT_PARTS);
