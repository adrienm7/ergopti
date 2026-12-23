// tools/test/test-linux-xi2-cookie-ci-contract.cjs
// Source controls for the isolated non-input native receiving cut; no native runs.
'use strict';
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const { loadInventory } = require('./lib/js-feature-inventory.cjs');
/** Admit exactly one literal Node owner, retaining the declared command token. */
function ownsCheck(inventory, file, command = 'node') {
	const checks = inventory.checks.filter((check) => check.args.includes(file));
	return (
		checks.length === 1 &&
		checks[0].cmd === command &&
		checks[0].args.length === 1 &&
		checks[0].args[0] === file &&
		!checks[0].platforms
	);
}

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const pipeline = require('./ci-pipeline.cjs');
const LinuxE2E = require('./fixtures/linux-e2e-shards.cjs');
const ROOT = path.resolve(__dirname, '..', '..');
const HARDWARE = 'apps/ergoptia/src/linux/tests/hardware/';
const sha = (value) => crypto.createHash('sha256').update(value).digest('hex');
const BLOCK =
	'      # The XI2 cookie prerequisites install in their own step, so a slow mirror\n      # fails the install and not the five-minute native qualification.\n      - name: Install prerequisites for Qualify three actual XI2 property cookies\n        if: ${{ !cancelled() && matrix.shard == \'input-display\' }}\n        shell: bash\n        run: |\n          set -euo pipefail\n          sudo python3 "$GITHUB_WORKSPACE/tools/ci/ubuntu_apt.py" -y --no-install-recommends gcc libx11-dev libxi-dev xvfb\n        timeout-minutes: 20\n\n      # Non-input C qualification uses the original exact full-family owner.\n      # This separate native receipt does not qualify the deferred E2E suite.\n      - name: Qualify three actual XI2 property cookies\n        id: native_xi2_cookies\n        if: ${{ !cancelled() && matrix.shard == \'input-display\' }}\n        shell: bash\n        run: |\n          set -euo pipefail\n          set +e\n          python3 apps/ergoptia/src/linux/tests/hardware/layouts/run_xi2_property_cookies.py "$RUNNER_TEMP/linux-xi2-property-cookies" 2>&1 | tee "$RUNNER_TEMP/linux-xi2-property-cookies.log"\n          xi2_pipeline_status=("${PIPESTATUS[@]}")\n          set -e\n          if [ "${#xi2_pipeline_status[@]}" -ne 2 ]; then exit 1; fi\n          if [ "${xi2_pipeline_status[0]}" -ne 0 ]; then exit "${xi2_pipeline_status[0]}"; fi\n          exit "${xi2_pipeline_status[1]}"\n        timeout-minutes: 5\n\n      - name: Retain actual XI2 property-cookie evidence\n        if: ${{ always() && matrix.shard == \'input-display\' }}\n        uses: actions/upload-artifact@v4\n        with:\n          name: linux-xi2-property-cookies-${{ github.sha }}-${{ github.run_attempt }}\n          retention-days: 7\n          path: |\n            ${{ runner.temp }}/linux-xi2-property-cookies\n            ${{ runner.temp }}/linux-xi2-property-cookies.log\n          if-no-files-found: error\n\n';
