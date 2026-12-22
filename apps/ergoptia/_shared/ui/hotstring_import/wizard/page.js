// _shared/ui/hotstring_import/wizard/page.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Page Helpers
 * DESCRIPTION:
 * The state of the dialog and what every part of it uses: the texts, the
 * elements, the status line and the clipboard. It declares the object the
 * modules of the dialog register on; wizard.js publishes what the editor
 * calls.
 * ==============================================================================
 */

/* global HotstringEditorPort */
// A classic script's top-level var is a global of the page.
// eslint-disable-next-line no-unused-vars
var HOTSTRING_IMPORT_WIZARD_PARTS = (function () {
	'use strict';

	const state = {
		sources: [],
		// The sources of the last drop or pick that could not be read, by name.
		unread: [],
		// The user's answers to the advice, kept across redraws: a trigger to use
		// instead of the source's, and the rows left out of the import, each by its
		// source, place and original trigger.
		renamed: new Map(),
		excluded: new Set(),
		planned: null,
		lastImport: null,
		built: false
	};
	const rowKey = (source, item) => `${source}\u0000${item.where}\u0000${item.trigger}`;

	const t = (key, values) => {
		let text = HotstringEditorPort.t(key);
		// Every key exists in all 21 locales (test-i18n gates); a missing one is a bug.
		if (typeof text !== 'string') throw new Error(`hotstring import: missing locale key ${key}`);
		for (const [name, value] of Object.entries(values || {}))
			text = text.split(`{${name}}`).join(String(value));
		return text;
	};

	/**
	 * Builds an element.
	 * @param {string} tag - The tag.
	 * @param {Object} [attributes] - Attributes; `text` sets the text, `on` the listeners.
	 * @param {Array<Node|string>} [children] - The children.
	 * @returns {HTMLElement} The element.
	 */
	function el(tag, attributes, children) {
		const node = document.createElement(tag);
		for (const [name, value] of Object.entries(attributes || {})) {
			if (value === null || value === undefined || value === false) continue;
			if (name === 'text') node.textContent = value;
			else if (name === 'on')
				for (const [type, fn] of Object.entries(value)) node.addEventListener(type, fn);
			else if (name === 'className') node.className = value;
			else node.setAttribute(name, value === true ? '' : value);
		}
		for (const child of children || []) if (child !== null) node.append(child);
		return node;
	}

	return { state, MODAL_ID: 'import-modal', CHOOSE_FILES_ID: 'import-choose-files', rowKey, t, el };
})();

(function (parts) {
	'use strict';

	const { el, t } = parts;

	function announce(message) {
		document.getElementById('import-status').textContent = message;
	}

	/**
	 * Copies a text and says whether it worked. A page without a secure address
	 * (the macOS window) has no clipboard API: a selected field copies there.
	 * @param {string} text - What to copy.
	 * @param {string} done - The message once it is copied.
	 */
	async function copy(text, done) {
		try {
			await navigator.clipboard.writeText(text);
			announce(done);
		} catch (_) {
			const opener = document.activeElement;
			const field = el('textarea', { className: 'theme-sr-only', 'aria-hidden': 'true' });
			field.value = text;
			// Inside the dialog: the rest of the page is inert and takes no selection.
			document.getElementById(parts.MODAL_ID).append(field);
			field.select();
			const copied = document.execCommand('copy');
			field.remove();
			if (opener) opener.focus();
			announce(copied ? done : t('import.copy_failed'));
		}
	}

	/**
	 * A button of the dialog.
	 * @param {string} text - Its label.
	 * @param {function(Event)} click - What it does.
	 * @param {Object} [more] - Other attributes; a small secondary button without them.
	 * @returns {HTMLElement} The button.
	 */
	function button(text, click, more) {
		return el(
			'button',
			Object.assign({ type: 'button', className: 'btn btn-sm btn-s', text, on: { click } }, more)
		);
	}

	Object.assign(parts, { announce, copy, button });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
