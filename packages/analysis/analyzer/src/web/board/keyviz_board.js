// packages/analysis/analyzer/src/web/board/keyviz_board.js

/**
 * ==============================================================================
 * MODULE: Lab Keyboards
 * DESCRIPTION:
 * What the Lab's pages give @ergopti/keyviz to draw a keyboard: every board
 * of the Comparer, the Optimiser, the fingering editor, the « Essayer » tab
 * and the layout editor is a keyviz board, so the Lab, the site and the app
 * draw keys one way. keyviz reads a .keylayout into a model of cells per key
 * and layer, on a geometry of key positions; the Lab holds the same facts as
 * library rows (four levels and dead-key tables) on the analysis engine's
 * boards and physical_keys.json, so this module writes that model and that
 * geometry, and the page passes its marks (heat colours, pressed keys) as
 * keyviz key options.
 *
 * FEATURES & RATIONALE:
 * 1. Levels map to keyviz layers one to one: base, Shift, AltGr (option),
 *    Shift+AltGr (shift_option); a dead key's terminator is its rule for Space.
 * 2. A geometry from the engine's board (key centres, rows, widths) or from
 *    the editor's key places, each key at its own place; a code keyviz does
 *    not know (the ErgoDox's extra keys) is drawn by its id and shows the
 *    cells of that id (remap), so every key the Lab measures is drawn.
 * 3. The heat scale of theme.css (--theme-chart-heat-1 to 5) read at a share
 *    as two stops and a mix, so a key's colour is the scale's own at that
 *    point, its ink the heat ink at 7:1 (test-heat-scale.cjs).
 * 4. The words of the boards from the shared catalogue's keyviz.* keys.
 * 5. Fail fast: an undeclared dead key, an empty board or a share outside
 *    0 to 1 throws; keyviz refuses an invalid geometry.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page.
// eslint-disable-next-line no-unused-vars
var LAYOUT_KEYVIZ = (function () {
	'use strict';

	// ============================
	// ======= 1/ Constants =======
	// ============================

	// The keyviz layer of each library level, in the rows' order.
	const LAYERS = Object.freeze([
		Object.freeze({ level: 'base', layer: 'base', modifiers: Object.freeze([]) }),
		Object.freeze({ level: 'shift', layer: 'shift', modifiers: Object.freeze(['shift']) }),
		Object.freeze({ level: 'altgr', layer: 'option', modifiers: Object.freeze(['option']) }),
		Object.freeze({
			level: 'shift_altgr',
			layer: 'shift_option',
			modifiers: Object.freeze(['shift', 'option'])
		})
	]);
	const DEAD_TYPED = 'dead:';
	const SPACE = ' ';
	// The library's rows are keyed like an ISO board (IntlBackslash beside the left Shift).
	const CONVENTION = 'iso';
	// The widest a drawn space bar gets, in keys: the engine measures a board's
	// space bar at its full width, a heat map draws it narrower.
	const SPACE_UNITS = 6;
	// How far below the highest key of a row, in keys, another one of it may be centred.
	const ROW_SPREAD = 0.5;
	// The engine's finger ids: hand then finger.
	const HANDS = Object.freeze({ l: 'left', r: 'right' });
	const FINGERS = Object.freeze({ p: 'pinky', r: 'ring', m: 'middle', i: 'index', t: 'thumb' });
	// The heat scale's stops in theme.css (--theme-chart-heat-1 … 5), unless the
	// page draws its boards in a hue of its own (--la-heat-1 … 5).
	const HEAT_STOPS = 5;
	const heatStop = (stop) => `var(--la-heat-${stop}, var(--theme-chart-heat-${stop}))`;
	// The class of a key coloured on the heat scale (layout_analysis/style.css).
	const HEAT_CLASS = 'la-heat';

	// How far two keys may reach into each other before they share a place, in key units.
	const OVERLAP_EPSILON = 1e-6;

	const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);

	/** keyviz, whole or its drawing alone (_generated/keyviz_drawing.js). */
	function keyviz() {
		if (!window.KEYVIZ || typeof window.KEYVIZ.buildViewModel !== 'function')
			throw new Error('layout keyboards: the page does not load keyviz');
		return window.KEYVIZ;
	}

	/** The whole of keyviz, which alone mounts an interactive board. */
	function interactiveKeyviz() {
		if (typeof keyviz().mountKeyviz !== 'function')
			throw new Error('layout keyboards: the page does not load _generated/keyviz_bundle.js');
		return window.KEYVIZ;
	}

	// ============================
	// ======= 2/ Model ===========
	// ============================

	/**
	 * A keyviz layout model from cells: per key, the cell each layer shows.
	 * @param {string} name - The layout's name.
	 * @param {Object<string, Object<string, object>>} keys - code → layer → keyviz cell.
	 * @param {Object<string, object>} [deadKeys] - state → {state, terminator, keys}.
	 * @returns {object} The model mountKeyviz draws.
	 */
	function cellsModel(name, keys, deadKeys) {
		return {
			name,
			convention: CONVENTION,
			layers: LAYERS.map((entry, index) => ({
				id: entry.layer,
				index,
				modifiers: [...entry.modifiers]
			})),
			combinations: Object.fromEntries(LAYERS.map((entry) => [entry.layer, entry.layer])),
			keys,
			deadKeys: deadKeys || {},
			unmappedCodes: []
		};
	}

	/**
	 * The keyviz layout model of a library layout.
	 * @param {{id: string, name?: string, rows: object, dead?: object}} layout
	 * @returns {object}
	 */
	function model(layout) {
		if (!layout || typeof layout.id !== 'string' || !layout.rows || typeof layout.rows !== 'object')
			throw new Error('layout keyboards: a layout needs an id and its rows');
		const dead = layout.dead || {};
		const table = (state) => {
			if (!own(dead, state))
				throw new Error(`layout keyboards: ${layout.id} names the undeclared dead key ${state}`);
			return dead[state];
		};
		const terminator = (state) => {
			const rule = table(state)[SPACE];
			return typeof rule === 'string' ? rule : '';
		};
		const deadCell = (state) => ({ kind: 'dead', state, terminator: terminator(state) });

		/** The cells of every key, as typed directly or after a dead key. */
		const cellsAfter = (state) => {
			const keys = {};
			for (const [code, row] of Object.entries(layout.rows)) {
				const out = {};
				LAYERS.forEach((entry, index) => {
					const cell = row[index];
					let drawn = null;
					if (state === null) {
						if (typeof cell === 'string' && cell !== '') drawn = { kind: 'text', text: cell };
						else if (cell && typeof cell.dead === 'string') drawn = deadCell(cell.dead);
					} else {
						const key = cell && typeof cell.dead === 'string' ? DEAD_TYPED + cell.dead : cell;
						const rule =
							typeof key === 'string' && own(table(state), key) ? table(state)[key] : null;
						if (typeof rule === 'string' && rule !== '') drawn = { kind: 'text', text: rule };
						else if (rule && typeof rule.dead === 'string') drawn = deadCell(rule.dead);
					}
					if (drawn) out[entry.layer] = drawn;
				});
				if (Object.keys(out).length) keys[code] = out;
			}
			return keys;
		};

		const deadKeys = {};
		for (const state of Object.keys(dead).sort())
			deadKeys[state] = { state, terminator: terminator(state), keys: cellsAfter(state) };
		return cellsModel(layout.name || layout.id, cellsAfter(null), deadKeys);
	}

	// ============================
	// ======= 3/ Geometry ========
	// ============================

	/**
	 * A keyviz geometry from key places, and the remap that shows each key
	 * keyviz has no code for by its own id.
	 * @param {string} id - The geometry id (^[a-z][a-z0-9_]*$).
	 * @param {Array<{code: string, x: number, y: number, w?: number, h?: number,
	 *   bottom?: {x: number, w: number}, finger?: string}>} places - Left and top
	 *   edges in key units; finger is an engine finger id (lp … rp).
	 * @param {string} [family] - A keyviz family (row_staggered by default).
	 * @returns {{geometry: object, remap: Object<string,string>}}
	 */
	function placesGeometry(id, places, family) {
		if (!places.length) throw new Error(`layout keyboards: the board ${id} has no key`);
		const K = keyviz();
		const known = new Set([...K.LAYOUT_CODES, ...K.FUNCTION_CODES]);
		const minX = Math.min(...places.map((place) => place.x));
		const minY = Math.min(...places.map((place) => place.y));
		const remap = {};
		const keys = places.map((place) => {
			const key = { id: place.code, x: place.x - minX, y: place.y - minY };
			if (known.has(place.code)) key.code = place.code;
			else remap[place.code] = place.code;
			if (place.w !== undefined && place.w !== 1) key.w = place.w;
			if (place.h !== undefined && place.h !== 1) key.h = place.h;
			if (place.bottom) key.bottom = { x: place.bottom.x - minX, w: place.bottom.w };
			if (place.finger) {
				key.hand = HANDS[place.finger[0]];
				key.finger = FINGERS[place.finger[1]];
				if (!key.hand || !key.finger)
					throw new Error(`layout keyboards: ${place.code} has the unknown finger ${place.finger}`);
			}
			return key;
		});
		const geometry = K.validateGeometry({
			id,
			name: id,
			family: family || 'row_staggered',
			keys
		});
		return { geometry, remap };
	}

	/**
	 * One of keyviz's own keyboards, each key that has a code named by it, as
	 * the other boards of this file name theirs.
	 * @param {string} id - A keyviz geometry id (apple_iso, ergodox…).
	 * @param {{functionRow?: boolean}} [options] - functionRow: with its Esc and F
	 *   row, left out where the keyboard has none.
	 * @returns {object} The geometry.
	 */
	function shippedGeometry(id, { functionRow = false } = {}) {
		const K = keyviz();
		const { keys, ...geometry } = K.getGeometry(id, {
			functionRow: functionRow && K.hasFunctionRow(id)
		});
		return K.validateGeometry({
			...geometry,
			keys: keys.map((key) => (key.code ? { ...key, id: key.code } : key))
		});
	}

	/**
	 * The keyboard a page draws until the reader picks one: the usual one of
	 * their system, Apple's on a page that does not know it (the website).
	 * @param {string} [platform] - 'macos', 'windows' or 'linux'.
	 * @returns {string} A keyviz geometry id.
	 */
	function usualGeometry(platform) {
		return keyviz().platformGeometry(platform || 'macos');
	}

	/**
	 * A keyviz geometry of an engine board (E.keyboard, E.layoutKeyboard): each
	 * key one unit wide at its centre, the space bar at most SPACE_UNITS wide.
	 * @param {{id: string, codes: string[], x: number[], y: number[], width: number[],
	 *   finger: number[]}} board
	 * @param {{skip?: Set<string>, fingers: string[], uniform?: boolean}} options - skip:
	 *   codes not drawn (the held modifiers); fingers: the model's finger ids, by
	 *   board.finger index; uniform: the space bar one unit wide too (a board of
	 *   every key, whose modifiers sit beside the space bar).
	 * @returns {{geometry: object, remap: Object<string,string>}}
	 */
	function boardGeometry(board, options) {
		const skip = options.skip || new Set();
		const places = [];
		// Two codes on one place are one physical key (the ErgoDox's Shift keys
		// and the characters they type tapped, board_geometries.json): the
		// first code drawn stands for it.
		const taken = (x, y, w) =>
			places.some(
				(place) =>
					x < place.x + place.w - OVERLAP_EPSILON &&
					place.x < x + w - OVERLAP_EPSILON &&
					Math.abs(place.y - y) < 1 - OVERLAP_EPSILON
			);
		board.codes.forEach((code, k) => {
			if (skip.has(code)) return;
			const w = code === 'Space' && !options.uniform ? Math.min(SPACE_UNITS, board.width[k]) : 1;
			if (taken(board.x[k] - w / 2, board.y[k] - 1, w)) return;
			places.push({
				code,
				x: board.x[k] - w / 2,
				y: board.y[k] - 1,
				w,
				finger: options.fingers[board.finger[k]]
			});
		});
		const id = String(board.id)
			.toLowerCase()
			.replace(/[^a-z0-9_]/g, '_');
		return placesGeometry(/^[a-z]/.test(id) ? id : `board_${id}`, places);
	}

	/**
	 * The codes a geometry draws: a code another key's place stands for
	 * (boardGeometry) is not among them, so a page marks only these and keeps
	 * the others in its table.
	 * @param {object} geometry - From boardGeometry.
	 * @returns {Set<string>}
	 */
	function drawnCodes(geometry) {
		return new Set(geometry.keys.map((key) => key.id));
	}

	// ============================
	// ======= 4/ Marks ===========
	// ============================

	/**
	 * A key's colour on the heat scale at a share of its extent: the two
	 * stops around that point and how far between them (layout_analysis/style.css).
	 * @param {number} share - 0 (the least) to 1 (the most).
	 * @returns {{classes: string[], style: Object<string,string>}}
	 */
	function heat(share) {
		if (typeof share !== 'number' || !(share >= 0 && share <= 1))
			throw new Error(`layout keyboards: a heat share must be 0 to 1, not ${share}`);
		const at = share * (HEAT_STOPS - 1);
		const from = Math.min(HEAT_STOPS - 2, Math.floor(at));
		return {
			classes: [HEAT_CLASS],
			style: {
				'--la-heat-from': heatStop(from + 1),
				'--la-heat-to': heatStop(from + 2),
				'--la-heat-at': `${Math.round((at - from) * 100)}%`
			}
		};
	}

	// ============================
	// ======= 5/ Words ===========
	// ============================

	/** The keyviz words from the shared catalogue's keyviz.* keys. */
	function labels() {
		const strings = window._i18n_strings || {};
		const out = { layers: {}, legends: {}, hands: {}, fingers: {} };
		const families = {
			layer: out.layers,
			legend: out.legends,
			hand: out.hands,
			finger: out.fingers
		};
		// One pass: the catalogue holds every string of the application, and a
		// board is drawn at each refresh of its page.
		for (const key in strings) {
			if (!key.startsWith('keyviz.')) continue;
			const [, name, ...rest] = key.split('.');
			if (rest.length > 0 && Object.prototype.hasOwnProperty.call(families, name))
				families[name][rest.join('.')] = strings[key];
		}
		for (const [name, value] of Object.entries(keyviz().DEFAULT_LABELS)) {
			if (typeof value !== 'string') continue;
			const snake =
				name === 'finger' ? 'finger_label' : name.replace(/[A-Z]/g, (c) => `_${c.toLowerCase()}`);
			const key = `keyviz.${snake}`;
			if (typeof strings[key] === 'string') out[name] = strings[key];
		}
		return out;
	}

	// ============================
	// ======= 6/ Mount ===========
	// ============================

	/**
	 * Mounts a Lab board: keyviz's board in the Lab's words, without the
	 * legend, the table and the magnifier unless the page asks for them (its
	 * own table and legend say what its colours mean).
	 * @param {Element} container
	 * @param {object} config - mountKeyviz's config; options.labels defaults to labels().
	 * @returns {object} The keyviz controller.
	 */
	function mount(container, config) {
		return interactiveKeyviz().mountKeyviz(container, {
			legend: false,
			table: false,
			magnifier: false,
			...config,
			options: { labels: labels(), ...(config.options || {}) }
		});
	}

	// The controller and the configuration each container was last drawn with.
	const drawn = new WeakMap();

	/**
	 * Draws a board in a container: mounts it the first time, updates it after
	 * (a container the page emptied gets a new board).
	 * @param {Element} container
	 * @param {object} config - As mount's; options replace the previous draw's.
	 * @returns {object} The keyviz controller.
	 */
	function draw(container, config) {
		const current = drawn.get(container);
		if (current && container.contains(current.controller.element)) {
			current.controller.update({
				...config,
				options: {
					remap: undefined,
					keys: undefined,
					single: undefined,
					labels: labels(),
					...config.options
				}
			});
			drawn.set(container, { controller: current.controller, config });
			return current.controller;
		}
		if (current) current.controller.destroy();
		const controller = mount(container, config);
		drawn.set(container, { controller, config });
		return controller;
	}

	/** The keyviz controller of a container draw() filled, or null. */
	function controllerOf(container) {
		const current = container ? drawn.get(container) : null;
		return current && container.contains(current.controller.element) ? current.controller : null;
	}

	/**
	 * Marks keys of a drawn board over its page's own key options: classes and
	 * a corner badge by code (the n-gram a row of worst_groups.js names, in the
	 * order its keys are typed); null takes the marks away.
	 * @param {Element} container - A container draw() filled.
	 * @param {Object<string,{classes?: string[], badge?: string}>|null} marks
	 */
	function mark(container, marks) {
		const current = drawn.get(container);
		if (!current) throw new Error('layout keyboards: mark on a container draw() never filled');
		const ids = new Set(current.controller.view().keys.map((key) => key.id));
		const keys = { ...(current.config.options.keys || {}) };
		for (const [code, extra] of Object.entries(marks || {})) {
			if (!ids.has(code)) continue;
			const base = keys[code] || {};
			keys[code] = {
				...base,
				classes: [...(base.classes || []), ...(extra.classes || [])],
				...(extra.badge ? { badge: extra.badge } : {})
			};
		}
		current.controller.update({ options: { ...current.config.options, keys } });
	}

	/**
	 * Where each key of a board is, in words a screen reader or a table can say:
	 * its row from the top and its rank from the left in that row. The keys of
	 * one row stand at several heights where the columns are staggered, so a row
	 * holds every key centred within half a key of its highest.
	 * @param {{codes: string[], x: number[], y: number[]}} board - The engine's board.
	 * @param {string[]} shown - The codes placed; the others count for nothing.
	 * @returns {Map<string, {row: number, column: number}>}
	 */
	function keyPlaces(board, shown) {
		const asked = new Set(shown);
		const keys = board.codes
			.map((code, k) => ({ code, x: board.x[k], y: board.y[k] }))
			.filter((key) => asked.has(key.code))
			.sort((a, b) => a.y - b.y);
		const rows = [];
		for (const key of keys) {
			const last = rows[rows.length - 1];
			if (last && key.y - last[0].y <= ROW_SPREAD) last.push(key);
			else rows.push([key]);
		}
		return new Map(
			rows.flatMap((row, r) =>
				row.sort((a, b) => a.x - b.x).map((key, c) => [key.code, { row: r + 1, column: c + 1 }])
			)
		);
	}

	return Object.freeze({
		LAYERS,
		HEAT_CLASS,
		SPACE_UNITS,
		cellsModel,
		model,
		placesGeometry,
		shippedGeometry,
		usualGeometry,
		boardGeometry,
		drawnCodes,
		keyPlaces,
		heat,
		labels,
		mount,
		draw,
		controllerOf,
		mark
	});
})();