const PINS = {
	c_source_sha256: '7e4f9d4c2615248787a05efa96dd8f464a8eebdd3e2267b9083e351a78c33e32',
	header_sha256: '96b02b21619deb2148b279e2b8dc183b311f1ab66aa57c7dbcef669d285691be',
	family_sha256: 'dd865765ac403f7b1522b3ad7b2b54a92b3c2d243b86e50945c5c18038048562'
};
const RUNNER_NEED = [
	'CASES = ["property-created", "property-modified", "property-deleted"]',
	'digest(FAMILY) == FAMILY_SHA',
	'"--receipt-fd",\n                    str(writer),\n                    "--token",\n                    token,\n                    "--",\n                    *command',
	'code = supervisor.wait()',
	'[row["stage"] for row in frames] == ["ready", "settled"]',
	'row["token"] == token',
	'row["supervisor"] == supervisor.pid',
	'terminal["namespace_absent"] is True',
	'terminal["acquired"] == terminal["reaped"] == terminal["closed"] >= 1',
	'terminal["status"] == code == 0',
	'["git", "show", source_sha + ":" + relative]',
	'"source must equal exact Git image"',
	'compiler_terminal = family_run(directory, "compile", command, 60, environment)',
	'native_terminal = family_run(\n            directory,\n            "native",\n            [',
	'            ],\n            25,\n            environment,\n        )',
	'display["rescue"] == 0',
	'display["termination_requested"] is True',
	'display["server_pidfd_closed"] is True',
	'facts["fetched"] == facts["freed"] == facts["published"] == len(CASES) == 3',
	'not (directory / "native.stderr").read_bytes()',
	'digest(executable) == executable_sha',
	'digest(ROOT / name) == sha',
	'qualified=False',
	'result.update(\n            qualified=True',
	'record(directory / "receiving.json", result)'
];
const DISPLAY_NEED = [
	'signal.pidfd_send_signal(server_pidfd, signal.SIGTERM)',
	'termination_requested = True',
	'assert leader.poll() is None, "owned Xvfb exited before native connection"',
	'assert leader.poll() is None, "owned Xvfb exited before native completion"',
	'facts["server_peer_pid"] == leader.pid',
	'facts["server_peer_uid"] == os.getuid()',
	'receipt["premature_xvfb_exit"] = True',
	'not termination_requested or receipt["xvfb_exit"] not in (0, -signal.SIGTERM)',
	'receipt["server_pidfd_closed"] = True',
	'if rescue:\n            result = 1'
];
function verify(subject) {
	assert.strictEqual(
		subject.workflow.split(BLOCK).length,
		2,
		'exact fatal step and always artifact'
	);
	// Use the real independent CI parser and its existing graph/field contracts.
	// Exact whole-file preimages belong to private receiving receipts only.
	const jobs = pipeline.jobsOfText(subject.workflow, '.github/workflows/ci-linux.yml');
	const required = [
		'test-linux',
		'integration-linux',
		'e2e-linux',
		'package-linux',
		'install-linux',
		'linux-ok'
	];
	for (const id of required)
		assert.strictEqual(
			jobs.filter((job) => job.id === id).length,
			1,
			'original mandatory job ' + id
		);
	const owner = jobs.find((job) => job.id === 'e2e-linux');
	const gate = jobs.find((job) => job.id === 'linux-ok');
	assert.strictEqual(pipeline.field(owner.body, 'runs-on'), 'ubuntu-latest');
	assert.strictEqual(pipeline.field(owner.body, 'if'), null, 'ordinary mandatory owner admission');
	assert.strictEqual(pipeline.field(owner.body, 'continue-on-error'), null);
	assert.deepStrictEqual(
		pipeline.needsOf(owner.body),
		['integration-linux'],
		'the full integration prerequisite, after every unit row, must finish before E2E'
	);
	const build = jobs.find((job) => job.id === 'package-linux');
	assert.deepStrictEqual(
		pipeline.needsOf(build.body),
		['e2e-linux'],
		'the package directly waits for E2E, the only link before it'
	);
	assert.strictEqual(
		pipeline.field(build.body, 'if'),
		null,
		'a failed E2E admits no package on any event, manual dispatch included'
	);
	assert.strictEqual(pipeline.field(gate.body, 'if'), 'always() && inputs.tail');
	assert.deepStrictEqual(
		pipeline.needsOf(gate.body),
		['install-linux'],
		'the verdict waits for the latest aggregate testbuild alone'
	);
	for (const [id, prior] of [
		['integration-linux', 'test-linux'],
		['e2e-linux', 'integration-linux'],
		['package-linux', 'e2e-linux'],
		['install-linux', 'package-linux']
	]) {
		const stage = jobs.find((job) => job.id === id);
		assert.deepStrictEqual(pipeline.needsOf(stage.body), [prior]);
		for (const [key, value] of Object.entries({
			ci_predecessors: '${{ toJSON(needs) }}',
			ci_source_sha: '${{ github.sha }}',
			ci_run_id: '${{ github.run_id }}',
			ci_attempt: '${{ github.run_attempt }}'
		}))
			assert.strictEqual(
				stage.body.split('      ' + key + ': ' + value + '\n').length,
				2,
				'genuine source-bound custody ' + id + ':' + key
			);
	}
	assert.ok(
		!owner.body.includes('ci_integration_result'),
		'E2E forwards no integration predicate: the chain is strictly sequential'
	);
	assert.strictEqual(
		pipeline
			.runOf(pipeline.step(build.body, 'Admit genuine preceding scheduler results'))
			.join('\n'),
		'node tools/ci/ci-stage-status.cjs admit-build linux'
	);
	const verdict = pipeline.step(gate.body, 'Assert all mandatory subjects ran and passed');
	assert.strictEqual(
		pipeline.stepField(verdict, 'if'),
		null,
		'mandatory verdict cannot be skipped'
	);
	assert.strictEqual(
		pipeline.stepField(verdict, 'continue-on-error'),
		null,
		'mandatory verdict cannot forgive failure'
	);
	assert(
		verdict.includes('          NEEDS: ${{ toJSON(needs) }}'),
		'verdict consumes the actual complete predecessor results'
	);
	assert.strictEqual(
		pipeline.runOf(verdict).slice(0, 8).join('\n'),
		// The persisted plan admits only the Unit rows a narrowed run left out.
		'set -euo pipefail\nNEEDS="$(node tools/ci/ci-stage-status.cjs complete linux)"\nnode tools/test/linux-ci-evidence.cjs verify \\\n    --manifest .github/linux-ci-coverage.json \\\n    --needs "$NEEDS" \\\n    --evidence-dir "$RUNNER_TEMP/linux-ci-evidence" \\\n    --plan "$RUNNER_TEMP/publication-plan/ci-publication-plan.json" \\\n    --sha "$GITHUB_SHA"',
		'same strict source-bound verdict rejects every failed mandatory job'
	);
	assert(owner.body.includes(BLOCK), 'owned block must remain inside the E2E job');
	const steps = pipeline.steps(owner.body);
	const uniqueIndex = (name) => {
		assert.strictEqual(
			steps.filter((step) => step.name === name).length,
			1,
			'unique anchor ' + name
		);
		return steps.findIndex((step) => step.name === name);
	};
	const source = uniqueIndex('Qualify actual X11 physical shortcut sources');
	const native = uniqueIndex('Qualify three actual XI2 property cookies');
	const upload = uniqueIndex('Retain actual XI2 property-cookie evidence');
	const cursor = uniqueIndex('Qualify actual cursor-display window switching');
	assert(
		source < native && native < upload && upload < cursor,
		'native receipt remains between original anchors'
	);
	for (const index of [source, cursor]) {
		assert.strictEqual(
			pipeline.stepField(steps[index].body, 'if'),
			LinuxE2E.condition(steps[index].name, '${{ !cancelled() }}')
		);
		assert.strictEqual(pipeline.stepField(steps[index].body, 'continue-on-error'), null);
	}
	assert.strictEqual(pipeline.stepField(steps[source].body, 'timeout-minutes'), '3');
	assert.strictEqual(pipeline.stepField(steps[cursor].body, 'timeout-minutes'), '4');
	assert.strictEqual(
		sha(subject.c),
		PINS.c_source_sha256,
		'original peer/scalar/fetch/free predicates'
	);
	assert.strictEqual(
		sha(subject.header),
		PINS.header_sha256,
		'original three exact ABI declarations'
	);
	assert.strictEqual(
		sha(subject.family),
		PINS.family_sha256,
		'original full-family custody unchanged'
	);
	for (const literal of RUNNER_NEED)
		assert(subject.runner.includes(literal), 'receiving fence: ' + literal);
	for (const literal of DISPLAY_NEED)
		assert(subject.display.includes(literal), 'original server fence: ' + literal);
	assert(
		ownsCheck(
			subject.suite,
			'tools/test/test-linux-xi2-cookie-ci-contract.cjs',
			'$NODE_EXECUTABLE'
		),
		'registered guard'
	);
}
const subject = {
	workflow: fs.readFileSync(path.join(ROOT, '.github/workflows/ci-linux.yml'), 'utf8'),
	c: fs.readFileSync(path.join(ROOT, HARDWARE + 'layouts/xi2_property_cookie.c'), 'utf8'),
	header: fs.readFileSync(path.join(ROOT, HARDWARE + 'layouts/xi2_property_types.h'), 'utf8'),
	family: fs.readFileSync(path.join(ROOT, HARDWARE + 'core/native_fixture_family.py'), 'utf8'),
	runner: fs.readFileSync(
		path.join(ROOT, HARDWARE + 'layouts/run_xi2_property_cookies.py'),
		'utf8'
	),
	display: fs.readFileSync(path.join(ROOT, HARDWARE + 'layouts/xi2_property_display.py'), 'utf8'),
	suite: loadInventory(ROOT)
};
verify(subject);
const mutations = [
	[
		'mandatory step omission',
		'workflow',
		'      - name: Qualify three actual XI2 property cookies',
		'      - name: omitted'
	],
	[
		'cancellation fence weakened',
		'workflow',
		"        id: native_xi2_cookies\n        if: ${{ !cancelled() && matrix.shard == 'input-display' }}",
		'        id: native_xi2_cookies\n        if: always()'
	],
	[
		'new native deadline inflated',
		'workflow',
		'          exit "${xi2_pipeline_status[1]}"\n        timeout-minutes: 5',
		'          exit "${xi2_pipeline_status[1]}"\n        timeout-minutes: 6'
	],
	[
		'raw runner status omitted',
		'workflow',
		'xi2_pipeline_status=("${PIPESTATUS[@]}")',
		'xi2_pipeline_status=(0 0)'
	],
	[
		'artifact omitted',
		'workflow',
		'      - name: Retain actual XI2 property-cookie evidence',
		'      - name: omitted'
	],
	['cookie free omitted', 'c', 'XFreeEventData(d,&e.xcookie);freed++;', 'freed++;'],
	['kernel peer binding omitted', 'c', 'if(!bind_peer(d,(pid_t)expected_pid,&peer))', 'if(0)'],
	['full family census omitted', 'family', '        self.children()', '        pass'],
	['terminal status bypassed', 'runner', 'terminal["status"] == code == 0', 'True'],
	['terminal physical namespace omitted', 'runner', 'terminal["namespace_absent"] is True', 'True'],
	['zero scenario accepted', 'runner', '>= 1', '>= 0'],
	[
		'source Git join omitted',
		'runner',
		'["git", "show", source_sha + ":" + relative]',
		'["git", "rev-parse", "HEAD"]'
	],
	[
		'native budget inflated',
		'runner',
		'],\n            25,\n            environment,\n        )',
		'],\n            26,\n            environment,\n        )'
	],
	[
		'server terminal currentness omitted',
		'display',
		'assert leader.poll() is None, "owned Xvfb exited before native completion"',
		'pass'
	],
	[
		'server close acknowledgement omitted',
		'display',
		'termination_requested = True',
		'termination_requested = False'
	],
	[
		'guard enrollment omitted',
		'suite',
		'tools/test/test-linux-xi2-cookie-ci-contract.cjs',
		'missing'
	]
];
for (const [name, role, before, after] of mutations) {
	const altered = { ...subject };
	if (role === 'suite') {
		const checks = structuredClone(subject.suite.checks);
		const selected = checks.filter((check) => check.args[0] === before);
		assert.equal(selected.length, 1, 'control must change the actual feature owner: ' + name);
		selected[0].args = [after];
		altered.suite = { ...subject.suite, checks };
	} else {
		assert(altered[role].includes(before), 'control must change actual source: ' + name);
		altered[role] = altered[role].replace(before, after);
	}
	assert.throws(() => verify(altered), undefined, name);
}
console.log(
	'PASS native XI2 CI source contract: positive baseline and 16 causal refusals; native UNRUN'
);

