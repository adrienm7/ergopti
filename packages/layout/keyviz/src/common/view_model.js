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
 *    class of its own (keyviz-dead-open), on a layer the view shows if any does.
 * 3. Customization without characters: `remap` makes a key show another
 *    physical key's outputs (or one layer of it), `keys` sets functional
 *    legends, tap-hold pairs, classes or hides a key, and `overlay` replaces
 *    the legends with another layer's labels (a navigation layer), all given
 *    by code and id; the labels come from the caller.
 * ==============================================================================
 */

import { LOOKS, checkLook, legendEntry } from './legends.js';
import { MODIFIER_LEGENDS, layerModifiers } from './layers.js';
import { deadKeyText, visibleText, wholeWords } from './text.js';
import { geometryBounds, validateGeometry } from './geometry.js';

/** The four slots of a key, in reading order of their legends. */
export const SLOTS = Object.freeze(['base', 'shift', 'option', 'shift_option']);

/** English labels; a caller passes its own words for any of them. */
export const DEFAULT_LABELS = Object.freeze({
	layers: Object.freeze({
		base: 'Base',
		shift: 'Shift',
		option: 'AltGr',
		shift_option: 'Shift AltGr',
		caps: 'Caps Lock',
		caps_shift: 'Caps Lock Shift',
		caps_option: 'Caps Lock AltGr',
		caps_shift_option: 'Caps Lock Shift AltGr',
		command: 'Command',
		control: 'Control',
		layer: 'Layer'
	}),
	legends: Object.freeze({}),
	hands: Object.freeze({ left: 'left', right: 'right' }),
	fingers: Object.freeze({
		pinky: 'pinky',
		ring: 'ring',
		middle: 'middle',
		index: 'index',
		thumb: 'thumb'
	}),
	finger: 'Finger',
	deadKey: 'dead key',
	deadKeyOpen: 'Showing what follows the dead key {key}. Press Escape to go back.',
	deadKeyClosed: 'Back to the layout.',
	empty: 'nothing',
	key: 'Key',
	tap: 'tap',
	hold: 'hold',
	keyboard: 'Keyboard {name}',
	instructions:
		'Arrow keys move between keys. Enter on a dead key shows what it gives, on a modifier latches it; Escape goes back.',
	allLayers: 'All layers',
	deadKeyChoice: 'Dead key',
	layerSelector: 'Layer shown',
	geometrySelector: 'Keyboard',
	exportSvg: 'Download as SVG',
	exportPng: 'Download as PNG',
	legendTitle: 'How to read a key',
	legendToggle: 'How to read this keyboard',
	legendSlots: 'Each character sits where its layer prints it.',
	legendDead: 'Dead key: click it to see what it gives',
	legendEmpty: 'Key that types nothing',
	legendSpace: 'a no-break space before or after the character',
	fingersTitle: 'The finger that types the key',
	deadPanel: 'Dead key {key}: what each key gives after it',
	deadPanelClose: 'Back to the layout',
	layerShown: 'Showing the layer {layer}.',
	tableView: 'Table view',
	tableCaption: '{name}: what each key types',
	tableDeadCaption: '{name}: what each key gives after the dead key {key}',
	terminator: 'alone'
});

/** Merges caller labels over the defaults, one level deep. */
export function mergeLabels(labels = {}) {
	const out = { ...DEFAULT_LABELS, ...labels };
	for (const group of ['layers', 'legends', 'hands', 'fingers'])
		out[group] = { ...DEFAULT_LABELS[group], ...(labels[group] ?? {}) };
	return out;
}

/** Replaces {name} placeholders. @param {string} template @param {Record<string, string|number>} values @returns {string} */
export function format(template, values) {
	return template.replace(/\{(\w+)\}/g, (all, name) => (name in values ? values[name] : all));
}

/** The legend of one model cell, or null for a key that types nothing there. */
function cellLegend(cell, slot, layer) {
	if (!cell || cell.kind === 'control') return null;
	if (cell.kind === 'dead')
		return {
			slot,
			layer,
			kind: 'dead',
			text: deadKeyText(cell.terminator),
			state: cell.state,
			value: cell.terminator
		};
	return { slot, layer, kind: 'text', text: visibleText(cell.text), value: cell.text };
}

/** Which layer feeds each slot, read from the model's combinations. */
function slotLayers(model, options) {
	if (options.single) {
		const layer = model.combinations[options.single] ?? options.single;
		return [{ slot: 'single', layer }];
	}
	// A slot whose combination reaches the keyMap of an earlier slot would repeat it.
	const seen = new Set();
	const out = [];
	for (const slot of options.slots ?? SLOTS) {
		const layer = model.combinations[slot] ?? slot;
		if (seen.has(layer)) continue;
		seen.add(layer);
		out.push({ slot, layer });
	}
	return out;
}

