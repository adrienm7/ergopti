// common/ui/hotstring_editor/personal_shown.js

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — What the Personal File Says
 * DESCRIPTION:
 * Turns personal_hotstrings.toml into the sections and the hotstrings the editor
 * shows on a phone, and finds where the file says each thing, for
 * personal_file.js, which writes it.
 * ==============================================================================
 */

/* global PERSONAL_TOML */
// Read by personal_file.js.
// eslint-disable-next-line no-unused-vars
const PERSONAL_SHOWN = (() => {
	'use strict';

	const toml = PERSONAL_TOML;

	const META = '_meta';
	const SECTIONS = 'sections';
	const ORDER = 'sections_order';
	const DESCRIPTION = 'description';
	/** What stands between two groups of the menu: no section. */
	const SEPARATOR = '-';

	const FLAGS = [
		'is_word',
		'auto_expand',
		'is_case_sensitive',
		'final_result',
		'is_case_sensitive_strict'
	];
	const sameNames = (one, other) =>
		one.length === other.length && one.every((name, index) => name === other[index]);

	/** The values the file says of itself, by their whole path. */
	function valuesOf(records) {
		let place = [];
		return records.flatMap((record) => {
			if (record.kind === 'header') {
				place = record.path;
				return [];
			}
			return [{ record, path: [...place, ...record.path] }];
		});
	}

	const valueAt = (records, path) =>
		valuesOf(records).find((each) => sameNames(each.path, path))?.record;

	/** One hotstring as the editor shows it, or null when the record is none. */
	function entryOf(record, isListed) {
		if (record.kind !== 'value' || record.path.length !== 1) return null;
		const [trigger] = record.path;
		if (typeof record.value === 'string')
			return isListed
				? shown({ trigger, output: record.value, is_word: true, final_result: true })
				: null;
		if (!record.members) return null;
		const { value } = record;
		if (typeof value.output !== 'string' && value.action === undefined) return null;
		return shown({ ...value, trigger });
	}

	/** An entry with a value for each thing the page asks. */
	function shown(value) {
		const entry = {
			trigger: value.trigger,
			output: typeof value.output === 'string' ? value.output : ''
		};
		for (const flag of FLAGS) entry[flag] = value[flag] === true;
		entry.template = value.template === true;
		entry.enabled = value.enabled !== false;
		if (value.alternatives !== undefined) entry.alternatives = value.alternatives;
		if (value.pick !== undefined) entry.pick = value.pick;
		if (typeof value.priority === 'number') entry.priority = value.priority;
		if (value.action !== undefined) {
			entry.action = value.action;
			if (value.workflow !== undefined) entry.workflow = value.workflow;
			entry.erase_trigger = value.erase_trigger !== false;
		}
		return entry;
	}

	/** The sections of hotstrings: their headers, their records and their rows. */
	function groupsOf(records) {
		const order = valueAt(records, [META, ORDER])?.value;
		const listed = new Set(Array.isArray(order) ? order : []);
		const groups = new Map();
		let group = null;
		for (const record of records) {
			if (record.kind !== 'header') {
				if (!group) continue;
				const entry = entryOf(record, listed.has(group.name));
				group.records.push({ record, entry });
				if (!entry) group.isForeign = true;
				continue;
			}
			group = null;
			// A table inside a section belongs to one of its parts: the rows around it may not move.
			for (const other of groups.values())
				if (
					record.path.length > other.path.length &&
					other.path.every((name, i) => name === record.path[i])
				)
					other.isForeign = true;
			if (record.path[0] === META || (!record.isList && record.path.length > 1)) continue;
			group = groups.get(record.name) ?? {
				name: record.name,
				path: record.path,
				headers: [],
				records: [],
				isForeign: false
			};
			group.headers.push(record);
			groups.set(record.name, group);
		}
		return { groups, order: Array.isArray(order) ? order : [] };
	}

	/** The name of a section as the user wrote it: a text, or anything else when the file translates it. */
	function descriptionOf(records, name) {
		const place = [META, SECTIONS, name];
		const record = valueAt(records, [...place, DESCRIPTION]) ?? valueAt(records, place);
		return record?.value;
	}

	/**
	 * What the editor shows of a file.
	 * @param {string|null} source - The file, or null when there is none yet.
	 * @returns {{sections_order: string[], sections: Object<string, {description: string, entries: object[]}>}|null}
	 *   Null when the file is no TOML: it cannot be edited.
	 */
	function read(source) {
		const records = toml.records(source ?? '');
		if (!records) return null;
		const { groups, order } = groupsOf(records);
		const names = order.filter((name) => name === SEPARATOR || groups.has(name));
		for (const name of groups.keys()) if (!names.includes(name)) names.push(name);
		const sections = {};
		for (const group of groups.values()) {
			const description = descriptionOf(records, group.name);
			sections[group.name] = {
				description: typeof description === 'string' ? description : group.name,
				entries: group.records.flatMap(({ entry }) => (entry ? [entry] : []))
			};
		}
		return { sections_order: names, sections };
	}

	return {
		META,
		SECTIONS,
		ORDER,
		DESCRIPTION,
		SEPARATOR,
		FLAGS,
		sameNames,
		valuesOf,
		valueAt,
		groupsOf,
		descriptionOf,
		read
	};
})();