// Separately counted scope controls preserve the original positive+16 above.
const fixtureMarker = '      - name: XI2 guard owned harmless fixture';
assert(!subject.workflow.includes(fixtureMarker), 'own fixture must be absent initially');
const fixture = subject.workflow.replace(BLOCK, BLOCK + fixtureMarker + '\n        run: true\n\n');
verify({ ...subject, workflow: fixture });
verify({ ...subject, workflow: fixture.replace(fixtureMarker, fixtureMarker + ' renamed') });
const removed = subject.workflow.replace(BLOCK, '');
const fixtureJobs = pipeline.jobsOfText(removed, '.github/workflows/ci-linux.yml');
const unitBody = fixtureJobs.find((job) => job.id === 'test-linux').body;
const ownerBody = fixtureJobs.find((job) => job.id === 'e2e-linux').body;
const cursorBody = pipeline.step(ownerBody, 'Qualify actual cursor-display window switching');
const unitMarker = '    steps:\n';
assert.strictEqual(unitBody.split(unitMarker).length, 2, 'existing unit steps mapping');
assert.strictEqual(removed.split(unitBody).length, 2, 'unique original unit body');
assert.strictEqual(removed.split(cursorBody).length, 2, 'unique original cursor body');
const placements = [
	[
		'moved to unit job',
		removed.replace(unitBody, unitBody.replace(unitMarker, unitMarker + BLOCK))
	],
	[
		'moved before source anchor',
		removed.replace(
			'      - name: Qualify actual X11 physical shortcut sources',
			BLOCK + '      - name: Qualify actual X11 physical shortcut sources'
		)
	],
	['moved after cursor anchor', removed.replace(cursorBody, cursorBody + '\n\n' + BLOCK)]
];
for (const [name, workflow] of placements) {
	assert.notStrictEqual(workflow, removed, 'placement must change actual source: ' + name);
	assert.throws(() => verify({ ...subject, workflow }), undefined, name);
}
console.log(
	'PASS native XI2 bounded workflow scope: unrelated-edit1/placement-refusals3; native UNRUN'
);

