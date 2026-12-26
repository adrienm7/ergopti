// tools/lib/modules/format-versions.cjs

/**
 * ==============================================================================
 * MODULE: Versioned Formats
 * DESCRIPTION:
 * Checks manifest/formats.json, the register of every data format a package
 * ships or a user keeps (the Ergopti layout source, the catalogs), against the
 * files themselves and against the shape recorded for each version.
 *
 * FEATURES & RATIONALE:
 * 1. A shape is the set of field paths of a format with the types each holds,
 *    read from its files. A field added keeps every reader working and only
 *    asks to be recorded; a field gone, or holding a new type, breaks a reader,
 *    so the format needs its next version and a written migration.
 * 2. A table keyed by data (a language, a key, a trigger) is one path, « * »:
 *    without that, each new entry would read as a new field. The register names
 *    it (`data_keys`), unless a key of it could be no field's name.
 * 3. A `strict` format has readers that refuse a field they do not know, so a
 *    field added to it breaks them as a field gone would.
 * 4. Pure: the register, the files and the record are handed in, so the gate
 *    proves each rule on planted formats.
 * ==============================================================================
 */

'use strict';

const FIELDS = Object.freeze([
	'id',
	'files',
	'version',
	'field',
	'data_keys',
	'user_kept',
	'strict',
	'migrations'
]);
const FIELD_NAME = /^_?[a-z][a-zA-Z0-9]*(?:_[a-zA-Z0-9]+)*$/;

const isTable = (value) =>
	value !== null && typeof value === 'object' && !Array.isArray(value) && !(value instanceof Date);

/** The type name of a value, as a reader tells them apart. */
function typeOf(value) {
	if (value === null) return 'null';
	if (Array.isArray(value)) return 'list';
	if (value instanceof Date) return 'date';
	return typeof value === 'object' ? 'table' : typeof value;
}

/** Whether some table met at one path has a key no field would have. */
function keyedByData(tables) {
	return tables.some((table) => Object.keys(table).some((key) => !FIELD_NAME.test(key)));
}

/**
 * The shape of a format.
 * @param {unknown[]} documents Its files, parsed.
 * @param {string[]} [keyed] The paths of its tables keyed by data, "" for the file itself.
 * @param {Record<string, string[]>} [recorded] The shape recorded for it: a table
 *   it holds stays keyed by data, or by fields, as it was then.
 * @returns {Record<string, string[]>} Each field path to its sorted type names.
 */
function shapeOf(documents, keyed = [], recorded = {}) {
	const shape = {};
	const known = Object.keys(recorded);
	const visit = (values, at) => {
		if (at !== '') shape[at] = [...new Set(values.map(typeOf))].sort();
		const items = values.filter(Array.isArray).flat();
		if (items.length > 0) visit(items, `${at}[]`);
		const tables = values.filter(isTable).filter((table) => Object.keys(table).length > 0);
		if (tables.length === 0) return;
		const prefix = at === '' ? '' : `${at}.`;
		const children = known.filter((path) => path.startsWith(prefix));
		const byData =
			keyed.includes(at) ||
			(children.length > 0 ? children.includes(`${prefix}*`) : keyedByData(tables));
		const groups = new Map();
		for (const table of tables)
			for (const [key, value] of Object.entries(table)) {
				// A private table (_meta) beside the data is a field of its own.
				const name = byData && !key.startsWith('_') ? '*' : key;
				if (!groups.has(name)) groups.set(name, []);
				groups.get(name).push(value);
			}
		for (const [name, held] of groups) visit(held, `${prefix}${name}`);
	};
	visit(documents, '');
	return Object.fromEntries(Object.entries(shape).sort(([a], [b]) => (a < b ? -1 : 1)));
}

/**
 * The rows of a SQL schema as one document: each table of a prefix, its columns
 * and a value of the type each holds.
 * @param {string} text CREATE TABLE statements, one column a line.
 * @param {string} prefix The tables to read.
 * @returns {Record<string, Record<string, string|number>>}
 */
function readTables(text, prefix) {
	const tables = {};
	for (const [, name, body] of text.matchAll(
		/^CREATE TABLE IF NOT EXISTS (\w+) \(\n([\s\S]*?)\n\);/gm
	)) {
		if (!name.startsWith(prefix)) continue;
		tables[name] = {};
		for (const line of body.split('\n')) {
			const column = /^\s*([a-z]\w*)\s+(TEXT|INTEGER|REAL)\b/.exec(line);
			if (column) tables[name][column[1]] = column[2] === 'TEXT' ? '' : 0;
		}
	}
	return tables;
}

/**
 * What changed between two shapes of a format.
 * @returns {{breaking: string[], added: string[]}} In a reader's words.
 */
function compareShapes(before, after) {
	const breaking = [];
	const added = [];
	for (const [path, types] of Object.entries(before)) {
		if (after[path] === undefined) breaking.push(`${path} is gone`);
		else
			for (const type of after[path])
				if (!types.includes(type)) breaking.push(`${path} now holds a ${type}`);
	}
	for (const path of Object.keys(after)) if (before[path] === undefined) added.push(path);
	return { breaking, added };
}

/**
 * The problems of one register entry on its own.
 * @param {object} format
 * @returns {string[]}
 */