/**
 * The keys that start the shown dead key, by code, and where each does. Those that start
 * it on a layer the view shows are the ones a reader sees; a dead key no shown layer
 * starts is left by the keys that start it elsewhere.
 * @param {object} model - From parseKeylayout.
 * @param {string|null} deadKey - The dead-key state shown.
 * @param {Array<{slot: string, layer: string}>} slots - The layers the view shows.
 * @returns {Map<string, {cell: object, layer: string, shown: boolean}>}
 */
function openers(model, deadKey, slots) {
	const all = new Map();
	if (deadKey === null) return all;
	const layers = slots.map(({ layer }) => layer);
	for (const [code, cells] of Object.entries(model.keys)) {
		const starting = Object.keys(cells).filter((layer) => cells[layer].state === deadKey);
		if (starting.length === 0) continue;
		const shown = starting.find((layer) => layers.includes(layer));
		const layer = shown ?? starting[0];
		all.set(code, { cell: cells[layer], layer, shown: shown !== undefined });
	}
	const seen = [...all].filter(([, { shown }]) => shown);
	return seen.length > 0 ? new Map(seen) : all;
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
export function buildViewModel(model, geometry, options = {}) {
	validateGeometry(geometry);
	const labels = mergeLabels(options.labels);
	const look = checkLook(options.look ?? LOOKS[0]);
	const deadKey = options.deadKey ?? null;
	if (deadKey !== null && !Object.prototype.hasOwnProperty.call(model.deadKeys, deadKey))
		throw new Error(`keyviz: the layout has no dead key « ${deadKey} »`);
	const ids = new Set(geometry.keys.map((key) => key.id));
	for (const id of options.only ?? [])
		if (!ids.has(id)) throw new Error(`keyviz: only names key « ${id} », not in ${geometry.id}`);
	for (const group of ['remap', 'keys'])
		for (const id of Object.keys(options[group] ?? {}))
			if (!ids.has(id))
				throw new Error(`keyviz: ${group} names key « ${id} », not in ${geometry.id}`);
	for (const [id, custom] of Object.entries(options.keys ?? {})) checkCustomKey(id, custom);

	const slots = slotLayers(model, options);
	const starts = openers(model, deadKey, slots);
	const cells = deadKey === null ? model.keys : model.deadKeys[deadKey].keys;
	const name = options.name ?? model.name;
	const hasCommand = geometry.keys.some((key) => key.legend === 'command');
	const keys = [];
	for (const key of geometry.keys) {
		const custom = options.keys?.[key.id] ?? {};
		if (custom.hidden) continue;
		if (options.hands && key.hand !== undefined && !options.hands.includes(key.hand)) continue;
		if (options.only && !options.only.includes(key.id)) continue;
		const remap = options.remap?.[key.id];
		const remapped =
			options.remap !== undefined && Object.prototype.hasOwnProperty.call(options.remap, key.id);
		const source =
			remap === null
				? undefined
				: typeof remap === 'object'
					? remap.code
					: remapped
						? remap
						: key.code;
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
			classes: [...(custom.classes ?? [])],
			style: custom.style ? { ...custom.style } : null,
			badge: custom.badge ?? null,
			tooltip: custom.tooltip ?? null
		};
		// The dead key being shown keeps its own legends, so a second press closes it; one
		// started on another layer shows the dead key alone, for the same press.
		const opener = starts.get(source);
		const row = opener?.shown ? model.keys[source] : opener ? undefined : cells[source];
		if (opener) view.classes.push('keyviz-dead-open');
		const overlay = options.overlay?.keys?.[source];
		if (options.overlay && overlay) {
			view.legends.push({
				slot: 'single',
				kind: 'overlay',
				text: overlay.symbol,
				name: overlay.name
			});
			view.classes.push('keyviz-overlay');
		} else if (custom.action) {
			view.legends.push(actionLegend(custom.action));
			view.classes.push('keyviz-runs-action');
		} else if (custom.caption !== undefined) {
			view.legends.push({
				slot: 'single',
				kind: 'caption',
				text: custom.caption,
				name: custom.caption,
				captionSize: custom.captionSize
			});
		} else if (opener && !opener.shown && !custom.legend && !custom.tap) {
			view.legends.push(cellLegend(opener.cell, 'single', opener.layer));
		} else if (row && !custom.legend && !custom.tap) {
			if (typeof remap === 'object' && remap.layer) {
				const layer = model.combinations[remap.layer] ?? remap.layer;
				const entry = cellLegend(row[layer], slots[0].slot === 'single' ? 'single' : 'base', layer);
				if (entry) view.legends.push(entry);
			} else
				for (const { slot, layer } of slots) {
					const entry = cellLegend(row[layer], slot, layer);
					if (entry) view.legends.push(entry);
				}
			view.legends = merge(options.keycap ? keycap(view.legends) : view.legends);
		}
		if ((custom.tap || custom.hold) && !(options.overlay && overlay)) {
			if (custom.hold)
				view.legends.push({
					slot: 'hold',
					kind: 'function',
					...legendEntry(custom.hold, labels, look)
				});
			if (custom.tap)
				view.legends.push({
					slot: 'tap',
					kind: 'function',
					...legendEntry(custom.tap, labels, look)
				});
			view.classes.push('keyviz-tap-hold');
		} else if (view.legends.length === 0) {
			const id = custom.legend ?? key.legend;
			if (id)
				view.legends.push({ slot: 'single', kind: 'function', ...legendEntry(id, labels, look) });
		}
		// A key the geometry or the page names by its function (Tab, Shift, the
		// space bar, a tap-hold key) and not by a character it types.
		if (custom.legend || custom.tap || custom.hold || key.legend)
			view.classes.push('keyviz-function');
		if (options.overlay && !overlay) view.classes.push('keyviz-dimmed');
		// A chord held is no single layer: the key latches nothing.
		const modifierLegend = Array.isArray(custom.hold)
			? null
			: (custom.hold ?? view.legends.find((entry) => entry.legend)?.legend);
		// Control opens a layout's Command layer only where no key is Command.
		const idle = modifierLegend === 'control' && hasCommand;
		view.modifier = idle ? null : (MODIFIER_LEGENDS[modifierLegend] ?? null);
		if (view.modifier && options.layerState) {
			view.toggle = true;
			view.active = layerModifiers(options.layerState.layer).includes(view.modifier);
			if (view.active) view.classes.push('keyviz-pressed');
		}
		const primary = view.legends.find((entry) => entry.slot === 'base' || entry.slot === 'single');
		if (primary && primary.kind === 'dead') view.deadState = primary.state;
		if (view.legends.some((entry) => entry.kind === 'dead')) view.classes.push('keyviz-has-dead');
		if (view.legends.length === 0) view.classes.push('keyviz-blank');
		view.name = custom.name ?? keyName(view, labels);
		view.description =
			custom.description ??
			(key.hand !== undefined
				? `${labels.finger}: ${labels.fingers[key.finger]} ${labels.hands[key.hand]}`
				: '');
		if (custom.figure) view.figure = true;
		if (custom.pressed !== undefined && !view.toggle && !view.deadState) {
			view.toggle = true;
			view.active = custom.pressed;
			if (custom.pressed) view.classes.push('keyviz-pressed');
		}
		keys.push(view);
	}
	// The drawing frames the keys it shows, not the keys it leaves out.
	const shownIds = new Set(keys.map((key) => key.id));
	const bounds = geometryBounds({ keys: geometry.keys.filter((key) => shownIds.has(key.id)) });
	let out = {
		name,
		labels,
		geometry: { id: geometry.id, name: geometry.name, ...bounds },
		slots,
		deadKey,
		deadKeyLegend: deadKey === null ? null : deadKeyText(model.deadKeys[deadKey].terminator),
		keys
	};
	if (options.customize) out = options.customize(out, { model, geometry, options });
	return out;
}

