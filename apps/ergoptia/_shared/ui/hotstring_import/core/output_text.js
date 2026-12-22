// _shared/ui/hotstring_import/core/output_text.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Output Text
 * DESCRIPTION:
 * Writes what a reader appended as an Ergoptia output: a plain output when
 * nothing needs the template language, a `template = true` output otherwise,
 * compiled with the shared template engine and refused with its reason when it
 * does not parse.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const PLAIN_KEY_NAMES = {
		enter: 'Enter',
		tab: 'Tab',
		escape: 'Escape',
		backspace: 'Backspace',
		delete: 'Delete',
		space: 'Space',
		up: 'Up',
		down: 'Down',
		left: 'Left',
		right: 'Right',
		home: 'Home',
		end: 'End',
		page_up: 'Page_Up',
		page_down: 'Page_Down',
		insert: 'Insert'
	};

	let templateEngine = null;

	function engine() {
		if (!templateEngine) templateEngine = parts.deps.template();
		return templateEngine;
	}

	/**
	 * Escapes a template argument (backslash protects the tag characters).
	 * @param {string} value - The argument.
	 * @returns {string} The escaped argument.
	 */
	function escapeArgument(value) {
		return String(value).replace(/[\\{}|,:=~]/g, (character) => '\\' + character);
	}

	/** One appended piece as the plain or the template form writes it. */
	function pieceText(part, template) {
		if (part.kind === 'variable') return part.value;
		if (part.kind === 'text')
			return part.value.replace(/[{}]/g, (brace) => (template ? brace + brace : `{${brace}}`));
		if (template) return `{key:${part.name}${part.count > 1 ? '*' + part.count : ''}}`;
		return `{${PLAIN_KEY_NAMES[part.name]}${part.count > 1 ? ' ' + part.count : ''}}`;
	}

	/**
	 * Writes the output of a builder.
	 * @param {Array<Object>} pieces - What the reader appended.
	 * @returns {{output: string, template: boolean, refusal: ?Object}} The output.
	 */
	function outputText(pieces) {
		const template = pieces.some((part) => part.kind === 'variable');
		const text = pieces.map((part) => pieceText(part, template)).join('');
		const check = template ? engine().compile(text) : { ok: true };
		return {
			output: text,
			template,
			refusal: check.ok ? null : { reason: check.reason, name: check.name || null }
		};
	}

	Object.assign(parts, { PLAIN_KEY_NAMES, escapeArgument, outputText });
})(HOTSTRING_IMPORT_PARTS);
