// tools/codegen/settings/codegen-phone-parity.cjs

/**
 * ============================================================================
 * MODULE: Phone Parity Table Generator
 * DESCRIPTION:
 * Writes {ergoptia.docs}/phone-parity-table.md: every computer feature,
 * bindable action and navigation layer entry of the platform parity table,
 * and whether the Android and iOS keyboards have it, could have it or cannot,
 * from the rules of phone_parity.toml. `--check` fails when the table is stale,
 * when a computer row has no rule, when a rule owns no row, or when a cell
 * lacks its proof (a production file that spells the evidence, or a reason).
 * ============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const toml = require('smol-toml');
const repoPaths = require('../../lib/repo-paths.cjs');
const { escapeTableCell } = require('../../lib/text/text-escape.cjs');
const platformParity = require('./codegen-platform-parity.cjs');

const ROOT = repoPaths.findRepoRoot(__dirname);
const RULES_FILE = repoPaths.rel('ergoptia.shared', 'settings/data/features/phone_parity.toml');
const SELF = repoPaths.rel('tools.codegen', 'settings/codegen-phone-parity.cjs');
const OUT_MD = repoPaths.rel('ergoptia.docs', 'phone-parity-table.md');
const PHONES = { android: 'Android', ios: 'iOS' };
const STATUSES = {
	have: {
		mark: '✓',
		text: 'the phone does it; the evidence is the production file that spells it'
	},
	partial: { mark: '◐', text: 'the phone does it more coarsely; the reason says how' },
	could: { mark: '○', text: 'possible on the phone, not delivered yet: a parity gap to close' },
	cannot: {
		mark: '—',
		text: 'the phone gives a keyboard no way to do it, or the idea exists only on a computer'
	}
};
const PROVEN = new Set(['have', 'partial']);
const EXPLAINED = new Set(['partial', 'could', 'cannot']);
// The kinds of rows the phones are compared on: menu rows only draw these.
const KINDS = {
	feature: 'Features and settings',
	action: 'Bindable actions',
	layer: 'Navigation layer entries'
};

/** @param {string} rel Repository path. @returns {string|null} Content, or null when absent. */
function readSource(rel) {
	const absolute = path.join(ROOT, rel);
	return fs.existsSync(absolute) ? fs.readFileSync(absolute, 'utf8') : null;
}

/**
 * The rule that owns one phone's cell of a row: the longest rule whose name is
 * the row's path or a prefix of it ending at a dot, among those naming that phone.
 * @param {string} rowPath Row path.
 * @param {object} rules Rules by name.
 * @param {string} phone Phone id.
 * @returns {string|null} Rule name.
 */
function ownerRule(rowPath, rules, phone) {
	let best = null;
	for (const name of Object.keys(rules))
		if (
			rules[name][phone] &&
			(rowPath === name || rowPath.startsWith(`${name}.`)) &&
			(!best || name.length > best.length)
		)
			best = name;
	return best;
}

/**
 * Checks one cell and resolves its evidence to a repository path.
 * @returns {string[]} Errors.
 */
