// tools/test/test-metrics-apps-linux-poll.cjs

/**
 * ==============================================================================
 * MODULE: The Apps Metrics Window Under The Linux Poll
 * DESCRIPTION:
 * On Linux the apps metrics page asks for a refresh every 2 s, and every
 * answer re-bootstrapped the whole dashboard: charts rebuilt, filters and
 * categories reset, even when nothing had changed. The page's own inline
 * bootstrap script is run here in a sandbox: an identical answer must change
 * nothing, and a changed one must only merge the new data.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const vm = require('vm');
const { installHostCapabilities } = require('./support/host-capabilities.cjs');
const assert = require('node:assert/strict');

const PAGE = path.resolve(__dirname, '../../apps/ergoptia/src/common/ui/metrics_apps/index.html');
const html = fs.readFileSync(PAGE, 'utf8');
const start = html.lastIndexOf('(function () {', html.indexOf('function apply_prefetch(blob)'));
const end = html.indexOf('})();', start);
if (start === -1 || end === -1) {
	console.error('\x1b[31m[ERROR] the apps page bootstrap script was not found.\x1b[0m');
	process.exit(1);
}
const script = html.slice(start, end + '})();'.length);

const calls = { bootstrap: 0, live: 0 };
let goal = null;
const window = {
	__ergopti_host_capabilities: { document_bridge: true },
	webkit: { messageHandlers: { metrics_apps_bridge: { postMessage() {} } } },
	bootstrapMetricsAppsData() {
		calls.bootstrap += 1;
	},
	receive_live_update() {
		calls.live += 1;
	},
	takeDailyGoal(minutes) {
		goal = minutes;
	}
};
const sandbox = {
	window,
	decodeHostBridgeResponse: (_isBase64, payload) => payload,
	createVisibilityPoller() {},
	JSON
};
vm.createContext(sandbox);
installHostCapabilities(sandbox);
vm.runInContext(script, sandbox);

const answer = (manifest) =>
	window.__hostBridgeResponse('metrics_apps_bridge', false, {
		metrics_manifest: manifest,
		goal_minutes: 90,
		driver_meta: {
			unmeasured: { space_switches: 'platform_reason.desktop_changes_need_workspace_interface' }
		}
	});
answer({ '2026-09-24': { firefox: { chars: 10 } } });
assert.equal(goal, 90, 'the daily goal this computer stores comes with the first paint');
// The KPIs the host cannot measure travel with the first paint, so the cards
// read « — » and the reason rather than a zero that looks measured.
assert.equal(
	window.metricsUnmeasured && window.metricsUnmeasured.space_switches,
	'platform_reason.desktop_changes_need_workspace_interface'
);
answer({ '2026-09-24': { firefox: { chars: 10 } } });
answer({ '2026-09-24': { firefox: { chars: 10 } } });
const failures = [];
if (calls.bootstrap !== 1)
	failures.push(`three identical answers bootstrapped ${calls.bootstrap} time(s), expected 1`);
if (calls.live !== 0)
	failures.push(`identical answers triggered ${calls.live} live update(s), expected 0`);
answer({ '2026-09-24': { firefox: { chars: 25 } } });
if (calls.bootstrap !== 1 || calls.live !== 1) {
	failures.push(
		`a changed answer must merge once without re-bootstrapping (bootstrap ${calls.bootstrap}, live ${calls.live})`
	);
}

// MET-04: every answer carries the state of its own read. The notice of an
// incomplete read, and what the host cannot measure, follow the latest answer
// even when its manifest is the one already drawn.
const incomplete = [];
window.metrics_freshness = {
	mark_incomplete(source, flag) {
		incomplete.push(`${source}:${flag}`);
	}
};
const read = (flag, unmeasured) =>
	window.__hostBridgeResponse('metrics_apps_bridge', false, {
		metrics_manifest: { '2026-09-24': { firefox: { chars: 25 } } },
		metrics_manifest_incomplete: flag,
		driver_meta: { unmeasured }
	});
read(true, {});
if (Object.keys(window.metricsUnmeasured || {}).length !== 0) {
	failures.push('met-04: a later answer that measures everything must clear the unmeasured cards');
}
read(false, { space_switches: 'platform_reason.desktop_changes_need_workspace_interface' });
if (incomplete.join(',') !== 'manifest:true,manifest:false') {
	failures.push(
		`met-04: later answers set the incomplete notice as [${incomplete.join(', ')}], expected [manifest:true, manifest:false]`
	);
}
if (!window.metricsUnmeasured || !window.metricsUnmeasured.space_switches) {
	failures.push('met-04: a later answer must replace what the host cannot measure');
}
if (calls.bootstrap !== 1 || calls.live !== 1) {
	failures.push(
		'met-04: the read state alone must neither re-bootstrap nor merge the same manifest'
	);
}

if (failures.length) {
	for (const failure of failures) console.error(`\x1b[31m[ERROR] ${failure}\x1b[0m`);
	process.exit(1);
}
console.log('\x1b[32m[OK] the apps metrics window keeps its state across the Linux poll.\x1b[0m');

// Execute the actual category owner, selected-filter state and bootstrap too.
// DOM drawing and the native transport remain explicit ports.
const actual = vm.createContext({
	console,
	document: {
		addEventListener() {},
		getElementById() {
			return null;
		}
	},
	makeHostBridge() {
		return () => {};
	},
	createVisibilityPoller() {},
	decodeHostBridgeResponse: (_base64, payload) => payload
});
actual.window = actual;
installHostCapabilities(actual);
require('./support/theme-tokens.cjs').installThemeTokens(actual);
actual.__ergopti_host_capabilities = { document_bridge: true };
actual.webkit = { messageHandlers: { metrics_apps_bridge: { postMessage() {} } } };
vm.runInContext(
	fs.readFileSync(
		path.join(path.dirname(PAGE), '../_generated/metrics_general_category_aliases.js'),
		'utf8'
	),
	actual
);
for (const file of ['../metrics_calendar.js', 'helpers.js', 'state.js', 'main.js']) {
	vm.runInContext(fs.readFileSync(path.join(path.dirname(PAGE), file), 'utf8'), actual, {
		filename: file
	});
}
let renders = 0;
actual.renderDashboard = () => {
	renders++;
};
vm.runInContext(script, actual);
const receive = (payload) => actual.__hostBridgeResponse('metrics_apps_bridge', false, payload);
const manifest = { '2026-09-24': { 'Synthetic editor': { category: 'Productivity', chars: 10 } } };
receive({
	metrics_manifest: manifest,
	user_categories: { 'Synthetic editor': { type: 'Productivity', score: 0 } }
});
vm.runInContext(
	"currentPeriod='month';currentSelectedDate='2026-09-24';currentCategoryFilter=new Set(['chosen']);",
	actual
);
const preferences = () =>
	vm.runInContext(
		'JSON.stringify([currentPeriod,currentSelectedDate,[...currentCategoryFilter]])',
		actual
	);
const original = preferences();
const category = () => vm.runInContext("getAppCategory('Synthetic editor','Productivity')", actual);
assert.equal(category().score, 0);
receive({
	metrics_manifest: manifest,
	user_categories: { 'Synthetic editor': { type: 'Productivity', score: 2 } }
});
assert.equal(
	category().score,
	2,
	'score-only changes must publish even with an identical manifest'
);
assert.equal(preferences(), original, 'category publication must preserve selected filters');
assert.equal(renders, 1);
receive({
	metrics_manifest: manifest,
	user_categories: { 'Synthetic editor': { type: 'Productivity', score: 2 } }
});
assert.equal(renders, 1, 'identical categories must not draw again');
receive({ metrics_manifest: { '2026-09-24': { 'Synthetic editor': { chars: 20 } } } });
assert.equal(
	category().score,
	2,
	'a manifest-only response must retain the accepted category owner'
);
receive({ metrics_manifest: manifest, user_categories: {} });
assert.equal(category().score, 0, 'explicitly empty categories clear the override');
assert.equal(preferences(), original);
console.log('Linux category-only publication with real shared scripts: OK');