// Additive LuaJIT enrollment leaves every original C3 assertion and mutation intact.
const { spawnSync } = require('node:child_process');
const { pythonExecutable } = require('../lib/python.cjs');
const LUAJIT_BLOCK =
	'      # The LuaJIT XI2 prerequisites install in their own step, so a slow mirror\n      # fails the install and not the seven-minute native qualification.\n      - name: Install prerequisites for Qualify actual LuaJIT XI2 ABI and property cookies\n        if: ${{ !cancelled() && matrix.group == \x27native\x27 }}\n        shell: bash\n        run: |\n          set -euo pipefail\n          sudo python3 "$GITHUB_WORKSPACE/tools/ci/ubuntu_apt.py" -y --no-install-recommends gcc luajit libx11-dev libxi-dev libx11-xcb1 libxkbcommon-dev libxkbcommon-x11-dev xkb-data xvfb\n        timeout-minutes: 20\n\n' +
	'      # Real LuaJIT cdata is qualified separately from the unchanged C3 baseline.\n      # The child-local libXi projection grants no installed runtime or input epoch.\n      - name: Qualify actual LuaJIT XI2 ABI and property cookies\n        id: native_xi2_luajit\n        if: ${{ !cancelled() && matrix.group == \x27native\x27 }}\n        shell: bash\n        run: |\n          set -euo pipefail\n          python3 -B apps/ergoptia/src/linux/tests/hardware/layouts/test_xi2_luajit_diagnostic_portable.py\n          python3 apps/ergoptia/src/linux/tests/hardware/layouts/run_xi2_luajit_diagnostic.py "$RUNNER_TEMP/linux-xi2-luajit" "$GITHUB_WORKSPACE" "$GITHUB_WORKSPACE/apps/ergoptia/src/linux/layouts/adapters/xkb_source_probe.lua"\n        timeout-minutes: 7\n\n      - name: Retain actual LuaJIT XI2 diagnostic evidence\n        if: ${{ always() && matrix.group == \x27native\x27 }}\n        uses: actions/upload-artifact@v4\n        with:\n          name: linux-xi2-luajit-${{ github.sha }}-${{ github.run_attempt }}\n          retention-days: 7\n          path: |\n            ${{ runner.temp }}/linux-xi2-luajit/receiving.json\n            ${{ runner.temp }}/linux-xi2-luajit/original-c3/receiving.json\n            ${{ runner.temp }}/linux-xi2-luajit/lua-native/display.json\n            ${{ runner.temp }}/linux-xi2-luajit/abi-compile.family.json\n            ${{ runner.temp }}/linux-xi2-luajit/lua-native.family.json\n            ${{ runner.temp }}/linux-xi2-luajit/lua-native/luajit.stdout\n            ${{ runner.temp }}/linux-xi2-luajit/lua-native/luajit.stderr\n          if-no-files-found: error\n\n';
