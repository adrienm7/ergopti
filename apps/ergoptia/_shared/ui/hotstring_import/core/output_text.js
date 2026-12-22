// _shared/ui/hotstring_import/core/output_text.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Output Text
 * DESCRIPTION:
 * Writes what a reader appended as an in-app output: a plain output when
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
		return checkedText(pieces.map((part) => pieceText(part, template)).join(''), template);
	}

	/** An output with the reason its template does not parse, if any. */
	function checkedText(text, template) {
		const check = template ? engine().compile(text) : { ok: true };
		return {
			output: text,
			template,
			refusal: check.ok ? null : { reason: check.reason, name: check.name || null }
		};
	}

	/** The other results of an entry as an item carries them, or null for one text. */
	function severalResults(entry) {
		if (entry.alternatives === undefined && entry.pick === undefined) return null;
		const { alternatives, pick, output, template } = entry;
		const check = parts.deps
			.results()
			.compile(engine(), { output, template: template === true, alternatives, pick });
		if (!check.ok) return { refusal: { reason: check.reason, name: check.name || null } };
		return { alternatives: alternatives.slice(), pick: check.pick };
	}

	/**
	 * An entry already in the application's spelling (its own export), as a builder.
	 * @param {Object} entry - { output, template, alternatives, pick }; a template,
	 *   and each result of an entry that has several, is compiled again here.
	 * @returns {Object} A builder: empty and build().
	 */
	const written = (entry) => ({
		empty: entry.output === '',
		build: () => ({
			...checkedText(entry.output, entry.template === true),
			...severalResults(entry),
			lookalikes: []
		})
	});

	/**
	 * Whether two entries type the same: one text, or the same results taken the same way.
	 * @param {Object} a - An entry or an item.
	 * @param {Object} b - Another one.
	 * @returns {boolean} Whether they do.
	 */
	function sameResults(a, b) {
		const key = ({ output, template, alternatives, pick }) =>
			JSON.stringify([
				output,
				template === true,
				alternatives || [],
				(alternatives && pick) || 'choose'
			]);
		return key(a) === key(b);
	}

	Object.assign(parts, { PLAIN_KEY_NAMES, escapeArgument, outputText, written, sameResults });
})(HOTSTRING_IMPORT_PARTS);
