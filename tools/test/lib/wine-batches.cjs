// tools/test/lib/wine-batches.cjs

/**
 * ==============================================================================
 * MODULE: Which Test Files Share A Process Under Wine
 * DESCRIPTION:
 * Cuts the files of a run into batches of one AutoHotkey process each. A file
 * the ledger lists for a cause that outlives its tests has a process of its own:
 * « layout row native modifier flags », impossible under Wine, left its process
 * deaf to the keyboard, and the next test that typed was red in each full run.
 *
 * The meta tests read the whole driver: the first one of each process reads and
 * masks its 13 million characters again, 10 s on an idle host and 40 s beside the
 * other gates. gatherSources() gives them few processes instead of one in each batch.
 *
 * It also says how to replay a process whose order turned a test red.
 * ==============================================================================
 */

'use strict';

const ledger = require('./ahk-wine-ledger.cjs');

/**
 * Cuts files into batches, in their order.
 * @param {string[]} files Paths below windows/tests/, in the order to run them.
 * @param {number} size The most files one process runs.
 * @param {object} [listed] Ledger content; the tracked one by default.
 * @returns {string[][]} The files each process runs: the shared ones, then the lone ones.
 */
function batchesOf(files, size, listed = ledger.read()) {
	const isLone = (file) =>
		Object.values(listed.tests[file] ?? {}).some((cause) => listed.causes[cause].alone);
	const shared = files.filter((file) => !isLone(file));
	const batches = [];
	for (let index = 0; index < shared.length; index += size)
		batches.push(shared.slice(index, index + size));
	return [...batches, ...files.filter(isLone).map((file) => [file])];
}

/** Whether a test file reads the driver's sources. */
const readsSources = (file) => file.startsWith('meta/');

/**
 * Cuts files into batches where those that read the driver's sources share one
 * process per desktop, dealt in turn: neighbors cost alike, and cut in a row one
 * process held half of the 270 s. A batch stands where its first file stood, so the
 * files nearest the change still run first and the budget still cuts from the end.
 * @param {string[]} files Paths below windows/tests/, in the order to run them.
 * @param {number} size The most files one process of the others runs.
 * @param {number} desktops How many processes run side by side.
 * @param {object} [listed] Ledger content; the tracked one by default.
 * @returns {string[][]} The files each process runs.
 */
function gatherSources(files, size, desktops, listed = ledger.read()) {
	const sources = files.filter(readsSources);
	const position = new Map(files.map((file, index) => [file, index]));
	const [together = [], ...alone] = batchesOf(sources, Math.max(1, sources.length), listed);
	const hands = Math.min(desktops, Math.ceil(together.length / size));
	const batches = [
		...Array.from({ length: hands }, (_, hand) =>
			together.filter((_, index) => index % hands === hand)
		),
		...alone,
		...batchesOf(
			files.filter((file) => !readsSources(file)),
			size,
			listed
		)
	];
	return batches.sort((a, b) => position.get(a[0]) - position.get(b[0]));
}

/**
 * How to replay each red that shared its process: a red that passes alone was
 * reported without what ran before it, and nobody could tell which test left it.
 * @param {{file: string, test: string}[]} reds The tests that turned the run red.
 * @param {string[][]} processes The files each process ran.
 * @param {number} [seed] The seed of the order, none for the order of the registry.
 * @returns {string[][]} The arguments of find-order-culprit.cjs, once per process with a
 *   red, for its first one.
 */
function replayArguments(reds, processes, seed) {
	return processes
		.filter((files) => files.length > 1)
		.map((files) => ({ files, red: reds.find(({ file }) => files.includes(file)) }))
		.filter(({ red }) => red)
		.map(({ files, red }) => [
			`--red=${red.file} - ${red.test}`,
			...(seed ? [`--shuffle=${seed}`] : []),
			`--process=${files.join(',')}`
		]);
}

module.exports = { batchesOf, gatherSources, replayArguments };