function verifyLuaJitEnrollment(value) {
	assert.strictEqual(
		value.workflow.split(LUAJIT_BLOCK).length,
		2,
		'exact fatal LuaJIT native and always evidence steps'
	);
	const jobs = pipeline.jobsOfText(value.workflow, '.github/workflows/ci-linux.yml');
	// An integration check: the Integration stage owns it, never a unit row.
	assert(
		!jobs.find((job) => job.id === 'test-linux').body.includes('native_xi2_luajit'),
		'the unit rows never run the native XI2 observation'
	);
	const owner = jobs.find((job) => job.id === 'integration-linux');
	assert(
		owner && owner.body.split(LUAJIT_BLOCK).length === 2,
		'real independent Integration-job native owner'
	);
	const steps = pipeline.steps(owner.body);
	const index = (name) => {
		assert.strictEqual(steps.filter((step) => step.name === name).length, 1, 'unique ' + name);
		return steps.findIndex((step) => step.name === name);
	};
	const driver = index('Run the driver integration tests');
	const install = index(
		'Install prerequisites for Qualify actual LuaJIT XI2 ABI and property cookies'
	);
	const native = index('Qualify actual LuaJIT XI2 ABI and property cookies');
	// The packages install in their own step, right before the qualification it serves.
	assert.strictEqual(
		install,
		native - 1,
		'the LuaJIT XI2 prerequisites install immediately before'
	);
	assert.strictEqual(
		pipeline.stepField(steps[install].body, 'if'),
		"${{ !cancelled() && matrix.group == 'native' }}"
	);
	assert.strictEqual(pipeline.stepField(steps[install].body, 'continue-on-error'), null);
	assert.deepStrictEqual(
		(pipeline.runOf(steps[install].body) || []).filter((line) => line.includes('ubuntu_apt.py')),
		[
			'sudo python3 "$GITHUB_WORKSPACE/tools/ci/ubuntu_apt.py" -y --no-install-recommends gcc luajit libx11-dev libxi-dev libx11-xcb1 libxkbcommon-dev libxkbcommon-x11-dev xkb-data xvfb'
		],
		'the LuaJIT XI2 prerequisites keep the signed acquisition owner'
	);
	const evidence = index('Retain actual LuaJIT XI2 diagnostic evidence');
	const record = index('Record mandatory integration evidence');
	assert(
		driver < native && native < evidence && evidence < record,
		'driver/LuaJIT/retention/evidence-record order'
	);
	assert.strictEqual(evidence, native + 1, 'native failure evidence is immediately retained');
	assert.strictEqual(
		pipeline.field(owner.body, 'if'),
		'inputs.tail',
		'integration owner admission: the change impact plan runs the later stages'
	);
	assert.strictEqual(
		pipeline.field(owner.body, 'continue-on-error'),
		null,
		'integration failures remain fatal'
	);
	assert.deepStrictEqual(pipeline.needsOf(owner.body), ['test-linux']);
	for (const at of [native, evidence])
		assert.strictEqual(pipeline.stepField(steps[at].body, 'continue-on-error'), null);
	// Both run once, in the native row of the Integration matrix, beside the
	// driver row and the distribution rows.
	assert.strictEqual(owner.body.match(/^ {10}- group: native$/gm)?.length, 1);
	assert.strictEqual(owner.body.match(/^ {10}- group: driver$/gm)?.length, 1);
	assert.strictEqual(
		pipeline.stepField(steps[native].body, 'if'),
		"${{ !cancelled() && matrix.group == 'native' }}"
	);
	assert.strictEqual(
		pipeline.stepField(steps[evidence].body, 'if'),
		"${{ always() && matrix.group == 'native' }}"
	);
	for (const literal of [
		'assert original.main() == 0, "original three C cases remain mandatory"',
		'["git", "show", source_sha + ":" + relative]',
		'candidate.is_file() and original.digest(candidate) == CANDIDATE_SHA',
		'original.family_run(\n        directory,\n        "abi-compile",',
		'original.family_run(\n        directory,\n        "lua-native",',
		'apps/ergoptia/src/_shared/core/logger/engine/init.lua',
		'result["display_pidfd_closed"] is True and result["rescue"] == 0'
	])
		assert(value.luaRunner.includes(literal), 'real diagnostic custody: ' + literal);
	assert(value.receiver.includes('local ffi = require("ffi")'), 'real FFI module');
	assert(value.receiver.includes('runtime.xi = xi_path'), 'explicit controlled child projection');
	assert(value.receiver.includes('comparisons == 29 and cases == 3'), 'nonzero ABI/cookie census');
	assert(
		value.receiver.includes('final_view.reason == "native-property-connection-retired"'),
		'candidate retirement readback'
	);
	assert(
		value.receiver.includes('cleanup_ok = W.ep_xvfb_peers(server_pid, uid) == 0 and cleanup_ok'),
		'native peer FD retirement'
	);
	assert(
		value.witness.includes('#include <X11/extensions/XInput2.h>'),
		'independent official header'
	);
	assert(value.witness.includes('TYPE(0, XGenericEventCookie)'), 'independent type layout witness');
}
const luaJitSubject = {
	workflow: subject.workflow,
	luaRunner: fs.readFileSync(
		path.join(ROOT, HARDWARE + 'layouts/run_xi2_luajit_diagnostic.py'),
		'utf8'
	),
	receiver: fs.readFileSync(path.join(ROOT, HARDWARE + 'layouts/xi2_luajit_receiver.lua'), 'utf8'),
	witness: fs.readFileSync(path.join(ROOT, HARDWARE + 'layouts/xi2_luajit_abi.c'), 'utf8')
};
verifyLuaJitEnrollment(luaJitSubject);
const luaJitMutations = [
	[
		'native omission',
		'workflow',
		'      - name: Qualify actual LuaJIT XI2 ABI and property cookies',
		'      - name: omitted'
	],
	[
		'failure evidence omission',
		'workflow',
		'      - name: Retain actual LuaJIT XI2 diagnostic evidence',
		'      - name: omitted'
	],
	[
		'cancel fence weakened',
		'workflow',
		"        id: native_xi2_luajit\n        if: ${{ !cancelled() && matrix.group == 'native' }}",
		'        id: native_xi2_luajit\n        if: success()'
	],
	[
		'masked native status',
		'workflow',
		'python3 apps/ergoptia/src/linux/tests/hardware/layouts/run_xi2_luajit_diagnostic.py ',
		'true # '
	],
	[
		'unowned APT fallback',
		'workflow',
		'sudo python3 "$GITHUB_WORKSPACE/tools/ci/ubuntu_apt.py" -y --no-install-recommends gcc luajit',
		'sudo apt-get install -y gcc luajit'
	],
	[
		'portable controls omitted',
		'workflow',
		'python3 -B apps/ergoptia/src/linux/tests/hardware/layouts/test_xi2_luajit_diagnostic_portable.py',
		'true'
	],
	[
		'whole-directory upload',
		'workflow',
		'${{ runner.temp }}/linux-xi2-luajit/receiving.json',
		'${{ runner.temp }}/linux-xi2-luajit/'
	],
	[
		'failure receipt omitted',
		'workflow',
		'            ${{ runner.temp }}/linux-xi2-luajit/lua-native/display.json\n',
		''
	],
	[
		'missing evidence allowed',
		'workflow',
		'            ${{ runner.temp }}/linux-xi2-luajit/lua-native/luajit.stderr\n          if-no-files-found: error',
		'            ${{ runner.temp }}/linux-xi2-luajit/lua-native/luajit.stderr\n          if-no-files-found: ignore'
	],
	[
		'original C3 bypass',
		'luaRunner',
		'assert original.main() == 0, "original three C cases remain mandatory"',
		'assert True'
	],
	[
		'Git source custody bypass',
		'luaRunner',
		'["git", "show", source_sha + ":" + relative]',
		'["git", "rev-parse", "HEAD"]'
	],
	[
		'ABI compiler family custody bypass',
		'luaRunner',
		'original.family_run(\n        directory,\n        "abi-compile",',
		'unowned_run(\n        directory,\n        "abi-compile",'
	],
	[
		'LuaJIT family custody bypass',
		'luaRunner',
		'original.family_run(\n        directory,\n        "lua-native",',
		'unowned_run(\n        directory,\n        "lua-native",'
	],
	['modeled FFI substituted', 'receiver', 'local ffi = require("ffi")', 'local ffi = {}'],
	[
		'zero cookie census',
		'receiver',
		'comparisons == 29 and cases == 3',
		'comparisons == 29 and cases == 0'
	],
	[
		'pending candidate cleanup promoted',
		'receiver',
		'final_view.reason == "native-property-connection-retired"',
		'true'
	],
	[
		'peer FD readback omitted',
		'receiver',
		'cleanup_ok = W.ep_xvfb_peers(server_pid, uid) == 0 and cleanup_ok',
		'cleanup_ok = true'
	],
	[
		'header oracle substituted',
		'witness',
		'#include <X11/extensions/XInput2.h>',
		'#include "candidate.h"'
	]
];
for (const dependency of ['libx11-xcb1', 'libxkbcommon-dev', 'libxkbcommon-x11-dev', 'xkb-data']) {
	luaJitMutations.push([
		'missing native dependency ' + dependency,
		'workflow',
		' ' + dependency + ' ',
		' '
	]);
}
for (const [name, role, before, after] of luaJitMutations) {
	assert(luaJitSubject[role].includes(before), 'nonvacuous actual mutation ' + name);
	if (role === 'workflow')
		assert(LUAJIT_BLOCK.includes(before), 'mutation stays in its owned region');
	const changed =
		role === 'workflow'
			? luaJitSubject.workflow.replace(LUAJIT_BLOCK, LUAJIT_BLOCK.replace(before, after))
			: luaJitSubject[role].replace(before, after);
	const altered = { ...luaJitSubject, [role]: changed };
	assert.throws(() => verifyLuaJitEnrollment(altered), undefined, name);
}
const unitTail = '      - name: Retain the source-bound linux-unit-suite qualification';
const driverHead = '      - name: Run the driver integration tests';
const uploadHead = '      - name: Upload mandatory integration evidence';
const harmlessUnitStep = '      - name: LuaJIT guard harmless adjacent step\n        run: true\n\n';
assert.strictEqual(luaJitSubject.workflow.split(unitTail).length, 2, 'unique original unit tail');
assert.strictEqual(luaJitSubject.workflow.split(driverHead).length, 2, 'unique driver head');
assert.strictEqual(luaJitSubject.workflow.split(uploadHead).length, 2, 'unique upload head');
verifyLuaJitEnrollment({
	...luaJitSubject,
	workflow: luaJitSubject.workflow.replace(driverHead, harmlessUnitStep + driverHead)
});
const omittedLuaJitBlock = luaJitSubject.workflow.replace(LUAJIT_BLOCK, '');
assert.notStrictEqual(
	omittedLuaJitBlock,
	luaJitSubject.workflow,
	'nonvacuous native block removal'
);
for (const [name, workflow] of [
	['native block omitted', omittedLuaJitBlock],
	[
		'behind skipped E2E prerequisite',
		omittedLuaJitBlock.replace(
			'      # A real X server and WM qualify logical RandR placement and input focus.',
			LUAJIT_BLOCK +
				'      # A real X server and WM qualify logical RandR placement and input focus.'
		)
	],
	['moved into a unit row', omittedLuaJitBlock.replace(unitTail, LUAJIT_BLOCK + unitTail)],
	[
		'before the driver integration tests',
		omittedLuaJitBlock.replace(driverHead, LUAJIT_BLOCK + driverHead)
	],
	['after its evidence record', omittedLuaJitBlock.replace(uploadHead, LUAJIT_BLOCK + uploadHead)]
]) {
	assert.notStrictEqual(workflow, luaJitSubject.workflow, 'nonvacuous placement mutation ' + name);
	assert.throws(() => verifyLuaJitEnrollment({ ...luaJitSubject, workflow }), undefined, name);
}
const portable = spawnSync(
	pythonExecutable(),
	['-B', path.join(ROOT, HARDWARE + 'layouts/test_xi2_luajit_diagnostic_portable.py')],
	{
		cwd: ROOT,
		encoding: 'utf8',
		timeout: HANG_BOUND_MS,
		maxBuffer: 65536,
		shell: false
	}
);
assert.ifError(portable.error);
assert.strictEqual(portable.signal, null, 'portable controls completed');
assert.strictEqual(portable.status, 0, 'actual portable controls: ' + portable.stderr);
assert.match(
	portable.stderr,
	/Ran 16 tests[\s\S]*\nOK(?:\r?\n|$)/,
	'all 16 actual portable cases executed'
);
console.log(
	'PASS additive LuaJIT XI2 enrollment: portable16/source refusals22/placement refusals5; ABI29/cookies3 native UNRUN'
);

