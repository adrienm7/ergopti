// tools/lib/path-literals/data.cjs

/**
 * ==============================================================================
 * MODULE: Path Literals Of Data
 * DESCRIPTION:
 * Turns the path literals of a data file into `{id}/rest`, once its reader
 * expands the ids. A data file cannot call a reader, so the file that loads it
 * does; the list below says which ones do.
 *
 * FEATURES & RATIONALE:
 * 1. A listed file is rewritten whole and stays so: a path added to it later is
 *    rewritten by the next run.
 * 2. In any JSON file, a key that starts with "$" or "_", or named
 *    "description", documents the data for a person: its text takes the ids
 *    with no reader.
 * 3. The readers expand an id wherever it stands, in a sentence too.
 * ==============================================================================
 */

'use strict';

const { isWritten } = require('./hits.cjs');

/** The data files whose reader expands the ids, by path template. */
const EXPANDED = Object.freeze([
	'{analyzer}/catalog/common/layout_library.json',
	'{analyzer}/catalog/common/sources.json',
	'{corpus}/catalog/common/register.json',
	'{dictionary.package}/catalog/common/dictionaries/sources.json',
	'{ergoptia.shared}/core/logger/data/vocabulary.json',
	'{ergoptia.shared}/core/network/data/owned_runtimes.json',
	'{ergoptia.shared}/core/ports/adapters.json',
	'{ergoptia.shared}/settings/data/features/behaviors.json',
	'{ergoptia.shared}/settings/data/features/linux_evidence.json',
	'{ergoptia.shared}/settings/data/features/platform_parity.toml',
	'{ergoptia.shared}/tests/corpus/contract_conversion_ledger.json',
	'{ergoptia.windows}/platform/script_native/script_assemblies/assemblies.json',
	'{tools.ci}/security/download-sites.json',
	'{tools.ci}/security/shipped-av-surface.json',
	'{tools}/data/wordlists/sources.json',
	'{tools.lint}/baselines/log-vocabulary-free-form-baseline.json',
	'{tools.test}/fixtures/field-log-analyse/vectors.json',
	'{tools.test}/site-semantic-html-allowlist.json'
]);

/** The text a JSON line writes under a key that documents it. */
const DOCUMENTATION = /^\s*"(?:[$_][^"]*|description)"\s*:\s*"/;

/** The line that holds a place, and where it starts. */
function lineAt(text, index) {
	const start = text.lastIndexOf('\n', index) + 1;
	return { start, line: text.slice(start, `${text}\n`.indexOf('\n', index)) };
}

/** Why a hit of a data file stays, or null. */
function dataReason(text, hit, isExpanded) {
	const { start, line } = lineAt(text, hit.index);
	const documented = DOCUMENTATION.exec(line);
	if (!hit.id) return 'a former path, kept on purpose or stale';
	if (!isWritten(hit)) return 'folder names or a Windows spelling in data';
	if (documented && hit.index - start >= documented[0].length) return null;
	if (!isExpanded) return 'data: its reader must expand the ids first';
	return null;
}

/**
 * Plans the edits of one data file.
 * @param {{text: string, isExpanded: boolean}} file Its text, and whether its reader expands ids.
 * @param {object[]} hits Its path literals, each with its id.
 * @returns {{edits: object[], left: {hit: object, reason: string}[], done: number}}
 */
function planData({ text, isExpanded }, hits) {
	const edits = [];
	const left = [];
	for (const hit of hits) {
		const reason = dataReason(text, hit, isExpanded);
		if (reason) left.push({ hit, reason });
		else edits.push({ start: hit.index, end: hit.index + hit.match.length, text: `{${hit.id}}` });
	}
	return { edits, left, done: edits.length };
}

module.exports = { EXPANDED, planData };
