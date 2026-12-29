// _shared/ui/_generated/keyviz_bundle.js

// ==========================================
// AUTO-GENERATED — do not edit manually
// Source: packages/layout/keyviz/src/web/index.js (@ergopti/keyviz)
// Run: npm run gen
// ==========================================

// @ergopti/keyviz as one classic script defining KEYVIZ, for the pages
// an app host inlines without a base URL.
// eslint-disable-next-line no-unused-vars
var KEYVIZ = (function(exports) {
	Object.defineProperty(exports, Symbol.toStringTag, { value: "Module" });
	// packages/layout/keyviz/src/common/keycodes.js
	const FIXED = Object.freeze([
		["Space", 49],
		["Digit1", 18],
		["Digit2", 19],
		["Digit3", 20],
		["Digit4", 21],
		["Digit5", 23],
		["Digit6", 22],
		["Digit7", 26],
		["Digit8", 28],
		["Digit9", 25],
		["Digit0", 29],
		["Minus", 27],
		["Equal", 24],
		["KeyQ", 12],
		["KeyW", 13],
		["KeyE", 14],
		["KeyR", 15],
		["KeyT", 17],
		["KeyY", 16],
		["KeyU", 32],
		["KeyI", 34],
		["KeyO", 31],
		["KeyP", 35],
		["BracketLeft", 33],
		["BracketRight", 30],
		["KeyA", 0],
		["KeyS", 1],
		["KeyD", 2],
		["KeyF", 3],
		["KeyG", 5],
		["KeyH", 4],
		["KeyJ", 38],
		["KeyK", 40],
		["KeyL", 37],
		["Semicolon", 41],
		["Quote", 39],
		["Backslash", 42],
		["KeyZ", 6],
		["KeyX", 7],
		["KeyC", 8],
		["KeyV", 9],
		["KeyB", 11],
		["KeyN", 45],
		["KeyM", 46],
		["Comma", 43],
		["Period", 47],
		["Slash", 44],
		["IntlYen", 93],
		["IntlRo", 94],
		["NumpadComma", 95]
	]);
	const SWAPPED = Object.freeze({
		ansi: Object.freeze([["Backquote", 50], ["IntlBackslash", 10]]),
		iso: Object.freeze([["Backquote", 10], ["IntlBackslash", 50]])
	});
	const CONVENTIONS = Object.freeze(Object.keys(SWAPPED));
	const LAYOUT_CODES = Object.freeze(FIXED.map(([code]) => code).concat(SWAPPED.ansi.map(([code]) => code)));
	function macCodeTable(convention) {
		if (!Object.prototype.hasOwnProperty.call(SWAPPED, convention)) throw new Error(`keyviz: unknown key code convention « ${convention} »`);
		return new Map(FIXED.concat(SWAPPED[convention]).map(([code, mac]) => [mac, code]));
	}
	// packages/layout/keyviz/src/common/keylayout.js
	const CANONICAL_SCHEMA = 1;
	const MODIFIER_TOKENS = Object.freeze({
		shift: "shift",
		rightShift: "shift",
		anyShift: "shift",
		option: "option",
		rightOption: "option",
		anyOption: "option",
		control: "control",
		rightControl: "control",
		anyControl: "control",
		command: "command",
		caps: "caps"
	});
	const WALKED = new Set([
		"keyboard",
		"layouts",
		"layout",
		"modifierMap",
		"keyMapSelect",
		"modifier",
		"keyMapSet",
		"keyMap",
		"key",
		"actions",
		"action",
		"when",
		"terminators"
	]);
	const NAMED_ENTITIES = Object.freeze({
		lt: "<",
		gt: ">",
		amp: "&",
		quot: "\"",
		apos: "'"
	});
	const NEUTRAL_STATE = "none";
	const MAX_SCALAR = 1114111;
	const CONTROL = /[\u0000-\u001F\u007F-\u009F]/;
	const MODIFIER_COMBINATIONS = Object.freeze([
		Object.freeze({
			id: "base",
			modifiers: Object.freeze([])
		}),
		Object.freeze({
			id: "shift",
			modifiers: Object.freeze(["shift"])
		}),
		Object.freeze({
			id: "option",
			modifiers: Object.freeze(["option"])
		}),
		Object.freeze({
			id: "shift_option",
			modifiers: Object.freeze(["shift", "option"])
		}),
		Object.freeze({
			id: "caps",
			modifiers: Object.freeze(["caps"])
		}),
		Object.freeze({
			id: "caps_shift",
			modifiers: Object.freeze(["caps", "shift"])
		}),
		Object.freeze({
			id: "caps_option",
			modifiers: Object.freeze(["caps", "option"])
		}),
		Object.freeze({
			id: "caps_shift_option",
			modifiers: Object.freeze([
				"caps",
				"shift",
				"option"
			])
		}),
		Object.freeze({
			id: "command",
			modifiers: Object.freeze(["command"])
		}),
		Object.freeze({
			id: "control",
			modifiers: Object.freeze(["control"])
		})
	]);
	var KeylayoutError = class extends Error {
		constructor(code, detail) {
			super(detail === void 0 ? code : `${code}: ${detail}`);
			this.name = "KeylayoutError";
			this.code = code;
		}
	};
	function decodeEntities(value) {
		return value.replace(/&(#x[0-9A-Fa-f]+|#[0-9]+|[A-Za-z]+);/g, (all, token) => {
			let scalar;
			if (token.startsWith("#x")) scalar = parseInt(token.slice(2), 16);
			else if (token.startsWith("#")) scalar = parseInt(token.slice(1), 10);
			else return Object.prototype.hasOwnProperty.call(NAMED_ENTITIES, token) ? NAMED_ENTITIES[token] : all;
			if (!(scalar <= MAX_SCALAR) || scalar >= 55296 && scalar <= 57343) throw new KeylayoutError("keylayout_entity", all);
			return String.fromCodePoint(scalar);
		});
	}
	function stripComments(text) {
		const parts = [];
		let position = 0;
		for (;;) {
			const start = text.indexOf("<!--", position);
			if (start === -1) break;
			const end = text.indexOf("-->", start + 4);
			if (end === -1) break;
			parts.push(text.slice(position, start));
			position = end + 3;
		}
		parts.push(text.slice(position));
		return parts.join("");
	}
	const NAME = /[A-Za-z][A-Za-z0-9]*/y;
	const SPACE = /\s+/y;
	const ATTRIBUTE_NAME = /[A-Za-z_:][\w:.-]*/y;
	const EQUALS = /\s*=\s*(["'])/y;
	const OPTIONAL_SPACE = /\s*/y;
	function stickyMatch(pattern, text, at) {
		pattern.lastIndex = at;
		return pattern.exec(text);
	}
	function matchTag(text, at) {
		let position = at + 1;
		let closing = false;
		if (text[position] === "/") {
			closing = true;
			position++;
		}
		const name = stickyMatch(NAME, text, position);
		if (!name) return null;
		position += name[0].length;
		const attrs = {};
		for (;;) {
			const space = stickyMatch(SPACE, text, position);
			if (!space) break;
			const afterSpace = position + space[0].length;
			const attribute = stickyMatch(ATTRIBUTE_NAME, text, afterSpace);
			if (!attribute) break;
			const cursor = afterSpace + attribute[0].length;
			const equals = stickyMatch(EQUALS, text, cursor);
			if (!equals) break;
			const valueStart = cursor + equals[0].length;
			const valueEnd = text.indexOf(equals[1], valueStart);
			if (valueEnd === -1) break;
			attrs[attribute[0]] = decodeEntities(text.slice(valueStart, valueEnd));
			position = valueEnd + 1;
		}
		position += stickyMatch(OPTIONAL_SPACE, text, position)[0].length;
		let selfClosing = false;
		if (text[position] === "/") {
			selfClosing = true;
			position++;
		}
		if (text[position] !== ">") return null;
		return {
			closing,
			name: name[0],
			attrs,
			selfClosing,
			next: position + 1
		};
	}
	function walkedTagStart(text, at) {
		const match = /^<\/?([A-Za-z][A-Za-z0-9]*)[\s/>]/.exec(text.slice(at, at + 64));
		return match !== null && WALKED.has(match[1]);
	}
	function integer(value, code) {
		if (value === void 0 || !/^\s*\d+\s*$/.test(value)) throw new KeylayoutError(code, value);
		return parseInt(value, 10);
	}
	function parseModifierKeys(keys) {
		const required = new Set();
		const optional = new Set();
		for (const token of keys.split(/\s+/)) {
			if (token === "") continue;
			const isOptional = token.endsWith("?");
			const name = isOptional ? token.slice(0, -1) : token;
			if (!Object.prototype.hasOwnProperty.call(MODIFIER_TOKENS, name)) throw new KeylayoutError("keylayout_modifier_token", token);
			(isOptional ? optional : required).add(MODIFIER_TOKENS[name]);
		}
		return {
			required: [...required].sort(),
			optional: [...optional].filter((token) => !required.has(token)).sort()
		};
	}
	function readKeylayout(text) {
		if (typeof text !== "string") throw new KeylayoutError("keylayout_text");
		const body = stripComments(text);
		let name = "";
		const layouts = [];
		const modifierMaps = new Map();
		const sets = new Map();
		const actions = new Map();
		const terminators = new Map();
		let modifierMap = null;
		let select = null;
		let set = null;
		let map = null;
		let action = null;
		let inTerminators = false;
		let position = 0;
		for (;;) {
			const open = body.indexOf("<", position);
			if (open === -1) break;
			const tag = matchTag(body, open);
			if (!tag) {
				if (walkedTagStart(body, open)) throw new KeylayoutError("keylayout_malformed_tag", `line ${body.slice(0, open).split("\n").length}`);
				position = open + 1;
				continue;
			}
			position = tag.next;
			const { attrs } = tag;
			if (tag.closing) {
				if (tag.name === "modifierMap") modifierMap = null;
				else if (tag.name === "keyMapSelect") select = null;
				else if (tag.name === "keyMapSet") set = null;
				else if (tag.name === "keyMap") map = null;
				else if (tag.name === "action") action = null;
				else if (tag.name === "terminators") inTerminators = false;
				continue;
			}
			switch (tag.name) {
				case "keyboard":
					name = attrs.name ?? "";
					break;
				case "layout":
					layouts.push(attrs);
					break;
				case "modifierMap":
					if (attrs.id === void 0) throw new KeylayoutError("keylayout_modifier_map_id");
					modifierMap = {
						default_index: integer(attrs.defaultIndex ?? "0", "keylayout_default_index"),
						selects: []
					};
					modifierMaps.set(attrs.id, modifierMap);
					if (tag.selfClosing) modifierMap = null;
					break;
				case "keyMapSelect":
					if (modifierMap) {
						select = {
							index: integer(attrs.mapIndex, "keylayout_map_index"),
							modifiers: []
						};
						modifierMap.selects.push(select);
						if (tag.selfClosing) select = null;
					}
					break;
				case "modifier":
					if (select) select.modifiers.push(parseModifierKeys(attrs.keys ?? ""));
					break;
				case "keyMapSet":
					if (attrs.id === void 0) throw new KeylayoutError("keylayout_key_map_set_id");
					if (!sets.has(attrs.id)) sets.set(attrs.id, new Map());
					set = {
						id: attrs.id,
						maps: sets.get(attrs.id)
					};
					if (tag.selfClosing) set = null;
					break;
				case "keyMap":
					if (set) {
						const index = integer(attrs.index, "keylayout_key_map_index");
						if (!set.maps.has(index)) set.maps.set(index, {
							index,
							keys: new Map()
						});
						map = set.maps.get(index);
						if (attrs.baseIndex !== void 0) map.base = {
							set: attrs.baseMapSet ?? set.id,
							index: integer(attrs.baseIndex, "keylayout_base_index")
						};
						if (tag.selfClosing) map = null;
					}
					break;
				case "key":
					if (set && map) {
						const code = integer(attrs.code, "keylayout_key_code");
						if (map.keys.has(code)) break;
						if (attrs.output !== void 0) map.keys.set(code, {
							code,
							output: attrs.output
						});
						else if (attrs.action !== void 0) map.keys.set(code, {
							code,
							action: attrs.action
						});
					}
					break;
				case "action":
					if (attrs.id === void 0) throw new KeylayoutError("keylayout_action_id");
					if (actions.has(attrs.id)) action = {
						whens: new Map(),
						discarded: true
					};
					else {
						action = {
							id: attrs.id,
							whens: new Map()
						};
						actions.set(attrs.id, action);
					}
					if (tag.selfClosing) action = null;
					break;
				case "when":
					if (action) {
						const state = attrs.state ?? NEUTRAL_STATE;
						if (!action.whens.has(state)) {
							const when = { state };
							if (attrs.output !== void 0 && attrs.output !== "") when.output = attrs.output;
							if (attrs.next !== void 0) when.next = attrs.next;
							action.whens.set(state, when);
						}
					} else if (inTerminators && attrs.state !== void 0 && !terminators.has(attrs.state)) terminators.set(attrs.state, attrs.output ?? "");
					break;
				case "terminators": inTerminators = !tag.selfClosing;
			}
		}
		const first = layouts.find((layout) => layout.first === "0");
		if (!first) throw new KeylayoutError("keylayout_no_layout");
		const mapSet = first.mapSet ?? "";
		const modifiersId = first.modifiers ?? "";
		if (!sets.has(mapSet)) throw new KeylayoutError("keylayout_no_map_set", mapSet);
		if (!modifierMaps.has(modifiersId)) throw new KeylayoutError("keylayout_no_modifier_map", modifiersId);
		const modifiers = modifierMaps.get(modifiersId);
		return {
			schema: 1,
			name,
			map_set: mapSet,
			default_index: modifiers.default_index,
			selects: modifiers.selects,
			key_map_sets: [...sets].map(([id, maps]) => ({
				id,
				key_maps: [...maps.values()].map((entry) => {
					const out = { index: entry.index };
					if (entry.base) out.base = entry.base;
					out.keys = [...entry.keys.values()];
					return out;
				})
			})),
			actions: [...actions.values()].map((entry) => ({
				id: entry.id,
				whens: [...entry.whens.values()]
			})),
			terminators: [...terminators].map(([state, output]) => ({
				state,
				output
			}))
		};
	}
	function modifierMatches(entry, down) {
		for (const name of entry.required) if (!down.has(name)) return false;
		for (const name of down) if (!entry.required.includes(name) && !entry.optional.includes(name)) return false;
		return true;
	}
	function selectIndex(canonical, pressed) {
		const down = new Set(pressed);
		for (const select of canonical.selects) for (const entry of select.modifiers) if (modifierMatches(entry, down)) return select.index;
		return canonical.default_index;
	}
	function indexCanonical(canonical) {
		if (!canonical || canonical.schema !== 1) throw new KeylayoutError("keylayout_schema", String(canonical && canonical.schema));
		const sets = new Map();
		for (const set of canonical.key_map_sets) {
			const maps = new Map();
			for (const map of set.key_maps) maps.set(map.index, {
				base: map.base,
				keys: new Map(map.keys.map((key) => [key.code, key]))
			});
			sets.set(set.id, maps);
		}
		const actions = new Map(canonical.actions.map((action) => [action.id, new Map(action.whens.map((when) => [when.state, when]))]));
		const terminators = new Map(canonical.terminators.map((entry) => [entry.state, entry.output]));
		for (const [, maps] of sets) for (const [, map] of maps) {
			const seen = new Set();
			let current = map;
			while (current && current.base) {
				if (seen.has(current)) throw new KeylayoutError("keylayout_base_cycle");
				seen.add(current);
				const baseSet = sets.get(current.base.set);
				if (!baseSet || !baseSet.has(current.base.index)) throw new KeylayoutError("keylayout_undefined_base", `${current.base.set}/${current.base.index}`);
				current = baseSet.get(current.base.index);
			}
			for (const key of map.keys.values()) if (key.action !== void 0 && !actions.has(key.action)) throw new KeylayoutError("keylayout_undefined_action", key.action);
		}
		return {
			sets,
			actions,
			terminators
		};
	}
	function keyEntry(index, canonical, keyMapIndex, code) {
		let maps = index.sets.get(canonical.map_set);
		let map = maps.get(keyMapIndex);
		while (map) {
			if (map.keys.has(code)) return map.keys.get(code);
			if (!map.base) return null;
			maps = index.sets.get(map.base.set);
			map = maps.get(map.base.index);
		}
		return null;
	}
	function textCell(text) {
		return CONTROL.test(text) || text === "" ? {
			kind: "control",
			text
		} : {
			kind: "text",
			text
		};
	}
	function whenCell(index, when) {
		if (when.next !== void 0 && when.next !== "" && when.next !== NEUTRAL_STATE) return {
			kind: "dead",
			state: when.next,
			terminator: index.terminators.get(when.next) ?? ""
		};
		if (when.output !== void 0) return textCell(when.output);
		return null;
	}
	function entryCell(index, entry, state) {
		if (!entry) return null;
		if (entry.output !== void 0) return state === NEUTRAL_STATE ? textCell(entry.output) : null;
		const when = index.actions.get(entry.action).get(state);
		return when ? whenCell(index, when) : null;
	}
	function buildLayoutModel(canonical, options = {}) {
		const convention = options.convention ?? "ansi";
		const table = macCodeTable(convention);
		const index = indexCanonical(canonical);
		const layers = [];
		const combinations = {};
		const byIndex = new Map();
		for (const combination of MODIFIER_COMBINATIONS) {
			const keyMapIndex = selectIndex(canonical, combination.modifiers);
			if (!byIndex.has(keyMapIndex)) {
				const layer = {
					id: combination.id,
					index: keyMapIndex,
					modifiers: [...combination.modifiers]
				};
				byIndex.set(keyMapIndex, layer);
				layers.push(layer);
			}
			combinations[combination.id] = byIndex.get(keyMapIndex).id;
		}
		for (const select of canonical.selects) if (!byIndex.has(select.index)) {
			const layer = {
				id: `keymap_${select.index}`,
				index: select.index,
				modifiers: select.modifiers.length ? [...select.modifiers[0].required] : []
			};
			byIndex.set(select.index, layer);
			layers.push(layer);
		}
		const codes = new Set();
		for (const layer of layers) {
			let maps = index.sets.get(canonical.map_set);
			let map = maps.get(layer.index);
			while (map) {
				for (const code of map.keys.keys()) codes.add(code);
				if (!map.base) break;
				maps = index.sets.get(map.base.set);
				map = maps.get(map.base.index);
			}
		}
		const unmappedCodes = [...codes].filter((code) => !table.has(code)).sort((a, b) => a - b);
		const mapped = [...codes].filter((code) => table.has(code)).sort((a, b) => a - b);
		const states = new Set();
		for (const action of index.actions.values()) for (const state of action.keys()) if (state !== NEUTRAL_STATE) states.add(state);
		for (const state of index.terminators.keys()) states.add(state);
		const cellsFor = (state) => {
			const keys = {};
			for (const code of mapped) {
				const row = {};
				for (const layer of layers) {
					const cell = entryCell(index, keyEntry(index, canonical, layer.index, code), state);
					if (cell) row[layer.id] = cell;
				}
				if (Object.keys(row).length) keys[table.get(code)] = row;
			}
			return keys;
		};
		const deadKeys = {};
		for (const state of [...states].sort()) deadKeys[state] = {
			state,
			terminator: index.terminators.get(state) ?? "",
			keys: cellsFor(state)
		};
		return {
			name: canonical.name,
			convention,
			layers,
			combinations,
			keys: cellsFor(NEUTRAL_STATE),
			deadKeys,
			unmappedCodes
		};
	}
	function parseKeylayout(text, options = {}) {
		return buildLayoutModel(readKeylayout(text), options);
	}
	// packages/layout/keyviz/src/common/legends.js
	const LEGENDS = Object.freeze({
		escape: Object.freeze({
			symbol: "Esc",
			name: "Escape"
		}),
		tab: Object.freeze({
			symbol: "↹",
			name: "Tab"
		}),
		caps_lock: Object.freeze({
			symbol: "⇪",
			classic: "🔒",
			name: "Caps Lock"
		}),
		shift: Object.freeze({
			symbol: "⇧",
			name: "Shift"
		}),
		control: Object.freeze({
			symbol: "Ctrl",
			name: "Control"
		}),
		alt: Object.freeze({
			symbol: "Alt",
			name: "Alt"
		}),
		alt_graph: Object.freeze({
			symbol: "AltGr",
			name: "AltGr"
		}),
		meta: Object.freeze({
			symbol: "⊞",
			classic: "Win",
			name: "Windows"
		}),
		command: Object.freeze({
			symbol: "⌘",
			name: "Command"
		}),
		option: Object.freeze({
			symbol: "⌥",
			classic: "Option",
			name: "Option"
		}),
		fn: Object.freeze({
			symbol: "Fn",
			name: "Function"
		}),
		menu: Object.freeze({
			symbol: "☰",
			name: "Menu"
		}),
		space: Object.freeze({
			symbol: "␣",
			name: "Space"
		}),
		enter: Object.freeze({
			symbol: "↩︎",
			name: "Enter"
		}),
		backspace: Object.freeze({
			symbol: "⌫",
			name: "Backspace"
		}),
		delete: Object.freeze({
			symbol: "⌦",
			name: "Delete"
		}),
		print_screen: Object.freeze({
			symbol: "PrtSc",
			name: "Print Screen"
		}),
		insert: Object.freeze({
			symbol: "Ins",
			name: "Insert"
		}),
		home: Object.freeze({
			symbol: "⇱",
			name: "Home"
		}),
		end: Object.freeze({
			symbol: "⇲",
			name: "End"
		}),
		page_up: Object.freeze({
			symbol: "⇞",
			name: "Page Up"
		}),
		page_down: Object.freeze({
			symbol: "⇟",
			name: "Page Down"
		}),
		arrow_left: Object.freeze({
			symbol: "←",
			name: "Left"
		}),
		arrow_right: Object.freeze({
			symbol: "→",
			name: "Right"
		}),
		arrow_up: Object.freeze({
			symbol: "↑",
			name: "Up"
		}),
		arrow_down: Object.freeze({
			symbol: "↓",
			name: "Down"
		}),
		layer: Object.freeze({
			symbol: "Layer",
			name: "Layer"
		}),
		layer_lower: Object.freeze({
			symbol: "▽",
			name: "Lower layer"
		}),
		layer_raise: Object.freeze({
			symbol: "△",
			name: "Raise layer"
		}),
		one_shot: Object.freeze({
			symbol: "OneShot",
			name: "One-shot Shift"
		}),
		caps_word: Object.freeze({
			symbol: "CapsWord",
			name: "Caps Word"
		}),
		copy: Object.freeze({
			symbol: "Ⓒ",
			name: "Copy"
		}),
		paste: Object.freeze({
			symbol: "Ⓥ",
			name: "Paste"
		}),
		cut: Object.freeze({
			symbol: "Ⓧ",
			name: "Cut"
		}),
		alt_tab: Object.freeze({
			symbol: "Alt ↹",
			name: "Alt+Tab"
		}),
		magic: Object.freeze({
			symbol: "★",
			name: "Magic key"
		}),
		convert: Object.freeze({
			symbol: "変換",
			name: "Convert"
		}),
		non_convert: Object.freeze({
			symbol: "無変換",
			name: "Non-convert"
		}),
		kana: Object.freeze({
			symbol: "かな",
			name: "Kana"
		}),
		hankaku: Object.freeze({
			symbol: "半/全",
			name: "Hankaku/Zenkaku"
		}),
		eisu: Object.freeze({
			symbol: "英数",
			name: "Eisu"
		}),
		touch_id: Object.freeze({
			symbol: "◎",
			name: "Touch ID"
		}),
		...Object.fromEntries(Array.from({ length: 12 }, (_, index) => `F${index + 1}`).map((key) => [key.toLowerCase(), Object.freeze({
			symbol: key,
			name: key
		})]))
	});
	const LEGEND_IDS = Object.freeze(Object.keys(LEGENDS));
	const LOOKS = Object.freeze(["contrast", "classic"]);
	function checkLook(look) {
		if (!LOOKS.includes(look)) throw new Error(`keyviz: unknown look « ${look} »`);
		return look;
	}
	function legend(id, names = {}, look = LOOKS[0]) {
		if (!Object.prototype.hasOwnProperty.call(LEGENDS, id)) throw new Error(`keyviz: unknown legend « ${id} »`);
		const { symbol, classic, name } = LEGENDS[id];
		return {
			symbol: checkLook(look) === "classic" && classic !== void 0 ? classic : symbol,
			name: names[id] ?? name
		};
	}
	function legendEntry(id, labels, look) {
		if (Array.isArray(id)) {
			if (id.length === 0) throw new Error("keyviz: a chord names at least one legend");
			const parts = id.map((part) => legend(part, labels.legends, look));
			return {
				text: parts.map((part) => part.symbol).join(" "),
				name: parts.map((part) => part.name).join(" + "),
				legend: null
			};
		}
		const { symbol, name } = legend(id, labels.legends, look);
		return {
			text: symbol,
			name,
			legend: id
		};
	}
	// packages/layout/keyviz/src/common/geometry.js
	const FUNCTION_CODES = Object.freeze([
		"Escape",
		"Tab",
		"CapsLock",
		"ShiftLeft",
		"ShiftRight",
		"ControlLeft",
		"ControlRight",
		"AltLeft",
		"AltRight",
		"MetaLeft",
		"MetaRight",
		"ContextMenu",
		"Fn",
		"Enter",
		"Backspace",
		"Delete",
		"Insert",
		"Home",
		"End",
		"PageUp",
		"PageDown",
		"PrintScreen",
		"ArrowLeft",
		"ArrowRight",
		"ArrowUp",
		"ArrowDown",
		"Convert",
		"NonConvert",
		"KanaMode",
		"Lang1",
		"Lang2",
		...Array.from({ length: 12 }, (_, index) => `F${index + 1}`)
	]);
	const HANDS = Object.freeze(["left", "right"]);
	const FINGERS = Object.freeze([
		"pinky",
		"ring",
		"middle",
		"index",
		"thumb"
	]);
	const KEY_FIELDS = new Set([
		"id",
		"code",
		"legend",
		"x",
		"y",
		"w",
		"h",
		"bottom",
		"r",
		"rx",
		"ry",
		"hand",
		"finger"
	]);
	const GEOMETRY_FIELDS = new Set([
		"id",
		"name",
		"family",
		"keys"
	]);
	const FAMILIES = new Set([
		"row_staggered",
		"ortholinear",
		"columnar",
		"split_columnar"
	]);
	const KNOWN_CODES = new Set([...LAYOUT_CODES, ...FUNCTION_CODES]);
	const EPSILON = 1e-6;
	const isNumber = (value) => typeof value === "number" && Number.isFinite(value);
	function rectangles(key) {
		const w = key.w ?? 1;
		const h = key.h ?? 1;
		if (!key.bottom) return [{
			x: key.x,
			y: key.y,
			w,
			h
		}];
		return [{
			x: key.x,
			y: key.y,
			w,
			h: 1
		}, {
			x: key.bottom.x,
			y: key.y + 1,
			w: key.bottom.w,
			h: h - 1
		}];
	}
	function overlap(a, b) {
		return a.x + a.w > b.x + EPSILON && b.x + b.w > a.x + EPSILON && a.y + a.h > b.y + EPSILON && b.y + b.h > a.y + EPSILON;
	}
	function geometryProblems(geometry) {
		const problems = [];
		if (!geometry || typeof geometry !== "object") return ["geometry is not an object"];
		for (const field of Object.keys(geometry)) if (!GEOMETRY_FIELDS.has(field)) problems.push(`unknown geometry field « ${field} »`);
		if (typeof geometry.id !== "string" || !/^[a-z][a-z0-9_]*$/.test(geometry.id)) problems.push("geometry id must match ^[a-z][a-z0-9_]*$");
		if (typeof geometry.name !== "string" || geometry.name === "") problems.push("geometry has no name");
		if (!FAMILIES.has(geometry.family)) problems.push(`unknown family « ${geometry.family} »`);
		if (!Array.isArray(geometry.keys) || geometry.keys.length === 0) return problems.concat("geometry has no keys");
		const ids = new Set();
		const codes = new Set();
		for (const key of geometry.keys) {
			const where = `key ${key && key.id}`;
			for (const field of Object.keys(key)) if (!KEY_FIELDS.has(field)) problems.push(`${where}: unknown field « ${field} »`);
			if (typeof key.id !== "string" || !/^[A-Za-z][A-Za-z0-9_]*$/.test(key.id)) problems.push(`${where}: id must match ^[A-Za-z][A-Za-z0-9_]*$`);
			else if (ids.has(key.id)) problems.push(`${where}: duplicate id`);
			ids.add(key.id);
			if (key.code !== void 0) {
				if (!KNOWN_CODES.has(key.code)) problems.push(`${where}: unknown code « ${key.code} »`);
				else if (codes.has(key.code)) problems.push(`${where}: code ${key.code} appears twice`);
				codes.add(key.code);
			}
			if (key.legend !== void 0 && !LEGEND_IDS.includes(key.legend)) problems.push(`${where}: unknown legend « ${key.legend} »`);
			if (!isNumber(key.x) || !isNumber(key.y)) problems.push(`${where}: x and y must be numbers`);
			for (const field of ["w", "h"]) if (key[field] !== void 0 && !(isNumber(key[field]) && key[field] > 0)) problems.push(`${where}: ${field} must be a positive number`);
			if (key.bottom !== void 0) {
				const { bottom } = key;
				const w = key.w ?? 1;
				if (!((key.h ?? 1) > 1)) problems.push(`${where}: an L key spans more than one row`);
				if (!bottom || !isNumber(bottom.x) || !(isNumber(bottom.w) && bottom.w > 0)) problems.push(`${where}: bottom needs x and a positive w`);
				else if (bottom.x <= key.x || bottom.x + bottom.w > key.x + w + EPSILON) problems.push(`${where}: the lower row must sit under the upper one, notched on the left`);
				else if (Object.keys(bottom).some((field) => field !== "x" && field !== "w")) problems.push(`${where}: bottom holds only x and w`);
			}
			if (key.r !== void 0) {
				if (!isNumber(key.r)) problems.push(`${where}: r must be a number of degrees`);
				if (!isNumber(key.rx) || !isNumber(key.ry)) problems.push(`${where}: a rotated key needs its centre rx, ry`);
			} else if (key.rx !== void 0 || key.ry !== void 0) problems.push(`${where}: rx and ry belong to a rotated key`);
			if (key.hand !== void 0 && !HANDS.includes(key.hand)) problems.push(`${where}: unknown hand « ${key.hand} »`);
			if (key.finger !== void 0 && !FINGERS.includes(key.finger)) problems.push(`${where}: unknown finger « ${key.finger} »`);
			if (key.hand === void 0 !== (key.finger === void 0)) problems.push(`${where}: hand and finger go together`);
		}
		const flat = geometry.keys.filter((key) => !key.r && isNumber(key.x) && isNumber(key.y));
		for (let i = 0; i < flat.length; i++) for (let j = i + 1; j < flat.length; j++) for (const a of rectangles(flat[i])) for (const b of rectangles(flat[j])) if (overlap(a, b)) problems.push(`keys ${flat[i].id} and ${flat[j].id} overlap`);
		return [...new Set(problems)];
	}
	function validateGeometry(geometry) {
		const problems = geometryProblems(geometry);
		if (problems.length) throw new Error(`keyviz: invalid geometry ${geometry && geometry.id}: ${problems.join("; ")}`);
		return geometry;
	}
	function rotatePoint(x, y, key) {
		if (!key.r) return [x, y];
		const angle = key.r * Math.PI / 180;
		const dx = x - key.rx;
		const dy = y - key.ry;
		return [key.rx + dx * Math.cos(angle) - dy * Math.sin(angle), key.ry + dx * Math.sin(angle) + dy * Math.cos(angle)];
	}
	function geometryBounds(geometry) {
		let minX = 1e400;
		let minY = 1e400;
		let maxX = -1e400;
		let maxY = -1e400;
		for (const key of geometry.keys) {
			const w = key.w ?? 1;
			const h = key.h ?? 1;
			for (const [cx, cy] of [
				[key.x, key.y],
				[key.x + w, key.y],
				[key.x, key.y + h],
				[key.x + w, key.y + h]
			]) {
				const [x, y] = rotatePoint(cx, cy, key);
				minX = Math.min(minX, x);
				minY = Math.min(minY, y);
				maxX = Math.max(maxX, x);
				maxY = Math.max(maxY, y);
			}
		}
		return {
			minX,
			minY,
			width: maxX - minX,
			height: maxY - minY
		};
	}
	function lPath(key, drawing) {
		if (!key.bottom || !((key.h ?? 1) > 1)) throw new Error("keyviz: the key is not a two-row L");
		const { gap, radius } = drawing;
		if (!(gap >= 0) || !(radius >= 0)) throw new Error("keyviz: gap and radius are key units");
		const width = (key.w ?? 1) - gap;
		const height = key.h - gap;
		const notchX = key.bottom.x - key.x;
		const notchY = 1 - gap;
		if (!(notchX > 0) || notchX + key.bottom.w - gap > width + 1e-9) throw new Error("keyviz: the lower row does not sit under the upper one");
		const r = Math.min(radius, notchX / 2, notchY / 2);
		const n = (value) => Number(value.toFixed(4));
		return {
			d: [
				`M ${n(r)} 0`,
				`H ${n(width - r)}`,
				`A ${n(r)} ${n(r)} 0 0 1 ${n(width)} ${n(r)}`,
				`V ${n(height - r)}`,
				`A ${n(r)} ${n(r)} 0 0 1 ${n(width - r)} ${n(height)}`,
				`H ${n(notchX + r)}`,
				`A ${n(r)} ${n(r)} 0 0 1 ${n(notchX)} ${n(height - r)}`,
				`V ${n(notchY + r)}`,
				`A ${n(r)} ${n(r)} 0 0 0 ${n(notchX - r)} ${n(notchY)}`,
				`H ${n(r)}`,
				`A ${n(r)} ${n(r)} 0 0 1 0 ${n(notchY - r)}`,
				`V ${n(r)}`,
				`A ${n(r)} ${n(r)} 0 0 1 ${n(r)} 0`,
				"Z"
			].join(" "),
			width,
			height,
			notchX,
			notchY
		};
	}
	function withFigures(geometry, keys = {}) {
		const small = geometry.keys.filter((key) => key.h < 1).map((key) => [key.id, { figure: true }]);
		return {
			...Object.fromEntries(small),
			...keys
		};
	}
	// packages/layout/keyviz/src/common/geometries/build.js
	const CHART = Object.freeze({
		left: Object.freeze({
			pinky: [
				"Escape",
				"Backquote",
				"Digit1",
				"Tab",
				"KeyQ",
				"CapsLock",
				"KeyA",
				"ShiftLeft",
				"IntlBackslash",
				"KeyZ",
				"ControlLeft",
				"MetaLeft",
				"Fn"
			],
			ring: [
				"Digit2",
				"KeyW",
				"KeyS",
				"KeyX"
			],
			middle: [
				"Digit3",
				"KeyE",
				"KeyD",
				"KeyC"
			],
			index: [
				"Digit4",
				"Digit5",
				"KeyR",
				"KeyT",
				"KeyF",
				"KeyG",
				"KeyV",
				"KeyB"
			],
			thumb: [
				"AltLeft",
				"NonConvert",
				"Lang2",
				"Space"
			]
		}),
		right: Object.freeze({
			index: [
				"Digit6",
				"Digit7",
				"KeyY",
				"KeyU",
				"KeyH",
				"KeyJ",
				"KeyN",
				"KeyM"
			],
			middle: [
				"Digit8",
				"KeyI",
				"KeyK",
				"Comma"
			],
			ring: [
				"Digit9",
				"KeyO",
				"KeyL",
				"Period"
			],
			pinky: [
				"Digit0",
				"Minus",
				"Equal",
				"IntlYen",
				"Backspace",
				"KeyP",
				"BracketLeft",
				"BracketRight",
				"Backslash",
				"Semicolon",
				"Quote",
				"Enter",
				"Slash",
				"IntlRo",
				"ShiftRight",
				"ControlRight",
				"ContextMenu",
				"MetaRight"
			],
			thumb: [
				"AltRight",
				"Convert",
				"KanaMode",
				"Lang1"
			]
		})
	});
	const FINGER_OF = new Map();
	for (const [hand, fingers] of Object.entries(CHART)) for (const [finger, codes] of Object.entries(fingers)) for (const code of codes) FINGER_OF.set(code, {
		hand,
		finger
	});
	function charted(key) {
		const out = {
			id: key.id ?? key.code,
			...key
		};
		const owner = key.code !== void 0 ? FINGER_OF.get(key.code) : void 0;
		if (owner && out.hand === void 0) Object.assign(out, owner);
		return out;
	}
	const tidy = (value) => Math.round(value * 1e6) / 1e6;
	function row(y, x0, specs) {
		const keys = [];
		let x = x0;
		for (const spec of specs) {
			const item = typeof spec === "string" ? { code: spec } : spec;
			const { gap = 0, ...rest } = item;
			x = tidy(x + gap);
			keys.push(charted({
				...rest,
				x,
				y
			}));
			x = tidy(x + (item.w ?? 1));
		}
		return keys;
	}
	function columns(half) {
		const keys = [];
		let x = half.x0;
		for (const column of half.columns) {
			column.keys.forEach((spec, rowIndex) => {
				if (spec === null) return;
				const item = typeof spec === "string" ? { code: spec } : spec;
				const key = {
					id: item.id ?? item.code,
					...item,
					x: x + (item.dx ?? 0),
					y: half.y0 + rowIndex + (column.dy ?? 0),
					hand: half.hand,
					finger: item.finger ?? column.finger
				};
				delete key.dx;
				if (column.w !== void 0 && key.w === void 0) key.w = column.w;
				keys.push(key);
			});
			x += column.w ?? 1;
		}
		return keys;
	}
	function rotated(keys, r, rx, ry) {
		return keys.map((key) => ({
			...key,
			r,
			rx,
			ry
		}));
	}
	function freezeGeometry(geometry) {
		for (const key of geometry.keys) {
			if (key.bottom) Object.freeze(key.bottom);
			Object.freeze(key);
		}
		Object.freeze(geometry.keys);
		return Object.freeze(geometry);
	}
	// packages/layout/keyviz/src/common/geometries/rows.js
	const DIGITS = [
		"Digit1",
		"Digit2",
		"Digit3",
		"Digit4",
		"Digit5",
		"Digit6",
		"Digit7",
		"Digit8",
		"Digit9",
		"Digit0"
	];
	const TOP = [
		"KeyQ",
		"KeyW",
		"KeyE",
		"KeyR",
		"KeyT",
		"KeyY",
		"KeyU",
		"KeyI",
		"KeyO",
		"KeyP"
	];
	const HOME = [
		"KeyA",
		"KeyS",
		"KeyD",
		"KeyF",
		"KeyG",
		"KeyH",
		"KeyJ",
		"KeyK",
		"KeyL",
		"Semicolon"
	];
	const BOTTOM = [
		"KeyZ",
		"KeyX",
		"KeyC",
		"KeyV",
		"KeyB",
		"KeyN",
		"KeyM",
		"Comma",
		"Period",
		"Slash"
	];
	const fn$1 = (code, legend, w = 1) => ({
		code,
		legend,
		w
	});
	const FUNCTION_KEYS = Array.from({ length: 12 }, (_, index) => fn$1(`F${index + 1}`, `f${index + 1}`));
	// packages/layout/keyviz/src/common/geometries/staggered.js
	function desktopBottom(y) {
		return row(y, 0, [
			fn$1("ControlLeft", "control", 1.25),
			fn$1("MetaLeft", "meta", 1.25),
			fn$1("AltLeft", "alt", 1.25),
			fn$1("Space", "space", 6.25),
			fn$1("AltRight", "alt_graph", 1.25),
			fn$1("MetaRight", "meta", 1.25),
			fn$1("ContextMenu", "menu", 1.25),
			fn$1("ControlRight", "control", 1.25)
		]);
	}
	function compactBottom$1(y) {
		return row(y, 0, [
			fn$1("ControlLeft", "control", 1.25),
			fn$1("MetaLeft", "meta", 1.25),
			fn$1("AltLeft", "alt", 1.25),
			fn$1("Space", "space", 6.25),
			fn$1("AltRight", "alt_graph"),
			fn$1("Fn", "fn"),
			fn$1("ControlRight", "control"),
			fn$1("ArrowLeft", "arrow_left"),
			fn$1("ArrowDown", "arrow_down"),
			fn$1("ArrowRight", "arrow_right")
		]);
	}
	function laptopBottom(y) {
		const w = 1.2;
		return [
			...row(y, 0, [
				fn$1("ControlLeft", "control", w),
				fn$1("Fn", "fn"),
				fn$1("MetaLeft", "meta"),
				fn$1("AltLeft", "alt"),
				fn$1("Space", "space", 5),
				fn$1("AltRight", "alt_graph"),
				fn$1("ControlRight", "control"),
				fn$1("ArrowLeft", "arrow_left", w)
			]),
			charted({
				...fn$1("ArrowUp", "arrow_up", w),
				x: 12.399999999999999,
				y,
				h: .5
			}),
			charted({
				...fn$1("ArrowDown", "arrow_down", w),
				x: 12.399999999999999,
				y: y + .5,
				h: .5
			}),
			charted({
				...fn$1("ArrowRight", "arrow_right", w),
				x: 13.6,
				y
			})
		];
	}
	function ansiRows$1(bottom, lastRow = [fn$1("ShiftRight", "shift", 2.75)]) {
		return [
			...row(0, 0, [
				"Backquote",
				...DIGITS,
				"Minus",
				"Equal",
				fn$1("Backspace", "backspace", 2)
			]),
			...row(1, 0, [
				fn$1("Tab", "tab", 1.5),
				...TOP,
				"BracketLeft",
				"BracketRight",
				{
					code: "Backslash",
					w: 1.5
				}
			]),
			...row(2, 0, [
				fn$1("CapsLock", "caps_lock", 1.75),
				...HOME,
				"Quote",
				fn$1("Enter", "enter", 2.25)
			]),
			...row(3, 0, [
				fn$1("ShiftLeft", "shift", 2.25),
				...BOTTOM,
				...lastRow
			]),
			...bottom(4)
		];
	}
	const ISO_ENTER = Object.freeze({
		code: "Enter",
		legend: "enter",
		x: 13.5,
		y: 1,
		w: 1.5,
		h: 2,
		bottom: {
			x: 13.75,
			w: 1.25
		}
	});
	function isoRows$1(bottom, lastRow = [fn$1("ShiftRight", "shift", 2.75)]) {
		return [
			...row(0, 0, [
				"Backquote",
				...DIGITS,
				"Minus",
				"Equal",
				fn$1("Backspace", "backspace", 2)
			]),
			...row(1, 0, [
				fn$1("Tab", "tab", 1.5),
				...TOP,
				"BracketLeft",
				"BracketRight"
			]),
			charted({
				...ISO_ENTER,
				bottom: { ...ISO_ENTER.bottom }
			}),
			...row(2, 0, [
				fn$1("CapsLock", "caps_lock", 1.75),
				...HOME,
				"Quote",
				"Backslash"
			]),
			...row(3, 0, [
				fn$1("ShiftLeft", "shift", 1.25),
				"IntlBackslash",
				...BOTTOM,
				...lastRow
			]),
			...bottom(4)
		];
	}
	const ANSI = freezeGeometry({
		id: "ansi",
		name: "ANSI",
		family: "row_staggered",
		keys: ansiRows$1(desktopBottom)
	});
	function laptopRows(iso) {
		const numbers = [
			"Backquote",
			...DIGITS,
			"Minus",
			"Equal",
			fn$1("Backspace", "backspace", 1.8)
		];
		const top = [
			fn$1("Tab", "tab", 1.4),
			...TOP,
			"BracketLeft",
			"BracketRight"
		];
		const home = [
			fn$1("CapsLock", "caps_lock", 1.6),
			...HOME,
			"Quote"
		];
		const right = fn$1("ShiftRight", "shift", 2.6);
		if (!iso) return [
			...row(0, 0, numbers),
			...row(1, 0, [...top, {
				code: "Backslash",
				w: 1.4
			}]),
			...row(2, 0, [...home, fn$1("Enter", "enter", 2.2)]),
			...row(3, 0, [
				fn$1("ShiftLeft", "shift", 2.2),
				...BOTTOM,
				right
			]),
			...laptopBottom(4)
		];
		return [
			...row(0, 0, numbers),
			...row(1, 0, top),
			charted({
				...fn$1("Enter", "enter", 1.4),
				x: 13.4,
				y: 1,
				h: 2,
				bottom: {
					x: 13.6,
					w: 1.2
				}
			}),
			...row(2, 0, [...home, "Backslash"]),
			...row(3, 0, [
				fn$1("ShiftLeft", "shift", 1.2),
				"IntlBackslash",
				...BOTTOM,
				right
			]),
			...laptopBottom(4)
		];
	}
	const ANSI_LAPTOP = freezeGeometry({
		id: "ansi_laptop",
		name: "ANSI (laptop)",
		family: "row_staggered",
		keys: laptopRows(false)
	});
	const COMPACT_SHIFT = [fn$1("ShiftRight", "shift", 1.75), fn$1("ArrowUp", "arrow_up")];
	const compactColumn = () => [
		charted({
			...fn$1("Home", "home"),
			x: 15,
			y: 0
		}),
		charted({
			...fn$1("PageUp", "page_up"),
			x: 15,
			y: 1
		}),
		charted({
			...fn$1("PageDown", "page_down"),
			x: 15,
			y: 2
		}),
		charted({
			...fn$1("End", "end"),
			x: 15,
			y: 3
		})
	];
	const ANSI_75 = freezeGeometry({
		id: "ansi_75",
		name: "ANSI 75 %",
		family: "row_staggered",
		keys: [...ansiRows$1(compactBottom$1, COMPACT_SHIFT), ...compactColumn()]
	});
	const ISO = freezeGeometry({
		id: "iso",
		name: "ISO",
		family: "row_staggered",
		keys: isoRows$1(desktopBottom)
	});
	const ISO_LAPTOP = freezeGeometry({
		id: "iso_laptop",
		name: "ISO (laptop)",
		family: "row_staggered",
		keys: laptopRows(true)
	});
	const ISO_75 = freezeGeometry({
		id: "iso_75",
		name: "ISO 75 %",
		family: "row_staggered",
		keys: [...isoRows$1(compactBottom$1, COMPACT_SHIFT), ...compactColumn()]
	});
	const ABNT = freezeGeometry({
		id: "abnt",
		name: "ABNT",
		family: "row_staggered",
		keys: isoRows$1(desktopBottom, ["IntlRo", fn$1("ShiftRight", "shift", 1.75)])
	});
	const JIS = freezeGeometry({
		id: "jis",
		name: "JIS",
		family: "row_staggered",
		keys: [
			...row(0, 0, [
				{ code: "Backquote" },
				...DIGITS,
				"Minus",
				"Equal",
				"IntlYen",
				fn$1("Backspace", "backspace")
			]),
			...row(1, 0, [
				fn$1("Tab", "tab", 1.5),
				...TOP,
				"BracketLeft",
				"BracketRight"
			]),
			charted({
				...ISO_ENTER,
				bottom: { ...ISO_ENTER.bottom }
			}),
			...row(2, 0, [
				fn$1("CapsLock", "eisu", 1.75),
				...HOME,
				"Quote",
				"Backslash"
			]),
			...row(3, 0, [
				fn$1("ShiftLeft", "shift", 2.25),
				...BOTTOM,
				"IntlRo",
				fn$1("ShiftRight", "shift", 1.75)
			]),
			...row(4, 0, [
				fn$1("ControlLeft", "control", 1.25),
				fn$1("MetaLeft", "meta"),
				fn$1("AltLeft", "alt", 1.25),
				fn$1("NonConvert", "non_convert"),
				fn$1("Space", "space", 4.5),
				fn$1("Convert", "convert", 1.25),
				fn$1("KanaMode", "kana", 1.25),
				fn$1("AltRight", "alt_graph", 1.25),
				fn$1("ContextMenu", "menu"),
				fn$1("ControlRight", "control", 1.25)
			])
		]
	});
	const DESKTOP_FUNCTION_ROW = Object.freeze(row(-1.25, 0, [
		fn$1("Escape", "escape"),
		{
			...FUNCTION_KEYS[0],
			gap: 1
		},
		...FUNCTION_KEYS.slice(1, 4),
		{
			...FUNCTION_KEYS[4],
			gap: .5
		},
		...FUNCTION_KEYS.slice(5, 8),
		{
			...FUNCTION_KEYS[8],
			gap: .5
		},
		...FUNCTION_KEYS.slice(9)
	]).map(Object.freeze));
	const COMPACT_FUNCTION_ROW = Object.freeze(row(-1, 0, [
		fn$1("Escape", "escape"),
		...FUNCTION_KEYS,
		fn$1("PrintScreen", "print_screen"),
		fn$1("Insert", "insert"),
		fn$1("Delete", "delete")
	]).map(Object.freeze));
	const LAPTOP_FUNCTION_ROW = Object.freeze(row(-.6, 0, [
		fn$1("Escape", "escape", 1.2),
		...FUNCTION_KEYS,
		fn$1("Delete", "delete", 1.6)
	].map((key) => ({
		...key,
		h: .6
	}))).map(Object.freeze));
	// packages/layout/keyviz/src/common/geometries/apple.js
	const thumb = (key, hand) => ({
		...key,
		hand,
		finger: "thumb"
	});
	const pinky = (key, hand) => ({
		...key,
		hand,
		finger: "pinky"
	});
	function compactBottom(y) {
		return [
			...row(y, 0, [
				fn$1("Fn", "fn"),
				fn$1("ControlLeft", "control"),
				pinky(fn$1("AltLeft", "option"), "left"),
				thumb(fn$1("MetaLeft", "command", 1.25), "left"),
				fn$1("Space", "space", 5),
				thumb(fn$1("MetaRight", "command", 1.25), "right"),
				thumb(fn$1("AltRight", "option"), "right"),
				fn$1("ArrowLeft", "arrow_left")
			]),
			charted({
				...fn$1("ArrowUp", "arrow_up"),
				x: 12.5,
				y,
				h: .5
			}),
			charted({
				...fn$1("ArrowDown", "arrow_down"),
				x: 12.5,
				y: y + .5,
				h: .5
			}),
			charted({
				...fn$1("ArrowRight", "arrow_right"),
				x: 13.5,
				y
			})
		];
	}
	function keypadBottom(y) {
		return row(y, 0, [
			fn$1("ControlLeft", "control", 1.5),
			pinky(fn$1("AltLeft", "option", 1.25), "left"),
			thumb(fn$1("MetaLeft", "command", 1.5), "left"),
			fn$1("Space", "space", 6),
			thumb(fn$1("MetaRight", "command", 1.5), "right"),
			thumb(fn$1("AltRight", "option", 1.25), "right"),
			fn$1("ControlRight", "control", 1.5)
		]);
	}
	const numberRow = () => row(0, 0, [
		"Backquote",
		...DIGITS,
		"Minus",
		"Equal",
		fn$1("Backspace", "backspace", 1.5)
	]);
	function isoRows(bottom) {
		return [
			...numberRow(),
			...row(1, 0, [
				fn$1("Tab", "tab", 1.5),
				...TOP,
				"BracketLeft",
				"BracketRight"
			]),
			charted({
				...fn$1("Enter", "enter"),
				x: 13.5,
				y: 1,
				h: 2,
				bottom: {
					x: 13.75,
					w: .75
				}
			}),
			...row(2, 0, [
				fn$1("CapsLock", "caps_lock", 1.75),
				...HOME,
				"Quote",
				"Backslash"
			]),
			...row(3, 0, [
				fn$1("ShiftLeft", "shift", 1.25),
				"IntlBackslash",
				...BOTTOM,
				fn$1("ShiftRight", "shift", 2.25)
			]),
			...bottom(4)
		];
	}
	function ansiRows(bottom) {
		return [
			...numberRow(),
			...row(1, 0, [
				fn$1("Tab", "tab", 1.5),
				...TOP,
				"BracketLeft",
				"BracketRight",
				"Backslash"
			]),
			...row(2, 0, [
				fn$1("CapsLock", "caps_lock", 1.75),
				...HOME,
				"Quote",
				fn$1("Enter", "enter", 1.75)
			]),
			...row(3, 0, [
				fn$1("ShiftLeft", "shift", 2.25),
				...BOTTOM,
				fn$1("ShiftRight", "shift", 2.25)
			]),
			...bottom(4)
		];
	}
	const APPLE_FUNCTION_ROW = Object.freeze(row(-1, 0, [
		fn$1("Escape", "escape", 1.5),
		...FUNCTION_KEYS,
		{
			id: "TouchId",
			legend: "touch_id"
		}
	]).map(Object.freeze));
	const apple = (id, name, keys) => freezeGeometry({
		id,
		name,
		family: "row_staggered",
		keys
	});
	const APPLE_ISO = apple("apple_iso", "Apple ISO", isoRows(compactBottom));
	const APPLE_ANSI = apple("apple_ansi", "Apple ANSI", ansiRows(compactBottom));
	const APPLE_ISO_KEYPAD = apple("apple_iso_keypad", "Apple ISO (with keypad)", isoRows(keypadBottom));
	const APPLE_ANSI_KEYPAD = apple("apple_ansi_keypad", "Apple ANSI (with keypad)", ansiRows(keypadBottom));
	// packages/layout/keyviz/src/common/geometries/ergonomic.js
	const fn = (code, legend, extra = {}) => ({
		code,
		legend,
		...extra
	});
	const blank = (id, extra = {}) => ({
		id,
		...extra
	});
	const STAGGER = [
		.25,
		.25,
		.125,
		0,
		.125,
		.25
	];
	const ERGODOX_STAGGER = [
		.375,
		.375,
		.125,
		0,
		.125,
		.25
	];
	function ergodox() {
		const left = columns({
			hand: "left",
			x0: 0,
			y0: 0,
			columns: [
				{
					dy: ERGODOX_STAGGER[0],
					w: 1.5,
					finger: "pinky",
					keys: [
						"Backquote",
						fn("Tab", "tab"),
						fn("CapsLock", "caps_lock"),
						fn("ShiftLeft", "shift"),
						null
					]
				},
				{
					dy: ERGODOX_STAGGER[1],
					finger: "pinky",
					keys: [
						"Digit1",
						"KeyQ",
						"KeyA",
						"KeyZ",
						blank("L_B1")
					]
				},
				{
					dy: ERGODOX_STAGGER[2],
					finger: "ring",
					keys: [
						"Digit2",
						"KeyW",
						"KeyS",
						"KeyX",
						blank("L_B2")
					]
				},
				{
					dy: ERGODOX_STAGGER[3],
					finger: "middle",
					keys: [
						"Digit3",
						"KeyE",
						"KeyD",
						"KeyC",
						blank("L_B3")
					]
				},
				{
					dy: ERGODOX_STAGGER[4],
					finger: "index",
					keys: [
						"Digit4",
						"KeyR",
						"KeyF",
						"KeyV",
						blank("L_B4")
					]
				},
				{
					dy: ERGODOX_STAGGER[5],
					finger: "index",
					keys: [
						"Digit5",
						"KeyT",
						"KeyG",
						"KeyB",
						null
					]
				}
			]
		});
		left.push({
			id: "L_B0",
			x: .5,
			y: 4 + ERGODOX_STAGGER[0],
			hand: "left",
			finger: "pinky"
		});
		left.push({
			id: "L_I0",
			x: 6.5,
			y: .25,
			hand: "left",
			finger: "index"
		}, {
			id: "L_I1",
			x: 6.5,
			y: 1.25,
			h: 1.5,
			hand: "left",
			finger: "index"
		}, {
			id: "L_I2",
			x: 6.5,
			y: 2.75,
			h: 1.5,
			hand: "left",
			finger: "index"
		});
		const leftThumb = rotated([
			{
				id: "L_T0",
				x: 7.5,
				y: 4.5
			},
			{
				id: "L_T1",
				x: 8.5,
				y: 4.5
			},
			{
				id: "L_T2",
				x: 8.5,
				y: 5.5
			},
			{
				id: "L_T3",
				x: 6.5,
				y: 5.5,
				h: 2
			},
			{
				id: "L_T4",
				x: 7.5,
				y: 5.5,
				h: 2
			},
			{
				id: "L_T5",
				x: 8.5,
				y: 6.5
			}
		].map((key) => ({
			...key,
			hand: "left",
			finger: "thumb"
		})), 25, 6.5, 4.5);
		const right = columns({
			hand: "right",
			x0: 12,
			y0: 0,
			columns: [
				{
					dy: ERGODOX_STAGGER[5],
					finger: "index",
					keys: [
						"Digit6",
						"KeyY",
						"KeyH",
						"KeyN",
						null
					]
				},
				{
					dy: ERGODOX_STAGGER[4],
					finger: "index",
					keys: [
						"Digit7",
						"KeyU",
						"KeyJ",
						"KeyM",
						blank("R_B4")
					]
				},
				{
					dy: ERGODOX_STAGGER[3],
					finger: "middle",
					keys: [
						"Digit8",
						"KeyI",
						"KeyK",
						"Comma",
						blank("R_B3")
					]
				},
				{
					dy: ERGODOX_STAGGER[2],
					finger: "ring",
					keys: [
						"Digit9",
						"KeyO",
						"KeyL",
						"Period",
						blank("R_B2")
					]
				},
				{
					dy: ERGODOX_STAGGER[1],
					finger: "pinky",
					keys: [
						"Digit0",
						"KeyP",
						"Semicolon",
						"Slash",
						blank("R_B1")
					]
				},
				{
					dy: ERGODOX_STAGGER[0],
					w: 1.5,
					finger: "pinky",
					keys: [
						"Minus",
						"BracketLeft",
						"Quote",
						fn("ShiftRight", "shift"),
						null
					]
				}
			]
		});
		right.push({
			id: "R_B0",
			x: 17,
			y: 4 + ERGODOX_STAGGER[0],
			hand: "right",
			finger: "pinky"
		});
		right.push({
			id: "R_I0",
			code: "Equal",
			x: 11,
			y: .25,
			hand: "right",
			finger: "index"
		}, {
			id: "R_I1",
			code: "BracketRight",
			x: 11,
			y: 1.25,
			h: 1.5,
			hand: "right",
			finger: "index"
		}, {
			id: "R_I2",
			code: "Backslash",
			x: 11,
			y: 2.75,
			h: 1.5,
			hand: "right",
			finger: "index"
		});
		const rightThumb = rotated([
			{
				id: "R_T0",
				x: 10,
				y: 4.5
			},
			{
				id: "R_T1",
				x: 9,
				y: 4.5
			},
			{
				id: "R_T2",
				x: 9,
				y: 5.5
			},
			{
				id: "R_T3",
				x: 11,
				y: 5.5,
				h: 2,
				code: "Space",
				legend: "space"
			},
			{
				id: "R_T4",
				x: 10,
				y: 5.5,
				h: 2,
				code: "Enter",
				legend: "enter"
			},
			{
				id: "R_T5",
				x: 9,
				y: 6.5
			}
		].map((key) => ({
			...key,
			hand: "right",
			finger: "thumb"
		})), -25, 12, 4.5);
		return [
			...left,
			...leftThumb,
			...right,
			...rightThumb
		];
	}
	const ERGODOX = freezeGeometry({
		id: "ergodox",
		name: "ErgoDox",
		family: "split_columnar",
		keys: ergodox()
	});
	function moonlander() {
		const half = (hand, x0, order) => columns({
			hand,
			x0,
			y0: 0,
			columns: order
		});
		const left = half("left", 0, [
			{
				dy: .25,
				finger: "pinky",
				keys: [
					"Backquote",
					fn("Tab", "tab"),
					fn("CapsLock", "caps_lock"),
					fn("ShiftLeft", "shift"),
					blank("L_B0")
				]
			},
			{
				dy: .25,
				finger: "pinky",
				keys: [
					"Digit1",
					"KeyQ",
					"KeyA",
					"KeyZ",
					blank("L_B1")
				]
			},
			{
				dy: .125,
				finger: "ring",
				keys: [
					"Digit2",
					"KeyW",
					"KeyS",
					"KeyX",
					blank("L_B2")
				]
			},
			{
				dy: 0,
				finger: "middle",
				keys: [
					"Digit3",
					"KeyE",
					"KeyD",
					"KeyC",
					blank("L_B3")
				]
			},
			{
				dy: .125,
				finger: "index",
				keys: [
					"Digit4",
					"KeyR",
					"KeyF",
					"KeyV",
					blank("L_B4")
				]
			},
			{
				dy: .25,
				finger: "index",
				keys: [
					"Digit5",
					"KeyT",
					"KeyG",
					"KeyB",
					null
				]
			},
			{
				dy: .25,
				finger: "index",
				keys: [
					blank("L_I0"),
					blank("L_I1"),
					blank("L_I2"),
					null,
					null
				]
			}
		]);
		const right = half("right", 10, [
			{
				dy: .25,
				finger: "index",
				keys: [
					fn("Equal"),
					"BracketRight",
					"Backslash",
					null,
					null
				]
			},
			{
				dy: .25,
				finger: "index",
				keys: [
					"Digit6",
					"KeyY",
					"KeyH",
					"KeyN",
					null
				]
			},
			{
				dy: .125,
				finger: "index",
				keys: [
					"Digit7",
					"KeyU",
					"KeyJ",
					"KeyM",
					blank("R_B4")
				]
			},
			{
				dy: 0,
				finger: "middle",
				keys: [
					"Digit8",
					"KeyI",
					"KeyK",
					"Comma",
					blank("R_B3")
				]
			},
			{
				dy: .125,
				finger: "ring",
				keys: [
					"Digit9",
					"KeyO",
					"KeyL",
					"Period",
					blank("R_B2")
				]
			},
			{
				dy: .25,
				finger: "pinky",
				keys: [
					"Digit0",
					"KeyP",
					"Semicolon",
					"Slash",
					blank("R_B1")
				]
			},
			{
				dy: .25,
				finger: "pinky",
				keys: [
					"Minus",
					"BracketLeft",
					"Quote",
					fn("ShiftRight", "shift"),
					blank("R_B0")
				]
			}
		]);
		const thumbs = (hand, keys, r, rx, ry) => rotated(keys.map((key) => ({
			...key,
			hand,
			finger: "thumb"
		})), r, rx, ry);
		return [
			...left,
			{
				id: "L_R",
				x: 6,
				y: 4.25,
				hand: "left",
				finger: "thumb"
			},
			...thumbs("left", [
				blank("L_T0", {
					x: 4.5,
					y: 5.5,
					code: "Space",
					legend: "space"
				}),
				blank("L_T1", {
					x: 5.5,
					y: 5.5
				}),
				blank("L_T2", {
					x: 6.5,
					y: 5.5
				})
			], 20, 4.5, 5.5),
			...right,
			{
				id: "R_R",
				x: 10,
				y: 4.25,
				hand: "right",
				finger: "thumb"
			},
			...thumbs("right", [
				blank("R_T2", {
					x: 9.5,
					y: 5.5
				}),
				blank("R_T1", {
					x: 10.5,
					y: 5.5
				}),
				blank("R_T0", {
					x: 11.5,
					y: 5.5,
					code: "Enter",
					legend: "enter"
				})
			], -20, 12.5, 5.5)
		];
	}
	const MOONLANDER = freezeGeometry({
		id: "moonlander",
		name: "Moonlander",
		family: "split_columnar",
		keys: moonlander()
	});
	const centre$1 = (key) => ({
		...key,
		hand: "right",
		finger: "index"
	});
	const TYPEMATRIX_2030 = freezeGeometry({
		id: "typematrix_2030",
		name: "TypeMatrix 2030",
		family: "ortholinear",
		keys: [
			...row(0, 0, [
				"Backquote",
				"Digit1",
				"Digit2",
				"Digit3",
				"Digit4",
				"Digit5"
			]),
			centre$1({
				id: "Delete",
				code: "Delete",
				legend: "delete",
				x: 6,
				y: 0
			}),
			...row(0, 7, [
				"Digit6",
				"Digit7",
				"Digit8",
				"Digit9",
				"Digit0",
				"Minus",
				"Equal"
			]),
			...row(1, 0, [
				fn("Tab", "tab"),
				"KeyQ",
				"KeyW",
				"KeyE",
				"KeyR",
				"KeyT"
			]),
			centre$1({
				id: "Backspace",
				code: "Backspace",
				legend: "backspace",
				x: 6,
				y: 1,
				h: 2
			}),
			...row(1, 7, [
				"KeyY",
				"KeyU",
				"KeyI",
				"KeyO",
				"KeyP",
				"BracketLeft",
				"BracketRight"
			]),
			charted({
				code: "ShiftLeft",
				legend: "shift",
				x: 0,
				y: 2,
				h: 2
			}),
			...row(2, 1, [
				"KeyA",
				"KeyS",
				"KeyD",
				"KeyF",
				"KeyG"
			]),
			...row(2, 7, [
				"KeyH",
				"KeyJ",
				"KeyK",
				"KeyL",
				"Semicolon",
				"Quote",
				"Backslash"
			]),
			...row(3, 1, [
				"KeyZ",
				"KeyX",
				"KeyC",
				"KeyV",
				"KeyB"
			]),
			centre$1({
				id: "Enter",
				code: "Enter",
				legend: "enter",
				x: 6,
				y: 3
			}),
			...row(3, 7, [
				"KeyN",
				"KeyM",
				"Comma",
				"Period",
				"Slash",
				fn("ShiftRight", "shift", { w: 2 })
			]),
			...row(4, 0, [
				fn("ControlLeft", "control", { w: 1.5 }),
				fn("MetaLeft", "meta"),
				fn("AltLeft", "alt"),
				fn("Space", "space", { w: 6 }),
				fn("AltRight", "alt_graph"),
				fn("ContextMenu", "menu"),
				fn("ControlRight", "control", { w: 1.5 })
			])
		]
	});
	const ORTHO_HOME = [
		fn("Escape", "escape"),
		"KeyA",
		"KeyS",
		"KeyD",
		"KeyF",
		"KeyG",
		"KeyH",
		"KeyJ",
		"KeyK",
		"KeyL",
		"Semicolon",
		"Quote"
	];
	const ORTHO_BOTTOM = [
		fn("ShiftLeft", "shift"),
		"KeyZ",
		"KeyX",
		"KeyC",
		"KeyV",
		"KeyB",
		"KeyN",
		"KeyM",
		"Comma",
		"Period",
		"Slash",
		fn("Enter", "enter")
	];
	const ORTHO_MODS = [
		fn("ControlLeft", "control"),
		fn("Fn", "fn"),
		fn("MetaLeft", "meta"),
		fn("AltLeft", "alt"),
		{
			id: "Lower",
			legend: "layer_lower",
			hand: "left",
			finger: "thumb"
		},
		fn("Space", "space", { w: 2 }),
		{
			id: "Raise",
			legend: "layer_raise",
			hand: "right",
			finger: "thumb"
		},
		fn("ArrowLeft", "arrow_left"),
		fn("ArrowDown", "arrow_down"),
		fn("ArrowUp", "arrow_up"),
		fn("ArrowRight", "arrow_right")
	];
	const TOP_LETTERS = [
		"KeyQ",
		"KeyW",
		"KeyE",
		"KeyR",
		"KeyT",
		"KeyY",
		"KeyU",
		"KeyI",
		"KeyO",
		"KeyP"
	];
	const PLANCK = freezeGeometry({
		id: "ortho_4x12",
		name: "Ortholinear 4×12 (Planck)",
		family: "ortholinear",
		keys: [
			...row(0, 0, [
				fn("Tab", "tab"),
				...TOP_LETTERS,
				fn("Backspace", "backspace")
			]),
			...row(1, 0, ORTHO_HOME),
			...row(2, 0, ORTHO_BOTTOM),
			...row(3, 0, ORTHO_MODS)
		]
	});
	const PREONIC = freezeGeometry({
		id: "ortho_5x12",
		name: "Ortholinear 5×12 (Preonic)",
		family: "ortholinear",
		keys: [
			...row(0, 0, [
				"Backquote",
				"Digit1",
				"Digit2",
				"Digit3",
				"Digit4",
				"Digit5",
				"Digit6",
				"Digit7",
				"Digit8",
				"Digit9",
				"Digit0",
				fn("Backspace", "backspace")
			]),
			...row(1, 0, [
				fn("Tab", "tab"),
				...TOP_LETTERS,
				fn("Delete", "delete")
			]),
			...row(2, 0, ORTHO_HOME),
			...row(3, 0, ORTHO_BOTTOM),
			...row(4, 0, ORTHO_MODS)
		]
	});
	const LEFT_FINGERS = [
		"pinky",
		"pinky",
		"ring",
		"middle",
		"index",
		"index"
	];
	function splitHalf(hand, x0, columnKeys) {
		return columns({
			hand,
			x0,
			y0: 0,
			columns: (hand === "left" ? [
				0,
				1,
				2,
				3,
				4,
				5
			] : [
				5,
				4,
				3,
				2,
				1,
				0
			]).map((index) => ({
				dy: STAGGER[index] + .125,
				finger: LEFT_FINGERS[index],
				keys: columnKeys[index]
			}))
		});
	}
	const thumbKeys = (hand, keys) => keys.map((key) => ({
		id: key.code,
		...key,
		hand,
		finger: "thumb"
	}));
	const CORNE = freezeGeometry({
		id: "split_3x6_3",
		name: "Split 3×6+3 (Corne)",
		family: "split_columnar",
		keys: [
			...splitHalf("left", 0, [
				[
					fn("Tab", "tab"),
					fn("ControlLeft", "control"),
					fn("ShiftLeft", "shift")
				],
				[
					"KeyQ",
					"KeyA",
					"KeyZ"
				],
				[
					"KeyW",
					"KeyS",
					"KeyX"
				],
				[
					"KeyE",
					"KeyD",
					"KeyC"
				],
				[
					"KeyR",
					"KeyF",
					"KeyV"
				],
				[
					"KeyT",
					"KeyG",
					"KeyB"
				]
			]),
			...thumbKeys("left", [fn("MetaLeft", "meta", {
				x: 3.5,
				y: 3.625
			}), {
				id: "L_Lower",
				legend: "layer_lower",
				x: 4.5,
				y: 3.625
			}]),
			...rotated(thumbKeys("left", [fn("Space", "space", {
				x: 5.6,
				y: 3.625
			})]), 15, 5.6, 3.625),
			...splitHalf("right", 8.5, [
				[
					fn("Backspace", "backspace"),
					"Quote",
					fn("Escape", "escape")
				],
				[
					"KeyP",
					"Semicolon",
					"Slash"
				],
				[
					"KeyO",
					"KeyL",
					"Period"
				],
				[
					"KeyI",
					"KeyK",
					"Comma"
				],
				[
					"KeyU",
					"KeyJ",
					"KeyM"
				],
				[
					"KeyY",
					"KeyH",
					"KeyN"
				]
			]),
			...rotated(thumbKeys("right", [fn("Enter", "enter", {
				x: 7.9,
				y: 3.625
			})]), -15, 8.9, 3.625),
			...thumbKeys("right", [{
				id: "R_Raise",
				legend: "layer_raise",
				x: 9,
				y: 3.625
			}, fn("AltRight", "alt_graph", {
				x: 10,
				y: 3.625
			})])
		]
	});
	const LILY58 = freezeGeometry({
		id: "split_4x6_5",
		name: "Split 4×6+5 (Lily58, Sofle)",
		family: "split_columnar",
		keys: [
			...splitHalf("left", 0, [
				[
					"Backquote",
					fn("Tab", "tab"),
					fn("ControlLeft", "control"),
					fn("ShiftLeft", "shift")
				],
				[
					"Digit1",
					"KeyQ",
					"KeyA",
					"KeyZ"
				],
				[
					"Digit2",
					"KeyW",
					"KeyS",
					"KeyX"
				],
				[
					"Digit3",
					"KeyE",
					"KeyD",
					"KeyC"
				],
				[
					"Digit4",
					"KeyR",
					"KeyF",
					"KeyV"
				],
				[
					"Digit5",
					"KeyT",
					"KeyG",
					"KeyB"
				]
			]),
			{
				id: "BracketLeft",
				code: "BracketLeft",
				x: 6,
				y: 3.5,
				hand: "left",
				finger: "index"
			},
			...thumbKeys("left", [
				fn("AltLeft", "alt", {
					x: 2.5,
					y: 4.625
				}),
				fn("MetaLeft", "meta", {
					x: 3.5,
					y: 4.625
				}),
				{
					id: "L_Lower",
					legend: "layer_lower",
					x: 4.5,
					y: 4.625
				}
			]),
			...rotated(thumbKeys("left", [fn("Space", "space", {
				x: 5.6,
				y: 4.625
			})]), 15, 5.6, 4.625),
			{
				id: "BracketRight",
				code: "BracketRight",
				x: 8,
				y: 3.5,
				hand: "right",
				finger: "index"
			},
			...splitHalf("right", 9, [
				[
					"Minus",
					"Backslash",
					"Quote",
					fn("ShiftRight", "shift")
				],
				[
					"Digit0",
					"KeyP",
					"Semicolon",
					"Slash"
				],
				[
					"Digit9",
					"KeyO",
					"KeyL",
					"Period"
				],
				[
					"Digit8",
					"KeyI",
					"KeyK",
					"Comma"
				],
				[
					"Digit7",
					"KeyU",
					"KeyJ",
					"KeyM"
				],
				[
					"Digit6",
					"KeyY",
					"KeyH",
					"KeyN"
				]
			]),
			...rotated(thumbKeys("right", [fn("Enter", "enter", {
				x: 8.4,
				y: 4.625
			})]), -15, 9.4, 4.625),
			...thumbKeys("right", [
				{
					id: "R_Raise",
					legend: "layer_raise",
					x: 9.5,
					y: 4.625
				},
				fn("Backspace", "backspace", {
					x: 10.5,
					y: 4.625
				}),
				fn("MetaRight", "meta", {
					x: 11.5,
					y: 4.625
				})
			])
		]
	});
	const KINESIS_STAGGER = [
		.5,
		.5,
		.25,
		0,
		.25,
		.375
	];
	function kinesisHalf(hand, x0, columnKeys) {
		return columns({
			hand,
			x0,
			y0: 0,
			columns: (hand === "left" ? [
				0,
				1,
				2,
				3,
				4,
				5
			] : [
				5,
				4,
				3,
				2,
				1,
				0
			]).map((index) => ({
				dy: KINESIS_STAGGER[index],
				w: index === 0 ? 1.25 : 1,
				finger: LEFT_FINGERS[index],
				keys: columnKeys[index]
			}))
		});
	}
	const KINESIS_ADVANTAGE = freezeGeometry({
		id: "kinesis_advantage",
		name: "Kinesis Advantage",
		family: "split_columnar",
		keys: [
			...kinesisHalf("left", 0, [
				[
					"Equal",
					fn("Tab", "tab"),
					fn("CapsLock", "caps_lock"),
					fn("ShiftLeft", "shift"),
					null
				],
				[
					"Digit1",
					"KeyQ",
					"KeyA",
					"KeyZ",
					"Backquote"
				],
				[
					"Digit2",
					"KeyW",
					"KeyS",
					"KeyX",
					"IntlBackslash"
				],
				[
					"Digit3",
					"KeyE",
					"KeyD",
					"KeyC",
					fn("ArrowLeft", "arrow_left")
				],
				[
					"Digit4",
					"KeyR",
					"KeyF",
					"KeyV",
					fn("ArrowRight", "arrow_right")
				],
				[
					"Digit5",
					"KeyT",
					"KeyG",
					"KeyB",
					null
				]
			]),
			...thumbKeys("left", [
				fn("ControlLeft", "control", {
					x: 7.25,
					y: 5
				}),
				fn("AltLeft", "alt", {
					x: 8.25,
					y: 5
				}),
				fn("Backspace", "backspace", {
					x: 6.25,
					y: 6,
					h: 2
				}),
				fn("Delete", "delete", {
					x: 7.25,
					y: 6,
					h: 2
				}),
				fn("Home", "home", {
					x: 8.25,
					y: 6
				}),
				fn("End", "end", {
					x: 8.25,
					y: 7
				})
			]),
			...thumbKeys("right", [
				fn("MetaRight", "meta", {
					x: 11.75,
					y: 5
				}),
				fn("ControlRight", "control", {
					x: 12.75,
					y: 5
				}),
				fn("PageUp", "page_up", {
					x: 11.75,
					y: 6
				}),
				fn("PageDown", "page_down", {
					x: 11.75,
					y: 7
				}),
				fn("Enter", "enter", {
					x: 12.75,
					y: 6,
					h: 2
				}),
				fn("Space", "space", {
					x: 13.75,
					y: 6,
					h: 2
				})
			]),
			...kinesisHalf("right", 14.75, [
				[
					"Minus",
					"Backslash",
					"Quote",
					fn("ShiftRight", "shift"),
					null
				],
				[
					"Digit0",
					"KeyP",
					"Semicolon",
					"Slash",
					"BracketRight"
				],
				[
					"Digit9",
					"KeyO",
					"KeyL",
					"Period",
					"BracketLeft"
				],
				[
					"Digit8",
					"KeyI",
					"KeyK",
					"Comma",
					fn("ArrowDown", "arrow_down")
				],
				[
					"Digit7",
					"KeyU",
					"KeyJ",
					"KeyM",
					fn("ArrowUp", "arrow_up")
				],
				[
					"Digit6",
					"KeyY",
					"KeyH",
					"KeyN",
					null
				]
			])
		]
	});
	const ERGO = freezeGeometry({
		id: "ergo",
		name: "Ergo (ortholinear, Ergo-L)",
		family: "ortholinear",
		keys: [
			...row(0, 0, [
				"Backquote",
				"Digit1",
				"Digit2",
				"Digit3",
				"Digit4",
				"Digit5"
			]),
			...row(0, 7, [
				"Digit6",
				"Digit7",
				"Digit8",
				"Digit9",
				"Digit0",
				"Minus"
			]),
			...row(1, 0, [
				fn("Tab", "tab"),
				"KeyQ",
				"KeyW",
				"KeyE",
				"KeyR",
				"KeyT"
			]),
			...row(1, 7, [
				"KeyY",
				"KeyU",
				"KeyI",
				"KeyO",
				"KeyP",
				"BracketLeft"
			]),
			...row(2, 1, [
				"KeyA",
				"KeyS",
				"KeyD",
				"KeyF",
				"KeyG"
			]),
			...row(2, 7, [
				"KeyH",
				"KeyJ",
				"KeyK",
				"KeyL",
				"Semicolon",
				"Quote"
			]),
			...row(3, 0, [
				"IntlBackslash",
				"KeyZ",
				"KeyX",
				"KeyC",
				"KeyV",
				"KeyB"
			]),
			...row(3, 7, [
				"KeyN",
				"KeyM",
				"Comma",
				"Period",
				"Slash",
				"BracketRight"
			]),
			...row(4, 2.5, [
				fn("MetaLeft", "meta"),
				fn("AltLeft", "alt"),
				fn("Space", "space", { w: 1.5 })
			]),
			...row(4, 7, [fn("AltRight", "alt_graph", { w: 1.5 }), fn("ShiftRight", "shift")])
		]
	});
	// packages/layout/keyviz/src/common/geometries/index.js
	const GEOMETRIES = Object.freeze(Object.fromEntries([
		ISO,
		ANSI,
		ABNT,
		JIS,
		ISO_LAPTOP,
		ANSI_LAPTOP,
		ISO_75,
		ANSI_75,
		APPLE_ISO,
		APPLE_ANSI,
		APPLE_ISO_KEYPAD,
		APPLE_ANSI_KEYPAD,
		ERGODOX,
		MOONLANDER,
		TYPEMATRIX_2030,
		PLANCK,
		PREONIC,
		CORNE,
		LILY58,
		KINESIS_ADVANTAGE,
		ERGO
	].map((geometry) => [geometry.id, geometry])));
	const PLATFORM_GEOMETRIES = Object.freeze({
		macos: Object.freeze({
			iso: APPLE_ISO.id,
			ansi: APPLE_ANSI.id
		}),
		windows: Object.freeze({
			iso: ISO.id,
			ansi: ANSI.id
		}),
		linux: Object.freeze({
			iso: ISO.id,
			ansi: ANSI.id
		})
	});
	function platformGeometry(platform, form = "iso") {
		const own = (object, key) => Object.prototype.hasOwnProperty.call(object, key) ? object[key] : void 0;
		const forms = own(PLATFORM_GEOMETRIES, platform);
		const id = forms && own(forms, form);
		if (!id) throw new Error(`keyviz: no default geometry for « ${platform} », « ${form} »`);
		return id;
	}
	const FUNCTION_ROWS = Object.freeze({
		iso: DESKTOP_FUNCTION_ROW,
		ansi: DESKTOP_FUNCTION_ROW,
		abnt: DESKTOP_FUNCTION_ROW,
		jis: DESKTOP_FUNCTION_ROW,
		iso_laptop: LAPTOP_FUNCTION_ROW,
		ansi_laptop: LAPTOP_FUNCTION_ROW,
		iso_75: COMPACT_FUNCTION_ROW,
		ansi_75: COMPACT_FUNCTION_ROW,
		apple_iso: APPLE_FUNCTION_ROW,
		apple_ansi: APPLE_FUNCTION_ROW,
		apple_iso_keypad: APPLE_FUNCTION_ROW,
		apple_ansi_keypad: APPLE_FUNCTION_ROW
	});
	function hasFunctionRow(id) {
		return Object.prototype.hasOwnProperty.call(FUNCTION_ROWS, id);
	}
	function getGeometry(id, { functionRow = false } = {}) {
		if (!Object.prototype.hasOwnProperty.call(GEOMETRIES, id)) throw new Error(`keyviz: unknown geometry « ${id} »`);
		const geometry = GEOMETRIES[id];
		if (!functionRow) return geometry;
		if (!hasFunctionRow(id)) throw new Error(`keyviz: the geometry ${id} has no function row`);
		return Object.freeze({
			...geometry,
			keys: Object.freeze([...FUNCTION_ROWS[id], ...geometry.keys])
		});
	}
	// packages/layout/keyviz/src/common/text.js
	const DOTTED_CIRCLE = "◌";
	const SPACING_ACCENTS = Object.freeze({
		768: "`",
		769: "´",
		770: "^",
		771: "~",
		772: "¯",
		774: "˘",
		775: "˙",
		776: "¨",
		778: "˚",
		779: "˝",
		780: "ˇ",
		807: "¸",
		808: "˛"
	});
	const STAND_INS = Object.freeze({
		32: "␣",
		160: "⍽",
		8239: "␣̲"
	});
	const NO_BREAK_MARK = STAND_INS[160];
	const NARROW_NO_BREAK_MARK = STAND_INS[8239];
	const isCombining = (code) => code >= 768 && code <= 879;
	function visibleText(text) {
		if (text === "") return "∅";
		const chars = Array.from(text);
		return chars.map((char, index) => {
			const code = char.codePointAt(0);
			if (chars.length === 1 && Object.prototype.hasOwnProperty.call(STAND_INS, code)) return STAND_INS[code];
			if (code === 160 || code === 8239) return STAND_INS[160];
			if (code < 32) return String.fromCodePoint(9216 + code);
			if (isCombining(code) && index === 0) return DOTTED_CIRCLE + char;
			return char;
		}).join("");
	}
	function deadKeyText(terminator) {
		const out = Array.from(String(terminator)).filter((char) => char !== DOTTED_CIRCLE).map((char) => {
			const code = char.codePointAt(0);
			if (isCombining(code)) return SPACING_ACCENTS[code] || DOTTED_CIRCLE + char;
			if (code < 32) return String.fromCodePoint(9216 + code);
			return char;
		}).join("").trim();
		return out === "" ? DOTTED_CIRCLE : out;
	}
	function wholeWords(words) {
		return words.replaceAll("­", "");
	}
	function escapeXml(text) {
		return String(text).replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;").replaceAll("\"", "&quot;");
	}
	// packages/layout/keyviz/src/common/action_legend.js
	const ELLIPSIS = "…";
	const SHORT_KEY = .7;
	const ACTION = Object.freeze({
		sign: .28,
		signMinimum: .17,
		signY: .24,
		signAloneY: .4,
		word: .19,
		wordMinimum: .15,
		wordShrink: .01,
		lineHeight: 1,
		wordsY: .6,
		wordsAloneY: .42,
		lines: 2,
		linesAlone: 3,
		corner: .16,
		cornerX: .14,
		cornerY: .15,
		signBandY: .18,
		wordsBandY: .45,
		wordsBandAloneY: .32,
		bandY: .62,
		bandHeight: .26,
		bandInset: .05,
		bandRadius: .06,
		cornerRoom: .2,
		padding: .085
	});
	const IDEOGRAPH = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}ー]/u;
	const WORD_WIDTHS = Object.freeze([
		[IDEOGRAPH, 1],
		[/\p{Script=Hangul}/u, .92],
		[/\p{Script=Arabic}/u, .5],
		[/[ijlI.,:;'’|!·]/u, .29],
		[/[ftr\-() ]/u, .4],
		[/[mwMW@%…]/u, .93],
		[/\p{Lu}/u, .72],
		[/[\p{Ll}\p{N}\p{Script=Hebrew}]/u, .6]
	]);
	const OTHER_WIDTH = .7;
	function wordEms(text) {
		let ems = 0;
		for (const composed of Array.from(text.normalize("NFC"))) {
			if (/\p{M}/u.test(composed)) continue;
			const char = /\p{Script=Hangul}/u.test(composed) ? composed : composed.normalize("NFD")[0];
			const known = WORD_WIDTHS.find(([letters]) => letters.test(char));
			ems += known ? known[1] : OTHER_WIDTH;
		}
		return ems;
	}
	const n$1 = (value) => Number(value.toFixed(3));
	const fits = (text, room, ems) => ems(wholeWords(text)) <= room;
	function breaks(word) {
		const chars = Array.from(word);
		return chars.flatMap((char, index) => {
			if (index === 0) return [];
			const [start, rest] = [chars.slice(0, index).join(""), chars.slice(index).join("")];
			if (char === "­") return [[`${wholeWords(start)}-`, rest.slice(1)]];
			if (chars[index - 1] === "-") return [[start, rest]];
			return IDEOGRAPH.test(char) && IDEOGRAPH.test(chars[index - 1]) ? [[start, rest]] : [];
		});
	}
	function breakWord(word, room, ems) {
		return breaks(word).reverse().find(([start]) => fits(start, room, ems)) || null;
	}
	function wrap(words, room, ems) {
		const lines = [];
		let line = "";
		const queue = words.split(/\s+/).filter(Boolean);
		while (queue.length) {
			const word = queue.shift();
			const joined = line ? `${line} ${word}` : word;
			if (fits(joined, room, ems)) {
				line = joined;
				continue;
			}
			if (line && fits(word, room, ems)) {
				lines.push(line);
				line = word;
				continue;
			}
			const broken = breakWord(joined, room, ems);
			if (broken) {
				lines.push(broken[0]);
				line = "";
				queue.unshift(broken[1]);
			} else if (line) {
				lines.push(line);
				line = "";
				queue.unshift(word);
			} else return null;
		}
		if (line) lines.push(line);
		return lines.map(wholeWords);
	}
	function cut(text, room, ems) {
		const chars = Array.from(text);
		while (chars.length > 1 && ems(chars.join("").trimEnd() + ELLIPSIS) > room) chars.pop();
		return chars.join("").trimEnd() + ELLIPSIS;
	}
	function fitWords(words, room, most, ems = wordEms) {
		const steps = Math.round((ACTION.word - ACTION.wordMinimum) / ACTION.wordShrink);
		for (let step = 0; step <= steps; step++) {
			const size = ACTION.word - step * ACTION.wordShrink;
			const lines = wrap(words, room / size, ems);
			if (lines && lines.length <= most) return {
				size,
				lines
			};
		}
		const size = ACTION.wordMinimum;
		const width = room / size;
		const lines = [];
		let rest = wholeWords(words).split(/\s+/).filter(Boolean);
		while (rest.length && lines.length < most) {
			const last = lines.length === most - 1;
			let count = rest.length;
			while (count > 1 && ems(rest.slice(0, count).join(" ")) > width) count--;
			const text = rest.slice(0, count).join(" ");
			const whole = ems(text) <= width;
			if (last && (count < rest.length || !whole)) lines.push(cut(rest.join(" "), width, ems));
			else lines.push(whole ? text : cut(text, width, ems));
			rest = rest.slice(count);
		}
		return {
			size,
			lines
		};
	}
	function signText({ sign, corner, held }, { box, short, room, words, ems }, measure) {
		if (!sign) return [];
		const signRoom = corner && !short ? room - 2 * ACTION.cornerRoom : room;
		const size = Math.min(ACTION.sign, Math.max(signRoom, 0) / Math.max(measure(sign), ems(sign)));
		const alone = short ? box.h / 2 : ACTION.signAloneY;
		return [{
			part: "sign",
			text: sign,
			x: box.w / 2,
			y: held && !short ? ACTION.signBandY : words ? ACTION.signY : alone,
			size: Math.max(ACTION.signMinimum, size)
		}];
	}
	function oneLine(part, words, box, room, y, ems) {
		const { size, lines } = fitWords(words, room, 1, ems);
		return [{
			part,
			text: lines[0],
			x: box.w / 2,
			y,
			size
		}];
	}
	function wordTexts({ sign, held }, { box, short, room, words, ems }) {
		if (!words) return [];
		if (held && !short) return oneLine("words", words, box, room, sign ? ACTION.wordsBandY : ACTION.wordsBandAloneY, ems);
		const [most, centre] = sign ? [ACTION.lines, ACTION.wordsY] : [ACTION.linesAlone, ACTION.wordsAloneY];
		const { size, lines } = fitWords(words, room, short ? 1 : most, ems);
		const middle = short ? box.h / 2 : centre;
		return lines.map((text, index) => ({
			part: "words",
			text,
			x: box.w / 2,
			y: middle + (index - (lines.length - 1) / 2) * size * ACTION.lineHeight,
			size
		}));
	}
	function bandOf(held, box, unit, lower, ems) {
		const y = ACTION.bandY + lower;
		const width = box.w - 2 * ACTION.bandInset;
		const at = {
			x: ACTION.bandInset,
			y,
			width,
			height: ACTION.bandHeight,
			rx: ACTION.bandRadius
		};
		return {
			rect: `<rect class="keyviz-action-band" ${Object.entries(at).map(([name, value]) => `${name}="${n$1(value * unit)}"`).join(" ")}/>`,
			texts: oneLine("held", held, box, width - ACTION.bandInset, y + ACTION.bandHeight / 2, ems)
		};
	}
	function renderActionLegend(action, box, unit, measure, ems = wordEms) {
		const short = box.h < SHORT_KEY;
		const place = {
			box,
			short,
			room: box.w - 2 * ACTION.padding,
			words: short && action.sign ? "" : action.words,
			ems
		};
		const lower = Math.max(box.h - 1, 0) / 2;
		const texts = [...signText(action, place, measure), ...wordTexts(action, place)].map((text) => ({
			...text,
			y: text.y + lower
		}));
		if (action.corner && !short) texts.push({
			part: "corner",
			text: action.corner,
			x: ACTION.cornerX,
			y: ACTION.cornerY,
			size: ACTION.corner
		});
		const band = action.held && !short ? bandOf(action.held, box, unit, lower, ems) : null;
		if (band) texts.push(...band.texts);
		const markup = texts.map(({ part, text, x, y, size }) => `<text class="keyviz-legend keyviz-kind-action keyviz-action-${part}" x="${n$1(x * unit)}" y="${n$1(y * unit)}" font-size="${n$1(size * unit)}" text-anchor="middle" dominant-baseline="central">${escapeXml(text)}</text>`);
		return `<g class="keyviz-action"${box.r ? ` transform="rotate(${n$1(-box.r)} ${n$1(box.w / 2 * unit)} ${n$1(box.h / 2 * unit)})"` : ""}>${band ? band.rect : ""}${markup.join("")}</g>`;
	}
	// packages/layout/keyviz/src/common/layers.js
	const MODIFIERS = Object.freeze([
		"caps",
		"shift",
		"option",
		"command",
		"layer"
	]);
	const MODIFIER_LEGENDS = Object.freeze({
		caps_lock: "caps",
		shift: "shift",
		alt_graph: "option",
		option: "option",
		command: "command",
		control: "command",
		layer: "layer"
	});
	const INITIAL_LAYER_STATE = Object.freeze({
		layer: "all",
		deadKey: null
	});
	const BASE_LAYER_STATE = Object.freeze({
		layer: "base",
		deadKey: null
	});
	const COMBINING = Object.freeze([
		"caps",
		"shift",
		"option"
	]);
	const VIEWS = Object.freeze(["all", "base"]);
	const DEAD_PREFIX = "dead:";
	function layerModifiers(layer) {
		if (VIEWS.includes(layer)) return [];
		if (layer === "command" || layer === "layer") return [layer];
		return layer.split("_").filter((part) => COMBINING.includes(part));
	}
	function layerOf(modifiers) {
		return MODIFIERS.filter((modifier) => modifiers.includes(modifier)).join("_");
	}
	function layerStateAvailable(model, state, overlays = {}) {
		if (state.deadKey !== null && !Object.prototype.hasOwnProperty.call(model.deadKeys, state.deadKey)) return false;
		if (VIEWS.includes(state.layer)) return true;
		if (state.layer === "layer" || Object.prototype.hasOwnProperty.call(overlays, state.layer)) return state.deadKey === null && Object.prototype.hasOwnProperty.call(overlays, state.layer);
		return Object.prototype.hasOwnProperty.call(model.combinations, state.layer);
	}
	function escaped(state, released) {
		if (state.deadKey === null && state.layer === "all") return state;
		return state.deadKey === null && state.layer === "base" ? INITIAL_LAYER_STATE : released;
	}
	function nextLayerState(model, state, action, overlays = {}) {
		const fromBase = state.layer === "base" || state.view === "base";
		const released = fromBase ? BASE_LAYER_STATE : INITIAL_LAYER_STATE;
		let next;
		if (action.select) next = action.select;
		else if (action.escape) next = escaped(state, released);
		else if (action.deadKey !== void 0) next = state.deadKey === action.deadKey ? released : {
			...released,
			deadKey: action.deadKey
		};
		else if (action.modifier !== void 0) {
			const modifier = action.modifier;
			if (!MODIFIERS.includes(modifier)) throw new Error(`keyviz: unknown modifier « ${modifier} »`);
			const current = layerModifiers(state.layer);
			const on = !current.includes(modifier);
			let modifiers;
			if (!COMBINING.includes(modifier)) modifiers = on ? [modifier] : [];
			else {
				const kept = current.filter((item) => COMBINING.includes(item) && item !== modifier);
				modifiers = on ? [...kept, modifier] : kept;
			}
			const deadKey = modifier === "shift" ? state.deadKey : null;
			if (modifiers.length === 0) next = {
				...released,
				deadKey
			};
			else next = {
				layer: layerOf(modifiers),
				deadKey,
				...fromBase ? { view: "base" } : {}
			};
		} else throw new Error("keyviz: unknown layer action");
		return layerStateAvailable(model, next, overlays) ? next : state;
	}
	function layerStateOptions(state, overlays = {}) {
		const options = {
			single: void 0,
			slots: void 0,
			overlay: void 0,
			deadKey: state.deadKey,
			layerState: state
		};
		if (state.layer === "layer" || Object.prototype.hasOwnProperty.call(overlays, state.layer)) options.overlay = overlays[state.layer] ?? void 0;
		else if (state.layer === "base") options.single = "base";
		else if (state.layer !== "all") options.single = state.layer;
		else if (state.deadKey !== null) options.slots = ["base", "shift"];
		return options;
	}
	function layerStateId(state) {
		if (state.deadKey === null) return state.layer;
		return state.layer === "all" ? DEAD_PREFIX + state.deadKey : `${DEAD_PREFIX}${state.deadKey}+${state.layer}`;
	}
	function parseLayerStateId(id) {
		if (!id.startsWith(DEAD_PREFIX)) return {
			layer: id,
			deadKey: null
		};
		const [deadKey, layer] = id.slice(5).split("+");
		return {
			layer: layer ?? "all",
			deadKey
		};
	}
	function layerStateChoices(model, labels, overlays, deadLegend) {
		const choices = [{
			id: "all",
			label: labels.allLayers,
			state: INITIAL_LAYER_STATE
		}, {
			id: "base",
			label: labels.layers.base,
			state: {
				layer: "base",
				deadKey: null
			}
		}];
		const seen = new Set([model.combinations.base]);
		for (const layer of [
			"shift",
			"option",
			"shift_option",
			"caps",
			"command"
		]) {
			const target = model.combinations[layer];
			if (target === void 0 || seen.has(target)) continue;
			seen.add(target);
			choices.push({
				id: layer,
				label: labels.layers[layer] ?? layer,
				state: {
					layer,
					deadKey: null
				}
			});
		}
		for (const [id, overlay] of Object.entries(overlays ?? {})) choices.push({
			id,
			label: overlay?.name ?? labels.layers[id] ?? id,
			state: {
				layer: id,
				deadKey: null
			}
		});
		const states = new Map();
		for (const cells of Object.values(model.keys)) for (const cell of Object.values(cells)) if (cell.kind === "dead" && !states.has(cell.state)) states.set(cell.state, cell.terminator);
		for (const [deadKey, terminator] of states) choices.push({
			id: DEAD_PREFIX + deadKey,
			label: `${labels.deadKeyChoice} ${deadLegend(terminator)}`,
			state: {
				layer: "all",
				deadKey
			}
		});
		return choices;
	}
	// packages/layout/keyviz/src/common/view_model.js
	const SLOTS = Object.freeze([
		"base",
		"shift",
		"option",
		"shift_option"
	]);
	const DEFAULT_LABELS = Object.freeze({
		layers: Object.freeze({
			base: "Base",
			shift: "Shift",
			option: "AltGr",
			shift_option: "Shift AltGr",
			caps: "Caps Lock",
			caps_shift: "Caps Lock Shift",
			caps_option: "Caps Lock AltGr",
			caps_shift_option: "Caps Lock Shift AltGr",
			command: "Command",
			control: "Control",
			layer: "Layer"
		}),
		legends: Object.freeze({}),
		hands: Object.freeze({
			left: "left",
			right: "right"
		}),
		fingers: Object.freeze({
			pinky: "pinky",
			ring: "ring",
			middle: "middle",
			index: "index",
			thumb: "thumb"
		}),
		finger: "Finger",
		deadKey: "dead key",
		deadKeyOpen: "Showing what follows the dead key {key}. Press Escape to go back.",
		deadKeyClosed: "Back to the layout.",
		empty: "nothing",
		key: "Key",
		tap: "tap",
		hold: "hold",
		keyboard: "Keyboard {name}",
		instructions: "Arrow keys move between keys. Enter on a dead key shows what it gives, on a modifier latches it; Escape goes back.",
		allLayers: "All layers",
		deadKeyChoice: "Dead key",
		layerSelector: "Layer shown",
		geometrySelector: "Keyboard",
		exportSvg: "Download as SVG",
		exportPng: "Download as PNG",
		legendTitle: "How to read a key",
		legendToggle: "How to read this keyboard",
		legendSlots: "Each character sits where its layer prints it.",
		legendDead: "Dead key: click it to see what it gives",
		legendEmpty: "Key that types nothing",
		legendSpace: "a no-break space before or after the character",
		fingersTitle: "The finger that types the key",
		deadPanel: "Dead key {key}: what each key gives after it",
		deadPanelClose: "Back to the layout",
		layerShown: "Showing the layer {layer}.",
		tableView: "Table view",
		tableCaption: "{name}: what each key types",
		tableDeadCaption: "{name}: what each key gives after the dead key {key}",
		terminator: "alone"
	});
	function mergeLabels(labels = {}) {
		const out = {
			...DEFAULT_LABELS,
			...labels
		};
		for (const group of [
			"layers",
			"legends",
			"hands",
			"fingers"
		]) out[group] = {
			...DEFAULT_LABELS[group],
			...labels[group] ?? {}
		};
		return out;
	}
	function format(template, values) {
		return template.replace(/\{(\w+)\}/g, (all, name) => name in values ? values[name] : all);
	}
	function cellLegend(cell, slot, layer) {
		if (!cell || cell.kind === "control") return null;
		if (cell.kind === "dead") return {
			slot,
			layer,
			kind: "dead",
			text: deadKeyText(cell.terminator),
			state: cell.state,
			value: cell.terminator
		};
		return {
			slot,
			layer,
			kind: "text",
			text: visibleText(cell.text),
			value: cell.text
		};
	}
	function slotLayers(model, options) {
		if (options.single) return [{
			slot: "single",
			layer: model.combinations[options.single] ?? options.single
		}];
		const seen = new Set();
		const out = [];
		for (const slot of options.slots ?? SLOTS) {
			const layer = model.combinations[slot] ?? slot;
			if (seen.has(layer)) continue;
			seen.add(layer);
			out.push({
				slot,
				layer
			});
		}
		return out;
	}
	function openers(model, deadKey, slots) {
		const all = new Map();
		if (deadKey === null) return all;
		const layers = slots.map(({ layer }) => layer);
		for (const [code, cells] of Object.entries(model.keys)) {
			const starting = Object.keys(cells).filter((layer) => cells[layer].state === deadKey);
			if (starting.length === 0) continue;
			const shown = starting.find((layer) => layers.includes(layer));
			const layer = shown ?? starting[0];
			all.set(code, {
				cell: cells[layer],
				layer,
				shown: shown !== void 0
			});
		}
		const seen = [...all].filter(([, { shown }]) => shown);
		return seen.length > 0 ? new Map(seen) : all;
	}
	function buildViewModel(model, geometry, options = {}) {
		validateGeometry(geometry);
		const labels = mergeLabels(options.labels);
		const look = checkLook(options.look ?? LOOKS[0]);
		const deadKey = options.deadKey ?? null;
		if (deadKey !== null && !Object.prototype.hasOwnProperty.call(model.deadKeys, deadKey)) throw new Error(`keyviz: the layout has no dead key « ${deadKey} »`);
		const ids = new Set(geometry.keys.map((key) => key.id));
		for (const id of options.only ?? []) if (!ids.has(id)) throw new Error(`keyviz: only names key « ${id} », not in ${geometry.id}`);
		for (const group of ["remap", "keys"]) for (const id of Object.keys(options[group] ?? {})) if (!ids.has(id)) throw new Error(`keyviz: ${group} names key « ${id} », not in ${geometry.id}`);
		for (const [id, custom] of Object.entries(options.keys ?? {})) checkCustomKey(id, custom);
		const slots = slotLayers(model, options);
		const starts = openers(model, deadKey, slots);
		const cells = deadKey === null ? model.keys : model.deadKeys[deadKey].keys;
		const name = options.name ?? model.name;
		const hasCommand = geometry.keys.some((key) => key.legend === "command");
		const keys = [];
		for (const key of geometry.keys) {
			const custom = options.keys?.[key.id] ?? {};
			if (custom.hidden) continue;
			if (options.hands && key.hand !== void 0 && !options.hands.includes(key.hand)) continue;
			if (options.only && !options.only.includes(key.id)) continue;
			const remap = options.remap?.[key.id];
			const remapped = options.remap !== void 0 && Object.prototype.hasOwnProperty.call(options.remap, key.id);
			const source = remap === null ? void 0 : typeof remap === "object" ? remap.code : remapped ? remap : key.code;
			const view = {
				id: key.id,
				code: key.code,
				source,
				x: key.x,
				y: key.y,
				w: key.w ?? 1,
				h: key.h ?? 1,
				bottom: key.bottom,
				r: key.r,
				rx: key.rx,
				ry: key.ry,
				hand: key.hand,
				finger: key.finger,
				legends: [],
				deadState: null,
				classes: [...custom.classes ?? []],
				style: custom.style ? { ...custom.style } : null,
				badge: custom.badge ?? null,
				tooltip: custom.tooltip ?? null
			};
			const opener = starts.get(source);
			const row = opener?.shown ? model.keys[source] : opener ? void 0 : cells[source];
			if (opener) view.classes.push("keyviz-dead-open");
			const overlay = options.overlay?.keys?.[source];
			if (options.overlay && overlay) {
				view.legends.push({
					slot: "single",
					kind: "overlay",
					text: overlay.symbol,
					name: overlay.name
				});
				view.classes.push("keyviz-overlay");
			} else if (custom.action) {
				view.legends.push(actionLegend(custom.action));
				view.classes.push("keyviz-runs-action");
			} else if (custom.caption !== void 0) view.legends.push({
				slot: "single",
				kind: "caption",
				text: custom.caption,
				name: custom.caption,
				captionSize: custom.captionSize
			});
			else if (opener && !opener.shown && !custom.legend && !custom.tap) view.legends.push(cellLegend(opener.cell, "single", opener.layer));
			else if (row && !custom.legend && !custom.tap) {
				if (typeof remap === "object" && remap.layer) {
					const layer = model.combinations[remap.layer] ?? remap.layer;
					const entry = cellLegend(row[layer], slots[0].slot === "single" ? "single" : "base", layer);
					if (entry) view.legends.push(entry);
				} else for (const { slot, layer } of slots) {
					const entry = cellLegend(row[layer], slot, layer);
					if (entry) view.legends.push(entry);
				}
				view.legends = merge(options.keycap ? keycap(view.legends) : view.legends);
			}
			if ((custom.tap || custom.hold) && !(options.overlay && overlay)) {
				if (custom.hold) view.legends.push({
					slot: "hold",
					kind: "function",
					...legendEntry(custom.hold, labels, look)
				});
				if (custom.tap) view.legends.push({
					slot: "tap",
					kind: "function",
					...legendEntry(custom.tap, labels, look)
				});
				view.classes.push("keyviz-tap-hold");
			} else if (view.legends.length === 0) {
				const id = custom.legend ?? key.legend;
				if (id) view.legends.push({
					slot: "single",
					kind: "function",
					...legendEntry(id, labels, look)
				});
			}
			if (custom.legend || custom.tap || custom.hold || key.legend) view.classes.push("keyviz-function");
			if (options.overlay && !overlay) view.classes.push("keyviz-dimmed");
			const modifierLegend = Array.isArray(custom.hold) ? null : custom.hold ?? view.legends.find((entry) => entry.legend)?.legend;
			view.modifier = modifierLegend === "control" && hasCommand ? null : MODIFIER_LEGENDS[modifierLegend] ?? null;
			if (view.modifier && options.layerState) {
				view.toggle = true;
				view.active = layerModifiers(options.layerState.layer).includes(view.modifier);
				if (view.active) view.classes.push("keyviz-pressed");
			}
			const primary = view.legends.find((entry) => entry.slot === "base" || entry.slot === "single");
			if (primary && primary.kind === "dead") view.deadState = primary.state;
			if (view.legends.some((entry) => entry.kind === "dead")) view.classes.push("keyviz-has-dead");
			if (view.legends.length === 0) view.classes.push("keyviz-blank");
			view.name = custom.name ?? keyName(view, labels);
			view.description = custom.description ?? (key.hand !== void 0 ? `${labels.finger}: ${labels.fingers[key.finger]} ${labels.hands[key.hand]}` : "");
			if (custom.figure) view.figure = true;
			if (custom.pressed !== void 0 && !view.toggle && !view.deadState) {
				view.toggle = true;
				view.active = custom.pressed;
				if (custom.pressed) view.classes.push("keyviz-pressed");
			}
			keys.push(view);
		}
		const shownIds = new Set(keys.map((key) => key.id));
		const bounds = geometryBounds({ keys: geometry.keys.filter((key) => shownIds.has(key.id)) });
		let out = {
			name,
			labels,
			geometry: {
				id: geometry.id,
				name: geometry.name,
				...bounds
			},
			slots,
			deadKey,
			deadKeyLegend: deadKey === null ? null : deadKeyText(model.deadKeys[deadKey].terminator),
			keys
		};
		if (options.customize) out = options.customize(out, {
			model,
			geometry,
			options
		});
		return out;
	}
	const BADGE_MAX = 3;
	const CUSTOM_PROPERTY = /^--[a-z][a-z0-9-]*$/;
	const CUSTOM_VALUE = /^[^;{}<>"\\]*$/;
	const ACTION_FIELDS = [
		"sign",
		"words",
		"name",
		"corner",
		"held"
	];
	function actionLegend(action) {
		const { sign = "", words = "", corner = "", held = "" } = action;
		return {
			slot: "single",
			kind: "action",
			text: sign || wholeWords(words),
			name: action.name ?? wholeWords(words),
			action: {
				sign,
				words,
				corner,
				held
			}
		};
	}
	function checkAction(where, action) {
		if (!action || typeof action !== "object") throw new Error(`${where} must be an object`);
		for (const [field, text] of Object.entries(action)) if (!ACTION_FIELDS.includes(field) || typeof text !== "string" || text === "") throw new Error(`${where}.${field} must be one of its non-empty texts`);
		if (!action.words && !action.name) throw new Error(`${where} needs words or a name`);
		if (!action.words && !action.sign) throw new Error(`${where} needs words or a sign`);
	}
	function checkCustomKey(id, custom) {
		const where = `keyviz: keys.${id}`;
		if (custom.style !== void 0) {
			if (!custom.style || typeof custom.style !== "object") throw new Error(`${where}.style must be an object`);
			for (const [name, value] of Object.entries(custom.style)) {
				if (!CUSTOM_PROPERTY.test(name)) throw new Error(`${where}.style names « ${name} », not a CSS custom property`);
				const text = typeof value === "number" && Number.isFinite(value) ? String(value) : value;
				if (typeof text !== "string" || !CUSTOM_VALUE.test(text)) throw new Error(`${where}.style gives ${name} the invalid value « ${value} »`);
			}
		}
		for (const field of [
			"name",
			"description",
			"tooltip"
		]) if (custom[field] !== void 0 && (typeof custom[field] !== "string" || custom[field] === "")) throw new Error(`${where}.${field} must be a non-empty text`);
		if (custom.captionSize !== void 0 && custom.captionSize !== "word") throw new Error(`${where}.captionSize must be 'word'`);
		if (custom.action !== void 0) checkAction(`${where}.action`, custom.action);
		for (const field of ["pressed", "figure"]) if (custom[field] !== void 0 && typeof custom[field] !== "boolean") throw new Error(`${where}.${field} must be a boolean`);
		if (custom.badge !== void 0 && (typeof custom.badge !== "string" || custom.badge === "" || Array.from(custom.badge).length > BADGE_MAX)) throw new Error(`${where}.badge must be a text of 1 to ${BADGE_MAX} characters`);
	}
	function keycap(legends) {
		const base = legends.find((entry) => entry.slot === "base");
		const shift = legends.find((entry) => entry.slot === "shift");
		if (!base || !shift || base.kind !== "text" || shift.kind !== "text") return legends;
		const letter = Array.from(base.value).length === 1 && /\p{L}/u.test(base.value);
		const isCapital = base.value.toUpperCase() === shift.value || shift.value.toLowerCase().startsWith(base.value);
		if (!letter || !isCapital || base.value === shift.value) return legends;
		const others = legends.filter((entry) => entry !== base && entry !== shift);
		return others.length ? [shift, ...others] : [{
			...shift,
			slot: "single"
		}];
	}
	function merge(legends) {
		const pairs = [[
			"base",
			"shift",
			"left"
		], [
			"option",
			"shift_option",
			"right"
		]];
		let out = legends;
		for (const [lower, upper, column] of pairs) {
			const low = out.find((entry) => entry.slot === lower);
			const high = out.find((entry) => entry.slot === upper);
			if (!low || !high || low.kind !== high.kind || low.text !== high.text) continue;
			if (low.kind === "dead" && low.state !== high.state) continue;
			out = out.filter((entry) => entry !== high).map((entry) => entry === low ? {
				...low,
				span: column,
				mergedLayer: high.layer
			} : entry);
		}
		if (out.length === 1 && out[0].span === "left") return [{
			...out[0],
			slot: "single",
			span: void 0
		}];
		return out;
	}
	const SAYABLE = /[\p{L}\p{N}]/u;
	function keyName(view, labels) {
		if (view.legends.length === 0) return `${labels.key} ${labels.empty}`;
		const name = legendNames(view, labels);
		return SAYABLE.test(name) ? name : `${labels.key} ${name}`;
	}
	function legendNames(view, labels) {
		return view.legends.map((entry) => {
			const value = entry.kind === "text" ? entry.text : entry.text;
			if (entry.kind === "function") {
				if (entry.slot === "tap") return `${labels.tap} ${entry.name}`;
				if (entry.slot === "hold") return `${labels.hold} ${entry.name}`;
				return entry.name;
			}
			if ([
				"overlay",
				"caption",
				"action"
			].includes(entry.kind)) return entry.name;
			const text = entry.kind === "dead" ? `${labels.deadKey} ${value}` : value;
			const also = entry.mergedLayer ? `, ${labels.layers[entry.mergedLayer] ?? entry.mergedLayer} ${text}` : "";
			if (entry.slot === "base" || entry.slot === "single") return text + also;
			return `${labels.layers[entry.layer] ?? entry.layer} ${text}${also}`;
		}).join(", ");
	}
	// packages/layout/keyviz/src/common/render.js
	const DRAWING = Object.freeze({
		unit: 60,
		gap: .1,
		radius: .12,
		margin: .08
	});
	const TYPE_SCALE = Object.freeze({
		single: .44,
		merged: .38,
		slot: .34,
		word: .22,
		tapHold: .2,
		minimum: .17
	});
	const CLASSIC_TYPE_SCALE = Object.freeze({
		single: .4,
		merged: .4,
		slot: .34,
		word: .3,
		caption: .28,
		corner: .19,
		stacked: .28,
		tapHold: .2,
		minimum: .15,
		legends: Object.freeze({
			backspace: .34,
			delete: .34,
			alt_graph: .28,
			option: .28
		})
	});
	const BADGE = Object.freeze({
		inset: .08,
		radius: .17,
		size: .2
	});
	const DEPTH = Object.freeze({
		contrast: .045,
		classic: .06
	});
	const DROP_SHADOW = Object.freeze({
		x: .1,
		y: .06
	});
	const TOP_INSET = Object.freeze({
		side: .055,
		top: .035,
		bottom: .1
	});
	const FLAT = Object.freeze({
		side: 0,
		top: 0,
		bottom: 0
	});
	const CLASSIC_DRAWING = Object.freeze({ radius: .064 });
	const CLASSIC_LINE_SHIFT = .04;
	const DEAD_HATCH = Object.freeze({
		step: .1,
		width: .03,
		fade: .06
	});
	const DEAD_SPLIT = Object.freeze({
		classic: .484,
		contrast: .5
	});
	const UPPER_SLOTS = new Set([
		"shift",
		"shift_option",
		"hold"
	]);
	const SHORT_KEY_LEGEND = .85;
	const PADDING = .1;
	const SLOT_POSITIONS = Object.freeze({
		base: {
			x: .28,
			y: .72
		},
		shift: {
			x: .28,
			y: .3
		},
		option: {
			x: .72,
			y: .72
		},
		shift_option: {
			x: .72,
			y: .3
		},
		hold: {
			x: .5,
			y: .3
		},
		tap: {
			x: .5,
			y: .72
		},
		single: {
			x: .5,
			y: .5
		}
	});
	const SPAN_POSITIONS = Object.freeze({
		left: {
			x: .28,
			y: .5
		},
		right: {
			x: .72,
			y: .5
		}
	});
	const STACK_POSITIONS = Object.freeze({
		top: {
			x: .5,
			y: .329
		},
		bottom: {
			x: .5,
			y: .639
		}
	});
	const STACK_MARK = Object.freeze({
		weight: 500,
		gap: .04,
		edge: .04,
		shrink: .92
	});
	const NOT_MARK = /[\p{L}\p{Nd}\p{Po}]/u;
	const MARK = /^[\p{Sk}\p{Lm}\p{Pc}\p{So}\p{Lo}\p{No}\p{Sm}\p{Ps}\p{Pe}\p{Pi}\p{Pf}]$/u;
	const MARK_INK = Object.freeze({
		height: .5,
		offset: .15
	});
	const CORNER_POSITIONS = Object.freeze({
		shift: {
			x: .2,
			y: .22
		},
		shift_option: {
			x: .8,
			y: .22
		},
		option: {
			x: .8,
			y: .78
		},
		right: {
			x: .8,
			y: .5
		}
	});
	const n = (value) => Number(value.toFixed(3));
	function textEms(text) {
		let ems = 0;
		for (const char of Array.from(text)) {
			const code = char.codePointAt(0);
			if (code >= 768 && code <= 879) continue;
			if (code >= 4352 && /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]/u.test(char)) ems += 1;
			else if (code === 8240) ems += 1.35;
			else if (code === 8241) ems += 1.75;
			else if (/[\p{Lu}MW@%]/u.test(char)) ems += .72;
			else if (/[\p{Ll}\p{N}]/u.test(char)) ems += .56;
			else ems += .7;
		}
		return Math.max(ems, .5);
	}
	const FUNCTION_NAME = /^\p{L}[\p{L}\p{N}]+$/u;
	const functionText = (entry) => entry.kind === "function" ? entry.text : "";
	function scaleStep(entry, scale) {
		if (entry.slot === "tap" || entry.slot === "hold") return "tapHold";
		if (entry.corner) return "corner";
		if (entry.stack) return "stacked";
		if (entry.captionSize) return entry.captionSize;
		if (entry.kind === "caption") return Object.prototype.hasOwnProperty.call(scale, "caption") ? "caption" : "single";
		if (entry.slot === "single") return Array.from(entry.text).length <= 2 && !FUNCTION_NAME.test(functionText(entry)) ? "single" : "word";
		if (entry.span) return "merged";
		return "slot";
	}
	function fitLegend(entry, room, unit, scale = TYPE_SCALE, width) {
		const step = scaleStep(entry, scale);
		const wanted = (scale.legends?.[entry.legend] ?? scale[step]) * unit;
		const minimum = scale.minimum * unit;
		const ems = width?.(entry) ?? textEms(entry.text);
		const size = Math.max(minimum, Math.min(wanted, room / ems));
		return {
			size,
			length: ems * size > room ? room : null,
			step
		};
	}
	function legendContent(text) {
		const chars = Array.from(text);
		if (chars.length < 2) return escapeXml(text);
		return chars.map((char) => char === NO_BREAK_MARK ? `<tspan class="keyviz-mark">${escapeXml(char)}</tspan>` : escapeXml(char)).join("");
	}
	function arrange(legends, classic) {
		if (!classic) return legends;
		const primary = legends.find((entry) => entry.slot === "base" && entry.span !== "right" || entry.span === "left");
		if (!primary || legends.some((entry) => entry.slot === "tap" || entry.slot === "hold")) return legends;
		const shift = primary.span === "left" ? null : legends.find((entry) => entry.slot === "shift");
		const shiftText = shift ? unmarked(shift.text) : null;
		const stacked = shift !== null && shift !== void 0 && shiftText !== primary.text;
		return legends.flatMap((entry) => {
			if (entry === primary) return stacked ? [{
				...entry,
				slot: "single",
				span: void 0,
				stack: "bottom"
			}] : [{
				...entry,
				slot: "single",
				span: void 0
			}];
			if (entry === shift) return stacked ? [{
				...entry,
				slot: "single",
				text: shiftText,
				stack: "top"
			}] : [];
			return [{
				...entry,
				corner: entry.span === "right" ? "right" : entry.slot
			}];
		});
	}
	function deadPart(arranged) {
		let upper = false;
		let lower = false;
		for (const entry of arranged) {
			if (entry.kind !== "dead") continue;
			if (entry.stack) {
				if (entry.stack === "top") upper = true;
				else lower = true;
			} else if (entry.corner) {
				if (entry.corner === "right") return "whole";
				if (UPPER_SLOTS.has(entry.corner)) upper = true;
				else lower = true;
			} else if (entry.slot === "single" || entry.span) return "whole";
			else if (UPPER_SLOTS.has(entry.slot)) upper = true;
			else lower = true;
		}
		if (upper && lower) return "whole";
		return upper ? "upper" : lower ? "lower" : null;
	}
	function hatchLines(width, height, step) {
		const parts = [];
		for (let start = -height; start < width; start += step) parts.push(`M ${n(start)} ${n(height)} L ${n(start + height)} 0`);
		return parts.join(" ");
	}
	function unmarked(text) {
		const kept = text.split(NARROW_NO_BREAK_MARK).join("").split(NO_BREAK_MARK).join("");
		return kept === "" ? text : kept;
	}
	function isMark(text, ink) {
		if (Array.from(text).length !== 1 || !MARK.test(text)) return false;
		if (NOT_MARK.test(text) && !/\p{Lm}/u.test(text)) return false;
		return ink.height < MARK_INK.height && Math.abs(ink.centre) > MARK_INK.offset;
	}
	function placeStack(entries, ink, box, unit, singleSize, minimum) {
		const placed = new Map();
		const parts = entries.map((entry) => {
			const metrics = ink(entry.text, STACK_MARK.weight);
			const mark = isMark(entry.text, metrics);
			return {
				entry,
				metrics,
				mark,
				slot: box.y + STACK_POSITIONS[entry.stack].y * box.h,
				size: mark ? singleSize(entry) : entry.size
			};
		});
		const edge = STACK_MARK.edge * unit;
		const centreOf = (part) => {
			const centre = part.mark ? part.slot : part.slot - part.metrics.centre * part.size;
			const half = part.metrics.height * part.size / 2;
			const low = box.y + edge + half;
			const high = box.y + box.h - edge - half;
			return Math.min(Math.max(centre, low), Math.max(low, high));
		};
		const inkOf = (part) => {
			const half = part.metrics.height * part.size / 2;
			return {
				top: centreOf(part) - half,
				bottom: centreOf(part) + half
			};
		};
		const top = parts.find((part) => part.entry.stack === "top");
		const bottom = parts.find((part) => part.entry.stack === "bottom");
		const gap = () => inkOf(bottom).top - inkOf(top).bottom;
		const floor = (part) => part.mark && part.size > part.entry.size ? part.entry.size : minimum;
		while (top && bottom && gap() < STACK_MARK.gap * unit) {
			const marks = parts.filter((part) => part.mark && part.size > part.entry.size);
			const shrinkable = marks.length ? marks : parts.filter((part) => part.size > minimum);
			if (shrinkable.length === 0) break;
			for (const part of shrinkable) part.size = Math.max(floor(part), part.size * STACK_MARK.shrink);
		}
		for (const part of parts) placed.set(part.entry.stack, {
			ty: centreOf(part) + part.metrics.centre * part.size,
			size: part.size,
			mark: part.mark
		});
		return placed;
	}
	function styleText(style) {
		return Object.entries(style).map(([name, value]) => `${name}: ${value}`).join("; ");
	}
	function renderKey(key, drawing, origin, focusId) {
		const { unit, gap, radius } = drawing;
		const inset = drawing.look === "classic" ? FLAT : TOP_INSET;
		const x = (key.x - origin.minX) * unit;
		const y = (key.y - origin.minY) * unit;
		const transforms = [];
		if (key.r) {
			const rx = (key.rx - origin.minX) * unit;
			const ry = (key.ry - origin.minY) * unit;
			transforms.push(`rotate(${n(key.r)} ${n(rx)} ${n(ry)})`);
		}
		transforms.push(`translate(${n(x + gap * unit / 2)} ${n(y + gap * unit / 2)})`);
		const width = (key.w - gap) * unit;
		const height = (key.h - gap) * unit;
		const classes = ["keyviz-key", ...key.classes];
		if (key.finger) classes.push(`keyviz-finger-${key.finger}`);
		if (key.hand) classes.push(`keyviz-hand-${key.hand}`);
		if (key.deadState) classes.push("keyviz-dead");
		const classic = drawing.look === "classic";
		const arranged = arrange(key.legends, classic);
		const hatched = deadPart(arranged);
		if (hatched) classes.push("keyviz-dead-hatched", `keyviz-dead-${hatched}`);
		if (key.modifier) classes.push("keyviz-modifier");
		const attributes = [
			`class="${escapeXml(classes.join(" "))}"`,
			`data-key-id="${escapeXml(key.id)}"`,
			key.source ? `data-code="${escapeXml(key.source)}"` : "",
			key.deadState ? `data-dead-state="${escapeXml(key.deadState)}"` : "",
			key.modifier ? `data-modifier="${escapeXml(key.modifier)}"` : "",
			key.style ? `style="${escapeXml(styleText(key.style))}"` : "",
			`transform="${transforms.join(" ")}"`
		].filter(Boolean);
		const keyRole = key.figure ? "img" : drawing.keyRole;
		const pressed = keyRole !== "button" ? null : key.deadState ? key.active : key.toggle ? key.active : null;
		const button = [
			"class=\"keyviz-button\"",
			`role="${keyRole}"`,
			key.figure ? "" : `tabindex="${key.id === focusId ? 0 : -1}"`,
			`aria-label="${escapeXml(key.name)}"`,
			key.description ? `aria-description="${escapeXml(key.description)}"` : "",
			pressed === null || pressed === void 0 ? "" : `aria-pressed="${pressed ? "true" : "false"}"`
		].filter(Boolean);
		const r = n(radius * unit);
		const depth = n(DEPTH[drawing.look] * unit);
		let shape;
		let top = "";
		const outline = (className, extra = "") => key.bottom ? `<path class="${className}" d="${lPath(key, {
			gap,
			radius
		}).d}"${extra} vector-effect="non-scaling-stroke"/>` : `<rect class="${className}" width="${n(width)}" height="${n(height)}" rx="${r}"${extra}/>`;
		const scaled = (offsetX, offsetY) => key.bottom ? ` transform="translate(${offsetX} ${offsetY}) scale(${unit})"` : ` transform="translate(${offsetX} ${offsetY})"`;
		if (drawing.look === "classic") {
			const maskId = `${drawing.id}-mask-${key.id}`;
			const reach = n(unit);
			const drop = DROP_SHADOW;
			shape = `<mask id="${escapeXml(maskId)}" maskUnits="userSpaceOnUse" x="${-reach}" y="${-reach}" width="${n(width + 2 * reach)}" height="${n((key.h - gap) * unit + 2 * reach)}"><rect x="${-reach}" y="${-reach}" width="${n(width + 2 * reach)}" height="${n((key.h - gap) * unit + 2 * reach)}" fill="#ffffff"/>` + outline("keyviz-mask-cut", ` fill="#000000"${scaled(0, 0)}`) + `</mask><g mask="url(#${escapeXml(maskId)})">` + outline("keyviz-drop", scaled(n(drop.x * unit), n(drop.y * unit))) + outline("keyviz-shadow", scaled(0, depth)) + "</g>" + outline("keyviz-cap", scaled(0, 0));
		} else if (key.bottom) shape = outline("keyviz-shadow", scaled(0, depth)) + outline("keyviz-cap", scaled(0, 0));
		else {
			shape = outline("keyviz-shadow", ` y="${depth}"`) + outline("keyviz-cap");
			top = `<rect class="keyviz-top" x="${n(inset.side * unit)}" y="${n(inset.top * unit)}" width="${n(width - 2 * inset.side * unit)}" height="${n(height - (inset.top + inset.bottom) * unit)}" rx="${n(Math.max(radius - inset.side, .04) * unit)}"/>`;
		}
		let mark = "";
		if (hatched) {
			const clip = escapeXml(`${drawing.id}-dead-${key.id}`);
			const lines = `<path class="keyviz-dead-hatch" stroke-width="${n(DEAD_HATCH.width * unit)}" d="${hatchLines(width, height, DEAD_HATCH.step * unit)}"/>`;
			const live = (maskUrl) => classic ? `<rect class="keyviz-dead-live" width="${n(width)}" height="${n(height)}"${maskUrl}/>` : "";
			mark = `<clipPath id="${clip}">${outline("keyviz-dead-clip", scaled(0, 0))}</clipPath>`;
			if (hatched === "whole") mark += `<g clip-path="url(#${clip})">${lines}</g>`;
			else {
				const split = DEAD_SPLIT[drawing.look] * height;
				const fade = DEAD_HATCH.fade * unit;
				const band = (id, from) => `<linearGradient id="${id}" gradientUnits="userSpaceOnUse" x1="0" y1="${n(split - fade)}" x2="0" y2="${n(split + fade)}"><stop offset="0" stop-color="${from}"/><stop offset="1" stop-color="${from === "#ffffff" ? "#000000" : "#ffffff"}"/></linearGradient><mask id="${id}-mask" maskUnits="userSpaceOnUse" x="0" y="0" width="${n(width)}" height="${n(height)}"><rect width="${n(width)}" height="${n(height)}" fill="url(#${id})"/></mask>`;
				const upper = hatched === "upper";
				mark += band(`${clip}-hatch`, upper ? "#ffffff" : "#000000") + (classic ? band(`${clip}-live`, upper ? "#000000" : "#ffffff") : "") + `<g clip-path="url(#${clip})">${live(` mask="url(#${clip}-live-mask)"`)}<g mask="url(#${clip}-hatch-mask)">${lines}</g></g>`;
			}
		}
		const surfaceX = inset.side * unit;
		const surfaceY = inset.top * unit;
		const surfaceW = width - 2 * inset.side * unit;
		const surfaceH = (key.bottom ? 1 - gap : key.h - gap) * unit - (inset.top + inset.bottom) * unit;
		const slotW = Math.min(surfaceW, (1.5 - gap) * unit - 2 * inset.side * unit);
		const slotH = Math.min(surfaceH, (1 - gap) * unit - (inset.top + inset.bottom) * unit);
		const slotX = surfaceX + (surfaceW - slotW) / 2;
		const slotY = surfaceY + (surfaceH - slotH) / 2;
		const pad = PADDING * unit;
		const scale = classic ? CLASSIC_TYPE_SCALE : TYPE_SCALE;
		let stackPlaces = null;
		const stacked = arranged.filter((entry) => entry.stack);
		if (classic && drawing.ink && stacked.length) {
			const room = surfaceW - 2 * pad;
			stackPlaces = placeStack(stacked.map((entry) => ({
				...entry,
				size: fitLegend(entry, room, unit, scale).size
			})), drawing.ink, {
				y: surfaceY,
				h: surfaceH
			}, unit, (entry) => fitLegend({
				...entry,
				stack: void 0
			}, room, unit, scale).size, scale.minimum * unit);
		}
		const texts = arranged.map((entry) => {
			if (entry.kind === "action") {
				if (!drawing.actionLegend) throw new Error("keyviz: drawing a key that runs an action needs the actionLegend option");
				return drawing.actionLegend(entry.action, {
					w: key.w - gap,
					h: (key.bottom ? 1 : key.h) - gap,
					r: key.r
				}, unit, textEms);
			}
			const whole = entry.slot === "single";
			const position = entry.stack ? STACK_POSITIONS[entry.stack] : entry.corner ? CORNER_POSITIONS[entry.corner] : entry.span ? SPAN_POSITIONS[entry.span] : SLOT_POSITIONS[entry.slot];
			const boxX = whole ? surfaceX : slotX;
			const boxY = whole ? surfaceY : slotY;
			const boxW = whole ? surfaceW : slotW;
			const boxH = whole ? surfaceH : slotH;
			const tx = boxX + position.x * boxW;
			let ty = boxY + position.y * boxH;
			const half = entry.slot === "single" || entry.slot === "tap" || entry.slot === "hold";
			const fit = fitLegend(entry, entry.corner ? boxW * .4 - pad / 2 : half ? boxW - 2 * pad : boxW / 2 - pad, unit, scale, drawing.width);
			if (whole && key.h < 1) fit.size = Math.min(fit.size, boxH * SHORT_KEY_LEGEND);
			const place = entry.stack ? stackPlaces?.get(entry.stack) : void 0;
			if (place) {
				ty = place.ty;
				fit.size = place.size;
			}
			if (classic && !entry.stack) ty -= CLASSIC_LINE_SHIFT * fit.size;
			const legendClasses = [
				"keyviz-legend",
				`keyviz-slot-${entry.slot}`,
				`keyviz-kind-${entry.kind}`,
				`keyviz-size-${fit.step}`
			];
			if (entry.span) legendClasses.push(`keyviz-span-${entry.span}`);
			if (entry.corner) legendClasses.push("keyviz-corner");
			if (entry.stack) legendClasses.push("keyviz-stacked", `keyviz-stack-${entry.stack}`);
			if (place?.mark) legendClasses.push("keyviz-stack-mark");
			if (entry.legend) legendClasses.push(`keyviz-fn-${entry.legend}`);
			const upright = key.r ? ` transform="rotate(${n(-key.r)} ${n(tx)} ${n(ty)})"` : "";
			const length = fit.length ? ` textLength="${n(fit.length)}" lengthAdjust="spacingAndGlyphs"` : "";
			return `<text class="${legendClasses.join(" ")}" x="${n(tx)}" y="${n(ty)}" font-size="${n(fit.size)}" text-anchor="middle" dominant-baseline="central"${length}${upright}>${legendContent(entry.text)}</text>`;
		});
		const badge = key.badge ? `<g class="keyviz-badge" aria-hidden="true"><circle cx="${n(BADGE.inset * unit)}" cy="${n(BADGE.inset * unit)}" r="${n(BADGE.radius * unit)}"/><text x="${n(BADGE.inset * unit)}" y="${n(BADGE.inset * unit)}" font-size="${n(BADGE.size * unit)}" text-anchor="middle" dominant-baseline="central">${escapeXml(key.badge)}</text></g>` : "";
		const tooltip = key.tooltip && !key.figure ? `<title>${escapeXml(key.tooltip)}</title>` : "";
		return `<g ${attributes.join(" ")}><g ${button.join(" ")}>${tooltip}${shape}${top}${mark}</g><g class="keyviz-legends" aria-hidden="true">${texts.join("")}</g>${badge}</g>`;
	}
	const KEY_ROLES = Object.freeze(["button", "img"]);
	function renderSvgParts(view, options = {}) {
		const drawing = {
			...DRAWING,
			...options.look === "classic" ? CLASSIC_DRAWING : {},
			...options,
			id: options.id ?? "keyviz",
			look: checkLook(options.look ?? LOOKS[0]),
			keyRole: options.keyRole ?? KEY_ROLES[0]
		};
		if (!KEY_ROLES.includes(drawing.keyRole)) throw new Error(`keyviz: a key is a ${KEY_ROLES.join(" or ")}, not « ${drawing.keyRole} »`);
		const { unit } = drawing;
		const margin = drawing.margin * unit;
		const width = n(view.geometry.width * unit + 2 * margin);
		const height = n(view.geometry.height * unit + 2 * margin);
		const focusId = options.focusId ?? view.keys.find((key) => !key.classes.includes("keyviz-blank"))?.id;
		const label = format(view.labels.keyboard, { name: view.name });
		const { id } = drawing;
		const keys = view.keys.map((key) => renderKey({
			...key,
			active: key.deadState ? key.deadState === view.deadKey : key.active
		}, drawing, view.geometry, focusId));
		const classes = [
			"keyviz",
			`keyviz-geometry-${view.geometry.id}`,
			`keyviz-look-${drawing.look}`
		];
		if (view.deadKey !== null) classes.push("keyviz-dead-mode");
		return {
			open: `<svg xmlns="http://www.w3.org/2000/svg" class="${classes.join(" ")}" viewBox="${n(-margin)} ${n(-margin)} ${width} ${height}" style="--keyviz-units: ${n(view.geometry.width)}" role="group" aria-label="${escapeXml(label)}" aria-describedby="${escapeXml(id)}-instructions"><desc id="${escapeXml(id)}-instructions">${escapeXml(view.labels.instructions)}</desc>`,
			keys,
			close: "</svg>"
		};
	}
	function renderSvg(view, options = {}) {
		const { open, keys, close } = renderSvgParts(view, options);
		return open + keys.join("") + close;
	}
	function renderTable(view) {
		const { labels } = view;
		const caption = view.deadKey === null ? format(labels.tableCaption, { name: view.name }) : format(labels.tableDeadCaption, {
			name: view.name,
			key: view.deadKeyLegend
		});
		const columns = view.slots.map(({ slot, layer }) => ({
			slot,
			label: labels.layers[layer] ?? layer
		}));
		const head = columns.map((column) => `<th scope="col">${escapeXml(column.label)}</th>`).join("");
		const rows = [];
		for (const key of view.keys) {
			const characters = key.legends.filter((entry) => entry.kind === "text" || entry.kind === "dead");
			if (characters.length === 0) continue;
			const cells = columns.map((column, index) => {
				const entry = characters.find((candidate) => candidate.slot === column.slot);
				const tag = index === 0 ? "th scope=\"row\"" : "td";
				const close = index === 0 ? "th" : "td";
				if (!entry) return `<${tag}>${index === 0 ? escapeXml(labels.empty) : ""}</${close}>`;
				return `<${tag}>${escapeXml(entry.kind === "dead" ? `${entry.text} (${labels.deadKey})` : entry.text)}</${close}>`;
			});
			rows.push(`<tr data-row-key="${escapeXml(key.id)}">${cells.join("")}</tr>`);
		}
		return `<table class="keyviz-table"><caption>${escapeXml(caption)}</caption><thead><tr>${head}</tr></thead><tbody>${rows.join("")}</tbody></table>`;
	}
	// packages/layout/keyviz/src/common/panels.js
	const GRID = Object.freeze({
		shift: "top-left",
		shift_option: "top-right",
		base: "bottom-left",
		option: "bottom-right"
	});
	function codePoints(text) {
		return Array.from(text).map((char) => `U+${char.codePointAt(0).toString(16).toUpperCase().padStart(4, "0")}`).join(" ");
	}
	function magnifierCell(entry, view, names) {
		const { labels } = view;
		const layer = entry.slot === "tap" || entry.slot === "hold" ? labels[entry.slot] : [
			"function",
			"overlay",
			"caption",
			"action"
		].includes(entry.kind) ? "" : labels.layers[entry.layer] ?? entry.layer ?? "";
		const merged = entry.mergedLayer ? `${layer ? `${layer}, ` : ""}${labels.layers[entry.mergedLayer] ?? entry.mergedLayer}` : layer;
		let detail = "";
		if (entry.value !== void 0) {
			const name = names(entry.value);
			detail = `${name ? `${name} · ` : ""}${codePoints(entry.value)}`;
			if (entry.kind === "dead") detail = `${labels.deadKey} · ${detail}`;
		} else if (entry.name && entry.name !== entry.text) detail = entry.name;
		return `<div class="keyviz-mag-cell keyviz-mag-${GRID[entry.slot] ?? (entry.span ? `span-${entry.span}` : "wide")} keyviz-kind-${entry.kind}"><span class="keyviz-mag-char">${escapeXml(entry.text)}</span>` + (merged ? `<span class="keyviz-mag-layer">${escapeXml(merged)}</span>` : "") + (detail ? `<span class="keyviz-mag-name">${escapeXml(detail)}</span>` : "") + "</div>";
	}
	function renderMagnifier(view, key, names) {
		const cells = key.legends.map((entry) => magnifierCell(entry, view, names));
		const empty = cells.length === 0 ? `<div class="keyviz-mag-cell keyviz-mag-wide"><span class="keyviz-mag-name">${escapeXml(view.labels.legendEmpty)}</span></div>` : "";
		return `<div class="keyviz-mag-cap${key.legends.some((entry) => Object.prototype.hasOwnProperty.call(GRID, entry.slot) || entry.span) ? " keyviz-mag-grid" : ""}">${cells.join("")}${empty}</div>` + (key.description ? `<p class="keyviz-mag-finger">${escapeXml(key.description)}</p>` : "");
	}
	function swatch(classes, inner = "") {
		return `<span class="keyviz-swatch ${escapeXml(classes.join(" "))}" aria-hidden="true"><svg viewBox="0 0 24 24" focusable="false"><rect class="keyviz-cap" x="1" y="1" width="22" height="22" rx="4"/>${inner}</svg></span>`;
	}
	function renderKeyLegend(view, options = {}) {
		const { labels } = view;
		const parts = [];
		const slots = view.slots.filter(({ slot }) => SLOTS.includes(slot));
		if (slots.length > 1) {
			const cells = [
				"shift",
				"shift_option",
				"base",
				"option"
			].map((slot) => {
				const shown = slots.find((entry) => entry.slot === slot);
				const text = shown ? labels.layers[shown.layer] ?? shown.layer : "";
				return `<span class="keyviz-legend-slot keyviz-mag-${GRID[slot]}">${escapeXml(text)}</span>`;
			});
			parts.push(`<div class="keyviz-legend-item"><span class="keyviz-legend-cap">${cells.join("")}</span><span>${escapeXml(labels.legendSlots)}</span></div>`);
		}
		if (view.keys.some((key) => key.deadState)) parts.push(`<div class="keyviz-legend-item">${swatch(["keyviz-dead", "keyviz-dead-hatched"], "<path class=\"keyviz-dead-hatch\" d=\"M 1 13 L 13 1 M 1 23 L 23 1 M 11 23 L 23 11\"/>")}<span>${escapeXml(labels.legendDead)}</span></div>`);
		if (view.keys.some((key) => key.classes.includes("keyviz-blank"))) parts.push(`<div class="keyviz-legend-item">${swatch(["keyviz-blank"])}<span>${escapeXml(labels.legendEmpty)}</span></div>`);
		const marks = new Set();
		for (const key of view.keys) for (const entry of key.legends) if (entry.kind === "text" && Array.from(entry.text).length > 1) {
			for (const char of entry.text) if (char === "⍽" || char === "␣") marks.add(char);
		}
		for (const mark of marks) parts.push(`<div class="keyviz-legend-item"><span class="keyviz-legend-mark" aria-hidden="true">${mark}</span><span>${escapeXml(labels.legendSpace)}</span></div>`);
		let colors = "";
		if (options.colors === "fingers") {
			const items = Object.keys(labels.fingers).map((finger) => `<li class="keyviz-legend-item">${swatch(["keyviz-hand-left", `keyviz-finger-${finger}`])}${swatch(["keyviz-hand-right", `keyviz-finger-${finger}`])}<span>${escapeXml(labels.fingers[finger])}</span></li>`);
			colors = colorBlock(labels.fingersTitle, items);
		} else if (options.colors && typeof options.colors === "object") {
			const items = options.colors.items.map((item) => `<li class="keyviz-legend-item${item.label ? "" : " keyviz-legend-step"}">${swatch(item.classes)}` + (item.label ? `<span>${escapeXml(item.label)}</span>` : "") + "</li>");
			colors = colorBlock(options.colors.title, items);
		}
		if (parts.length === 0 && !colors) return "";
		return `<details class="keyviz-key-legend"${options.open ? " open" : ""}><summary>${escapeXml(labels.legendToggle)}</summary><p class="keyviz-legend-title">${escapeXml(labels.legendTitle)}</p><div class="keyviz-legend-items">${parts.join("")}</div>${colors}</details>`;
	}
	function colorBlock(title, items) {
		return `<p class="keyviz-legend-title">${escapeXml(title)}</p><ul class="keyviz-legend-colors">${items.join("")}</ul>`;
	}
	function deadPanelText(view) {
		if (view.deadKey === null) return "";
		return format(view.labels.deadPanel, { key: view.deadKeyLegend });
	}
	// packages/layout/keyviz/src/common/navigation.js
	function centre(key) {
		return {
			x: key.x + key.w / 2,
			y: key.y + key.h / 2
		};
	}
	function nearestKey(keys, from, direction) {
		const origin = centre(from);
		let best = null;
		let bestScore = 1e400;
		for (const key of keys) {
			if (key === from) continue;
			const point = centre(key);
			const dx = point.x - origin.x;
			const dy = point.y - origin.y;
			const along = {
				left: -dx,
				right: dx,
				up: -dy,
				down: dy
			}[direction];
			const across = direction === "left" || direction === "right" ? Math.abs(dy) : Math.abs(dx);
			if (along <= .01) continue;
			const score = along + across * 2;
			if (score < bestScore) {
				bestScore = score;
				best = key;
			}
		}
		return best;
	}
	function rowEdge(keys, from, edge) {
		if (edge !== "start" && edge !== "end") throw new Error(`keyviz: no row edge ${edge}`);
		const origin = centre(from);
		let best = from;
		for (const key of keys) {
			const point = centre(key);
			if (Math.abs(point.y - origin.y) >= from.h / 2) continue;
			if (edge === "start" ? point.x < centre(best).x : point.x > centre(best).x) best = key;
		}
		return best;
	}
	// packages/layout/keyviz/src/web/exporter.js
	const SVG_NS = "http://www.w3.org/2000/svg";
	const PROPERTIES = Object.freeze([
		"fill",
		"fill-opacity",
		"stroke",
		"stroke-width",
		"stroke-dasharray",
		"stroke-opacity",
		"opacity",
		"font-family",
		"font-size",
		"font-weight",
		"paint-order",
		"filter"
	]);
	const DROPPED = Object.freeze([
		"tabindex",
		"role",
		"aria-pressed",
		"aria-describedby"
	]);
	function boardSvgText(svg, options = {}) {
		const copy = svg.cloneNode(true);
		const live = [svg, ...svg.querySelectorAll("*")];
		const copied = [copy, ...copy.querySelectorAll("*")];
		live.forEach((element, index) => {
			const target = copied[index];
			const computed = getComputedStyle(element);
			const style = PROPERTIES.map((name) => `${name}:${computed.getPropertyValue(name)}`).join(";");
			target.setAttribute("style", style);
			for (const name of DROPPED) target.removeAttribute(name);
			target.removeAttribute("class");
		});
		const [x, y, width, height] = copy.getAttribute("viewBox").split(/\s+/).map(Number);
		copy.setAttribute("xmlns", SVG_NS);
		copy.setAttribute("width", String(width));
		copy.setAttribute("height", String(height));
		if (options.background) {
			const rect = document.createElementNS(SVG_NS, "rect");
			for (const [name, value] of Object.entries({
				x,
				y,
				width,
				height,
				fill: options.background
			})) rect.setAttribute(name, String(value));
			copy.insertBefore(rect, copy.firstChild);
		}
		return new XMLSerializer().serializeToString(copy);
	}
	function boardPngBlob(svgText) {
		const url = URL.createObjectURL(new Blob([svgText], { type: "image/svg+xml" }));
		return new Promise((resolve, reject) => {
			const image = new Image();
			image.onload = () => {
				const canvas = document.createElement("canvas");
				canvas.width = image.naturalWidth * 2;
				canvas.height = image.naturalHeight * 2;
				const context = canvas.getContext("2d");
				context.scale(2, 2);
				context.drawImage(image, 0, 0);
				URL.revokeObjectURL(url);
				canvas.toBlob((blob) => {
					if (blob) resolve(blob);
					else reject(new Error("keyviz: the browser could not encode the PNG"));
				}, "image/png");
			};
			image.onerror = () => {
				URL.revokeObjectURL(url);
				reject(new Error("keyviz: the browser could not draw the board SVG"));
			};
			image.src = url;
		});
	}
	function download(blob, name) {
		const url = URL.createObjectURL(blob);
		const link = document.createElement("a");
		link.href = url;
		link.download = name;
		document.body.append(link);
		link.click();
		link.remove();
		setTimeout(() => URL.revokeObjectURL(url), 0);
	}
	function fileStem(name) {
		const stem = name.normalize("NFKD").replace(/[̀-ͯ]/g, "").replace(/[^\p{L}\p{N}]+/gu, "-").replace(/^-+|-+$/g, "").toLowerCase();
		return stem === "" ? "keyboard" : stem;
	}
	// packages/layout/keyviz/src/web/press.js
	function pressGuard(board) {
		let pressed = false;
		let waiting = null;
		const down = () => pressed = true;
		const settle = () => {
			pressed = false;
			const task = waiting;
			waiting = null;
			task?.();
		};
		const up = () => pressed && setTimeout(settle, 0);
		const document = board.ownerDocument;
		board.addEventListener("pointerdown", down);
		document.addEventListener("pointerup", up);
		document.addEventListener("pointercancel", up);
		return {
			run(task) {
				if (pressed) waiting = task;
				else task();
			},
			stop() {
				waiting = null;
				board.removeEventListener("pointerdown", down);
				document.removeEventListener("pointerup", up);
				document.removeEventListener("pointercancel", up);
			}
		};
	}
	// packages/layout/keyviz/src/web/mount.js
	const MOUNTED = new WeakSet();
	let instances = 0;
	const ROW_EDGES = Object.freeze({
		Home: "start",
		End: "end"
	});
	const ARROWS = Object.freeze({
		ArrowLeft: "left",
		ArrowRight: "right",
		ArrowUp: "up",
		ArrowDown: "down"
	});
	const LEGEND_OPEN_KEY = "keyviz.legend.open";
	function legendOpen() {
		return typeof sessionStorage !== "undefined" && sessionStorage.getItem(LEGEND_OPEN_KEY) === "true";
	}
	const KEYS_AFTER = 1;
	const MAGNIFIER_GAP = 8;
	const DRAG_THRESHOLD = 6;
	function labelledSelect(id, className) {
		const wrapper = document.createElement("div");
		wrapper.className = `keyviz-control ${className}`;
		const label = document.createElement("label");
		label.htmlFor = id;
		const select = document.createElement("select");
		select.id = id;
		wrapper.append(label, select);
		return {
			wrapper,
			label,
			select
		};
	}
	function fillSelect(select, choices, value) {
		select.replaceChildren(...choices.map(([optionValue, text]) => {
			const option = document.createElement("option");
			option.value = optionValue;
			option.textContent = text;
			return option;
		}));
		select.value = value;
	}
	const WORDS_WEIGHT = 600;
	function inkMeter(root) {
		const context = document.createElement("canvas").getContext("2d");
		const cache = new Map();
		const measure = (text, weight) => {
			const font = `${weight} 100px ${getComputedStyle(root).getPropertyValue("--keyviz-font").trim()}`;
			const key = `${font}|${text}`;
			if (!cache.has(key)) {
				context.font = font;
				context.textBaseline = "middle";
				const metrics = context.measureText(text);
				const ascent = metrics.actualBoundingBoxAscent;
				const descent = metrics.actualBoundingBoxDescent;
				cache.set(key, {
					centre: (ascent - descent) / 200,
					height: (ascent + descent) / 100,
					width: metrics.width / 100
				});
			}
			return cache.get(key);
		};
		measure.forget = () => cache.clear();
		return measure;
	}
	function mountKeyviz(container, config) {
		if (MOUNTED.has(container)) throw new Error("keyviz: this container already holds a keyboard");
		MOUNTED.add(container);
		const id = `keyviz-${++instances}`;
		let state = {
			...config,
			options: { ...config.options ?? {} },
			layerState: config.layerState ?? INITIAL_LAYER_STATE
		};
		let view = null;
		let focusId = config.focusKey ?? null;
		let drag = null;
		let dropped = false;
		let shownKeyId = null;
		let destroyed = false;
		const names = new Map();
		const root = document.createElement("div");
		root.className = "keyviz-root";
		const toolbar = document.createElement("div");
		toolbar.className = "keyviz-toolbar";
		const layerControl = labelledSelect(`${id}-layer`, "keyviz-layer-control");
		const geometryControl = labelledSelect(`${id}-geometry`, "keyviz-geometry-control");
		const exportSvgButton = document.createElement("button");
		exportSvgButton.type = "button";
		exportSvgButton.className = "keyviz-export keyviz-export-svg";
		const exportPngButton = document.createElement("button");
		exportPngButton.type = "button";
		exportPngButton.className = "keyviz-export keyviz-export-png";
		const deadPanel = document.createElement("div");
		deadPanel.className = "keyviz-dead-panel";
		const deadText = document.createElement("p");
		const deadClose = document.createElement("button");
		deadClose.type = "button";
		deadPanel.append(deadText, deadClose);
		const board = document.createElement("div");
		board.className = "keyviz-board";
		const magnifier = document.createElement("div");
		magnifier.className = "keyviz-magnifier";
		magnifier.id = `${id}-magnifier`;
		magnifier.setAttribute("role", "tooltip");
		magnifier.hidden = true;
		const status = document.createElement("p");
		status.className = "keyviz-status";
		status.setAttribute("role", "status");
		const legend = document.createElement("div");
		legend.className = "keyviz-legend-host";
		const details = document.createElement("details");
		details.className = "keyviz-details";
		const summary = document.createElement("summary");
		const tableHost = document.createElement("div");
		tableHost.className = "keyviz-table-host";
		details.append(summary, tableHost);
		root.append(toolbar, board, deadPanel, magnifier, status, legend);
		if (config.table !== false) root.append(details);
		container.replaceChildren(root);
		let drawnParts = null;
		const altered = new Set();
		const alterations = new MutationObserver(noteAltered);
		alterations.observe(board, {
			attributes: true,
			characterData: true,
			childList: true,
			subtree: true
		});
		const keyElement = (keyId) => board.querySelector(`[data-key-id="${CSS.escape(keyId)}"] > .keyviz-button`);
		const controlled = () => typeof state.onLayerState === "function";
		const ink = inkMeter(root);
		const measured = (estimate) => (text) => Math.max(estimate(text), ink(text, WORDS_WEIGHT).width);
		const wordsWidth = measured(wordEms);
		const captionWidth = measured(textEms);
		const actionLegend = (action, box, unit, signWidth) => renderActionLegend(action, box, unit, signWidth, wordsWidth);
		const width = ({ kind, text }) => kind === "caption" ? captionWidth(text) : null;
		const currentLook = () => checkLook(state.look ?? LOOKS[0]);
		const overlays = () => state.overlays ?? {};
		function drawOptions() {
			const { layer, deadKey } = state.layerState;
			const look = currentLook();
			const keys = state.onKey || state.onMove ? state.options.keys : withFigures(state.geometry, state.options.keys);
			const options = {
				...state.options,
				keys
			};
			if (controlled() || layer === "all" && deadKey === null) return {
				...options,
				look,
				layerState: state.layerState
			};
			return {
				...options,
				look,
				...layerStateOptions(state.layerState, overlays())
			};
		}
		function renderToolbar() {
			const { labels } = view;
			const controls = state.controls ?? {};
			const parts = [];
			if (controls.layers) {
				layerControl.label.textContent = labels.layerSelector;
				const choices = layerStateChoices(state.model, labels, overlays(), deadKeyText).map((choice) => [choice.id, choice.label]);
				const current = layerStateId(state.layerState);
				if (!choices.some(([value]) => value === current)) {
					const { deadKey, layer } = state.layerState;
					const dead = deadKey === null ? "" : `${labels.deadKeyChoice} ${view.deadKeyLegend} + `;
					choices.push([current, `${dead}${labels.layers[layer] ?? layer}`]);
				}
				fillSelect(layerControl.select, choices, current);
				parts.push(layerControl.wrapper);
			}
			if (controls.geometries?.length) {
				geometryControl.label.textContent = labels.geometrySelector;
				fillSelect(geometryControl.select, controls.geometries.map((geometryId) => [geometryId, labels.geometries?.[geometryId] ?? getGeometry(geometryId).name]), state.geometry.id);
				parts.push(geometryControl.wrapper);
			}
			if (state.exports) {
				exportSvgButton.textContent = labels.exportSvg;
				exportPngButton.textContent = labels.exportPng;
				parts.push(exportSvgButton, exportPngButton);
			}
			toolbar.replaceChildren(...parts);
			toolbar.hidden = parts.length === 0;
		}
		function render(keepFocus) {
			view = buildViewModel(state.model, state.geometry, drawOptions());
			if (!view.keys.some((key) => key.id === focusId)) focusId = view.keys.find((key) => !key.figure && !key.classes.includes("keyviz-blank"))?.id ?? null;
			const look = currentLook();
			root.dataset.look = look;
			if (typeof state.onMove === "function") root.dataset.movable = "true";
			else delete root.dataset.movable;
			drawKeys(renderSvgParts(view, {
				focusId,
				id,
				look,
				ink,
				width,
				actionLegend
			}));
			renderToolbar();
			deadText.textContent = deadPanelText(view);
			deadClose.textContent = view.labels.deadPanelClose;
			deadPanel.hidden = view.deadKey === null;
			const unfolded = legend.querySelector(".keyviz-key-legend")?.open ?? legendOpen();
			legend.innerHTML = state.legend === false ? "" : renderKeyLegend(view, {
				colors: state.colorLegend ?? null,
				open: unfolded
			});
			summary.textContent = view.labels.tableView;
			if (config.table !== false) tableHost.innerHTML = renderTable(view);
			hideMagnifier();
			if (keepFocus && focusId) refocus(keyElement(focusId));
		}
		function refocus(button) {
			if (!button) return;
			if (document.activeElement === button) onFocusIn({ target: button });
			else button.focus();
		}
		function drawKeys(parts) {
			noteAltered(alterations.takeRecords());
			const svg = board.firstElementChild;
			if (drawnParts !== null && svg !== null && svg.childElementCount === parts.keys.length + KEYS_AFTER && drawnParts.open === parts.open && drawnParts.keys.length === parts.keys.length) {
				const nodes = Array.from(svg.children).slice(KEYS_AFTER);
				const changed = nodes.map((_, i) => i).filter((i) => altered.has(nodes[i]) || drawnParts.keys[i] !== parts.keys[i]);
				if (changed.length > 0) {
					const fresh = document.createElementNS(svg.namespaceURI, "svg");
					fresh.innerHTML = changed.map((i) => parts.keys[i]).join("");
					const drawn = Array.from(fresh.children);
					changed.forEach((i, at) => svg.replaceChild(drawn[at], nodes[i]));
				}
			} else board.innerHTML = parts.open + parts.keys.join("") + parts.close;
			drawnParts = parts;
			altered.clear();
			alterations.takeRecords();
		}
		function noteAltered(records) {
			for (const { target } of records) {
				const key = (target.closest ? target : target.parentElement)?.closest("[data-key-id]");
				if (key) altered.add(key);
				else drawnParts = null;
			}
		}
		function move(toId) {
			const previous = keyElement(focusId);
			if (previous) previous.setAttribute("tabindex", "-1");
			focusId = toId;
			const next = keyElement(toId);
			next.setAttribute("tabindex", "0");
			next.focus();
		}
		function announce(previous, next) {
			const { labels } = view;
			if (next.deadKey !== null && next.deadKey !== previous.deadKey) return format(labels.deadKeyOpen, { key: deadKeyText(state.model.deadKeys[next.deadKey].terminator) });
			if (next.deadKey === null && previous.deadKey !== null) return labels.deadKeyClosed;
			if (next.layer === "all") return labels.deadKeyClosed;
			const layer = Object.prototype.hasOwnProperty.call(overlays(), next.layer) ? overlays()[next.layer]?.name ?? labels.layers[next.layer] ?? next.layer : labels.layers[next.layer] ?? next.layer;
			return format(labels.layerShown, { layer });
		}
		function apply(next, keepFocus) {
			const previous = state.layerState;
			if (next === previous) return false;
			if (controlled()) state.onLayerState(next);
			else {
				state.layerState = next;
				render(keepFocus);
			}
			status.textContent = announce(previous, next);
			return true;
		}
		function activate(keyId) {
			const key = view.keys.find((candidate) => candidate.id === keyId);
			if (!key || key.figure) return;
			focusId = keyId;
			let action = null;
			if (state.layerKeys !== false) {
				if (key.deadState) action = { deadKey: key.deadState };
				else if (key.modifier) action = { modifier: key.modifier };
			}
			if (action) apply(nextLayerState(state.model, state.layerState, action, overlays()), true);
			if (state.onKey) state.onKey({
				key,
				view
			});
		}
		function textName(text) {
			if (typeof state.characterName !== "function") return null;
			const parts = [];
			for (const char of Array.from(text)) {
				if (!names.has(char)) {
					const answer = state.characterName(char);
					if (answer && typeof answer.then === "function") {
						names.set(char, null);
						answer.then((name) => {
							names.set(char, name ?? null);
							if (destroyed || !shownKeyId) return;
							refreshMagnifier();
							placeMagnifier();
						});
					} else names.set(char, answer ?? null);
				}
				const name = names.get(char);
				if (!name) return null;
				parts.push(name);
			}
			return parts.join(" + ");
		}
		function refreshMagnifier() {
			const key = view.keys.find((candidate) => candidate.id === shownKeyId);
			if (!key) return hideMagnifier();
			magnifier.innerHTML = renderMagnifier(view, key, textName);
		}
		function placeMagnifier() {
			const button = keyElement(shownKeyId);
			if (!button) return;
			magnifier.style.left = "0";
			const keyBox = button.getBoundingClientRect();
			const rootBox = root.getBoundingClientRect();
			const box = magnifier.getBoundingClientRect();
			let left = keyBox.left - rootBox.left + keyBox.width / 2 - box.width / 2;
			left = Math.max(0, Math.min(left, rootBox.width - box.width));
			let top = keyBox.top - rootBox.top - box.height - MAGNIFIER_GAP;
			if (top < 0) top = keyBox.bottom - rootBox.top + MAGNIFIER_GAP;
			magnifier.style.left = `${Math.floor(left)}px`;
			magnifier.style.top = `${Math.round(top)}px`;
		}
		function showMagnifier(keyId) {
			if (state.magnifier === false) return;
			const button = keyElement(keyId);
			if (!button) return;
			if (shownKeyId && shownKeyId !== keyId) unmark();
			shownKeyId = keyId;
			button.parentElement.classList.add("keyviz-magnified");
			button.setAttribute("aria-describedby", magnifier.id);
			refreshMagnifier();
			magnifier.hidden = false;
			placeMagnifier();
		}
		function unmark() {
			const button = shownKeyId ? keyElement(shownKeyId) : null;
			if (button) {
				button.parentElement.classList.remove("keyviz-magnified");
				button.removeAttribute("aria-describedby");
			}
		}
		function hideMagnifier() {
			unmark();
			shownKeyId = null;
			magnifier.hidden = true;
		}
		function onClick(event) {
			if (dropped) {
				dropped = false;
				return;
			}
			const target = event.target.closest("[data-key-id]");
			if (target) activate(target.getAttribute("data-key-id"));
		}
		function onKeyDown(event) {
			const target = event.target.closest("[data-key-id]");
			if (!target) return;
			const keyId = target.getAttribute("data-key-id");
			if (Object.prototype.hasOwnProperty.call(ARROWS, event.key) || Object.prototype.hasOwnProperty.call(ROW_EDGES, event.key)) {
				const from = view.keys.find((key) => key.id === keyId);
				const reachable = view.keys.filter((key) => !key.figure);
				const next = Object.prototype.hasOwnProperty.call(ARROWS, event.key) ? nearestKey(reachable, from, ARROWS[event.key]) : rowEdge(reachable, from, ROW_EDGES[event.key]);
				if (next) {
					move(next.id);
					showMagnifier(next.id);
				}
				event.preventDefault();
			} else if (event.key === "Enter" || event.key === " ") {
				activate(keyId);
				event.preventDefault();
			} else if (event.key === "Escape") {
				const wasShown = shownKeyId !== null;
				hideMagnifier();
				focusId = keyId;
				if (apply(nextLayerState(state.model, state.layerState, { escape: true }, overlays()), true) || wasShown) event.preventDefault();
			}
		}
		function onPointerOver(event) {
			const target = event.target.closest?.("[data-key-id]");
			if (target) showMagnifier(target.getAttribute("data-key-id"));
		}
		function onFocusIn(event) {
			const target = event.target.closest?.("[data-key-id]");
			if (target && event.target.matches(":focus-visible")) showMagnifier(target.getAttribute("data-key-id"));
		}
		function onFocusOut(event) {
			if (!board.contains(event.relatedTarget)) hideMagnifier();
		}
		function keyAt(x, y) {
			const hit = document.elementFromPoint(x, y)?.closest?.("[data-key-id]");
			return hit && board.contains(hit) ? hit : null;
		}
		function endDrag() {
			if (!drag) return;
			root.classList.remove("keyviz-dragging");
			for (const node of board.querySelectorAll(".keyviz-drag-source, .keyviz-drop-target")) node.classList.remove("keyviz-drag-source", "keyviz-drop-target");
			drag = null;
		}
		function onPointerDown(event) {
			if (typeof state.onMove !== "function" || event.button !== 0) return;
			const target = event.target.closest?.("[data-key-id]");
			if (!target) return;
			dropped = false;
			drag = {
				from: target.getAttribute("data-key-id"),
				x: event.clientX,
				y: event.clientY,
				moving: false
			};
		}
		function onPointerMove(event) {
			if (!drag) return;
			if (!drag.moving) {
				if (Math.hypot(event.clientX - drag.x, event.clientY - drag.y) < DRAG_THRESHOLD) return;
				drag.moving = true;
				hideMagnifier();
				root.classList.add("keyviz-dragging");
				board.querySelector(`[data-key-id="${CSS.escape(drag.from)}"]`)?.classList.add("keyviz-drag-source");
			}
			for (const node of board.querySelectorAll(".keyviz-drop-target")) node.classList.remove("keyviz-drop-target");
			const over = keyAt(event.clientX, event.clientY);
			if (over && over.getAttribute("data-key-id") !== drag.from) over.classList.add("keyviz-drop-target");
			event.preventDefault();
		}
		function onPointerUp(event) {
			if (!drag) return;
			const { from, moving } = drag;
			endDrag();
			if (!moving) return;
			dropped = true;
			const to = keyAt(event.clientX, event.clientY)?.getAttribute("data-key-id");
			if (to && to !== from) state.onMove({
				from,
				to,
				copy: event.ctrlKey || event.altKey
			});
		}
		function onLayerSelect() {
			apply(nextLayerState(state.model, state.layerState, { select: parseLayerStateId(layerControl.select.value) }, overlays()), false);
		}
		function onGeometrySelect() {
			const geometryId = geometryControl.select.value;
			if (typeof state.onGeometry === "function") state.onGeometry(geometryId);
			else {
				state.geometry = getGeometry(geometryId);
				render(false);
			}
		}
		function onLegendToggle(event) {
			if (!event.target.matches(".keyviz-key-legend") || typeof sessionStorage === "undefined") return;
			sessionStorage.setItem(LEGEND_OPEN_KEY, String(event.target.open));
		}
		function onDeadClose() {
			apply(nextLayerState(state.model, state.layerState, { escape: true }, overlays()), false);
			if (focusId) keyElement(focusId)?.focus();
		}
		const exportSvg = () => boardSvgText(board.querySelector("svg.keyviz"), { background: getComputedStyle(board).backgroundColor });
		const onExportSvg = () => download(new Blob([exportSvg()], { type: "image/svg+xml" }), `${fileStem(view.name)}.svg`);
		const onExportPng = () => boardPngBlob(exportSvg()).then((blob) => download(blob, `${fileStem(view.name)}.png`));
		const listeners = [
			[
				board,
				"click",
				onClick
			],
			[
				board,
				"keydown",
				onKeyDown
			],
			[
				board,
				"pointerover",
				onPointerOver
			],
			[
				board,
				"focusin",
				onFocusIn
			],
			[
				board,
				"focusout",
				onFocusOut
			],
			[
				root,
				"pointerleave",
				hideMagnifier
			],
			[
				board,
				"pointerdown",
				onPointerDown
			],
			[
				document,
				"pointermove",
				onPointerMove
			],
			[
				document,
				"pointerup",
				onPointerUp
			],
			[
				document,
				"pointercancel",
				endDrag
			],
			[
				layerControl.select,
				"change",
				onLayerSelect
			],
			[
				geometryControl.select,
				"change",
				onGeometrySelect
			],
			[
				deadClose,
				"click",
				onDeadClose
			],
			[
				legend,
				"toggle",
				onLegendToggle,
				true
			],
			[
				exportSvgButton,
				"click",
				onExportSvg
			],
			[
				exportPngButton,
				"click",
				onExportPng
			]
		];
		for (const [target, type, listener, capture] of listeners) target.addEventListener(type, listener, capture === true);
		render(false);
		const remeasure = () => {
			ink.forget();
			render(board.contains(document.activeElement));
		};
		const press = pressGuard(board);
		const onFonts = () => press.run(remeasure);
		document.fonts?.addEventListener("loadingdone", onFonts);
		return {
			update(change) {
				if (destroyed) throw new Error("keyviz: update after destroy");
				state = {
					...state,
					...change,
					options: {
						...state.options,
						...change.options ?? {}
					}
				};
				if (change.focusKey !== void 0) focusId = change.focusKey;
				render(board.contains(document.activeElement));
			},
			element: root,
			view() {
				return view;
			},
			layerState() {
				return state.layerState;
			},
			exportSvg,
			exportPng() {
				return boardPngBlob(exportSvg());
			},
			destroy() {
				if (destroyed) throw new Error("keyviz: destroyed twice");
				destroyed = true;
				document.fonts?.removeEventListener("loadingdone", onFonts);
				press.stop();
				for (const [target, type, listener, capture] of listeners) target.removeEventListener(type, listener, capture === true);
				alterations.disconnect();
				root.remove();
				MOUNTED.delete(container);
			}
		};
	}
	exports.CANONICAL_SCHEMA = CANONICAL_SCHEMA;
	exports.CLASSIC_TYPE_SCALE = CLASSIC_TYPE_SCALE;
	exports.CONVENTIONS = CONVENTIONS;
	exports.DEFAULT_LABELS = DEFAULT_LABELS;
	exports.DRAWING = DRAWING;
	exports.FINGERS = FINGERS;
	exports.FUNCTION_CODES = FUNCTION_CODES;
	exports.GEOMETRIES = GEOMETRIES;
	exports.HANDS = HANDS;
	exports.INITIAL_LAYER_STATE = INITIAL_LAYER_STATE;
	exports.KeylayoutError = KeylayoutError;
	exports.LAYOUT_CODES = LAYOUT_CODES;
	exports.LEGENDS = LEGENDS;
	exports.LEGEND_IDS = LEGEND_IDS;
	exports.LOOKS = LOOKS;
	exports.MODIFIERS = MODIFIERS;
	exports.MODIFIER_COMBINATIONS = MODIFIER_COMBINATIONS;
	exports.MODIFIER_LEGENDS = MODIFIER_LEGENDS;
	exports.SLOTS = SLOTS;
	exports.TYPE_SCALE = TYPE_SCALE;
	exports.boardPngBlob = boardPngBlob;
	exports.boardSvgText = boardSvgText;
	exports.buildLayoutModel = buildLayoutModel;
	exports.buildViewModel = buildViewModel;
	exports.checkLook = checkLook;
	exports.codePoints = codePoints;
	exports.deadKeyText = deadKeyText;
	exports.deadPanelText = deadPanelText;
	exports.fileStem = fileStem;
	exports.fitLegend = fitLegend;
	exports.format = format;
	exports.geometryBounds = geometryBounds;
	exports.geometryProblems = geometryProblems;
	exports.getGeometry = getGeometry;
	exports.hasFunctionRow = hasFunctionRow;
	exports.lPath = lPath;
	exports.layerModifiers = layerModifiers;
	exports.layerStateAvailable = layerStateAvailable;
	exports.layerStateChoices = layerStateChoices;
	exports.layerStateId = layerStateId;
	exports.layerStateOptions = layerStateOptions;
	exports.legend = legend;
	exports.mergeLabels = mergeLabels;
	exports.mountKeyviz = mountKeyviz;
	exports.nearestKey = nearestKey;
	exports.nextLayerState = nextLayerState;
	exports.parseKeylayout = parseKeylayout;
	exports.parseLayerStateId = parseLayerStateId;
	exports.platformGeometry = platformGeometry;
	exports.readKeylayout = readKeylayout;
	exports.renderActionLegend = renderActionLegend;
	exports.renderKeyLegend = renderKeyLegend;
	exports.renderMagnifier = renderMagnifier;
	exports.renderSvg = renderSvg;
	exports.renderTable = renderTable;
	exports.rowEdge = rowEdge;
	exports.selectIndex = selectIndex;
	exports.textEms = textEms;
	exports.validateGeometry = validateGeometry;
	exports.visibleText = visibleText;
	return exports;
})({});
