// tools/lib/closed-json.cjs

/**
 * ==============================================================================
 * MODULE: Closed JSON
 * DESCRIPTION:
 * Reads a JSON record whose fields are a closed list. JSON.parse keeps the last
 * of two equal field names in silence, so a record could show one value to its
 * reader and give another to the program; this one refuses it.
 * ==============================================================================
 */
'use strict';

/**
 * Parses a JSON text and refuses a field name written twice in one object.
 * @param {string} raw The JSON text.
 * @returns {*} The parsed value.
 */
function parseClosedJson(raw) {
	const value = JSON.parse(raw),
		stack = [];
	for (let i = 0; i < raw.length; i++) {
		if (raw[i] === '{') stack.push(new Set());
		else if (raw[i] === '}') stack.pop();
		else if (raw[i] === '"') {
			const start = i++;
			for (; i < raw.length; i++) {
				if (raw.charCodeAt(i) === 92) i++;
				else if (raw[i] === '"') break;
			}
			const text = JSON.parse(raw.slice(start, i + 1));
			let next = i + 1;
			while (/\s/.test(raw[next] || '') && next < raw.length) next++;
			if (raw[next] === ':') {
				const fields = stack[stack.length - 1];
				if (!fields || fields.has(text)) throw new Error('Duplicate JSON field.');
				fields.add(text);
			}
		}
	}
	return value;
}

module.exports = { parseClosedJson };
