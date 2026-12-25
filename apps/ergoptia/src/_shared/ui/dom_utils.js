// _shared/ui/dom_utils.js

// ===========================================================================
// MODULE: DOM Utilities
// DESCRIPTION:
// The one escapeHtml() of every webview app. Load it before any script that
// uses it.
// ===========================================================================

/**
 * Escapes a value for safe insertion into HTML content or attribute values.
 * Converts the five characters &, <, >, ", ' into their named entities.
 * @param {any} s - The value to escape (coerced to string).
 * @returns {string} HTML-safe string.
 */
function escapeHtml(s) {
	return String(s == null ? '' : s)
		.replace(/&/g, '&amp;')
		.replace(/</g, '&lt;')
		.replace(/>/g, '&gt;')
		.replace(/"/g, '&quot;')
		.replace(/'/g, '&#039;');
}
