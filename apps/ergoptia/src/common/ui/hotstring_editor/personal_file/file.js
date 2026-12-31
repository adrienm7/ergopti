// common/ui/hotstring_editor/personal_file/file.js

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Personal File
 * DESCRIPTION:
 * Writes what the editor saves into personal_hotstrings.toml, on a phone. With
 * shown.js, which reads it, it is the port of personal_model.lua and
 * replays the same cases (personal_editor_preservation.json): comments,
 * settings and fields the editor does not show stay as they are.
 *
 * FEATURES & RATIONALE:
 * 1. The file is written again from its own text, then read back: a result that
 *    does not say what was asked is refused, never given.
 * 2. The keyboard adds hotstrings while the page is open. What it added since the
 *    page read the file joins what the page saves (`joined`), so neither writer
 *    loses an addition of the other.
 * ==============================================================================
 */

/* global PERSONAL_TOML, PERSONAL_SHOWN */
// Read by the bridge of the phones' page.
const PERSONAL_FILE = (() => {
	'use strict';

	const toml = PERSONAL_TOML;

	const { META, SECTIONS, ORDER, DESCRIPTION, SEPARATOR, FLAGS } = PERSONAL_SHOWN;
	const { sameNames, valuesOf, valueAt, groupsOf, descriptionOf, read } = PERSONAL_SHOWN;

	/** The fields the editor writes, in the order of the file. */
	const OWNED = [
		'output',
		...FLAGS,
		'template',
		'alternatives',
		'pick',
		'priority',
		'action',
		'workflow',
		'erase_trigger',
		'enabled'
	];

	class Refusal extends Error {}

	const refuse = (reason) => {
		throw new Refusal(reason);
	};

	// ===================================
	// ======= 1/ What is written ========
	// ===================================

	/** A text as the file keeps it: line breaks and keys by their names. */
	function stored(text, isTemplate, spellings) {
		const [enter, tab] = isTemplate ? ['{enter}', '{tab}'] : ['{Enter}', '{Tab}'];
		const kept = text.replace(/\r\n|\r|\n/g, enter).replace(/\t/g, tab);
		if (isTemplate) return kept;
		return kept.replace(/\{([^}]+)\}/g, (whole, name) => {
			const spelling = spellings[name.toLowerCase()];
			return spelling ? `{${spelling}}` : whole;
		});
	}

	/** The fields of an entry as the file keeps them; one that says the usual is left out. */
	function fieldsOf(entry, spellings) {
		const fields = { output: stored(entry.output, entry.template === true, spellings) };
		for (const flag of FLAGS) fields[flag] = entry[flag] === true;
		if (entry.template === true) fields.template = true;
		if (entry.alternatives?.length)
			fields.alternatives = entry.alternatives.map((text) => stored(text, true, spellings));
		if (entry.pick !== undefined && entry.pick !== null) fields.pick = entry.pick;
		if (typeof entry.priority === 'number') fields.priority = entry.priority;
		if (entry.action) {
			fields.action = entry.action;
			if (entry.workflow) fields.workflow = entry.workflow;
			if (entry.erase_trigger === false) fields.erase_trigger = false;
		}
		if (entry.enabled === false) fields.enabled = false;
		return fields;
	}

	/** Whether two entries say the same. */
	const isSame = (one, other, spellings) =>
		one.trigger === other.trigger &&
		one.output === other.output &&
		JSON.stringify({ ...fieldsOf(one, spellings), output: '' }) ===
			JSON.stringify({ ...fieldsOf(other, spellings), output: '' });

	/** The line of an entry, with the fields and the comment its record already had. */
	function lineOf(entry, record, eol, spellings) {
		const fields = fieldsOf(entry, spellings);
		const written = OWNED.filter((name) => name in fields).map(
			(name) => `${name} = ${toml.spelled(fields[name])}`
		);
		for (const [name, member] of record?.members ?? [])
			if (!OWNED.includes(name)) written.push(member.source.trim());
		const comment = record?.comment ? ` ${record.comment}` : '';
		return `${toml.spelled(entry.trigger)} = { ${written.join(', ')} }${comment}${record ? record.eol : eol}`;
	}

	function checkEntries(entries) {
		const seen = new Set();
		if (!Array.isArray(entries)) refuse('invalid-personal-row');
		for (const entry of entries) {
			const isWhole =
				typeof entry?.trigger === 'string' &&
				entry.trigger !== '' &&
				typeof entry.output === 'string' &&
				!seen.has(entry.trigger);
			if (!isWhole) refuse('invalid-personal-row');
			seen.add(entry.trigger);
		}
	}

	/** The sections asked for, in their order. */
	function wantedOf(model) {
		const wanted = new Map();
		for (const name of model.sections_order) {
			if (name === SEPARATOR) continue;
			if (wanted.has(name) || !model.sections[name] || !toml.isPath(name))
				refuse('invalid-personal-section');
			checkEntries(model.sections[name].entries);
			wanted.set(name, model.sections[name]);
		}
		for (const name of Object.keys(model.sections))
			if (!wanted.has(name)) refuse('unlisted-personal-section');
		return wanted;
	}

	/** The text of a file, changed by places: what each one becomes, and what comes after it. */
	class Patch {
		constructor(source, eol) {
			this.source = source;
			this.eol = eol;
			this.changes = [];
		}

		replace(record, text) {
			this.changes.push({ start: record.start, end: record.end, text });
		}

		/** Puts whole lines after a record. */
		after(record, text) {
			this.changes.push({ start: record.end, end: record.end, text });
		}

		result() {
			let [text, at] = ['', this.source.startsWith('\ufeff') ? 1 : 0];
			const add = (part) => {
				if (part && text && !text.endsWith('\n')) text += this.eol;
				text += part;
			};
			const sorted = this.changes
				.map((change, index) => ({ ...change, index }))
				.sort((a, b) => a.start - b.start || a.end - b.end || a.index - b.index);
			for (const change of sorted) {
				add(this.source.slice(at, change.start));
				add(change.text);
				at = change.end;
			}
			add(this.source.slice(at));
			return this.source.slice(0, this.source.startsWith('\ufeff') ? 1 : 0) + text;
		}
	}

	/** Writes the rows of the sections a file has; gives those to write in new ones. */
	function writeRows(patch, groups, wanted, spellings) {
		const owned = new Map();
		for (const group of groups.values())
			for (const row of group.records)
				if (row.entry) owned.set(JSON.stringify([group.name, row.entry.trigger]), row);
		const claimed = new Map();
		const claim = (section, entry) => {
			const from =
				entry._origin ?? (entry._identity_new ? null : { section, trigger: entry.trigger });
			const row = from && owned.get(JSON.stringify([from.section, from.trigger]));
			if (entry._origin && (!row || claimed.has(row))) refuse('invalid-personal-origin');
			if (row && !claimed.has(row)) claimed.set(row, { section, entry });
			else return null;
			return row;
		};
		const rows = new Map();
		// A row that says where it comes from is served first.
		for (const isOrigin of [true, false])
			for (const [name, section] of wanted)
				for (const entry of section.entries)
					if (Boolean(entry._origin) === isOrigin) rows.set(entry, claim(name, entry));
		const lineFor = (entry) => {
			const row = rows.get(entry);
			if (!row) return lineOf(entry, null, patch.eol, spellings);
			if (isSame(row.entry, entry, spellings))
				return patch.source.slice(row.record.start, row.record.end);
			return lineOf(entry, row.record, patch.eol, spellings);
		};
		const ended = (line) => (line.endsWith('\n') ? line : line + patch.eol);
		for (const group of groups.values()) {
			const section = wanted.get(group.name);
			if (!section && group.isForeign) refuse('unowned-personal-section');
			writeGroup(patch, group, section, rows, claimed, lineFor, ended);
		}
		return (section) => section.entries.map((entry) => ended(lineFor(entry))).join('');
	}

	/** Writes again the rows that stay where they are (none when `lineFor` is null) and takes the others out. */
	function replaceRows(patch, group, claimed, lineFor) {
		for (const row of group.records) {
			if (!row.entry) continue;
			const taken = claimed.get(row);
			// The comment of a hotstring that goes is not the editor's to remove.
			const left = !taken && row.record.comment ? row.record.comment + row.record.eol : '';
			const isKept = lineFor && taken?.section === group.name;
			patch.replace(row.record, isKept ? lineFor(taken.entry) : left);
		}
	}

	function writeGroup(patch, group, section, rows, claimed, lineFor, ended) {
		const entries = section?.entries ?? [];
		const here = new Set(group.records.map(({ record }) => record));
		const stays = entries.filter((entry) => here.has(rows.get(entry)?.record));
		const isInOrder = stays.every(
			(entry, index) =>
				!index || rows.get(stays[index - 1]).record.start < rows.get(entry).record.start
		);
		if (!isInOrder && group.isForeign) refuse('unowned-personal-order');
		replaceRows(patch, group, claimed, isInOrder ? lineFor : null);
		if (!section) {
			for (const header of group.headers)
				patch.replace(header, header.comment ? header.comment + header.eol : '');
			return;
		}
		const lineOfNew = (entry) => ended(lineFor(entry));
		if (!isInOrder) return patch.after(group.headers[0], entries.map(lineOfNew).join(''));
		const isFirstNew = stays.length > 0 && entries.indexOf(stays[0]) > 0;
		const lastOf = (list) => list[list.length - 1];
		const last = lastOf(group.records)?.record ?? lastOf(group.headers);
		let before = isFirstNew ? group.headers[0] : last;
		for (const entry of entries) {
			if (stays.includes(entry)) before = rows.get(entry).record;
			else patch.after(before, lineOfNew(entry));
		}
	}

	/** Two names that only their case tells apart would be two owners of one setting. */
	function checkAliases(records, targets) {
		const known = records.flatMap((record) => (record.kind === 'header' ? [record.path] : []));
		known.push(...valuesOf(records).map(({ path }) => path));
		for (const target of targets)
			for (const path of known)
				for (let index = 0; index < Math.min(path.length, target.length); index++) {
					if (path[index] === target[index]) continue;
					if (path[index].toLowerCase() === target[index].toLowerCase())
						refuse('ambiguous-personal-metadata');
					break;
				}
	}

	/** Gives values to what the file says of itself, one after the other. */
	function writeMeta(source, updates, eol) {
		let text = source;
		for (const { table, name, value } of updates) {
			const records = toml.records(text) ?? refuse('invalid-personal-candidate');
			const patch = new Patch(text, eol);
			const line = `${name === ORDER || name === DESCRIPTION ? name : toml.spelled(name)} = ${toml.spelled(value)}`;
			const found = valueAt(records, [...table, name]);
			if (found) {
				const [head, end] = [text.slice(found.start, found.from), text.slice(found.to, found.end)];
				if (JSON.stringify(found.value) !== JSON.stringify(value))
					patch.replace(found, head + toml.spelled(value) + end);
				text = patch.result();
				continue;
			}
			const header = records.findIndex(
				(record) => record.kind === 'header' && !record.isList && sameNames(record.path, table)
			);
			if (header >= 0) {
				const next = records.findIndex(
					(record, index) => index > header && record.kind === 'header'
				);
				patch.after(records[(next < 0 ? records.length : next) - 1], line + eol);
			} else {
				// A new table comes after what the file already says of itself, before the hotstrings.
				const says = records
					.map((record) => record.kind === 'header' && record.path[0] === META)
					.lastIndexOf(true);
				const next = records.findIndex((record, index) => index > says && record.kind === 'header');
				const last = says < 0 ? null : records[(next < 0 ? records.length : next) - 1];
				const block = `[${table.map((each) => (/^[\w-]+$/.test(each) ? each : toml.spelled(each))).join('.')}]${eol}${line}${eol}`;
				if (last) patch.after(last, eol + block);
				else {
					const start = text.startsWith('\ufeff') ? 1 : 0;
					patch.changes.push({ start, end: start, text: block + (text.length > start ? eol : '') });
				}
			}
			text = patch.result();
		}
		return text;
	}

	/** What the file has to say of itself for the sections asked. */
	function metaOf(records, model, wanted, isNew) {
		const updates = [{ table: [META], name: ORDER, value: model.sections_order }];
		if (isNew)
			updates.push({ table: [META], name: DESCRIPTION, value: model.meta?.description ?? '' });
		for (const [name, section] of wanted) {
			const now = descriptionOf(records, name);
			const asked = typeof section.description === 'string' ? section.description : name;
			if (now !== undefined && typeof now !== 'string') {
				if (asked !== name) refuse('unowned-personal-description');
				continue;
			}
			const table = [META, SECTIONS, name];
			const hasTable = records.some(
				(record) => record.kind === 'header' && sameNames(record.path, table)
			);
			updates.push(
				hasTable
					? { table, name: DESCRIPTION, value: asked }
					: { table: table.slice(0, 2), name, value: asked }
			);
		}
		return updates;
	}

	/** Refuses a result that does not say what was asked. */
	function check(text, model, wanted, spellings) {
		const said = read(text) ?? refuse('invalid-personal-candidate');
		for (const [name, section] of wanted) {
			const entries = said.sections[name]?.entries ?? [];
			const isWhole =
				entries.length === section.entries.length &&
				section.entries.every((entry, index) => {
					const asked = {
						...entry,
						output: stored(entry.output, entry.template === true, spellings)
					};
					const found = entries[index];
					return isSame(found, entry, spellings) || isSame(found, asked, spellings);
				});
			if (!isWhole) refuse('personal-projection-mismatch');
		}
		if (JSON.stringify(said.sections_order) !== JSON.stringify(model.sections_order))
			refuse('personal-projection-mismatch');
	}

	function prepared(source, model, spellings) {
		const isNew = source === null;
		const before = source ?? '';
		const records = toml.records(before) ?? refuse('malformed-personal-source');
		const wanted = wantedOf(model);
		const eol = before.includes('\r\n') ? '\r\n' : '\n';
		const updates = metaOf(records, model, wanted, isNew);
		checkAliases(
			records,
			updates.map(({ table, name }) => [...table, name])
		);
		const { groups } = groupsOf(records);
		const patch = new Patch(before, eol);
		const linesOf = writeRows(patch, groups, wanted, spellings);
		let text = patch.result();
		const added = [...wanted]
			.filter(([name]) => !groups.has(name))
			.map(([name, section]) => `[[${name}]]${eol}${linesOf(section)}`);
		if (added.length && text && !text.endsWith('\n')) text += eol;
		text = writeMeta(text + added.join(eol), updates, eol);
		check(text, model, wanted, spellings);
		return text;
	}

	/**
	 * The file once the editor saved.
	 * @param {string|null} source - The file the editor read, or null when there was none.
	 * @param {object} model - The sections and their order, as `read` gives them. An entry that moved or changed its
	 *   abbreviation says where it was in `_origin` ({section, trigger}).
	 * @param {Object<string, string>} spellings - The name of each key, by each of its names in small letters.
	 * @returns {{text: string}|{refusal: string}} The new file, or why nothing may be written.
	 */
	function write(source, model, spellings) {
		try {
			return { text: prepared(source, model, spellings) };
		} catch (error) {
			if (error instanceof Refusal) return { refusal: error.message };
			throw error;
		}
	}

	// =====================================
	// ======= 2/ Two writers ==============
	// =====================================

	/**
	 * What the editor saves, with what the keyboard added since the editor read the file.
	 * @param {string|null} base - The file the editor read.
	 * @param {string} now - The file as it is.
	 * @param {object} model - What the editor saves.
	 * @returns {object|null} The model to write over `now`, or null when something else than an addition changed: the
	 *   editor then has to read the file again.
	 */
	function joined(base, now, model) {
		const [before, after] = [read(base), read(now)];
		if (!before || !after) return null;
		const sections = { ...model.sections };
		const order = [...model.sections_order];
		const used = new Set(
			Object.values(sections).flatMap(({ entries }) => entries.map((entry) => entry.trigger))
		);
		for (const [name, section] of Object.entries(after.sections)) {
			const known = before.sections[name]?.entries ?? [];
			const added = section.entries.filter(
				(entry) => !known.some((each) => each.trigger === entry.trigger)
			);
			const rest = section.entries.filter((entry) => !added.includes(entry));
			if (JSON.stringify(rest) !== JSON.stringify(known)) return null;
			// The page may have given the same abbreviation meanwhile: what it shows is what the user sees.
			const kept = added.filter((entry) => !used.has(entry.trigger));
			if (!kept.length) continue;
			if (!sections[name]) order.push(name);
			const held = sections[name] ?? { description: section.description, entries: [] };
			sections[name] = { ...held, entries: [...held.entries, ...kept] };
		}
		const isWhole = Object.keys(before.sections).every((name) => after.sections[name]);
		return isWhole ? { ...model, sections_order: order, sections } : null;
	}

	return { read, write, joined };
})();
