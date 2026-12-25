// tools/test/fixtures/ci-scoped-full-branches.cjs
'use strict';

/** Inspect retained full command bodies after admitting one exact reviewed scope wrapper. */
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { memoizeBySource } = require('../../lib/drivers/script-source.cjs');
const raw = require('../ci-pipeline.cjs');
const qualification = require('../../ci/release/dev-release-qualification.cjs');
const contract = require('./ci-scoped-full-branches.json');

function validateBoundary() {
	const policy = qualification.validatePolicy(
		qualification.parseClosedJson(fs.readFileSync(qualification.STABLE_POLICY_PATH, 'utf8'))
	);
	assert.deepEqual(
		Object.keys(policy.scopes),
		contract.scope_ids,
		'unknown qualification scope inventory'
	);
	return policy;
}
function unwrap(code, protocol) {
	if (protocol.embedded === true) {
		assert.equal(
			code.split(protocol.prefix).length,
			2,
			'unknown or weakened embedded scope admission'
		);
		assert.equal(protocol.suffix, '', 'unknown embedded scope refusal');
		let full = code.replace(protocol.prefix, '');
		for (const edit of protocol.edits) {
			assert.equal(
				full.split(edit.before).length,
				edit.count + 1,
				'embedded full-default binding must remain'
			);
			full = full.split(edit.before).join(edit.after);
		}
		assert.ok(full.trim(), 'the retained embedded command must remain nonempty');
		return full;
	}
	assert.ok(code.startsWith(protocol.prefix), 'unknown or weakened scoped command admission');
	assert.ok(code.endsWith(protocol.suffix), 'unknown or weakened scoped command refusal');
	let full = code.slice(protocol.prefix.length, -protocol.suffix.length);
	assert.ok(full.trim(), 'the retained full command body must be nonempty');
	full = full
		.split('\n')
		.map((line) => {
			if (!line.trim()) return '';
			assert.ok(
				line.startsWith(' '.repeat(protocol.strip)),
				'invalid retained command indentation'
			);
			return line.slice(protocol.strip);
		})
		.join('\n');
	// The wrapper adds the same strict shell setup as the retained original body.
	// Two identical consecutive setups convey one full-default command boundary.
	full = full.replace(/^set -euo pipefail\nset -euo pipefail\n/, 'set -euo pipefail\n');
	return [protocol.retained_prefix, full, protocol.retained_suffix]
		.filter((part) => part !== undefined)
		.join('\n');
}
/**
 * Projects every reviewed scoped command of a workflow onto its full body. A
 * control changes one workflow at a time, so the others, with the policy that
 * admitted them, are projected once.
 */
