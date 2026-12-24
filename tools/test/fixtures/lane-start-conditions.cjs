// tools/test/fixtures/lane-start-conditions.cjs
'use strict';

/**
 * When Build and Install and launch run, written here apart from the workflows. A
 * release keeps the strict chain; any other run builds and starts the application
 * whatever its tests said, and its verdict still requires every stage.
 */
const after = (tests) =>
	`\${{ !cancelled() && inputs.tail && (needs.${tests}.result == 'success' || !inputs.release) }}`;
const built = (build) => `\${{ !cancelled() && needs.${build}.result == 'success' }}`;

const COMPLETE = "needs.validate.outputs.complete == 'true' && (inputs.os_lanes || 'all') == 'all'";

module.exports = Object.freeze({
	'package-windows': after('e2e-ahk'),
	'launch-windows': built('package-windows'),
	'package-linux': after('e2e-linux'),
	'install-linux': built('package-linux'),
	// The macOS application also carries the Ollama archives this run built.
	'package-macos': after('e2e-hs').replace(
		'inputs.tail',
		"inputs.tail && needs.e2e-ollama-build.result == 'success'"
	),
	launch: built('package-macos'),
	// What a complete run of every system adds beside the lanes, and the site of dev.
	complete: COMPLETE,
	unstable: COMPLETE,
	follow: "needs.validate.outputs.complete == 'true'",
	'dev-site': "github.event_name == 'push' && github.ref == 'refs/heads/dev'"
});
