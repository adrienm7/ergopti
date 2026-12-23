// _shared/ui/_generated/keyviz_drawing.js

// ==========================================
// AUTO-GENERATED — do not edit manually
// Source: packages/layout/keyviz/src/common/drawing.js (@ergopti/keyviz)
// Run: npm run gen
// ==========================================

// @ergopti/keyviz as one classic script defining KEYVIZ, for the pages
// an app host inlines without a base URL.
// eslint-disable-next-line no-unused-vars
var KEYVIZ = (function(exports) {
	Object.defineProperty(exports, Symbol.toStringTag, { value: "Module" });
	// packages/layout/keyviz/src/common/legends.js
	/**
	* ==============================================================================
	* MODULE: Functional Legends
	* DESCRIPTION:
	* The legends of keys that type no character (modifiers, editing and
	* navigation keys), by id. Geometries and customizations name a legend by its
	* id; only this table spells its symbol, and its accessible name comes from
	* the labels a caller passes (English by default).
	*
	* FEATURES & RATIONALE:
	* 1. One table: a geometry never spells a symbol, so the gate that refuses
	*    hand-typed characters in keyboard data has a single admitted place.
	* 2. Names are labels, overridable as a whole or one by one, so a French page
	*    or a localized WebView passes its own words.
	* 3. The classic look prints a few legends as words, as Ergopti's first site
	*    drew them (Win, Option, a padlock): a `classic` spelling beside the symbol.
	* ==============================================================================
	*/
	/** Symbol and default English name of each functional legend. */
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
	/** Every legend id. */
	const LEGEND_IDS = Object.freeze(Object.keys(LEGENDS));
	/**
	* The looks a board is drawn in: `contrast`, the default (7:1 legends on
	* light or dark keys), and `classic`, the translucent finger colours, light
	* type and black function keys of Ergopti's first site.
	*/
	const LOOKS = Object.freeze(["contrast", "classic"]);
	/**
	* Throws unless a look is one of LOOKS.
	* @param {string} look - The look asked for.
	* @returns {string} The same look.
	* @throws {Error} On an unknown look.
	*/
	function checkLook(look) {
		if (!LOOKS.includes(look)) throw new Error(`keyviz: unknown look « ${look} »`);
		return look;
	}
	/**
	* The symbol and name of a legend.
	* @param {string} id - A LEGENDS id.
	* @param {Object<string,string>} [names] - Accessible names by id, overriding English.
	* @param {string} [look] - One of LOOKS; the classic look prints a legend's classic spelling.
	* @returns {{symbol: string, name: string}}
	* @throws {Error} On an unknown id or look.
	*/
	function legend(id, names = {}, look = LOOKS[0]) {
		if (!Object.prototype.hasOwnProperty.call(LEGENDS, id)) throw new Error(`keyviz: unknown legend « ${id} »`);
		const { symbol, classic, name } = LEGENDS[id];
		return {
			symbol: checkLook(look) === "classic" && classic !== void 0 ? classic : symbol,
			name: names[id] ?? name
		};
	}
	/**
	* A functional legend's symbol and name; a list of ids is a chord, its symbols
	* and names one after another, which stands for no single modifier.
	* @param {string|string[]} id - A LEGENDS id, or the ids of a chord.
	* @param {{legends: Object<string,string>}} labels - The caller's words.
	* @param {string} look - One of LOOKS.
	* @returns {{text: string, name: string, legend: string|null}} What a key shows and says.
	* @throws {Error} On an unknown id or look, or an empty chord.
	*/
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
	// packages/layout/keyviz/src/common/keycodes.js
	/**
	* ==============================================================================
	* MODULE: macOS Key Codes
	* DESCRIPTION:
	* The macOS virtual key code a .keylayout uses for each character key, named
	* by its W3C KeyboardEvent.code (the position id every geometry uses).
	*
	* FEATURES & RATIONALE:
	* 1. Apple ISO and ANSI boards number the key left of 1 and the ISO key left
	*    of Z the other way round, so those two depend on the file's convention:
	*    `ansi` follows Apple's kVK names (50 is left of 1), `iso` the reverse.
	* 2. JIS and ABNT keys (Yen, Ro, the keypad comma) keep Apple's kVK_JIS_*
	*    codes; the Space bar is listed since layouts type on it.
	* ==============================================================================
	*/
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
	Object.freeze(Object.keys(SWAPPED));
	/** Every W3C code a .keylayout can type on. */
	const LAYOUT_CODES = Object.freeze(FIXED.map(([code]) => code).concat(SWAPPED.ansi.map(([code]) => code)));
	// packages/layout/keyviz/src/common/geometry.js
	/**
	* ==============================================================================
	* MODULE: Geometry Schema
	* DESCRIPTION:
	* A geometry is pure data: where each physical key sits, its size, shape and
	* rotation, in key units (u), with the W3C code it sends, the hand and finger
	* that strike it and, for a key that types no character, a functional legend
	* id. It carries no character of any layout: the layout model fills the keys.
	*
	* FEATURES & RATIONALE:
	* 1. A closed schema: validateGeometry refuses an unknown field, so a geometry
	*    cannot smuggle a label in; text lives in the layout and in legends.js.
	* 2. The ISO Enter is one L-shaped outline: `bottom` gives the lower row's x
	*    and width, and keyOutline draws it as one closed path (every Lab board,
	*    the layout editor's included, draws it here).
	* 3. Keys of one geometry never overlap and never share an id or a code;
	*    rotated keys (thumb clusters) are exempt from the overlap check.
	* ==============================================================================
	*/
	/** Codes of keys that type no character, which a geometry may also name. */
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
	const KEY_FIELDS = /* @__PURE__ */ new Set([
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
	const GEOMETRY_FIELDS = /* @__PURE__ */ new Set([
		"id",
		"name",
		"family",
		"keys"
	]);
	const FAMILIES = /* @__PURE__ */ new Set([
		"row_staggered",
		"ortholinear",
		"columnar",
		"split_columnar"
	]);
	const KNOWN_CODES = /* @__PURE__ */ new Set([...LAYOUT_CODES, ...FUNCTION_CODES]);
	const EPSILON = 1e-6;
	const isNumber = (value) => typeof value === "number" && Number.isFinite(value);
	/** The rectangles a non-rotated key covers: one, or two for the L. */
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
	/** Whether two rectangles share more than an edge. */
	function overlap(a, b) {
		return a.x + a.w > b.x + EPSILON && b.x + b.w > a.x + EPSILON && a.y + a.h > b.y + EPSILON && b.y + b.h > a.y + EPSILON;
	}
	/**
	* The problems of a geometry, empty when it is valid.
	* @param {object} geometry - The data.
	* @returns {string[]} One message per problem.
	*/
	function geometryProblems(geometry) {
		const problems = [];
		if (!geometry || typeof geometry !== "object") return ["geometry is not an object"];
		for (const field of Object.keys(geometry)) if (!GEOMETRY_FIELDS.has(field)) problems.push(`unknown geometry field « ${field} »`);
		if (typeof geometry.id !== "string" || !/^[a-z][a-z0-9_]*$/.test(geometry.id)) problems.push("geometry id must match ^[a-z][a-z0-9_]*$");
		if (typeof geometry.name !== "string" || geometry.name === "") problems.push("geometry has no name");
		if (!FAMILIES.has(geometry.family)) problems.push(`unknown family « ${geometry.family} »`);
		if (!Array.isArray(geometry.keys) || geometry.keys.length === 0) return problems.concat("geometry has no keys");
		const ids = /* @__PURE__ */ new Set();
		const codes = /* @__PURE__ */ new Set();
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
	/**
	* Throws unless a geometry is valid.
	* @param {object} geometry - The data.
	* @returns {object} The same geometry.
	* @throws {Error} Listing every problem.
	*/
	function validateGeometry(geometry) {
		const problems = geometryProblems(geometry);
		if (problems.length) throw new Error(`keyviz: invalid geometry ${geometry && geometry.id}: ${problems.join("; ")}`);
		return geometry;
	}
	/** A corner of a key, rotated about its centre of rotation. */
	function rotatePoint(x, y, key) {
		if (!key.r) return [x, y];
		const angle = key.r * Math.PI / 180;
		const dx = x - key.rx;
		const dy = y - key.ry;
		return [key.rx + dx * Math.cos(angle) - dy * Math.sin(angle), key.ry + dx * Math.sin(angle) + dy * Math.cos(angle)];
	}
	/**
	* The box every key of a geometry fits in, rotations included.
	* @param {object} geometry - A valid geometry.
	* @returns {{minX: number, minY: number, width: number, height: number}} In key units.
	*/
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
	/**
	* The L-shaped outline of a two-row key as one closed SVG path, its box from
	* (0, 0) to its drawn width and height (both less the gap).
	* @param {{x: number, w: number, h: number, bottom: {x: number, w: number}}} key - In key units.
	* @param {{gap: number, radius: number}} drawing - Gap between keys and corner radius, in key units.
	* @returns {{d: string, width: number, height: number, notchX: number, notchY: number}}
	* @throws {Error} On a key that is not such an L.
	*/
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
	// packages/layout/keyviz/src/common/text.js
	/**
	* ==============================================================================
	* MODULE: Legend Text
	* DESCRIPTION:
	* Turns what a key types into the text its legend shows: a visible stand-in
	* for spaces and control characters, and a dead key as its bare accent.
	*
	* FEATURES & RATIONALE:
	* 1. A dead key reads as its spacing accent (« ^ », « ¨ »), centred like any
	*    character, never as a combining mark on a dotted circle, which sits off
	*    centre and reads as a broken glyph.
	* 2. A lone combining mark typed as text keeps a dotted circle: it is a
	*    character the key types, not an accent to come.
	* 3. Spaces are told apart: the space, the no-break and the narrow no-break
	*    space each have their own stand-in.
	* ==============================================================================
	*/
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
	/** The stand-in of a no-break space typed beside a character. */
	const NO_BREAK_MARK = STAND_INS[160];
	/** The stand-in of a narrow no-break space typed beside a character. */
	const NARROW_NO_BREAK_MARK = STAND_INS[8239];
	const isCombining = (code) => code >= 768 && code <= 879;
	/**
	* The visible form of a text a key types.
	* @param {string} text - The characters.
	* @returns {string} The text with stand-ins for spaces, controls and lone marks.
	*/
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
	/**
	* The bare accent a dead key shows.
	* @param {string} terminator - What the dead key types alone.
	* @returns {string} The spacing accent, or the terminator itself when it is no accent.
	*/
	function deadKeyText(terminator) {
		const out = Array.from(String(terminator)).filter((char) => char !== DOTTED_CIRCLE).map((char) => {
			const code = char.codePointAt(0);
			if (isCombining(code)) return SPACING_ACCENTS[code] || DOTTED_CIRCLE + char;
			if (code < 32) return String.fromCodePoint(9216 + code);
			return char;
		}).join("").trim();
		return out === "" ? DOTTED_CIRCLE : out;
	}
	/** Escapes text for an XML attribute or element. */
	function escapeXml(text) {
		return String(text).replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;").replaceAll("\"", "&quot;");
	}
	// packages/layout/keyviz/src/common/action_legend.js
	/**
	* ==============================================================================
	* MODULE: Action Legend
	* DESCRIPTION:
	* What a key that runs an action shows (keys[id].action): a sign over one or
	* two lines of words, and the character the key usually types in its corner.
	* Words wrap at a size a reader can read; they are never squeezed.
	*
	* FEATURES & RATIONALE:
	* 1. A word breaks at its soft hyphens (U+00AD), which the page's translations
	*    place, and shows a hyphen there; Chinese and Japanese break anywhere.
	* 2. Words that do not fit at the smallest size end with an ellipsis: the
	*    key's name, tooltip and magnifier keep the whole text.
	* 3. What a key does while held is a filled band at its bottom, so the short and
	*    the long press read apart without colour. The short one keeps one line.
	* 4. A key less than a unit high shows its sign alone, or one line of words.
	* ==============================================================================
	*/
	const SOFT_HYPHEN = "­";
	const ELLIPSIS = "…";
	const SHORT_KEY = .7;
	/**
	* Sizes and places, in key units from the key's top left corner. The words'
	* lines are centred in the space the sign leaves above them.
	*/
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
		padding: .05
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
	/**
	* The width of words in ems, a letter's accents left out.
	* @param {string} text
	* @returns {number}
	*/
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
	/**
	* The action legend's text without its break points.
	* @param {string} words
	* @returns {string}
	*/
	function wholeWords(words) {
		return words.replaceAll(SOFT_HYPHEN, "");
	}
	/** Whether a text, without its break points, fits a width in ems. */
	const fits = (text, room) => wordEms(wholeWords(text)) <= room;
	/** The places a word may break: at a hyphen, seen or soft, and between ideographs, which take no hyphen. */
	function breaks(word) {
		const chars = Array.from(word);
		return chars.flatMap((char, index) => {
			if (index === 0) return [];
			const [start, rest] = [chars.slice(0, index).join(""), chars.slice(index).join("")];
			if (char === SOFT_HYPHEN) return [[`${wholeWords(start)}-`, rest.slice(1)]];
			if (chars[index - 1] === "-") return [[start, rest]];
			return IDEOGRAPH.test(char) && IDEOGRAPH.test(chars[index - 1]) ? [[start, rest]] : [];
		});
	}
	/** The longest start of a word that fits, with its hyphen, and what follows; null when none does. */
	function breakWord(word, room) {
		return breaks(word).reverse().find(([start]) => wordEms(start) <= room) || null;
	}
	/**
	* The words on lines of a width, in ems.
	* @returns {string[]|null} The lines, null when a part that cannot break is too wide.
	*/
	function wrap(words, room) {
		const lines = [];
		let line = "";
		const queue = words.split(/\s+/).filter(Boolean);
		while (queue.length) {
			const word = queue.shift();
			const joined = line ? `${line} ${word}` : word;
			if (fits(joined, room)) {
				line = joined;
				continue;
			}
			if (line && fits(word, room)) {
				lines.push(line);
				line = word;
				continue;
			}
			const broken = breakWord(joined, room);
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
	/** A line cut with an ellipsis, so that it fits a width in ems. */
	function cut(text, room) {
		const chars = Array.from(text);
		while (chars.length > 1 && wordEms(chars.join("").trimEnd() + ELLIPSIS) > room) chars.pop();
		return chars.join("").trimEnd() + ELLIPSIS;
	}
	/**
	* The words' lines and size, in key units: the largest size they fit at, else
	* the smallest with an ellipsis.
	* @param {string} words - May hold soft hyphens.
	* @param {number} room - The width, in key units.
	* @param {number} most - How many lines fit.
	* @returns {{size: number, lines: string[]}}
	*/
	function fitWords(words, room, most) {
		const steps = Math.round((ACTION.word - ACTION.wordMinimum) / ACTION.wordShrink);
		for (let step = 0; step <= steps; step++) {
			const size = ACTION.word - step * ACTION.wordShrink;
			const lines = wrap(words, room / size);
			if (lines && lines.length <= most) return {
				size,
				lines
			};
		}
		const size = ACTION.wordMinimum;
		const ems = room / size;
		const lines = [];
		let rest = wholeWords(words).split(/\s+/).filter(Boolean);
		while (rest.length && lines.length < most) {
			const last = lines.length === most - 1;
			let count = rest.length;
			while (count > 1 && wordEms(rest.slice(0, count).join(" ")) > ems) count--;
			const text = rest.slice(0, count).join(" ");
			const whole = wordEms(text) <= ems;
			if (last && (count < rest.length || !whole)) lines.push(cut(rest.join(" "), ems));
			else lines.push(whole ? text : cut(text, ems));
			rest = rest.slice(count);
		}
		return {
			size,
			lines
		};
	}
	/** The sign, centred between the corner and its mirror. */
	function signText({ sign, corner, held }, { box, short, room, words }, measure) {
		if (!sign) return [];
		const signRoom = corner && !short ? room - 2 * ACTION.cornerRoom : room;
		const size = Math.min(ACTION.sign, Math.max(signRoom, 0) / Math.max(measure(sign), wordEms(sign)));
		const alone = short ? box.h / 2 : ACTION.signAloneY;
		return [{
			part: "sign",
			text: sign,
			x: box.w / 2,
			y: held && !short ? ACTION.signBandY : words ? ACTION.signY : alone,
			size: Math.max(ACTION.signMinimum, size)
		}];
	}
	/** One line of words at a height. */
	function oneLine(part, words, box, room, y) {
		const { size, lines } = fitWords(words, room, 1);
		return [{
			part,
			text: lines[0],
			x: box.w / 2,
			y,
			size
		}];
	}
	/** The words' lines, centred in the space the sign leaves. */
	function wordTexts({ sign, held }, { box, short, room, words }) {
		if (!words) return [];
		if (held && !short) return oneLine("words", words, box, room, sign ? ACTION.wordsBandY : ACTION.wordsBandAloneY);
		const [most, centre] = sign ? [ACTION.lines, ACTION.wordsY] : [ACTION.linesAlone, ACTION.wordsAloneY];
		const { size, lines } = fitWords(words, room, short ? 1 : most);
		const middle = short ? box.h / 2 : centre;
		return lines.map((text, index) => ({
			part: "words",
			text,
			x: box.w / 2,
			y: middle + (index - (lines.length - 1) / 2) * size * ACTION.lineHeight,
			size
		}));
	}
	/** The band that says what the key does while held, and its words. */
	function bandOf(held, box, unit, lower) {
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
			texts: oneLine("held", held, box, width - ACTION.bandInset, y + ACTION.bandHeight / 2)
		};
	}
	/**
	* The SVG texts of an action legend.
	* @param {{sign: string, words: string, corner: string, held: string}} action
	* @param {{w: number, h: number, r?: number}} box - The key's drawn size, in
	*   key units (its first row, for an ISO Enter), and its rotation.
	* @param {number} unit - Pixels per key unit.
	* @param {function(string): number} measure - A sign's width in ems.
	* @returns {string} The markup.
	*/
	function renderActionLegend(action, box, unit, measure) {
		const short = box.h < SHORT_KEY;
		const place = {
			box,
			short,
			room: box.w - 2 * ACTION.padding,
			words: short && action.sign ? "" : action.words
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
		const band = action.held && !short ? bandOf(action.held, box, unit, lower) : null;
		if (band) texts.push(...band.texts);
		const markup = texts.map(({ part, text, x, y, size }) => `<text class="keyviz-legend keyviz-kind-action keyviz-action-${part}" x="${n$1(x * unit)}" y="${n$1(y * unit)}" font-size="${n$1(size * unit)}" text-anchor="middle" dominant-baseline="central">${escapeXml(text)}</text>`);
		return `<g class="keyviz-action"${box.r ? ` transform="rotate(${n$1(-box.r)} ${n$1(box.w / 2 * unit)} ${n$1(box.h / 2 * unit)})"` : ""}>${band ? band.rect : ""}${markup.join("")}</g>`;
	}
	Object.freeze([
		"caps",
		"shift",
		"option",
		"command",
		"layer"
	]);
	/** The modifier each functional legend id latches. */
	const MODIFIER_LEGENDS = Object.freeze({
		caps_lock: "caps",
		shift: "shift",
		alt_graph: "option",
		option: "option",
		command: "command",
		control: "command",
		layer: "layer"
	});
	Object.freeze({
		layer: "all",
		deadKey: null
	});
	const COMBINING = Object.freeze([
		"caps",
		"shift",
		"option"
	]);
	const VIEWS = Object.freeze(["all", "base"]);
	/**
	* The modifiers latched in a layer.
	* @param {string} layer - A layer of a layer state.
	* @returns {string[]} MODIFIERS members.
	*/
	function layerModifiers(layer) {
		if (VIEWS.includes(layer)) return [];
		if (layer === "command" || layer === "layer") return [layer];
		return layer.split("_").filter((part) => COMBINING.includes(part));
	}
	// packages/layout/keyviz/src/common/view_model.js
	/**
	* ==============================================================================
	* MODULE: View Model
	* DESCRIPTION:
	* The step between parsing and rendering: buildViewModel(model, geometry,
	* options) says, for every key of a geometry, which legends it shows, how it
	* is named for assistive technology and how it is styled. Site-specific
	* tweaks live in its options and in its `customize` hook, never in the
	* parser, the geometry or the renderer.
	*
	* FEATURES & RATIONALE:
	* 1. Slots: a key shows up to four layers (base bottom left, Shift top left,
	*    AltGr bottom right, Shift+AltGr top right) or a single layer, centred.
	* 2. Dead keys: with `deadKey` set to a state, every key shows what it gives
	*    after that dead key, from the layout's own rules; dead keys are marked
	*    and say so in their name, and the key that starts the shown one has a
	*    class of its own (keyviz-dead-open).
	* 3. Customization without characters: `remap` makes a key show another
	*    physical key's outputs (or one layer of it), `keys` sets functional
	*    legends, tap-hold pairs, classes or hides a key, and `overlay` replaces
	*    the legends with another layer's labels (a navigation layer), all given
	*    by code and id; the labels come from the caller.
	* ==============================================================================
	*/
	/** The four slots of a key, in reading order of their legends. */
	const SLOTS = Object.freeze([
		"base",
		"shift",
		"option",
		"shift_option"
	]);
	/** English labels; a caller passes its own words for any of them. */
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
	/** Merges caller labels over the defaults, one level deep. */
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
	/** Replaces {name} placeholders. */
	function format(template, values) {
		return template.replace(/\{(\w+)\}/g, (all, name) => name in values ? values[name] : all);
	}
	/** The legend of one model cell, or null for a key that types nothing there. */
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
	/** Which layer feeds each slot, read from the model's combinations. */
	function slotLayers(model, options) {
		if (options.single) return [{
			slot: "single",
			layer: model.combinations[options.single] ?? options.single
		}];
		const seen = /* @__PURE__ */ new Set();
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
	/**
	* Builds the view model of a layout on a geometry.
	* @param {object} model - From parseKeylayout.
	* @param {object} geometry - A valid geometry.
	* @param {object} [options]
	* @param {string[]} [options.slots] - Combination ids shown, at most the four SLOTS.
	* @param {string} [options.single] - One combination id shown alone, centred.
	* @param {string|null} [options.deadKey] - A dead-key state to show the outputs of.
	* @param {Object<string,string|{code: string, layer?: string}|null>} [options.remap] -
	*   Key id to the code whose outputs it shows (with `layer`, that layer only, as
	*   its base); null shows no output there.
	* @param {Object<string,object>} [options.keys] - Key id to {legend, caption, action, tap,
	*   hold, classes, hidden, style, name, description, pressed, badge, tooltip, figure}; `tap` and `hold` are
	*   legend ids, or a list of them for a chord (Command and Shift held together); a caption is a free
	*   text such as the layout's name, as large as fits, or with `captionSize: 'word'` the
	*   size of the modifiers' names; `action` is what the key runs, {sign, words, name, corner, held}: a
	*   sign over short words (soft hyphens say where one breaks), its whole name when they
	*   shorten it, the key's usual character in its corner and what it does while held on a
	*   filled band; `style` gives the key's group CSS custom properties (`--name` to a string
	*   or number: a heat value the page's stylesheet turns into a colour); `name` and
	*   `description` replace the key's accessible name and description (what the key means on
	*   the page, such as its value on a heat map); `pressed` makes the key a toggle button
	*   pressed or not (a key the page selects); `badge` is a short mark drawn in the key's top left corner (the
	*   order a key is typed in), hidden from assistive technology: the page says it;
	*   `figure` draws the key as an image and not as a control, out of the board's
	*   arrow path: a key too small to aim at that does nothing on the page;
	*   `tooltip` is the text a pointer hovering the key shows (its button's SVG title).
	* @param {boolean} [options.keycap] - Print keys as keycaps do: a letter whose
	*   Shift output is its capital shows the capital alone.
	* @param {string[]} [options.hands] - Only the keys of these hands (and keys
	*   no hand owns) are drawn.
	* @param {string[]} [options.only] - Only these keys (geometry ids) are drawn.
	* @param {{name: string, keys: Object<string,{symbol: string, name: string}>}|null} [options.overlay] -
	*   Labels by code that replace the character legends.
	* @param {string} [options.name] - The layout's display name.
	* @param {object} [options.labels] - Words, see DEFAULT_LABELS.
	* @param {string} [options.look] - One of LOOKS (`contrast` by default); the classic
	*   look prints the classic spelling of a few functional legends.
	* @param {Function} [options.customize] - (view, {model, geometry, options}) → view.
	* @returns {object} {name, geometry: {id, name, minX, minY, width, height}, slots,
	*   deadKey, keys: [{id, code, source, x, y, w, h, bottom, r, rx, ry, hand,
	*   finger, legends, deadState, name, description, classes}]}.
	* @throws {Error} On an invalid geometry, an unknown dead-key state or a
	*   customization naming a key the geometry does not have.
	*/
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
			const normal = source !== void 0 ? model.keys[source] : void 0;
			const opensActive = deadKey !== null && normal && Object.values(normal).some((cell) => cell.state === deadKey);
			const row = source !== void 0 ? opensActive ? normal : cells[source] : void 0;
			if (opensActive) view.classes.push("keyviz-dead-open");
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
	/** The one legend of a key that runs an action. */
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
	/**
	* Refuses an action keyviz could not draw or say.
	* @param {string} where - The field, for the message.
	* @param {object} action
	* @throws {Error} On an unknown or empty text, or an action with nothing to say.
	*/
	function checkAction(where, action) {
		if (!action || typeof action !== "object") throw new Error(`${where} must be an object`);
		for (const [field, text] of Object.entries(action)) if (!ACTION_FIELDS.includes(field) || typeof text !== "string" || text === "") throw new Error(`${where}.${field} must be one of its non-empty texts`);
		if (!action.words && !action.name) throw new Error(`${where} needs words or a name`);
		if (!action.words && !action.sign) throw new Error(`${where} needs words or a sign`);
	}
	/**
	* Refuses a key customization keyviz would draw wrong: a style that is not a
	* map of CSS custom properties to plain values, a name or description that is
	* not a text, a pressed state that is not a boolean.
	* @param {string} id - The key id.
	* @param {object} custom - Its customization.
	* @throws {Error} On the first invalid field.
	*/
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
	/**
	* The legends a keycap prints: a letter whose Shift output is its capital shows
	* the capital alone, centred; any other key keeps its slots.
	*/
	function keycap(legends) {
		const base = legends.find((entry) => entry.slot === "base");
		const shift = legends.find((entry) => entry.slot === "shift");
		if (!base || !shift || base.kind !== "text" || shift.kind !== "text") return legends;
		if (!(Array.from(base.value).length === 1 && /\p{L}/u.test(base.value)) || base.value.toLocaleUpperCase() !== shift.value || base.value === shift.value) return legends;
		const others = legends.filter((entry) => entry !== base && entry !== shift);
		return others.length ? [shift, ...others] : [{
			...shift,
			slot: "single"
		}];
	}
	/**
	* One legend for two slots that type the same: a Shift output equal to the
	* base output (a digit on both levels) is drawn once, filling the left
	* column, and likewise Shift AltGr equal to AltGr on the right; a key left
	* with that one legend shows it centred, as a keycap does.
	*/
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
	/**
	* The accessible name of a key: each legend with its layer, dead keys said.
	* A key that only shows symbols (« $ », « & ») is named « Key $ »: a glyph
	* alone is skipped or mispronounced by some readers.
	*/
	function keyName(view, labels) {
		if (view.legends.length === 0) return `${labels.key} ${labels.empty}`;
		const name = legendNames(view, labels);
		return SAYABLE.test(name) ? name : `${labels.key} ${name}`;
	}
	/** Each legend said with its layer, joined. */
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
	/**
	* ==============================================================================
	* MODULE: Renderers
	* DESCRIPTION:
	* Writes a view model as markup: renderSvg draws the keyboard, renderTable
	* gives the same data as a table. Both return strings, so they run in Node
	* (tests, server-side rendering) and in a browser alike.
	*
	* FEATURES & RATIONALE:
	* 1. SVG in key units scaled by `unit`: crisp at any size. Each key is a
	*    group holding a role="button" cap with an accessible name, and its
	*    legends; the board has one tab stop (roving tabindex, mount.js moves it).
	* 2. Legends sit where keycaps print them: base bottom left, Shift top left,
	*    AltGr bottom right, Shift+AltGr top right; a single legend is centred.
	*    Each key is a cap, a shadow and a top surface, and every legend has a
	*    size from one type scale in key units, shrunk to the room it has so it
	*    never overflows; legends of a rotated key stay upright.
	* 3. Styling is classes only (finger, hand, kind of legend, dead key), so the
	*    page's theme and keyviz.css decide colours and contrast.
	* 4. The classic look (LOOKS) draws keys as Ergopti's first site did: one
	*    large character centred on the key, a different Shift output stacked
	*    over it, the old type sizes and a deeper key edge; layers other than
	*    base and Shift go small in its corners.
	* ==============================================================================
	*/
	/** Drawing constants, in key units unless named otherwise. */
	const DRAWING = Object.freeze({
		unit: 60,
		gap: .1,
		radius: .12,
		margin: .08
	});
	/**
	* The type scale, in key units: the font size of each kind of legend before
	* it shrinks to fit. Characters alone on a key are the largest, the four
	* slots of a key share one size, words (modifiers, captions) are smaller.
	*/
	const TYPE_SCALE = Object.freeze({
		single: .44,
		merged: .38,
		slot: .34,
		word: .22,
		tapHold: .2,
		minimum: .17
	});
	/**
	* The classic look's type scale, in key units: Ergopti's first site set a
	* key's character at 0.4 of a key, its words (Ctrl, Win, Alt) at 0.3 and the
	* space bar's caption and AltGr at 0.28, a stacked pair at 0.28; layers
	* other than base and Shift sit small in the corners.
	*/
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
	const UPPER_SLOTS = /* @__PURE__ */ new Set([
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
	/** The width of a text in ems, from the kind of each character. */
	function textEms(text) {
		let ems = 0;
		for (const char of Array.from(text)) {
			const code = char.codePointAt(0);
			if (code >= 768 && code <= 879) continue;
			if (code >= 4352 && /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]/u.test(char)) ems += 1;
			else if (/[\p{Lu}MW@%]/u.test(char)) ems += .72;
			else if (/[\p{Ll}\p{N}]/u.test(char)) ems += .56;
			else ems += .7;
		}
		return Math.max(ems, .5);
	}
	const FUNCTION_NAME = /^\p{L}[\p{L}\p{N}]+$/u;
	const functionText = (entry) => entry.kind === "function" ? entry.text : "";
	/** The scale step of a legend. */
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
	/**
	* The font size of a legend, shrunk until it fits the room it has, and the
	* forced length when even the smallest size would overflow. The scale is
	* TYPE_SCALE, or CLASSIC_TYPE_SCALE for the classic look.
	* @returns {{size: number, length: number|null, step: string}} Sizes in pixels.
	*/
	function fitLegend(entry, room, unit, scale = TYPE_SCALE) {
		const step = scaleStep(entry, scale);
		const wanted = (scale.legends?.[entry.legend] ?? scale[step]) * unit;
		const minimum = scale.minimum * unit;
		const ems = textEms(entry.text);
		const size = Math.max(minimum, Math.min(wanted, room / ems));
		return {
			size,
			length: ems * size > room ? room : null,
			step
		};
	}
	/** A legend's text, its space stand-ins in their own fainter spans. */
	function legendContent(text) {
		const chars = Array.from(text);
		if (chars.length < 2) return escapeXml(text);
		return chars.map((char) => char === NO_BREAK_MARK ? `<tspan class="keyviz-mark">${escapeXml(char)}</tspan>` : escapeXml(char)).join("");
	}
	/**
	* The legends of a key as the look places them. The classic look centres the
	* character of the key's first layer, as a keycap prints it; a Shift output
	* that is not simply its capital stacks above it, as the first site printed
	* its punctuation (« : » over « . »), the no-break space it may type unmarked;
	* a Shift output that is the same character once that space is left out
	* leaves the base alone. Other layers go to the corners, small. Any other
	* look keeps the slots.
	*/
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
	/**
	* Which part of a key its dead outputs hatch: the half of each dead output it
	* shows (the upper half for Shift, the lower for the base, as the legends sit),
	* the whole face when a dead output fills the key or both halves are dead.
	* @param {object[]} arranged - The legends as arrange() places them.
	* @returns {'whole'|'upper'|'lower'|null} Null when the key shows no dead output.
	*/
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
	/** Diagonal lines across a box, as one path. */
	function hatchLines(width, height, step) {
		const parts = [];
		for (let start = -height; start < width; start += step) parts.push(`M ${n(start)} ${n(height)} L ${n(start + height)} 0`);
		return parts.join(" ");
	}
	/** A legend's text without its no-break space marks, unless it is nothing else. */
	function unmarked(text) {
		const kept = text.split(NARROW_NO_BREAK_MARK).join("").split(NO_BREAK_MARK).join("");
		return kept === "" ? text : kept;
	}
	/** Whether a stacked text is a mark, from its ink measured in em. */
	function isMark(text, ink) {
		if (Array.from(text).length !== 1 || !MARK.test(text)) return false;
		if (NOT_MARK.test(text) && !/\p{Lm}/u.test(text)) return false;
		return ink.height < MARK_INK.height && Math.abs(ink.centre) > MARK_INK.offset;
	}
	/**
	* Where a stacked pair goes when the page can measure ink (drawing.ink): a mark
	* is drawn at a character's size with its ink centred in its slot, a text
	* keeps the first site's line box; marks, then both, shrink until the inks
	* keep their gap, and the pair stays inside the key.
	* @returns {Map<string, {ty: number, size: number, mark: boolean}>} By stack (top, bottom).
	*/
	function placeStack(entries, ink, box, unit, singleSize, minimum) {
		const placed = /* @__PURE__ */ new Map();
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
	/** A key's custom properties as a style declaration list (view_model checked them). */
	function styleText(style) {
		return Object.entries(style).map(([name, value]) => `${name}: ${value}`).join("; ");
	}
	/** One key's group. */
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
			if (entry.kind === "action") return renderActionLegend(entry.action, {
				w: key.w - gap,
				h: (key.bottom ? 1 : key.h) - gap,
				r: key.r
			}, unit, textEms);
			const whole = entry.slot === "single";
			const position = entry.stack ? STACK_POSITIONS[entry.stack] : entry.corner ? CORNER_POSITIONS[entry.corner] : entry.span ? SPAN_POSITIONS[entry.span] : SLOT_POSITIONS[entry.slot];
			const boxX = whole ? surfaceX : slotX;
			const boxY = whole ? surfaceY : slotY;
			const boxW = whole ? surfaceW : slotW;
			const boxH = whole ? surfaceH : slotH;
			const tx = boxX + position.x * boxW;
			let ty = boxY + position.y * boxH;
			const half = entry.slot === "single" || entry.slot === "tap" || entry.slot === "hold";
			const fit = fitLegend(entry, entry.corner ? boxW * .4 - pad / 2 : half ? boxW - 2 * pad : boxW / 2 - pad, unit, scale);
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
	/**
	* The keyboard's SVG in parts, for a page that draws again only the keys that
	* changed: what opens it (the element and its description), one element per
	* key, in the view's order, and what closes it.
	* @param {object} view - From buildViewModel.
	* @param {object} [options] - As renderSvg.
	* @returns {{open: string, keys: string[], close: string}} Markup.
	*/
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
	/**
	* The keyboard as one SVG element.
	* @param {object} view - From buildViewModel.
	* @param {{unit?: number, gap?: number, radius?: number, margin?: number, focusId?: string, id?: string, look?: string, keyRole?: string, ink?: Function}} [options] -
	*   Drawing sizes, the focused key, the id prefix, the look (LOOKS, `contrast` by default),
	*   the role of the keys (`button` by default, `img` for a board that only shows),
	*   and, in a browser, `ink(text,
	*   weight)` → {centre, height}: a glyph's ink in em of the legend font, centre above the
	*   em box's middle, which places the classic look's stacked marks on their ink.
	* @returns {string} The SVG markup.
	*/
	function renderSvg(view, options = {}) {
		const { open, keys, close } = renderSvgParts(view, options);
		return open + keys.join("") + close;
	}
	/**
	* The same data as a table: one row per key that shows something.
	* @param {object} view - From buildViewModel.
	* @returns {string} The table markup.
	*/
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
	// packages/layout/keyviz/src/common/navigation.js
	/**
	* Where a board's one Tab stop goes next: the nearest key under an arrow, the
	* end of the row under Home and End. Pure, so that a page drawing a board
	* without mounting it moves inside it the same way.
	*/
	/** The centre of a key, for moving between keys with the arrows. */
	function centre(key) {
		return {
			x: key.x + key.w / 2,
			y: key.y + key.h / 2
		};
	}
	/**
	* The nearest key in one direction, or null.
	* @param {object[]} keys - View keys.
	* @param {object} from - The current key.
	* @param {'left'|'right'|'up'|'down'} direction
	* @returns {object|null}
	*/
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
	/**
	* The first or the last key of a key's row: the keys whose centre sits within
	* half the key's height of its own, the leftmost or the rightmost of them.
	* @param {object[]} keys - View keys.
	* @param {object} from - The current key.
	* @param {'start'|'end'} edge
	* @returns {object} The key itself when it is the row's edge.
	*/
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
	exports.DEFAULT_LABELS = DEFAULT_LABELS;
	exports.FUNCTION_CODES = FUNCTION_CODES;
	exports.LAYOUT_CODES = LAYOUT_CODES;
	exports.buildViewModel = buildViewModel;
	exports.geometryBounds = geometryBounds;
	exports.nearestKey = nearestKey;
	exports.renderSvg = renderSvg;
	exports.renderTable = renderTable;
	exports.rowEdge = rowEdge;
	exports.validateGeometry = validateGeometry;
	return exports;
})({});