function projectScopedSteps(text, rel) {
	return projections(JSON.stringify([rel, validateBoundary(), text]));
}
const projections = memoizeBySource(
	(key) => {
		const [rel, policy, text] = JSON.parse(key);
		return projectWorkflow(text, rel, policy);
	},
	64 * 1024 * 1024
);
function projectWorkflow(text, rel, policy) {
	let result = text;
	const seen = new Set();
	const seenConsumers = new Set();
	const seenRepublishers = new Set();
	for (const job of raw.jobsOfText(text, rel))
		for (const step of raw.steps(job.body)) {
			const matches = contract.slots.filter(
				(slot) => slot.file === rel && slot.job === job.id && slot.step === step.name
			);
			const consumers = contract.receipt_consumers.filter(
				(owner) => owner.file === rel && owner.job === job.id && owner.step === step.name
			);
			const republishers = contract.receipt_republishers.filter(
				(owner) => owner.file === rel && owner.job === job.id && owner.step === step.name
			);
			const lines = raw.runOf(step.body);
			if (!lines) {
				assert.equal(
					matches.length + consumers.length + republishers.length,
					0,
					'the reviewed scoped command must retain its run body'
				);
				continue;
			}
			const code = lines.join('\n');
			// A republisher admits receipts another job issued and branches on no
			// disposition: its exact body validates them and leaves no full route.
			if (republishers.length) {
				assert.equal(republishers.length, 1, 'duplicate receipt republisher');
				assert.equal(matches.length + consumers.length, 0, 'a republisher issues nothing');
				const owner = republishers[0];
				assert.notEqual(owner.issuer_job, job.id, 'a republisher receives from another job');
				assert.ok(owner.scopes.length > 0, 'a republisher names the scopes it admits');
				for (const scope of owner.scopes)
					assert.ok(Object.hasOwn(policy.scopes, scope), 'unknown republished scope ' + scope);
				assert.equal(code, owner.body, 'unknown or weakened receipt republisher');
				const identity = job.id + '/' + step.name;
				assert.ok(!seenRepublishers.has(identity), 'duplicate receipt republisher');
				seenRepublishers.add(identity);
				continue;
			}
			if (consumers.length) {
				assert.equal(consumers.length, 1, 'duplicate receipt consumer');
				assert.equal(matches.length, 0, 'a receipt consumer cannot become an issuer');
				const consumer = consumers[0];
				const issuer = contract.slots.filter(
					(slot) =>
						slot.file === rel &&
						slot.job === consumer.issuer_job &&
						slot.step === consumer.issuer_step
				);
				assert.equal(issuer.length, 1, 'the receipt consumer must retain its original issuer');
				assert.equal(
					contract.protocols[issuer[0].protocol].scope,
					consumer.scope,
					'consumer scope must match issuer'
				);
				assert.equal(
					policy.scopes[consumer.scope].path,
					rel,
					'consumer workflow must match issuer'
				);
				assert.equal(
					policy.scopes[consumer.scope].args[0],
					consumer.issuer_job,
					'original issuer job must remain'
				);
				assert.equal(
					policy.scopes[consumer.scope].args[1],
					consumer.issuer_command,
					'original issuer command must remain'
				);
				assert.equal(code, consumer.body, 'unknown or weakened readonly receipt consumer');
				const identity = job.id + '/' + step.name;
				assert.ok(!seenConsumers.has(identity), 'duplicate readonly receipt consumer');
				seenConsumers.add(identity);
				continue;
			}
			if (!matches.length && !code.includes('--validate-scope-receipt')) continue;
			assert.equal(
				matches.length,
				1,
				'unknown or duplicated scoped command owner: ' + rel + '/' + job.id + '/' + step.name
			);
			const slot = matches[0],
				protocol = contract.protocols[slot.protocol];
			assert.equal(policy.scopes[protocol.scope].path, rel, 'scope and workflow owner must agree');
			if (slot.owner_job !== undefined) {
				const siblings = {
					'Receive actual managed HTTP native clients': [
						'macos-native-http',
						'Receive actual independent managed HTTP native clients'
					],
					'Run Swift launcher tests on macOS 26': [
						'macos-native-pac',
						'Qualify actual native PAC and WPAD XCTest controls'
					]
				};
				// The macOS 26 launcher cell repeats these scopes of the macOS 15 cells.
				assert.equal(job.id, 'e2e-hs', 'reviewed duplicate job must remain');
				assert.ok(Object.hasOwn(siblings, step.name), 'unknown duplicate scoped owner');
				assert.equal(protocol.scope, siblings[step.name][0], 'duplicate scope family must remain');
				assert.equal(slot.owner_job, 'e2e-hs', 'original scope owner must remain');
				assert.equal(slot.owner_step, siblings[step.name][1], 'original scope step must remain');
				assert.equal(
					policy.scopes[protocol.scope].args[1],
					slot.owner_step,
					'scope and original step owner must agree'
				);
			}
			assert.equal(
				policy.scopes[protocol.scope].args[0],
				slot.owner_job ?? job.id,
				'scope and job owner must agree'
			);
			const identity = job.id + '/' + step.name;
			assert.ok(!seen.has(identity), 'duplicate scoped command owner');
			seen.add(identity);
			const full = unwrap(code, protocol);
			const run = /^        run: \|\n(?: {10}[^\n]*(?:\n|$)|\n)*/m.exec(step.body);
			assert.ok(run, 'the reviewed wrapper must have one literal run block');
			const replacement = full.includes('\n')
				? '        run: |\n' +
					full
						.split('\n')
						.map((line) => '          ' + line)
						.join('\n') +
					'\n'
				: '        run: ' + full + '\n';
			const projected = step.body.replace(run[0], () => replacement);
			assert.equal(
				result.split(step.body).length,
				2,
				'the source step must be unique and nonempty'
			);
			result = result.replace(step.body, () => projected);
		}
	const expected = contract.slots
		.filter((slot) => slot.file === rel)
		.map((slot) => slot.job + '/' + slot.step);
	assert.equal(
		new Set(expected).size,
		expected.length,
		'reviewed command identities must be unique'
	);
	assert.deepEqual(
		[...seen].sort(),
		expected.sort(),
		'every reviewed scoped command owner must remain'
	);
	const expectedConsumers = contract.receipt_consumers
		.filter((owner) => owner.file === rel)
		.map((owner) => owner.job + '/' + owner.step);
	assert.equal(
		new Set(expectedConsumers).size,
		expectedConsumers.length,
		'receipt consumers must be unique'
	);
	assert.deepEqual(
		[...seenConsumers].sort(),
		expectedConsumers.sort(),
		'every readonly receipt consumer must remain'
	);
	assert.deepEqual(
		[...seenRepublishers].sort(),
		contract.receipt_republishers
			.filter((owner) => owner.file === rel)
			.map((owner) => owner.job + '/' + owner.step)
			.sort(),
		'every receipt republisher must remain'
	);
	return result;
}
function projectLinuxHarness(source) {
	const { prefix, suffix } = contract.linux_harness;
	assert.equal(source.split(prefix).length, 2, 'exact native harness scope admission must remain');
	assert.equal(source.split(suffix).length, 2, 'exact native harness refusal must remain');
	const start = source.indexOf(prefix),
		end = source.indexOf(suffix, start + prefix.length);
	const body = source.slice(start + prefix.length, end);
	assert.ok(body.trim(), 'native full command must remain nonempty');
	assert.ok(
		body.split('\n').every((line) => line.startsWith('\t\t')),
		'native full command indentation'
	);
	return (
		source.slice(0, start) +
		body
			.split('\n')
			.map((line) => line.slice(1))
			.join('\n') +
		source.slice(end + suffix.length)
	);
}
module.exports = { projectScopedSteps, projectLinuxHarness, unwrap, contract };
