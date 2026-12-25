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

import { LEGEND_IDS } from './legends.js';
import { LAYOUT_CODES } from './keycodes.js';

/** Codes of keys that type no character, which a geometry may also name. */
export const FUNCTION_CODES = Object.freeze([
	'Escape',
	'Tab',
	'CapsLock',
	'ShiftLeft',
	'ShiftRight',
	'ControlLeft',
	'ControlRight',
	'AltLeft',
	'AltRight',
	'MetaLeft',
	'MetaRight',
	'ContextMenu',
	'Fn',
	'Enter',
	'Backspace',
	'Delete',
	'Insert',
	'Home',
	'End',
	'PageUp',
	'PageDown',
	'PrintScreen',
	'ArrowLeft',
	'ArrowRight',
	'ArrowUp',
	'ArrowDown',
	'Convert',
	'NonConvert',
	'KanaMode',
	'Lang1',
	'Lang2',
	...Array.from({ length: 12 }, (_, index) => `F${index + 1}`)
]);

/**
 * @typedef {object} GeometryKey
 * @property {string} id
 * @property {string} [code] - The W3C code it sends.
 * @property {string} [legend] - A functional legend id.
 * @property {number} x - Left edge, in key units like every length here.
 * @property {number} y - Top edge.
 * @property {number} [w] - Width, 1 by default.
 * @property {number} [h] - Height, 1 by default.
 * @property {{x: number, w: number}} [bottom] - The lower row of an L-shaped key.
 * @property {number} [r] - Rotation in degrees, clockwise.
 * @property {number} [rx] - Its centre.
 * @property {number} [ry]
 * @property {string} [hand] - One of HANDS.
 * @property {string} [finger] - One of FINGERS.
 */

/**
 * @typedef {object} Geometry
 * @property {string} id
 * @property {string} name
 * @property {string} family
 * @property {readonly Readonly<GeometryKey>[]} keys
 */

export const HANDS = Object.freeze(['left', 'right']);
export const FINGERS = Object.freeze(['pinky', 'ring', 'middle', 'index', 'thumb']);

const KEY_FIELDS = new Set([
	'id',
	'code',
	'legend',
	'x',
	'y',
	'w',
	'h',
	'bottom',
	'r',
	'rx',
	'ry',
	'hand',
	'finger'
]);
const GEOMETRY_FIELDS = new Set(['id', 'name', 'family', 'keys']);
const FAMILIES = new Set(['row_staggered', 'ortholinear', 'columnar', 'split_columnar']);
const KNOWN_CODES = new Set([...LAYOUT_CODES, ...FUNCTION_CODES]);
const EPSILON = 1e-6;

const isNumber = (value) => typeof value === 'number' && Number.isFinite(value);

/** The rectangles a non-rotated key covers: one, or two for the L. */
function rectangles(key) {
	const w = key.w ?? 1;
	const h = key.h ?? 1;
	if (!key.bottom) return [{ x: key.x, y: key.y, w, h }];
	return [
		{ x: key.x, y: key.y, w, h: 1 },
		{ x: key.bottom.x, y: key.y + 1, w: key.bottom.w, h: h - 1 }
	];
}

/** Whether two rectangles share more than an edge. */
function overlap(a, b) {
	return (
		a.x + a.w > b.x + EPSILON &&
		b.x + b.w > a.x + EPSILON &&
		a.y + a.h > b.y + EPSILON &&
		b.y + b.h > a.y + EPSILON
	);
}

/**
 * The problems of a geometry, empty when it is valid.
 * @param {object} geometry - The data.
 * @returns {string[]} One message per problem.
 */