// The longest badge a key's corner holds, in characters.
const BADGE_MAX = 3;
// A custom property name, and a value that cannot leave its declaration.
const CUSTOM_PROPERTY = /^--[a-z][a-z0-9-]*$/;
const CUSTOM_VALUE = /^[^;{}<>"\\]*$/;

// The texts of a key's action.
const ACTION_FIELDS = ['sign', 'words', 'name', 'corner', 'held'];

/** The one legend of a key that runs an action. */
function actionLegend(action) {
	const { sign = '', words = '', corner = '', held = '' } = action;
	return {
		slot: 'single',
		kind: 'action',
		text: sign || wholeWords(words),
		name: action.name ?? wholeWords(words),
		action: { sign, words, corner, held }
	};
}

/**
 * Refuses an action keyviz could not draw or say.
 * @param {string} where - The field, for the message.
 * @param {object} action
 * @throws {Error} On an unknown or empty text, or an action with nothing to say.
 */
function checkAction(where, action) {
	if (!action || typeof action !== 'object') throw new Error(`${where} must be an object`);
	for (const [field, text] of Object.entries(action))
		if (!ACTION_FIELDS.includes(field) || typeof text !== 'string' || text === '')
			throw new Error(`${where}.${field} must be one of its non-empty texts`);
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
	if (custom.style !== undefined) {
		if (!custom.style || typeof custom.style !== 'object')
			throw new Error(`${where}.style must be an object`);
		for (const [name, value] of Object.entries(custom.style)) {
			if (!CUSTOM_PROPERTY.test(name))
				throw new Error(`${where}.style names « ${name} », not a CSS custom property`);
			const text = typeof value === 'number' && Number.isFinite(value) ? String(value) : value;
			if (typeof text !== 'string' || !CUSTOM_VALUE.test(text))
				throw new Error(`${where}.style gives ${name} the invalid value « ${value} »`);
		}
	}
	for (const field of ['name', 'description', 'tooltip'])
		if (custom[field] !== undefined && (typeof custom[field] !== 'string' || custom[field] === ''))
			throw new Error(`${where}.${field} must be a non-empty text`);
	if (custom.captionSize !== undefined && custom.captionSize !== 'word')
		throw new Error(`${where}.captionSize must be 'word'`);
	if (custom.action !== undefined) checkAction(`${where}.action`, custom.action);
	for (const field of ['pressed', 'figure'])
		if (custom[field] !== undefined && typeof custom[field] !== 'boolean')
			throw new Error(`${where}.${field} must be a boolean`);
	if (
		custom.badge !== undefined &&
		(typeof custom.badge !== 'string' ||
			custom.badge === '' ||
			Array.from(custom.badge).length > BADGE_MAX)
	)
		throw new Error(`${where}.badge must be a text of 1 to ${BADGE_MAX} characters`);
}

/**
 * The legends a keycap prints: a letter whose Shift output is its capital shows it
 * alone, centred; any other key keeps its slots. A Turkish İ lowers to i and a dot.
 */
function keycap(legends) {
	const base = legends.find((entry) => entry.slot === 'base');
	const shift = legends.find((entry) => entry.slot === 'shift');
	if (!base || !shift || base.kind !== 'text' || shift.kind !== 'text') return legends;
	const letter = Array.from(base.value).length === 1 && /\p{L}/u.test(base.value);
	const isCapital =
		base.value.toUpperCase() === shift.value || shift.value.toLowerCase().startsWith(base.value);
	if (!letter || !isCapital || base.value === shift.value) return legends;
	const others = legends.filter((entry) => entry !== base && entry !== shift);
	return others.length ? [shift, ...others] : [{ ...shift, slot: 'single' }];
}

/**
 * One legend for two slots that type the same: a Shift output equal to the
 * base output (a digit on both levels) is drawn once, filling the left
 * column, and likewise Shift AltGr equal to AltGr on the right; a key left
 * with that one legend shows it centred, as a keycap does.
 */
function merge(legends) {
	const pairs = [
		['base', 'shift', 'left'],
		['option', 'shift_option', 'right']
	];
	let out = legends;
	for (const [lower, upper, column] of pairs) {
		const low = out.find((entry) => entry.slot === lower);
		const high = out.find((entry) => entry.slot === upper);
		if (!low || !high || low.kind !== high.kind || low.text !== high.text) continue;
		if (low.kind === 'dead' && low.state !== high.state) continue;
		out = out
			.filter((entry) => entry !== high)
			.map((entry) => (entry === low ? { ...low, span: column, mergedLayer: high.layer } : entry));
	}
	if (out.length === 1 && out[0].span === 'left')
		return [{ ...out[0], slot: 'single', span: undefined }];
	return out;
}

// A name a screen reader can say as a word: one letter or digit at least.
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
	return view.legends
		.map((entry) => {
			const value = entry.kind === 'text' ? entry.text : entry.text;
			if (entry.kind === 'function') {
				if (entry.slot === 'tap') return `${labels.tap} ${entry.name}`;
				if (entry.slot === 'hold') return `${labels.hold} ${entry.name}`;
				return entry.name;
			}
			if (['overlay', 'caption', 'action'].includes(entry.kind)) return entry.name;
			const text = entry.kind === 'dead' ? `${labels.deadKey} ${value}` : value;
			const also = entry.mergedLayer
				? `, ${labels.layers[entry.mergedLayer] ?? entry.mergedLayer} ${text}`
				: '';
			if (entry.slot === 'base' || entry.slot === 'single') return text + also;
			return `${labels.layers[entry.layer] ?? entry.layer} ${text}${also}`;
		})
		.join(', ');
}
