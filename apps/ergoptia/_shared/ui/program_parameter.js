// _shared/ui/program_parameter.js

/** Literal program parameters are data; they never undergo shell expansion. */
var ProgramParameter = (() => {
	/**
	 * Whether the value is a string the parameter channel can carry: no NUL
	 * separator, and no surrogate left without its pair.
	 *
	 * The reader hands this the strings JSON.parse produced, so a value of
	 * another type has no code units to walk and refuses the payload with it.
	 * @param {string} value - The candidate string.
	 * @returns {boolean} True when the value is a well-formed string.
	 */
	function cleanString(value) {
		if (value.includes('\0')) return false;
		let index = 0;
		while (index !== value.length) {
			const code = value.charCodeAt(index);
			if (code >= 0xd800 && code <= 0xdbff) {
				const next = value.charCodeAt(index + 1);
				if (!(next >= 0xdc00 && next <= 0xdfff)) return false;
				index += 1;
			} else if (code >= 0xdc00 && code <= 0xdfff) return false;
			index += 1;
		}
		return true;
	}

	/**
	 * Whether a raw payload names each field at most once.
	 *
	 * JSON.parse discards duplicate object keys, so the string tokens a colon
	 * follows are inspected first, escaped keys having the same identity as
	 * plain ones. Only the three fields of this payload may sit at the top
	 * level, so a key inside a nested value is refused by the shape check
	 * instead of being counted here.
	 * @param {string} raw - The JSON text the page received.
	 * @returns {boolean} True when no field repeats.
	 */
	function uniqueFields(raw) {
		const fields = new Set();
		let index = 0;
		while (raw.charAt(index) !== '') {
			if (raw.charAt(index) === '"') {
				const start = index;
				index += 1;
				// An escaped quote belongs to the string, not to its end.
				while (raw.charAt(index) !== '"' && raw.charAt(index) !== '') {
					if (raw.charAt(index) === '\\') index += 1;
					index += 1;
				}
				let following = index + 1;
				while (/\s/.test(raw.charAt(following))) following += 1;
				if (raw.charAt(following) === ':') {
					const key = JSON.parse(raw.slice(start, index + 1));
					if (fields.has(key)) return false;
					fields.add(key);
				}
			}
			index += 1;
		}
		return true;
	}

	// The host names its executable path syntax; the page never infers it.
	const EXECUTABLE_SYNTAXES = {
		windows: (executable) =>
			(/^[A-Za-z]:[/\\]/.test(executable) || /^\\\\[^\\/]+\\[^\\/]+\\./.test(executable)) &&
			!/^\\\\[?.]\\/.test(executable),
		posix: (executable) => executable.startsWith('/')
	};

	/**
	 * Reads the program parameter payload a host serialised.
	 *
	 * A payload is one object carrying exactly the three fields below: the
	 * version it was written in, the program's executable path in the host's
	 * syntax, and the literal arguments. Anything else is data this page must
	 * not act on.
	 * @param {*} raw - The payload text.
	 * @param {*} syntax - The host's executable path syntax.
	 * @returns {{executable: string, arguments: string[]} | null} The parameter.
	 */
	function parse(raw, syntax) {
		if (!Object.prototype.hasOwnProperty.call(EXECUTABLE_SYNTAXES, syntax)) return null;
		try {
			if (!uniqueFields(raw)) return null;
			const data = JSON.parse(raw);
			if (Object.keys(data).length !== 3) return null;
			if (data.version !== 1) return null;
			if (!cleanString(data.executable)) return null;
			if (!EXECUTABLE_SYNTAXES[syntax](data.executable)) return null;
			if (!Array.isArray(data.arguments)) return null;
			for (const argument of data.arguments) {
				if (!cleanString(argument)) return null;
			}
			return { executable: data.executable, arguments: data.arguments };
		} catch {
			return null;
		}
	}

	/**
	 * Serialises a program parameter, refusing anything the parser would not
	 * read back.
	 * @param {*} executable - The program's path in the host's syntax.
	 * @param {*} argumentsValue - The literal arguments.
	 * @param {*} syntax - The host's executable path syntax.
	 * @returns {string | null} The payload text, or null when it is not one.
	 */
	function encode(executable, argumentsValue, syntax) {
		try {
			const raw = JSON.stringify({ version: 1, executable, arguments: argumentsValue });
			return parse(raw, syntax) === null ? null : raw;
		} catch {
			return null;
		}
	}
	return { parse, encode };
})();
