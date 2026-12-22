// tools/lib/hotstring-import-file.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import File Layer (Node)
 * DESCRIPTION:
 * What the `npm run migrate` command line needs beyond the shared parser:
 * where the app keeps personal_hotstrings.toml on this OS, the model the
 * editor would show for that file, a text edit that writes an applied import
 * into it while keeping every other byte (comments, tuning, hand-written
 * rows), and the backup and journal that let one command undo it.
 *
 * FEATURES & RATIONALE:
 * 1. Paths come from _shared/core/fs/data/paths/app_dirs.toml and
 *    manifest/products.json, the sources the drivers' generated tables come
 *    from, with the ConfigDirPath of paths.toml honoured on macOS and Windows.
 * 2. The edit renders rows exactly as the drivers' writer does
 *    (HOTSTRING_IMPORT.renderEntry) and is verified before anything is
 *    written: the edited text must parse and hold every applied row.
 * 3. A row to replace that spans several lines is refused with a clear error:
 *    the editor, which owns that rewrite, can replace it.
 * 4. Undo restores the backup only when the file is still the one the import
 *    wrote (same SHA-256), so a later edit is never overwritten.
 * ==============================================================================
 */

'use strict';

const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { shared } = require('./paths.cjs');
const products = require('./products.cjs');
const { loadCjsModule } = require('./load-cjs-module.cjs');

const TOML = loadCjsModule(shared('ui', 'vendor', 'smol-toml.js'));
const APP_DIRS = TOML.parse(
	fs.readFileSync(shared('core', 'fs', 'data', 'paths', 'app_dirs.toml'), 'utf8')
);
const PERSONAL_FILES = JSON.parse(
	fs.readFileSync(shared('hotstrings', 'data', 'catalogue', 'personal_files.json'), 'utf8')
);
const JOURNAL_NAME = `.${products.name('app', 'slug')}-import-undo.json`;
const PERSONAL_DESCRIPTION = 'Personal';

// ====================================
// ====================================
// ======= 1/ Locations ===============
// ====================================
// ====================================

/** The OS key of app_dirs.toml for a Node platform. */
function systemOf(platform) {
	const system = { win32: 'windows', darwin: 'macos', linux: 'linux' }[platform];
	if (!system) throw new Error(`migrate: no driver of the application runs on ${platform}`);
	return system;
}

/** Fills {app} and {xdg_app} in a path segment. */
function fillSegment(segment) {
	return segment
		.replace('{app}', products.name('app', APP_DIRS.app.folder_name_field))
		.replace('{xdg_app}', products.name('app', APP_DIRS.app.xdg_folder_name_field));
}

/** Resolves a base (an environment variable, HOME) with its XDG fallback. */
function resolveBase(base, fallback, env, home) {
	if (base === 'HOME') return home;
	// The XDG specification has a relative value ignored, as if it were unset.
	if (env[base] && (!fallback || path.posix.isAbsolute(env[base]))) return env[base];
	if (fallback) return path.join(home, ...fallback);
	throw new Error(`migrate: ${base} is not set`);
}

/**
 * The personal hotstrings file the app reads on this OS.
 * @param {Object} [options] - { platform, env, home } for the tests.
 * @returns {string} The absolute path.
 */
function personalFile(options = {}) {
	const platform = options.platform || process.platform;
	const env = options.env || process.env;
	const home = options.home || os.homedir();
	const system = systemOf(platform);
	const join = system === 'windows' ? path.win32.join : path.posix.join;
	let configDir;
	if (system === 'linux') {
		const xdg = APP_DIRS.xdg.linux;
		configDir = join(
			resolveBase(xdg.config_base, xdg.config_fallback, env, home),
			products.name('app', APP_DIRS.app.xdg_folder_name_field)
		);
	} else {
		const spec = APP_DIRS.config[system];
		const root = resolveBase(spec.base, null, env, home);
		configDir = join(root, ...spec.segments.map(fillSegment));
		const pathsFile = join(system === 'macos' ? home : root, ...spec.paths_file.map(fillSegment));
		if (fs.existsSync(pathsFile)) {
			const override = TOML.parse(fs.readFileSync(pathsFile, 'utf8'))[APP_DIRS.config.override_key];
			if (typeof override === 'string' && override.trim()) configDir = override.trim();
		}
	}
	return join(configDir, APP_DIRS.config.hotstrings_dir, APP_DIRS.config.personal_hotstrings_file);
}

/**
 * The folders a location of import_sources.json names on this machine: a
 * segment that ends with a star stands for every folder it starts.
 * @param {string} base - The absolute folder the location starts from.
 * @param {string[]} segments - The location's segments.
 * @param {Object} host - { paths, exists(path), list(folder) }.
 * @returns {string[]} The candidates, which may not exist.
 */
function expandLocation(base, segments, host) {
	let candidates = [base];
	for (const segment of segments) {
		candidates = candidates.flatMap((folder) => {
			if (!segment.endsWith('*')) return [host.paths.join(folder, segment)];
			if (!host.exists(folder)) return [];
			return [...host.list(folder)]
				.sort()
				.filter((name) => name.startsWith(segment.slice(0, -1)))
				.map((name) => host.paths.join(folder, name));
		});
	}
	return candidates;
}