// The ordered suites converge before packaging; no event admits a package after a failed E2E.
for (const [name, before, replacement] of [
	['package omits E2E', '    needs: [e2e-linux]', '    needs: []'],
	[
		'manual dispatch admits a failed E2E',
		'    needs: [e2e-linux]\n',
		"    needs: [e2e-linux]\n    if: ${{ !cancelled() && (needs.e2e-linux.result == 'success' || github.event_name == 'workflow_dispatch') }}\n"
	],
	[
		'package runs whatever the E2E result',
		'    needs: [e2e-linux]\n',
		'    needs: [e2e-linux]\n    if: always()\n'
	],
	[
		'unit prerequisite omitted',
		'    needs: [test-linux]\n    if: inputs.tail\n',
		'    if: inputs.tail\n'
	],
	['integration prerequisite omitted', '    needs: [integration-linux]\n', ''],
	[
		'verdict omits unit',
		'      ci_predecessors: ${{ toJSON(needs) }}',
		'      ci_predecessors: success'
	],
	[
		'verdict omits E2E',
		'    needs: [package-linux]\n    strategy:',
		'    needs: []\n    strategy:'
	],
	[
		'verdict ignores actual results',
		'          NEEDS: ${{ toJSON(needs) }}',
		'          NEEDS: success'
	]
]) {
	let workflow = subject.workflow;
	if (name === 'verdict omits unit' || name === 'verdict ignores actual results') {
		const owner = name === 'verdict omits unit' ? 'install-linux' : 'linux-ok';
		const body = pipeline
			.jobsOfText(workflow, '.github/workflows/ci-linux.yml')
			.find((job) => job.id === owner).body;
		assert.strictEqual(
			body.split(before).length,
			2,
			'unique scoped prerequisite mutation: ' + name
		);
		workflow = workflow.replace(body, body.replace(before, replacement));
	} else {
		assert.strictEqual(workflow.split(before).length, 2, 'unique prerequisite mutation: ' + name);
		workflow = workflow.replace(before, replacement);
	}
	assert.throws(() => verify({ ...subject, workflow }), undefined, name);
}
console.log(
	'PASS ordered XI2 prerequisites: 8 causal graph/status/consumer refusals; existing Linux-evidence truth tables remain authoritative; native UNRUN'
);
