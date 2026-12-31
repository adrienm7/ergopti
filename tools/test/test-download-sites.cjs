// tools/test/test-download-sites.cjs

/**
 * ==============================================================================
 * MODULE: Download Sites Test
 * DESCRIPTION:
 * Runs {tools.ci}/security/download-sites.cjs on this checkout (every driver source that
 * can start a download is registered with its trigger and guard, the AI-off
 * boot gates of Windows, macOS and Linux hold, and AI is disabled by default),
 * then proves each check can fail: an unregistered download, a count that
 * drifts, a removed consent guard, a removed AI-off boot gate, a shared
 * default that turns AI on, and a policy that leaves an OS without a gate.
 * ==============================================================================
 */

'use strict';
const repoPaths = require('../lib/repo-paths.cjs');

const assert = require('node:assert/strict');
const fs = require('node:fs');
const Gate = require('../ci/security/download-sites.cjs');

const raw = repoPaths.readData(Gate.POLICY_PATH);
const policy = Gate.validatePolicy(raw);

// 1. The checkout passes: every download site is registered and guarded.
const files = Gate.listSources();
const live = Gate.check(policy, files, Gate.readRepo);
assert.deepEqual(live.errors, [], live.errors.join('\n'));
assert.ok(policy.sites.length >= 40, 'the registry names the known download sites');

/**
 * Runs the gate over the checkout with some files replaced.
 * @param {object} overrides path -> text (null removes the file).
 * @param {object} [usePolicy] Compiled policy.
 * @returns {string[]} The errors.
 */
function verdict(overrides, usePolicy = policy) {
	const extra = Object.keys(overrides).filter((file) => !files.includes(file));
	const read = (file) => (file in overrides ? overrides[file] : Gate.readRepo(file));
	return Gate.check(usePolicy, [...files, ...extra], read).errors;
}

// 2. A new download nobody reviewed fails, in each driver's language.
for (const [file, text] of [
	[
		repoPaths.expand('{ergoptia.linux}/modules/new_feature.lua'),
		'HttpClient.download(url, {}, path, {}, done)'
	],
	[
		repoPaths.expand('{ergoptia.windows}/modules/new_feature.ahk'),
		'Download("https://example.invalid/m.bin", Path)'
	],
	[
		repoPaths.expand('{ergoptia.windows}/vendor/new_feature.ps1'),
		'Invoke-WebRequest -Uri $u -OutFile $p'
	],
	[
		repoPaths.expand('{ergoptia.macos}/modules/new_feature.sh'),
		'curl --fail \\\n\t--output "$p" "$u"'
	],
	[repoPaths.expand('{ergoptia.macos}/ai/new_model.py'), 'snapshot_download("org/model")'],
	[repoPaths.expand('{ergoptia.macos}/ai/new_pull.lua'), 'run("ollama pull " .. tag)']
]) {
	const errors = verdict({ [file]: text });
	assert.ok(
		errors.some((error) => error.startsWith(`${file}: unregistered download site`)),
		`${file} must be refused: ${errors.join('\n')}`
	);
}

// 3. A registered site whose count grows fails until it is reviewed.
const mb = repoPaths.expand('{ergoptia.windows}/ai/engine/ollama/managed_bootstrap.ahk');
const mbText = Gate.readRepo(mb);
assert.ok(
	verdict({ [mb]: `${mbText}\n; ollama pull again\n` }).some((e) =>
		e.includes('ollama_pull occurs')
	)
);

// 4. Removing the model consent of the Windows bootstrap fails the gate
// (its two helpers name it as their guard too).
const unguarded = mbText.replace('if !this._Consent("model", this.Model)', 'if false');
const guardErrors = verdict({ [mb]: unguarded });
assert.ok(
	guardErrors.some((e) => e.startsWith(`${mb}: its consent guard`)),
	guardErrors.join('\n')
);
assert.ok(guardErrors.some((e) => e.includes('ollama-model-pull.ps1: its consent guard')));

// 5. A silent boot that consents to install or pull fails the AI-off gate.
const silentInstall = mbText.replace('return Kind == "start"', 'return true');
assert.ok(
	verdict({ [mb]: silentInstall }).some((e) => e.includes('(windows): the AI-off boot gate'))
);

// 6. The macOS and Linux boot gates are each load-bearing.
const macInit = repoPaths.expand('{ergoptia.macos}/init.lua');
const macErrors = verdict({
	[macInit]: Gate.readRepo(macInit).replace('if boot_llm_enabled then', 'if true then')
});
assert.ok(macErrors.some((e) => e.includes('(macos): the AI-off boot gate')));
const repair = repoPaths.rel('ai', 'engine/local_servers/runtime_repair.lua');
const linuxErrors = verdict({
	[repair]: Gate.readRepo(repair).replace(
		"if explicit_consent~=true or (action~='download'",
		'if (false'
	)
});
assert.ok(linuxErrors.some((e) => e.includes('(linux): the AI-off boot gate')));

// 7. AI enabled by default fails.
const defaults = policy.default_ai.path;
const on = JSON.stringify({ ...JSON.parse(Gate.readRepo(defaults)), llm_enabled: true });
assert.ok(verdict({ [defaults]: on }).some((e) => e.includes('llm_enabled must default to false')));

// 8. A removed site is reported so its entry cannot outlive it.
const ps1 = repoPaths.expand('{ergoptia.windows}/vendor/ergopti_updater_staging.ps1');
assert.ok(verdict({ [ps1]: null }).some((e) => e.includes('no longer exists')));

// 9. The policy needs an AI-off gate per OS and a guard per site.
assert.throws(
	() => Gate.validatePolicy({ ...raw, ai_off: raw.ai_off.filter((entry) => entry.os !== 'linux') }),
	/no boot gate for linux/
);
assert.throws(
	() => Gate.validatePolicy({ ...raw, sites: [{ ...raw.sites[0], guard: '' }] }),
	/needs the guard/
);
assert.throws(
	() => Gate.validatePolicy({ ...raw, sites: [{ ...raw.sites[0], trigger: 'boot' }] }),
	/unknown trigger/
);

console.log(`download-sites: ${policy.sites.length} sites and every failure mode checked.`);