/**
 * The tools of import_sources.json whose data folder exists here.
 * @param {Object} catalogue - import_sources.json.
 * The drivers' windows look the same locations up (import_detection.lua and
 * .ahk) and name a pattern's folder; the command line reads what it is given,
 * so it names each match.
 * @param {Object} [options] - { platform, env, home, exists(path), list(folder) }.
 * @returns {Array<{id: string, name: string, path: string}>} What was found.
 */
function detectInstalled(catalogue, options = {}) {
	const platform = options.platform || process.platform;
	const env = options.env || process.env;
	const home = options.home || os.homedir();
	const system = systemOf(platform);
	const paths = system === 'windows' ? path.win32 : path.posix;
	const exists = options.exists || fs.existsSync;
	const list = options.list || fs.readdirSync;
	const found = [];
	for (const row of catalogue.sources) {
		for (const location of (row.locations || {})[system] || []) {
			let base;
			try {
				base = resolveBase(location.base, location.fallback, env, home);
			} catch (_) {
				continue;
			}
			if (!paths.isAbsolute(base)) continue;
			const candidates = expandLocation(base, location.segments, { paths, exists, list });
			for (const candidate of candidates)
				if (exists(candidate)) found.push({ id: row.id, name: row.name, path: candidate });
		}
	}
	return found;
}

// ====================================
// ====================================
// ======= 2/ Model ===================
// ====================================
// ====================================

/**
 * The editor's model of a personal file: its sections in order with their
 * descriptions and entries.
 * @param {string} text - The file text ('' for a file that does not exist yet).
 * @returns {{sections: Array<Object>}} The model.
 */
function readModel(text) {
	const parsed = TOML.parse(text);
	const meta = parsed._meta || {};
	const descriptions = meta.sections || {};
	const order = Array.isArray(meta.sections_order) ? meta.sections_order : [];
	const names = [
		...order,
		...Object.keys(parsed).filter((name) => name !== '_meta' && !order.includes(name))
	];
	const sections = [];
	for (const name of names) {
		if (name === '-' || parsed[name] === undefined) continue;
		const tables = Array.isArray(parsed[name]) ? parsed[name] : [parsed[name]];
		const entries = [];
		for (const table of tables)
			for (const [trigger, value] of Object.entries(table))
				if (value && typeof value === 'object' && typeof value.output === 'string')
					entries.push(Object.assign({ trigger }, value));
		sections.push({
			name,
			description: typeof descriptions[name] === 'string' ? descriptions[name] : name,
			entries
		});
	}
	return { sections };
}

// ====================================
// ====================================
// ======= 3/ Text edit ===============
// ====================================
// ====================================

