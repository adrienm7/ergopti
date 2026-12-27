// tools/test/lib/check-outputs.cjs

/**
 * ==============================================================================
 * MODULE: What A Red JS Check Says
 * DESCRIPTION:
 * Compares the output of a red check with the one it gives on the base of the
 * change, line by line. A check red on both sides can say something new: a
 * ratchet already red hid each count added after it.
 *
 * FEATURES & RATIONALE:
 * 1. What changes from one run to the next is taken out of a line: the checkout,
 *    temporary paths, durations, clock times, addresses, ports, process ids,
 *    progress counters, line numbers and the order. Call stacks and passed cases
 *    are left out.
 * 2. The same line twice counts twice, so a second finding in a file is new.
 * 3. A check that was killed did not say everything: it is never excused.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { stripVTControlCharacters } = require('node:util');

/** Lines that tell no failure: a timing, a call stack, a passed case, Node's own banner. */
const SILENT =
	/^(?:# lua_timing .*|at .+(?::\d+|<anonymous>|native)\)?(?: \{)?|(?:ok|pass(?:ed)?|\[ok\]|✓|✅|✔)(?:\s.*)?|Node\.js v[\d.]+|[\^~\s]*)$/i;

/** What a line holds that another run would not repeat, and what stands for it. */
const VARYING = [
	[/\b\d{4}-\d\d-\d\d[T ]\d\d:\d\d(?::\d\d(?:\.\d+)?)?Z?/g, '<time>'],
	[/\b1[5-9]\d{11}\b/g, '<time>'],
	[/\b\d\d:\d\d:\d\d(?:\.\d+)?\b/g, '<time>'],
	[/\b\d+(?:\.\d+)? ?(?:ms|s|sec|seconds?|min|minutes?)\b/g, '<duration>'],
	[/\b((?:duration|elapsed)_ms\W+)\d+(?:\.\d+)?/g, '$1<duration>'],
	[/\b0x[0-9a-f]+\b/gi, '<address>'],
	// The six characters mkdtemp ends a folder name with.
	[/-(?=[a-z]*[A-Z\d])(?=[A-Z\d]*[a-z])[A-Za-z\d]{6}(?=[/\\'"\s]|$)/g, '-<random>'],
	[/\b(127\.0\.0\.1|localhost|\[::1\]):\d+/g, '$1:<port>'],
	[/\b(pid|process)([ =:]+)\d+/gi, '$1$2<pid>'],
	[/^((?:(?:fail|not ok|running)\s+)?[[(]?)\d+\/\d+(?=[\])]?(?:\s|$))/i, '$1<count>'],
	[/^((?:not ok|fail)\s+)\d+(?=\s)/i, '$1<count>'],
	[
		/(\.[cm]?[jt]sx?|\.lua|\.ahk|\.py|\.sh|\.html|\.css|\.json|\.toml|\.md):\d+(?::\d+)?/g,
		'$1:<line>'
	]
];

const escaped = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/** Every spelling of a folder: as given, resolved, with either separator, as an address. */
function spellings(folder) {
	const real = fs.existsSync(folder) ? fs.realpathSync(folder) : folder;
	return [...new Set([folder, real])]
		.flatMap((one) => [one, one.replaceAll('\\', '/'), JSON.stringify(one).slice(1, -1)])
		.sort((a, b) => b.length - a.length);
}

/**
 * The lines of an output that another run would repeat.
 * @param {string} text What the check said.
 * @param {string} root Checkout it ran in.
 * @returns {string[]} Sorted lines; one said twice is there twice.
 */
function repeatable(text, root) {
	const anyOf = (folder) => spellings(folder).map(escaped).join('|');
	const checkout = new RegExp(`(?:file:/{2,3})?(?:${anyOf(root)})`, 'g');
	const temporary = new RegExp(
		`(?:file:/{2,3})?(?:${anyOf(os.tmpdir())})[^\\s'"\`,;)\\]}<>]*`,
		'g'
	);
	return stripVTControlCharacters(text)
		.replace(checkout, '<checkout>')
		.replace(temporary, '<temporary>')
		.split(/\r?\n/)
		.map((line) => line.trim())
		.filter((line) => !SILENT.test(line))
		.map((line) => VARYING.reduce((said, [found, sign]) => said.replace(found, sign), line))
		.sort();
}

/**
 * What the red checks of a run said.
 * @param {string} directory The RUNNER_TEMP given to run-js-suite.cjs.
 * @param {string} root Checkout they ran in.
 * @returns {Map<string, {lines: string[], cut: boolean}>} By check id: its lines, and
 *   whether it was stopped before its end.
 */
function outputsOf(directory, root) {
	const outputs = new Map();
	if (!fs.existsSync(directory)) return outputs;
	for (const file of fs.readdirSync(directory, { recursive: true })) {
		if (path.basename(file) !== 'receipt.json') continue;
		const folder = path.dirname(path.join(directory, file));
		const receipt = JSON.parse(fs.readFileSync(path.join(folder, 'receipt.json'), 'utf8'));
		const said = ['stdout.txt', 'stderr.txt'].map((name) =>
			fs.readFileSync(path.join(folder, name), 'utf8')
		);
		outputs.set(receipt.check_id, {
			lines: [`exit code ${receipt.exit_code}`, ...repeatable(said.join('\n'), root)],
			cut: receipt.signal !== null || receipt.error_code !== null
		});
	}
	return outputs;
}

/** The lines of a list that another does not have as many times. */
function beyond(lines, known) {
	const left = [...known];
	return lines.filter((line) => {
		const at = left.indexOf(line);
		if (at >= 0) left.splice(at, 1);
		return at < 0;
	});
}

/**
 * Splits checks red on both sides by what they say.
 * @param {string[]} ids Checks red on the change.
 * @param {Map<string, {lines: string[], cut: boolean}>} here What they said (outputsOf).
 * @param {Record<string, string[]>} onBase What the base says of those red there.
 * @returns {{known: string[], report: string[]}} The checks that say nothing new, and,
 *   for each of the others, its new lines beside the base's.
 */
function compareOutputs(ids, here, onBase) {
	const known = [];
	const report = [];
	for (const id of ids.filter((one) => Object.hasOwn(onBase, one))) {
		const { lines, cut } = here.get(id) ?? { lines: [], cut: true };
		const added = beyond(lines, onBase[id]);
		if (!cut && added.length === 0) known.push(id);
		else
			report.push(
				`${id} is red on the base too, but ${cut ? 'did not reach its end here' : 'says something else here'}:`,
				...added.map((line) => `  here: ${line}`),
				...beyond(onBase[id], lines).map((line) => `  base: ${line}`)
			);
	}
	return { known, report };
}

module.exports = { compareOutputs, outputsOf, repeatable };
