// tools/test/mutation/tools/diagnostics/lib/transcript-faults.cjs

/**
 * ==============================================================================
 * MODULE: Broken XCTest Transcripts
 * DESCRIPTION:
 * The single faults a serial XCTest transcript judge must refuse, each made from
 * a passing transcript.
 * ==============================================================================
 */
'use strict';

const { MODULE, BUNDLE } = require('./harness.cjs');

const OTHER = `-[${MODULE}Tests.Other testX]`;

/**
 * Every broken form of a passing transcript.
 * @param {string[]} passing Lines in the order root, bundle, first suite, its cases.
 * @returns {Array<[string, string[]]>} Fault name and broken lines.
 */
function faults(passing) {
	const is = (pattern) => (line) => pattern.test(line);
	const [root, bundle, suite] = passing;
	const starts = passing.filter(is(/^Test Case .* started\.$/));
	const first = passing.indexOf(starts[0]);
	const finish = passing.findIndex(is(/^Test Case .* passed /));
	const closes = (line) => line.startsWith(`Test Suite '${BUNDLE}' passed`);
	const bundleEnd = passing.findIndex(closes);
	const suiteEnd = passing.findIndex(
		(line) => /^Test Suite '(?!Selected)[^']+' passed/.test(line) && !closes(line)
	);
	const insert = (at, ...lines) => [...passing.slice(0, at), ...lines, ...passing.slice(at)];
	const without = (at) => passing.filter((_, index) => index !== at);
	const replace = (at, line) => passing.map((value, index) => (index === at ? line : value));
	return [
		['a suite opened twice', insert(3, suite)],
		[
			'a suite also run, empty, before the bundle',
			insert(1, suite, passing[suiteEnd], passing[suiteEnd + 1])
		],
		['a suite never opened', without(2)],
		['the bundle closed twice', insert(bundleEnd + 2, ...passing.slice(bundleEnd, bundleEnd + 2))],
		['a case without its end', without(finish)],
		['a finished case started again', insert(finish + 1, starts[0])],
		['a later case started before the first', insert(first, starts[1])],
		['a foreign case started', insert(3, `Test Case '${OTHER}' started.`)],
		['a foreign case ended', insert(2, `Test Case '${OTHER}' passed (1 seconds).`)],
		['an end naming a foreign case', replace(finish, `Test Case '${OTHER}' passed (1 seconds).`)],
		[
			'the root opened after the bundle closed',
			[...passing.slice(1, bundleEnd + 2), root, ...passing.slice(bundleEnd + 2)]
		],
		['a bundle opened twice', insert(2, bundle)],
		[
			'a foreign suite run',
			insert(
				bundleEnd,
				"Test Suite 'Other' started at 2026-01-01 00:00:00.000.",
				"Test Suite 'Other' passed at 2026-01-01 00:00:00.000.",
				passing[bundleEnd - 1]
			)
		],
		// A judge that reads the root opening as a summary still sees one root.
		[
			'the root opened where the bundle count belongs',
			[
				passing[bundleEnd + 1],
				...passing.slice(1, bundleEnd + 1),
				root,
				...passing.slice(bundleEnd + 2)
			]
		]
	];
}

module.exports = { faults };
