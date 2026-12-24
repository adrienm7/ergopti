// tools/test/lib/linux-updater-fixture-cases.cjs

/**
 * ==============================================================================
 * MODULE: Linux Updater Fixture Cases
 * DESCRIPTION:
 * Says which cases of a refused updater ownership or allocation fixture failed,
 * from the private log its runner (run-linux-updater-temp-native.cjs) keeps.
 * ==============================================================================
 */

'use strict';

const REASON_CHARS = 300;
/**
 * Names the cases a refused fixture failed and why, so a CI failure says which
 * assertion broke. Only the known case names and their assertion texts leave the
 * private log, on one line each, with every absolute path removed.
 * @param {string[]} labels The fixture's case names.
 * @param {object} result The owned child phase result.
 * @returns {string} One diagnostic line.
 */
function failedCases(labels, result) {
	const lines = typeof result?.stdout === 'string' ? result.stdout.split('\n') : [];
	const heads = labels.flatMap((label) => [
		['PASS native ' + label, label, true],
		['FAIL native ' + label, label, false]
	]);
	const seen = new Set();
	const failures = [];
	let failure = null;
	for (const line of lines) {
		const head = heads.find(([text]) => line === text || line.startsWith(text + ': '));
		if (head) {
			seen.add(head[1]);
			failure = head[2] ? null : { label: head[1], text: line.slice(head[0].length + 2) };
			if (failure) failures.push(failure);
		} else if (/^(RETAINED|Native updater temporary) /.test(line)) failure = null;
		else if (failure) failure.text += ' | ' + line.trim();
	}
	const said = failures.map(
		({ label, text }) =>
			label +
			' (' +
			text.replace(/(^|[^\w.])\/[^\s'",:;)]+/g, '$1<path>').slice(0, REASON_CHARS) +
			')'
	);
	const unseen = labels.filter((label) => !seen.has(label));
	return (
		(result && !result.error && result.signal == null ? 'exit ' + result.status : 'not closed') +
		(said.length ? '; failed: ' + said.join('; ') : '') +
		(unseen.length ? '; not reported: ' + unseen.join(', ') : '') +
		(result?.stderr ? '; stderr is not empty' : '')
	);
}

module.exports = { failedCases };
