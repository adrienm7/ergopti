// tools/test/lib/composed-widget.cjs

/**
 * ==============================================================================
 * MODULE: Reader Of A Composed Widget
 * DESCRIPTION:
 * What composed_widget.json allows, in the fewest words: the check of its cases runs
 * them through it, so that a case no reader could answer never reaches the systems.
 *
 * FEATURES & RATIONALE:
 * 1. A refusal names the field, as the reader of each system does.
 * 2. A description is refused for a field nobody knows: it may come from someone else.
 * ==============================================================================
 */

'use strict';

/** The fields of each kind of part, besides its kind and those its action takes. */
const FIELDS = Object.freeze({
	figure: ['metric'],
	text: ['text'],
	image: ['file'],
	button: ['action', 'label'],
	clock: []
});
const ALL = ['schema', 'id', 'name', 'title', 'size', 'color', 'transparency', 'parts'];

/** A text that says something and is no longer than allowed. */
const isSaid = (text, most) =>
	typeof text === 'string' && text.trim() !== '' && [...text].length <= most;

const strange = (object, fields) => Object.keys(object).find((key) => !fields.includes(key));

/** The field a part is refused for, or an empty text. */
function refusedPart(part, shared, metrics) {
	const kind = shared.kinds.find(({ id }) => id === part.kind);
	if (!kind) return 'kind';
	const action = shared.actions.find(({ id }) => id === part.action);
	if (part.kind === 'button' && !action) return 'action';
	const takes = action?.takes ? [action.takes] : [];
	const unknown = strange(part, ['kind', ...FIELDS[part.kind], ...takes]);
	if (unknown) return unknown;
	if (part.kind === 'figure') return metrics.includes(part.metric) ? '' : 'metric';
	if (part.kind === 'image') return new RegExp(shared.image.pattern).test(part.file) ? '' : 'file';
	const texts = part.kind === 'text' ? ['text'] : part.kind === 'button' ? ['label', ...takes] : [];
	return texts.find((field) => !isSaid(part[field], shared.lengths[field])) ?? '';
}

/**
 * The field a description is refused for.
 * @param {object} description A composed widget.
 * @param {object} shared What composed_widget.json allows.
 * @param {string[]} metrics The figures of widgets.json.
 * @returns {string} The name of the field, empty when the description is taken.
 */
function refused(description, shared, metrics) {
	if (description.schema !== shared.schema) return 'schema';
	const unknown = strange(description, ALL);
	if (unknown) return unknown;
	if (!new RegExp(shared.id).test(description.id)) return 'id';
	if (!isSaid(description.name, shared.lengths.name)) return 'name';
	if ('title' in description && !isSaid(description.title, shared.lengths.title)) return 'title';
	if (!shared.sizes.includes(description.size)) return 'size';
	if (!shared.colors.includes(description.color)) return 'color';
	if (!shared.transparency.includes(description.transparency)) return 'transparency';
	const { parts } = description;
	if (!Array.isArray(parts) || parts.length === 0) return 'parts';
	for (const part of parts) {
		const field = refusedPart(part, shared, metrics);
		if (field) return field;
	}
	const isCrowded = ({ id, most }) => parts.filter(({ kind }) => kind === id).length > most;
	return shared.kinds.some(isCrowded) ? 'parts' : '';
}

/** Whether a part holds what its user wrote or chose. */
const isPrivate = (part, shared) =>
	shared.kinds.find(({ id }) => id === part.kind).private ||
	shared.actions.some(({ id, private: own }) => own && id === part.action);

/**
 * The parts a system draws in a size.
 * @returns {{drawn: number[], left: number[]}} Their numbers, and those kept without being drawn.
 */
function shown(parts, { size, platform, locked }, shared) {
	const room = shared.rooms.find((it) => it.size === size);
	const taken = { parts: 0 };
	const drawn = [];
	const left = [];
	parts.forEach((part, at) => {
		const has = (list, name) => list.find(({ id }) => id === name).platforms.includes(platform);
		const isKnown =
			has(shared.kinds, part.kind) && (!part.action || has(shared.actions, part.action));
		const isBehind = part.kind === 'image';
		const count = taken[part.kind] ?? 0;
		if (!isKnown || count >= room[part.kind] || (!isBehind && taken.parts >= room.parts)) {
			left.push(at);
			return;
		}
		taken[part.kind] = count + 1;
		if (!isBehind) taken.parts += 1;
		if (!locked || !isPrivate(part, shared)) drawn.push(at);
	});
	return { drawn, left };
}

module.exports = { FIELDS, refused, shown };
