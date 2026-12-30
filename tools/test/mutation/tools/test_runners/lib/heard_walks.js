// tools/test/mutation/tools/test_runners/lib/heard_walks.js

/**
 * ==============================================================================
 * MODULE: Whole Walks With A Reader That Hears
 * DESCRIPTION:
 * Runs the command of the screen reader walk on pages of one heading, heard as
 * they are written unless a test makes the reader say something else.
 * ==============================================================================
 */

import { smallPage, smallReader, walk } from './walked_pages.js';

export const HEADING = '- heading "One" [level=1]';
export const MISSING = 'headings | not announced in order: heading level 1 « One »';
export const CALIBRATION = [
	'The polite calibration region was filled.',
	'The alert calibration region was filled.'
];

export const REPORT = '/a/report.json';
/** The report a run wrote. */
export const reportOf = ({ written }) => JSON.parse(written.get(REPORT));

/** A reader that hears each page as it is written, or as `says` answers. */
export function hearing(says = {}) {
	const reader = smallReader({ landmarks: false });
	let top = 0;
	reader.toContent = async () => (top = 0);
	reader.says = {
		heading: () => (top++ === 0 ? ['One, heading 1'] : ['no more headings']),
		live: () => CALIBRATION,
		...says
	};
	return reader;
}
export const page = (more) => () => smallPage({ still: true, snapshot: HEADING, ...more });
export const run = async (args, options) => {
	const world = walk({ pageOf: page(), reader: hearing(), ...options });
	await world.main(args);
	return world;
};
