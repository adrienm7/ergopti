// tools/test/fixtures/lane-start-conditions.cjs
'use strict';

/**
 * When each job after the unit tests runs, written here apart from the workflows. On
 * Windows and Linux they all start with the lane, so no red test hides whether the
 * application starts; Install and launch takes the files of Build, and has no condition
 * of its own. On macOS a release keeps the strict chain, and any other run builds and
 * starts the application whatever its tests said. Each verdict requires every job.
 */
module.exports = Object.freeze({
	'e2e-ahk': 'inputs.tail',
	'package-windows': 'inputs.tail',
	'launch-windows': null,
	// Only a complete run makes them.
	'integration-linux-distros': 'inputs.tail && inputs.complete',
	'e2e-linux': 'inputs.tail',
	'package-linux': 'inputs.tail',
	'install-linux': null,
	// The macOS application also carries the Ollama archives this run built.
	'package-macos':
		"${{ !cancelled() && inputs.tail && needs.e2e-ollama-build.result == 'success' && (needs.e2e-hs.result == 'success' || !inputs.release) }}",
	launch: "${{ !cancelled() && needs.package-macos.result == 'success' }}"
});