export function geometryProblems(geometry) {
	const problems = [];
	if (!geometry || typeof geometry !== 'object') return ['geometry is not an object'];
	for (const field of Object.keys(geometry))
		if (!GEOMETRY_FIELDS.has(field)) problems.push(`unknown geometry field « ${field} »`);
	if (typeof geometry.id !== 'string' || !/^[a-z][a-z0-9_]*$/.test(geometry.id))
		problems.push('geometry id must match ^[a-z][a-z0-9_]*$');
	if (typeof geometry.name !== 'string' || geometry.name === '')
		problems.push('geometry has no name');
	if (!FAMILIES.has(geometry.family)) problems.push(`unknown family « ${geometry.family} »`);
	if (!Array.isArray(geometry.keys) || geometry.keys.length === 0)
		return problems.concat('geometry has no keys');
	const ids = new Set();
	const codes = new Set();
	for (const key of geometry.keys) {
		const where = `key ${key && key.id}`;
		for (const field of Object.keys(key))
			if (!KEY_FIELDS.has(field)) problems.push(`${where}: unknown field « ${field} »`);
		if (typeof key.id !== 'string' || !/^[A-Za-z][A-Za-z0-9_]*$/.test(key.id))
			problems.push(`${where}: id must match ^[A-Za-z][A-Za-z0-9_]*$`);
		else if (ids.has(key.id)) problems.push(`${where}: duplicate id`);
		ids.add(key.id);
		if (key.code !== undefined) {
			if (!KNOWN_CODES.has(key.code)) problems.push(`${where}: unknown code « ${key.code} »`);
			else if (codes.has(key.code)) problems.push(`${where}: code ${key.code} appears twice`);
			codes.add(key.code);
		}
		if (key.legend !== undefined && !LEGEND_IDS.includes(key.legend))
			problems.push(`${where}: unknown legend « ${key.legend} »`);
		if (!isNumber(key.x) || !isNumber(key.y)) problems.push(`${where}: x and y must be numbers`);
		for (const field of ['w', 'h'])
			if (key[field] !== undefined && !(isNumber(key[field]) && key[field] > 0))
				problems.push(`${where}: ${field} must be a positive number`);
		if (key.bottom !== undefined) {
			const { bottom } = key;
			const w = key.w ?? 1;
			if (!((key.h ?? 1) > 1)) problems.push(`${where}: an L key spans more than one row`);
			if (!bottom || !isNumber(bottom.x) || !(isNumber(bottom.w) && bottom.w > 0))
				problems.push(`${where}: bottom needs x and a positive w`);
			else if (bottom.x <= key.x || bottom.x + bottom.w > key.x + w + EPSILON)
				problems.push(`${where}: the lower row must sit under the upper one, notched on the left`);
			else if (Object.keys(bottom).some((field) => field !== 'x' && field !== 'w'))
				problems.push(`${where}: bottom holds only x and w`);
		}
		if (key.r !== undefined) {
			if (!isNumber(key.r)) problems.push(`${where}: r must be a number of degrees`);
			if (!isNumber(key.rx) || !isNumber(key.ry))
				problems.push(`${where}: a rotated key needs its centre rx, ry`);
		} else if (key.rx !== undefined || key.ry !== undefined)
			problems.push(`${where}: rx and ry belong to a rotated key`);
		if (key.hand !== undefined && !HANDS.includes(key.hand))
			problems.push(`${where}: unknown hand « ${key.hand} »`);
		if (key.finger !== undefined && !FINGERS.includes(key.finger))
			problems.push(`${where}: unknown finger « ${key.finger} »`);
		if ((key.hand === undefined) !== (key.finger === undefined))
			problems.push(`${where}: hand and finger go together`);
	}
	const flat = geometry.keys.filter((key) => !key.r && isNumber(key.x) && isNumber(key.y));
	for (let i = 0; i < flat.length; i++)
		for (let j = i + 1; j < flat.length; j++)
			for (const a of rectangles(flat[i]))
				for (const b of rectangles(flat[j]))
					if (overlap(a, b)) problems.push(`keys ${flat[i].id} and ${flat[j].id} overlap`);
	return [...new Set(problems)];
}

/**
 * Throws unless a geometry is valid.
 * @param {object} geometry - The data.
 * @returns {object} The same geometry.
 * @throws {Error} Listing every problem.
 */
export function validateGeometry(geometry) {
	const problems = geometryProblems(geometry);
	if (problems.length)
		throw new Error(`keyviz: invalid geometry ${geometry && geometry.id}: ${problems.join('; ')}`);
	return geometry;
}

/** A corner of a key, rotated about its centre of rotation. */
function rotatePoint(x, y, key) {
	if (!key.r) return [x, y];
	const angle = (key.r * Math.PI) / 180;
	const dx = x - key.rx;
	const dy = y - key.ry;
	return [
		key.rx + dx * Math.cos(angle) - dy * Math.sin(angle),
		key.ry + dx * Math.sin(angle) + dy * Math.cos(angle)
	];
}

/**
 * The box every key of a geometry fits in, rotations included.
 * @param {object} geometry - A valid geometry.
 * @returns {{minX: number, minY: number, width: number, height: number}} In key units.
 */
export function geometryBounds(geometry) {
	let minX = Infinity;
	let minY = Infinity;
	let maxX = -Infinity;
	let maxY = -Infinity;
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
	return { minX, minY, width: maxX - minX, height: maxY - minY };
}

/**
 * The L-shaped outline of a two-row key as one closed SVG path, its box from
 * (0, 0) to its drawn width and height (both less the gap).
 * @param {{x: number, w: number, h: number, bottom: {x: number, w: number}}} key - In key units.
 * @param {{gap: number, radius: number}} drawing - Gap between keys and corner radius, in key units.
 * @returns {{d: string, width: number, height: number, notchX: number, notchY: number}}
 * @throws {Error} On a key that is not such an L.
 */
export function lPath(key, drawing) {
	if (!key.bottom || !((key.h ?? 1) > 1)) throw new Error('keyviz: the key is not a two-row L');
	const { gap, radius } = drawing;
	if (!(gap >= 0) || !(radius >= 0)) throw new Error('keyviz: gap and radius are key units');
	const width = (key.w ?? 1) - gap;
	const height = key.h - gap;
	const notchX = key.bottom.x - key.x;
	const notchY = 1 - gap;
	if (!(notchX > 0) || notchX + key.bottom.w - gap > width + 1e-9)
		throw new Error('keyviz: the lower row does not sit under the upper one');
	const r = Math.min(radius, notchX / 2, notchY / 2);
	const n = (value) => Number(value.toFixed(4));
	const d = [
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
		'Z'
	].join(' ');
	return { d, width, height, notchX, notchY };
}

/**
 * The page's own marks, plus the keys less than one unit high as figures (the
 * up and down arrows of an Apple board): a pointer cannot aim at them on a board
 * whose keys are 44 pixels (WCAG 2.5.5), and they type nothing.
 * @param {object} geometry - A geometry.
 * @param {Object<string,object>} [keys] - The page's marks by key id, which win.
 * @returns {Object<string,object>}
 */
export function withFigures(geometry, keys = {}) {
	const small = geometry.keys.filter((key) => key.h < 1).map((key) => [key.id, { figure: true }]);
	return { ...Object.fromEntries(small), ...keys };
}