function entryProblems(format) {
	const problems = [];
	const unknown = Object.keys(format).filter((name) => !FIELDS.includes(name));
	if (unknown.length > 0) problems.push(`unknown field ${unknown.join(', ')}`);
	if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(format.id ?? '')) problems.push('id must be kebab-case');
	if (!Array.isArray(format.files) || format.files.length === 0)
		problems.push('files are expected');
	if (!Number.isInteger(format.version) || format.version < 1)
		problems.push('version must be a whole number from 1');
	const migrations = format.migrations ?? {};
	const listed = Object.keys(migrations).map(Number);
	for (const [version, text] of Object.entries(migrations))
		if (typeof text !== 'string' || text.trim().length < 20)
			problems.push(`the migration to version ${version} must say what a reader does`);
	if (listed.some((version) => !(version > 1 && version <= format.version)))
		problems.push('a migration names a version the format never had');
	if (listed.length > 0 && !listed.includes(format.version))
		problems.push(`the migration to version ${format.version} is not written`);
	return problems;
}

/** The files whose own version field disagrees with the register. */
function fieldProblems(format, files, documents) {
	if (!format.field) return [];
	return files.flatMap((file, index) => {
		const said = documents[index][format.field];
		return said === format.version
			? []
			: [`${file} says ${format.field} ${said}, the register ${format.version}`];
	});
}

/**
 * Judges the shape of a format against the recorded one.
 * @param {object} format Its register entry.
 * @param {object} shape The shape of its files.
 * @param {{version: number, shape: object}} [old] What was recorded.
 * @returns {{problem: string|null, refused: boolean}} A refused change is never recorded.
 */
function judgeShape(format, shape, old) {
	if (!old)
		return { problem: 'its shape is not recorded; run npm run formats:record', refused: false };
	if (format.version < old.version)
		return {
			problem: `version ${format.version} is older than the recorded ${old.version}`,
			refused: true
		};
	const { breaking, added } = compareShapes(old.shape, shape);
	if (format.strict) breaking.push(...added.splice(0).map((path) => `${path} is new`));
	if (format.version > old.version)
		return format.migrations?.[format.version]
			? { problem: 'its shape moved; run npm run formats:record', refused: false }
			: { problem: `the migration to version ${format.version} is not written`, refused: true };
	if (breaking.length > 0) {
		const more = breaking.length > 3 ? `; ${breaking.length - 3} more` : '';
		return {
			problem:
				`a reader of version ${old.version} breaks (${breaking.slice(0, 3).join('; ')}${more}). ` +
				'Raise the version and write its migration (recipe change-a-format.md)',
			refused: true
		};
	}
	return {
		problem: added.length > 0 ? 'its shape moved; run npm run formats:record' : null,
		refused: false
	};
}

/** The catalog files that no entry covers, or that two entries do. */
function coverageProblems(owners) {
	return [...owners].flatMap(([file, claims]) => {
		if (claims.length === 0)
			return [`${file}: no format of manifest/formats.json covers this file`];
		return claims.length > 1 ? [`${file}: covered twice, by ${claims.join(' and ')}`] : [];
	});
}

/**
 * Checks the register against the files and the recorded shapes.
 * @param {{schema: number, formats: object[], unversioned: object[]}} register
 * @param {{files: string[], match: (pattern: string, file: string) => boolean,
 *   read: (file: string) => object}} tree Every catalog file, and how to read one.
 * @param {Record<string, {version: number, shape: object}>} record
 * @returns {{problems: string[], record: object}} The problems, and the record as it
 *   should be; it keeps the old entry of a format whose change is refused.
 */
function check(register, tree, record) {
	const lists = [register.formats, register.unversioned];
	if (register.schema !== 1 || !lists.every(Array.isArray))
		return { problems: ['schema 1 with formats and unversioned lists expected'], record };
	const problems = [];
	const fresh = {};
	const owners = new Map(tree.files.map((file) => [file, []]));
	const claim = (patterns, owner) => {
		const claimed = new Set();
		for (const pattern of patterns) {
			const files = tree.files.filter((file) => tree.match(pattern, file));
			if (files.length === 0) problems.push(`${owner}: ${pattern} matches no file`);
			for (const file of files) claimed.add(file);
		}
		for (const file of claimed) owners.get(file).push(owner);
		return [...claimed].sort();
	};
	const ids = new Set();
	for (const format of register.formats) {
		const where = `format « ${format.id} »`;
		const own = entryProblems(format);
		if (ids.has(format.id)) own.push('id must be unique');
		ids.add(format.id);
		if (own.length === 0) {
			const files = claim(format.files, where);
			const documents = files.map((file) => tree.read(file));
			const old = record[format.id];
			const shape = shapeOf(documents, format.data_keys, old?.shape);
			const { problem, refused } = judgeShape(format, shape, old);
			own.push(...fieldProblems(format, files, documents));
			if (problem) own.push(problem);
			fresh[format.id] = refused ? old : { version: format.version, shape };
		}
		problems.push(...own.map((problem) => `${where}: ${problem}`));
	}
	for (const { files = [], reason } of register.unversioned) {
		const where = `unversioned ${files.join(', ')}`;
		if (typeof reason !== 'string' || reason.trim().length < 20)
			problems.push(`${where}: a reason is expected`);
		claim(files, where);
	}
	problems.push(...coverageProblems(owners));
	for (const id of Object.keys(record))
		if (!ids.has(id)) problems.push(`recorded format « ${id} » is not in the register`);
	return { problems, record: fresh };
}

module.exports = { check, readTables, shapeOf };