function checkCell(cell, { sources, where, cache }) {
	const errors = [];
	if (!STATUSES[cell.status]) return [`${where}: unknown status ${JSON.stringify(cell.status)}`];
	if (EXPLAINED.has(cell.status) && !(typeof cell.reason === 'string' && cell.reason.trim()))
		errors.push(`${where}: a ${cell.status} cell needs a reason`);
	if (PROVEN.has(cell.status)) {
		const match = /^([a-z_]+)\/([^#]+)#(.+)$/.exec(cell.evidence || '');
		if (!match || !sources[match[1]]) {
			errors.push(`${where}: evidence must be « source/file#text » with a source of [sources]`);
			return errors;
		}
		const file = `${sources[match[1]]}/${match[2]}`;
		if (!(file in cache)) cache[file] = readSource(file);
		if (cache[file] === null) errors.push(`${where}: evidence file ${file} does not exist`);
		else if (!cache[file].includes(match[3]))
			errors.push(`${where}: ${file} does not spell ${JSON.stringify(match[3])}`);
		cell.file = file;
		cell.text = match[3];
	} else if (cell.evidence) errors.push(`${where}: a ${cell.status} cell takes no evidence`);
	return errors;
}

/** @returns {{rows: Array<object>, en: object}} The computer rows and the English locale. */
function computerRows() {
	const platform = platformParity.build();
	if (platform.errors.length)
		throw new Error(`Platform parity rules broken:\n  - ${platform.errors.join('\n  - ')}`);
	return { rows: platform.table, en: platform.locales.en };
}

/** @param {object} row Platform row. @returns {boolean} Whether a computer has the row. */
function isComputerFeature(row) {
	return (
		Boolean(KINDS[row.kind]) &&
		Object.values(row.cells).some((state) => state.status !== 'unavailable')
	);
}

/**
 * Gives each computer row its phone cells; a cell is the rule's own object.
 * @returns {Array<object>} Rows with `phones`.
 */
function projectRows(rows, rules, { errors, used }) {
	const table = [];
	for (const row of rows.filter(isComputerFeature)) {
		const phones = {};
		for (const phone of Object.keys(PHONES)) {
			const name = ownerRule(row.path, rules, phone);
			if (!name)
				errors.push(`${row.path}: no rule of ${RULES_FILE} says what ${PHONES[phone]} does`);
			else {
				used.add(`${name}/${phone}`);
				phones[phone] = rules[name][phone];
			}
		}
		table.push({ ...row, phones });
	}
	return table;
}

/** Checks every rule: known keys, an owned row, and the proof of each cell. */
function checkRules(rules, sources, { errors, used }) {
	const cache = {};
	for (const [name, rule] of Object.entries(rules)) {
		for (const key of Object.keys(rule))
			if (!PHONES[key] && key !== 'note') errors.push(`rule ${name}: unknown key ${key}`);
		for (const phone of Object.keys(PHONES).filter((id) => rule[id])) {
			if (!used.has(`${name}/${phone}`)) errors.push(`rule ${name}: owns no ${PHONES[phone]} cell`);
			errors.push(...checkCell(rule[phone], { sources, where: `rule ${name} (${phone})`, cache }));
		}
	}
}

/**
 * Builds and validates the table.
 * @param {{rows?: Array<object>, rules?: object, en?: object}} [input] Fixtures for the tests.
 * @returns {{table: Array<object>, errors: string[], en: object}} Result.
 */
function build(input = {}) {
	const { rows, en } = input.rows ? { rows: input.rows, en: input.en || {} } : computerRows();
	const declared = input.rules || toml.parse(fs.readFileSync(path.join(ROOT, RULES_FILE), 'utf8'));
	const rules = declared.rules || {};
	const sources = Object.fromEntries(
		Object.entries(declared.sources || {}).map(([name, folder]) => [name, repoPaths.expand(folder)])
	);
	const state = { errors: [], used: new Set() };
	const table = projectRows(rows, rules, state);
	checkRules(rules, sources, state);
	return { table, errors: state.errors, en };
}

/** @param {object} cell Phone cell. @returns {string} Markdown. */
function cellText(cell) {
	const mark = STATUSES[cell.status].mark;
	const link = cell.file
		? ` [${path.basename(cell.file)}](${path.relative(path.dirname(OUT_MD), cell.file).replace(/\\/g, '/')})`
		: '';
	const reason = cell.reason ? ` ${cell.reason}` : '';
	return escapeTableCell(`${mark}${link}${reason}`);
}

/** @param {object} row Table row. @param {object} en English locale. @returns {string} Label. */
function label(row, en) {
	return (row.label_key && en[row.label_key]) || row.id || row.path;
}

/**
 * Renders the Markdown table.
 * @param {Array<object>} table Rows.
 * @param {object} en English locale.
 * @returns {string} Markdown.
 */
function render(table, en) {
	const lines = [
		`<!-- Generated by ${SELF}. Do not edit. -->`,
		'',
		'# Phone parity table',
		'',
		`Every computer feature and setting, bindable action and navigation layer entry of the [platform parity table](platform-parity-table.md) that Windows, macOS or Linux has, and whether the Android and iOS keyboards have it. The rules live in [phone_parity.toml](${path.relative(path.dirname(OUT_MD), RULES_FILE)}); regenerate with \`node ${SELF}\`. \`npm run test:phone-parity\` fails when this file is stale, when a new computer row has no rule, or when a cell lacks its evidence or its reason.`,
		'',
		...Object.entries(STATUSES).map(
			([status, { mark, text }]) => `- ${mark} **${status}**: ${text}.`
		),
		'',
		'## Counts',
		'',
		'| Phone | Have | Partial | Could | Cannot |',
		'| --- | ---: | ---: | ---: | ---: |'
	];
	for (const [phone, name] of Object.entries(PHONES)) {
		const count = (status) => table.filter((row) => row.phones[phone].status === status).length;
		lines.push(
			`| ${name} | ${count('have')} | ${count('partial')} | ${count('could')} | ${count('cannot')} |`
		);
	}
	for (const [kind, title] of Object.entries(KINDS)) {
		const rows = table.filter((row) => row.kind === kind);
		lines.push(
			'',
			`## ${title} (${rows.length})`,
			'',
			'| Entry | Label | Android | iOS |',
			'| --- | --- | --- | --- |'
		);
		for (const row of rows)
			lines.push(
				`| \`${row.path}\` | ${escapeTableCell(label(row, en))} | ${cellText(row.phones.android)} | ${cellText(row.phones.ios)} |`
			);
	}
	return `${lines.join('\n')}\n`;
}

/** Builds, validates and renders; throws on the first broken rule. */
function output() {
	const { table, errors, en } = build();
	if (errors.length) throw new Error(`Phone parity rules broken:\n  - ${errors.join('\n  - ')}`);
	// The formatter resolves its configuration from the other table, in the same folder.
	return platformParity.format(render(table, en));
}

/** Fails when the committed table differs from a fresh render. */
function check() {
	if (readSource(OUT_MD) !== output()) throw new Error(`${OUT_MD} is stale; run node ${SELF}`);
}

if (require.main === module) {
	if (process.argv.includes('--check')) check();
	else fs.writeFileSync(path.join(ROOT, OUT_MD), output());
}

module.exports = { build, check, output, ownerRule, render };