const HEADER = /^\s*\[\[?\s*([^\]]+?)\s*\]\]?\s*(#.*)?$/;

/** The header lines of a file: { index, name, array }. */
function headers(lines) {
	const list = [];
	lines.forEach((line, index) => {
		const match = HEADER.exec(line);
		if (match)
			list.push({ index, name: match[1].replace(/^"|"$/g, ''), array: /^\s*\[\[/.test(line) });
	});
	return list;
}

/** The line after the last line of the block that starts at a header. */
function blockEnd(lines, header) {
	const next = headers(lines).find((candidate) => candidate.index > header.index);
	let end = next ? next.index : lines.length;
	while (end > header.index + 1 && lines[end - 1].trim() === '') end--;
	return end;
}

/** The key a single-line row defines, or null. */
function rowKey(line) {
	if (!line.trim() || line.trim().startsWith('#') || HEADER.test(line)) return null;
	try {
		const keys = Object.keys(TOML.parse(line));
		return keys.length === 1 ? keys[0] : null;
	} catch (_) {
		return null;
	}
}

/** The first header of a name. */
const headerNamed = (lines, name) => headers(lines).find((header) => header.name === name);

/** Removes a row from the section the model read it from. */
function removeRow(lines, change) {
	for (const header of headers(lines)) {
		if (!header.array || header.name !== change.section) continue;
		const end = blockEnd(lines, header);
		for (let index = header.index + 1; index < end; index++)
			if (rowKey(lines[index]) === change.trigger) {
				lines.splice(index, 1);
				return;
			}
	}
	throw new Error(
		`migrate: the row « ${change.trigger} » spans several lines; replace it from the editor or choose keep or rename`
	);
}

/** Declares a new category: its place in the order, its description, its block. */
function addSection(lines, change, quote) {
	const meta = headerNamed(lines, '_meta');
	const metaEnd = blockEnd(lines, meta);
	const orderLine = lines
		.slice(meta.index + 1, metaEnd)
		.findIndex((line) => rowKey(line) === 'sections_order');
	if (orderLine < 0) lines.splice(metaEnd, 0, `sections_order = [${quote(change.name)}]`);
	else {
		const at = meta.index + 1 + orderLine;
		const order = TOML.parse(lines[at]).sections_order.concat(change.name);
		lines[at] = `sections_order = [${order.map(quote).join(', ')}]`;
	}
	if (!headerNamed(lines, '_meta.sections'))
		lines.splice(blockEnd(lines, headerNamed(lines, '_meta')), 0, '[_meta.sections]');
	lines.splice(
		blockEnd(lines, headerNamed(lines, '_meta.sections')),
		0,
		`${change.name} = ${quote(change.description)}`
	);
	lines.push('', `[[${change.name}]]`);
}

/** Adds a row after the last one of its section. */
function addRow(lines, change, Import) {
	const blocks = headers(lines).filter((header) => header.array && header.name === change.section);
	if (!blocks.length) throw new Error(`migrate: the file has no section ${change.section}`);
	lines.splice(blockEnd(lines, blocks[blocks.length - 1]), 0, Import.renderEntry(change.entry));
}

/**
 * Writes the changes of an applied import into the file text, keeping every
 * other line as it is.
 * @param {string} text - The current file text.
 * @param {Array<Object>} changes - apply().changes.
 * @param {Object} Import - HOTSTRING_IMPORT (for the row rendering).
 * @returns {string} The new text.
 */
function editText(text, changes, Import) {
	const eol = text.includes('\r\n') ? '\r\n' : '\n';
	const lines = text === '' ? [] : text.replace(/\r\n/g, '\n').replace(/\n$/, '').split('\n');
	const quote = (value) => `"${Import.tomlEscape(value)}"`;
	if (!headerNamed(lines, '_meta'))
		lines.unshift('[_meta]', `description = ${quote(PERSONAL_DESCRIPTION)}`, 'sections_order = []');

	for (const change of changes) {
		if (change.op === 'remove') removeRow(lines, change);
		else if (change.op === 'section') addSection(lines, change, quote);
		else if (change.op === 'add') addRow(lines, change, Import);
		else throw new Error(`migrate: unknown change ${change.op}`);
	}
	return lines.join(eol) + eol;
}

/**
 * Checks that an edited text parses and holds the expected model's rows.
 * @param {string} text - The edited text.
 * @param {Object} expected - apply().data.
 */
function verify(text, expected) {
	const model = readModel(text);
	const read = new Map(
		model.sections.flatMap((section) => section.entries.map((entry) => [entry.trigger, entry]))
	);
	for (const section of expected.sections)
		for (const entry of section.entries) {
			const found = read.get(entry.trigger);
			if (!found) throw new Error(`migrate: the edited file lost « ${entry.trigger} »`);
		}
	if (read.size !== expected.sections.reduce((count, section) => count + section.entries.length, 0))
		throw new Error('migrate: the edited file does not hold the expected number of rows');
}

// ====================================
// ====================================
// ======= 4/ Backup and undo =========
// ====================================
// ====================================

const sha256 = (text) => crypto.createHash('sha256').update(text).digest('hex');

/** A backup name the hotstring loaders skip (<stem>.backup-<stamp>.toml). */
function backupPath(file, date) {
	const stamp = date.toISOString().replace(/[-:]/g, '').replace(/\..*$/, '').replace('T', '-');
	const extension = PERSONAL_FILES.extension;
	return file.slice(0, -extension.length) + PERSONAL_FILES.backup_infix + stamp + extension;
}

/**
 * Writes the import: backup of the current file (when there is one), the new
 * text, and the journal undo() reads.
 * @param {string} file - The personal file.
 * @param {string} before - Its current text ('' when absent).
 * @param {string} after - The new text.
 * @param {Date} date - The import time.
 * @returns {{backup: ?string, journal: string}} What was written.
 */
function writeImport(file, before, after, date) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	const existed = fs.existsSync(file);
	const backup = existed ? backupPath(file, date) : null;
	if (backup) fs.copyFileSync(file, backup, fs.constants.COPYFILE_EXCL);
	const temporary = `${file}.import-${process.pid}.tmp`;
	fs.writeFileSync(temporary, after, 'utf8');
	fs.renameSync(temporary, file);
	const journal = path.join(path.dirname(file), JOURNAL_NAME);
	fs.writeFileSync(
		journal,
		JSON.stringify(
			{ file, backup, existed, written_sha256: sha256(after), date: date.toISOString() },
			null,
			'\t'
		) + '\n'
	);
	return { backup, journal };
}

/**
 * Undoes the last import of a personal file.
 * @param {string} file - The personal file.
 * @returns {string} What was done, for the user.
 */
function undo(file) {
	const journalFile = path.join(path.dirname(file), JOURNAL_NAME);
	if (!fs.existsSync(journalFile)) throw new Error('migrate: there is no import to undo here');
	const journal = JSON.parse(fs.readFileSync(journalFile, 'utf8'));
	const current = fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : null;
	if (current === null || sha256(current) !== journal.written_sha256)
		throw new Error('migrate: the file changed after the import; undo it from its backup by hand');
	if (journal.existed) fs.copyFileSync(journal.backup, file);
	else fs.unlinkSync(file);
	fs.unlinkSync(journalFile);
	return journal.existed ? `restored ${journal.backup}` : 'removed the file the import created';
}

module.exports = {
	personalFile,
	detectInstalled,
	readModel,
	editText,
	verify,
	writeImport,
	undo
};
