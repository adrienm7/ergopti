// tools/test/test-windows-screen-vision-replay-contract.cjs

/**
 * Keep the Windows C# matcher replay wired in CI. The compiled
 * ergopti_screen_vision.dll is the matcher the worker loads, and only a
 * Windows runner can run it, so a replay step that is dropped, moved before
 * the build, or pointed at a corpus vector the script cannot read would leave
 * the port unpinned without any red. This test runs here (Node) and pins:
 *
 * 1. the package-windows job builds the assembly and then replays the corpus,
 *    in Windows PowerShell 5.1 (the worker's host), once per run;
 * 2. the script loads the built assembly and the shared corpus, and reads
 *    only the corpus keys that exist in it, each vector field it uses
 *    included, so a renamed key fails here rather than on a runner;
 * 3. the script asserts every field the AutoHotkey replay asserts.
 */

'use strict';

const { REPO_ROOT: ROOT, expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const read = (relative) => readSpelled(path.join(ROOT, relative));

// The pipeline's view: the shared build action's steps sit in package-windows.
const workflow = require('./ci-pipeline.cjs').file(repoPath('{github.workflows}/ci-windows.yml'));
const script = read(repoPath('{tools.test}/test_screen_vision_matcher_replay.ps1'));
const cases = (name) =>
	JSON.parse(read(`${repoPath('{ergoptia.shared}')}/tests/corpus/keep_awake/${name}.json`));
const corpus = cases('auto_click_match_vectors');
const replayStep = 'Replay the auto-click corpus through the C# matcher';

// 1/ Workflow wiring.
const buildAt = workflow.indexOf(
	repoPath('./{tools.build}/windows/build_windows_screen_vision.ps1'),
	workflow.indexOf('package-windows:')
);
const replayAt = workflow.indexOf(`- name: ${replayStep}`);
assert.ok(buildAt > 0, 'package-windows builds the screen vision assembly');
assert.ok(replayAt > buildAt, 'the replay runs after the assembly is built');
assert.equal(workflow.split(`- name: ${replayStep}`).length - 1, 1, 'the replay runs once per run');
const step = workflow.slice(replayAt, workflow.indexOf('\n\n', replayAt));
assert.match(step, /shell: powershell\n/, 'the replay uses Windows PowerShell 5.1');
assert.match(step, /run: \.\/tools\/test\/test_screen_vision_matcher_replay\.ps1\b/);
assert.ok(
	replayAt > workflow.indexOf('package-windows:') && replayAt < workflow.indexOf('launch-windows:'),
	'the replay belongs to the package-windows job'
);

// 2/ The script reads what exists.
assert.match(script, /vendor[\\/]ergopti_screen_vision\.dll/);
assert.match(script, /keep_awake[\\/]auto_click_match_vectors\.json/);
for (const key of [
	'palette',
	'templates',
	'options',
	'vectors',
	'fractional_vectors',
	'resize_vectors',
	'ratio_vectors'
]) {
	assert.ok(key in corpus, `the corpus defines ${key}`);
	assert.match(script, new RegExp(`\\$Corpus\\.${key}\\b`), `the script reads ${key}`);
}
for (const key of [
	'threshold',
	'scales',
	'display_scales',
	'coarse_min_px',
	'coarse_margin',
	'coarse_candidates'
]) {
	assert.ok(key in corpus.options, `the corpus options define ${key}`);
	assert.match(script, new RegExp(`options\\.${key}\\b`), `the script reads options.${key}`);
}
const used = new Set();
for (const vector of corpus.vectors) {
	for (const key of Object.keys(vector)) used.add(key);
}
for (const key of ['template_scale', 'threshold', 'reason', 'score_near', 'expect', 'scene']) {
	assert.ok(used.has(key), `a corpus vector uses ${key}`);
	assert.ok(script.includes(key), `the script handles ${key}`);
}
for (const key of ['capture_scale', 'display_scale', 'scales']) {
	assert.ok(
		corpus.fractional_vectors.some((vector) => vector.options && key in vector.options),
		`a fractional vector overrides ${key}`
	);
	assert.ok(script.includes(`'${key}'`), `the script applies the override ${key}`);
}
for (const key of ['factor', 'rows', 'expect'])
	assert.match(script, new RegExp(`\\.${key}\\b`), `the script reads ${key}`);
for (const key of ['capture_scale', 'display_scale']) {
	assert.match(script, new RegExp(`\\.${key}\\b`), `the script reads the ratio vector's ${key}`);
}
assert.match(script, /Matcher\]::Ratio\(/, 'the script replays the ratio');
const sceneKeys = new Set();
for (const vector of corpus.vectors) {
	for (const key of Object.keys(vector.scene)) sceneKeys.add(key);
}
for (const key of sceneKeys) assert.ok(script.includes(key), `the script handles scene.${key}`);

// 3/ Same assertions as the AutoHotkey replay.
assert.match(script, /'auto_click_refusal_vectors\.json'/);
const refusals = cases('auto_click_refusal_vectors');
for (const key of [
	'options',
	'template',
	'image',
	'ratio_vectors',
	'option_vectors',
	'size_vectors'
]) {
	assert.ok(key in refusals, `the refusal cases define ${key}`);
	assert.match(
		script,
		new RegExp(`\\$Refusals\\.${key}\\b`),
		`the script reads the refusal ${key}`
	);
}
assert.match(script, /Matcher\]::ScalesRefusal\(/, 'the script replays the refusal reasons');
for (const field of ['x', 'y', 'width', 'height', 'scale']) {
	assert.match(script, new RegExp(`expect\\.${field}\\b`), `the script asserts expect.${field}`);
}
assert.match(script, /\.Score/, 'the script pins the best score');
assert.match(script, /template_uniform/, 'the script pins the uniform-template refusal');

console.log(
	'[OK] the Windows C# matcher replay is wired after the assembly build and reads only the corpus it has.'
);
