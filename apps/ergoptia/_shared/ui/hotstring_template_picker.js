// _shared/ui/hotstring_template_picker.js

/**
 * ==============================================================================
 * MODULE: Hotstring Template Picker Model
 * DESCRIPTION:
 * The data behind the « Variables et actions » panel of the personal hotstrings
 * editor: every variable, filter and example of the template registry as an item
 * with its syntax, its one-line help key, its rendered example, its per-OS
 * availability and its insertion text; the search over them; the key chord
 * helper; the date token helper; the did-you-mean of an unknown name; and the
 * plain-words refusal. Built only from the registry
 * (_shared/hotstrings/data/template_variables.json) and the template engine
 * port, so a new variable appears here and in the docs without another edit.
 * No DOM, no fetch: the editor renders the items, the Node tests check them.
 *
 * FEATURES & RATIONALE:
 * 1. One source: nothing is listed by hand; the catalogue covers the registry
 *    exactly (tools/test/test-hotstring-template-picker.cjs fails otherwise).
 * 2. Honest availability: a variable the OS cannot provide stays listed, greyed,
 *    with the reason, never silently hidden.
 * 3. Previews use sample values; the user's clipboard and screen are never read.
 *
 * Contract: packages/features/hotstrings/docs/hotstring-templates.md.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var HOTSTRING_TEMPLATE_PICKER = (function () {
	'use strict';

	const SUGGESTION_DISTANCE = 2;
	const NAMED_KEYS = {
		Enter: 'enter',
		Tab: 'tab',
		Space: 'space',
		Backspace: 'backspace',
		Delete: 'delete',
		Escape: 'escape',
		Home: 'home',
		End: 'end',
		PageUp: 'page_up',
		PageDown: 'page_down',
		ArrowUp: 'up',
		ArrowDown: 'down',
		ArrowLeft: 'left',
		ArrowRight: 'right',
		Insert: 'insert',
		Minus: 'minus',
		Equal: 'equal',
		Comma: 'comma',
		Period: 'period',
		Slash: 'slash',
		Backslash: 'backslash',
		Semicolon: 'semicolon',
		Quote: 'quote',
		BracketLeft: 'bracket_left',
		BracketRight: 'bracket_right',
		Backquote: 'backquote'
	};

	/** Levenshtein distance of two short names. */
	function distance(a, b) {
		let previous = Array.from({ length: b.length + 1 }, (_, index) => index);
		for (let row = 1; row <= a.length; row++) {
			const current = [row];
			for (let column = 1; column <= b.length; column++) {
				const cost = a[row - 1] === b[column - 1] ? 0 : 1;
				current[column] = Math.min(
					previous[column] + 1,
					current[column - 1] + 1,
					previous[column - 1] + cost
				);
			}
			previous = current;
		}
		return previous[b.length];
	}

	/**
	 * @param {object} registry The template registry.
	 * @param {object} engine The template engine port built over that registry.
	 * @param {string} [lang] The driver language, whose dates the previews show.
	 * @returns {object} The picker model.
	 */
	function create(registry, engine, lang = registry.preview.lang) {
		const preview = registry.preview;

		/** The sample env of the previews: the registry's values, never the user's. */
		function sampleEnv(os) {
			let draws = 0;
			return {
				os,
				now: preview.now,
				timestamp: preview.timestamp,
				lang,
				provider: (name, argument) => {
					const entry = preview.values[name + ':' + (argument || '')];
					if (!entry) return { reason: 'unavailable' };
					return entry.value !== undefined ? entry.value : { reason: entry.reason };
				},
				uuid: () => preview.uuid,
				random: (low, high) => low + (preview.random_offset % (high - low + 1)),
				secureRandom: (low, high) => low + ((preview.secure_step * ++draws) % (high - low + 1)),
				counter: (name) => (preview.counters[name] !== undefined ? preview.counters[name] : null)
			};
		}

		/** The operation list as a short readable line. */
		function describeOps(ops) {
			return ops
				.map((operation) => {
					if (operation.text !== undefined) return operation.text;
					if (operation.key !== undefined) return '[' + operation.key + ']';
					if (operation.wait !== undefined) return '[' + operation.wait + ' ms]';
					if (operation.paste !== undefined) return '[paste: ' + operation.paste + ']';
					if (operation.notify !== undefined) return '[notify: ' + operation.notify + ']';
					if (operation.beep) return '[beep]';
					if (operation.open !== undefined) return '[open: ' + operation.open + ']';
					if (operation.workflow !== undefined) return '[workflow: ' + operation.workflow + ']';
					return '[cursor]';
				})
				.join('');
		}

		/** Renders a template with the sample values. */
		function previewOf(template, os) {
			const compiled = engine.compile(template, { os });
			if (!compiled.ok) return { ok: false, ...compiled };
			// A draw types another hotstring: there is nothing to render here.
			if (compiled.draw) return { ok: true, ops: [], text: '[#' + compiled.draw.category + ']' };
			const result = engine.render(compiled, sampleEnv(os));
			if (!result.ok) return { ok: false, ...result };
			return { ok: true, ops: result.ops, text: describeOps(result.ops) };
		}

		/** The closest registry name to an unknown one, or null. */
		function suggest(name, kind) {
			if (!name) return null;
			const ids = (kind === 'filter' ? registry.filters : registry.variables).map(
				(item) => item.id
			);
			let best = null;
			let bestDistance = SUGGESTION_DISTANCE + 1;
			for (const id of ids) {
				const gap =
					id.startsWith(name) || name.startsWith(id) ? 1 : distance(name.toLowerCase(), id);
				if (gap < bestDistance) {
					best = id;
					bestDistance = gap;
				}
			}
			return bestDistance <= SUGGESTION_DISTANCE ? best : null;
		}

		/** Checks a template for a host OS; a refusal carries its suggestion. */
		function validate(template, os) {
			const result = engine.compile(template, { os });
			if (result.ok) return { ok: true };
			const kind = result.reason === 'unknown_filter' ? 'filter' : 'variable';
			const suggestion =
				result.reason === 'unknown_variable' || result.reason === 'unknown_filter'
					? suggest(result.name, kind)
					: null;
			return { ok: false, reason: result.reason, pos: result.pos, name: result.name, suggestion };
		}

		/**
		 * The plain-words refusal of a template or a render result.
		 * @param {object} refusal { reason, pos, name, suggestion }
		 * @param {function} t The page's translator (key -> text).
		 */
		function describeRefusal(refusal, t) {
			let text = t('hotstring_template.refusal.' + refusal.reason)
				.replace('%1', refusal.name === undefined ? '' : refusal.name)
				.replace('%2', refusal.pos === undefined ? '' : String(refusal.pos));
			if (refusal.suggestion) {
				text += ' ' + t('hotstring_template.did_you_mean').replace('%1', refusal.suggestion);
			}
			return text;
		}

		/** One item of the catalogue. */
		function item(kind, source, os) {
			const family =
				kind === 'filter' ? 'filters' : kind === 'example' ? 'examples' : source.family;
			// A system whose driver has no executor yet offers nothing of the language.
			const pending = (registry.pending_executors && registry.pending_executors[os]) || null;
			const available = pending ? 'no' : kind === 'variable' ? source.os[os] || 'no' : 'yes';
			const example = kind === 'example' ? source.template : source.example;
			const insert = kind === 'example' ? source.template : source.insert;
			const shown = example;
			const rendered = previewOf(shown, os);
			return {
				kind,
				id: source.id,
				family,
				syntax: kind === 'example' ? source.template : source.syntax,
				insert,
				select: kind === 'example' ? null : source.select,
				example: shown,
				preview: rendered.ok ? rendered.text : null,
				availability: available,
				reason: pending || (kind === 'variable' ? source.reason : null),
				helpKey:
					kind === 'variable'
						? 'hotstring_template.var.' + source.id
						: kind === 'filter'
							? 'hotstring_template.filter.' + source.id
							: 'hotstring_template.example.' + source.id,
				permission: kind === 'variable' ? source.permission : 'none'
			};
		}

		/** Every item, grouped by family, for a host OS. */
		function catalogue(os) {
			const groups = registry.families.map((id) => ({ id, items: [] }));
			const byId = new Map(groups.map((group) => [group.id, group]));
			for (const variable of registry.variables)
				byId.get(variable.family).items.push(item('variable', variable, os));
			for (const filter of registry.filters)
				byId.get('filters').items.push(item('filter', filter, os));
			for (const example of registry.examples)
				byId.get('examples').items.push(item('example', example, os));
			return groups;
		}

		/** The items matching a query (names, syntax and the translated help). */
		function search(groups, query, translate) {
			const needle = query.trim().toLowerCase();
			if (needle === '') return groups;
			return groups
				.map((group) => ({
					id: group.id,
					items: group.items.filter((entry) =>
						(entry.id + ' ' + entry.syntax + ' ' + translate(entry.helpKey))
							.toLowerCase()
							.includes(needle)
					)
				}))
				.filter((group) => group.items.length > 0);
		}

		/** The text to insert and the range to select afterwards. */
		function insertionOf(entry) {
			const start = entry.select ? entry.insert.indexOf(entry.select) : -1;
			if (start < 0)
				return { text: entry.insert, from: entry.insert.length, to: entry.insert.length };
			return { text: entry.insert, from: start, to: start + entry.select.length };
		}

		/** The chord of a keyboard event: the OS-specific one and the portable `mod` one. */
		function chordOf(event, os) {
			let key = NAMED_KEYS[event.code];
			if (!key && /^Key[A-Z]$/.test(event.code || '')) key = event.code.slice(3).toLowerCase();
			if (!key && /^Digit[0-9]$/.test(event.code || '')) key = event.code.slice(5);
			if (!key && /^F([1-9]|1[0-9]|2[0-4])$/.test(event.code || '')) key = event.code.toLowerCase();
			if (!key || !registry.keys.includes(key)) return null;
			const primary = registry.chord_modifiers[os].primary;
			const held = [];
			if (event.ctrlKey) held.push('ctrl');
			if (event.altKey) held.push('alt');
			if (event.shiftKey) held.push('shift');
			if (event.metaKey) held.push(registry.chord_modifiers[os].meta);
			const ordered = registry.modifier_order.filter((modifier) => held.includes(modifier));
			const specific = ordered.concat([key]).join('+');
			const portable = ordered
				.map((modifier) => (modifier === primary ? 'mod' : modifier))
				.concat([key])
				.join('+');
			return { specific, portable };
		}

		/** The sample time in one date format, or '' when it is refused. */
		function sampleOf(format, os) {
			const rendered = previewOf('{date:' + format + '}', os);
			return rendered.ok ? rendered.text : '';
		}

		/** The date format tokens with their rendering of the sample time. */
		function dateTokens(os) {
			return registry.date_tokens.map((token) => {
				if (!registry.twelve_hour_tokens.includes(token))
					return { token, sample: sampleOf(token, os) };
				// An hour of the 12-hour clock is a token only beside a day half, and back.
				const isHour = token.startsWith('h');
				const pair = isHour ? token + '[\\|]A' : 'h[\\|]' + token;
				return { token, sample: sampleOf(pair, os).split('|')[isHour ? 0 : 1] || '' };
			});
		}

		return Object.freeze({
			catalogue,
			search,
			insertionOf,
			chordOf,
			dateTokens,
			validate,
			suggest,
			previewOf,
			describeRefusal,
			describeOps,
			sampleEnv
		});
	}

	return Object.freeze({ create });
})();

// Node (tests) reads the module through a vm context or require().
if (typeof module !== 'undefined' && module.exports) module.exports = HOTSTRING_TEMPLATE_PICKER;
