// tools/test/linux-ci-evidence.cjs

/**
 * ============================================================================
 * MODULE: Linux CI Evidence Contract
 * DESCRIPTION:
 * Records machine-readable proof for Linux CI subjects and verifies that every
 * mandatory manifest subject both ran and passed before linux-ok, the evidence
 * gate of {github.workflows}/ci-linux.yml, can be green.
 * A job the manifest splits into matrix shards must deliver exactly one
 * document per declared shard: a successful matrix whose row recorded nothing
 * (or a row the matrix lost) is refused even when its subjects look complete.
 * A narrowed run (change-impact.cjs) may scope the Unit stage to the rows that
 * hold the changed features' tests; a group row left out records a scoped-out
 * envelope, which verify admits only when the persisted plan names that run's
 * scope and leaves the row out.
 * ============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

// A shard is a matrix value that also names an artifact and a file.
const SHARD = /^[a-z0-9][a-z0-9-]*$/;

function fail(message) {
	throw new Error(message);
}

function parseArgs(argv) {
	const parsed = { subjects: [] };
	for (let index = 0; index < argv.length; index += 1) {
		const argument = argv[index];
		if (!argument.startsWith('--')) fail(`unexpected argument: ${argument}`);
		const key = argument.slice(2).replace(/-/g, '_');
		const value = argv[index + 1];
		if (!value || value.startsWith('--')) fail(`missing value for ${argument}`);
		index += 1;
		if (key === 'subject') parsed.subjects.push(value);
		else parsed[key] = value;
	}
	return parsed;
}

function readJson(filePath, label) {
	try {
		return JSON.parse(fs.readFileSync(filePath, 'utf8'));
	} catch (error) {
		fail(`${label} is not readable JSON: ${error.message}`);
	}
}

function validateManifest(manifest) {
	if (manifest.schema_version !== 1 || !manifest.jobs || Array.isArray(manifest.jobs)) {
		fail('Linux CI coverage manifest must have schema_version 1 and a jobs object');
	}
	for (const [job, contract] of Object.entries(manifest.jobs)) {
		if (!['mandatory', 'optional', 'complete'].includes(contract.classification)) {
			fail(`${job} has an invalid coverage classification`);
		}
		if (!contract.subjects || Object.keys(contract.subjects).length === 0) {
			fail(`${job} declares no evidence subjects`);
		}
		if (
			contract.shards !== undefined &&
			(!Array.isArray(contract.shards) ||
				contract.shards.length === 0 ||
				new Set(contract.shards).size !== contract.shards.length ||
				contract.shards.some((shard) => typeof shard !== 'string' || !SHARD.test(shard)))
		) {
			fail(`${job} declares invalid shards`);
		}
		for (const [subject, floor] of Object.entries(contract.subjects)) {
			if (!subject || !Number.isInteger(floor) || floor < 1) {
				fail(`${job}/${subject} has an invalid assertion floor`);
			}
		}
		// A job whose rows record different subjects names them per row; together
		// they are exactly the job's subjects, each recorded by one row.
		if (contract.shard_subjects !== undefined) {
			const rows = contract.shard_subjects;
			const listed = Object.values(rows ?? {}).flat();
			if (
				!rows ||
				Array.isArray(rows) ||
				JSON.stringify(Object.keys(rows)) !== JSON.stringify(contract.shards ?? []) ||
				Object.values(rows).some((subjects) => !Array.isArray(subjects) || subjects.length === 0) ||
				new Set(listed).size !== listed.length ||
				JSON.stringify([...listed].sort()) !== JSON.stringify(Object.keys(contract.subjects).sort())
			) {
				fail(`${job} declares invalid shard subjects`);
			}
		}
	}
}

function validateEvidenceDocument(document, expectedSha) {
	if (document.schema_version !== 1) fail('evidence has an unsupported schema_version');
	for (const field of ['job', 'sha', 'architecture', 'distro', 'session', 'interpreter']) {
		if (typeof document[field] !== 'string' || document[field].trim() === '') {
			fail(`evidence is missing ${field}`);
		}
	}
	if (document.sha !== expectedSha) {
		fail(`${document.job} evidence belongs to ${document.sha}, expected ${expectedSha}`);
	}
	if (!document.subjects || Array.isArray(document.subjects)) {
		fail(`${document.job} evidence has no subjects object`);
	}
	if (
		document.shard !== undefined &&
		(typeof document.shard !== 'string' || !SHARD.test(document.shard))
	) {
		fail(`${document.job} evidence has an invalid shard`);
	}
	for (const [subject, assertions] of Object.entries(document.subjects)) {
		if (!subject || !Number.isInteger(assertions) || assertions < 1) {
			fail(`${document.job}/${subject} has no positive executed assertion count`);
		}
	}
}

/** The job whose group rows a scoped Unit stage may leave out. */
const SCOPED_JOB = 'test-linux';

/**
 * The Unit rows a persisted plan left out of this run, or none.
 * @param {object|null} plan A read publication plan record, or null.
 * @param {string} expectedSha The run's source.
 * @returns {Set<string>}
 */
function scopedOutRows(plan, expectedSha) {
	if (plan === null) return new Set();
	const { validate } = require('../ci/release/publication-plan.cjs');
	const UnitScope = require('../ci/scope/unit-scope.cjs');
	validate(plan);
	if (plan.context.source_sha !== expectedSha) fail('the persisted plan belongs to another source');
	const known = UnitScope.everyRow('linux');
	const scope = UnitScope.parseSummary(plan.plan.unit_rows_linux, known);
	return new Set(known.filter((row) => !scope.rows.includes(row)));
}

/**
 * What a persisted plan leaves to the complete run: the jobs the manifest
 * classifies so, and the installation lots of the other distributions.
 * @param {object} manifest The coverage manifest.
 * @param {object|null} plan A read publication plan record, or null for everything.
 * @returns {{jobs: Set<string>, keys: Set<string>}} keys are job/subject.
 */
function leftToComplete(manifest, plan) {
	const { isComplete } = require('../ci/release/publication-plan.cjs');
	if (plan === null || isComplete(plan)) return { jobs: new Set(), keys: new Set() };
	const { loadPlan, lotsOfRun } = require('../ci/scope/linux-install-matrix.cjs');
	const install = loadPlan(path.resolve(__dirname, '../..'));
	const kept = new Set(lotsOfRun(install, false));
	return {
		jobs: new Set(
			Object.keys(manifest.jobs).filter((job) => manifest.jobs[job].classification === 'complete')
		),
		keys: new Set(
			install.matrix.lot
				.filter((lot) => !kept.has(lot))
				.map((lot) => 'install-linux/' + install.metadata[lot].id)
		)
	};
}

function verifyAggregate({ manifest, needs, evidence, expectedSha, plan = null }) {
	validateManifest(manifest);
	if (!needs || Array.isArray(needs)) fail('needs must be an object');
	const leftOut = scopedOutRows(plan, expectedSha);
	const later = leftToComplete(manifest, plan);

	const indexedEvidence = new Map();
	const scopedEvidence = new Set();
	const shardEvidence = new Set();
	for (const document of evidence) {
		validateEvidenceDocument(document, expectedSha);
		const owner = manifest.jobs[document.job];
		if (owner && (owner.shards !== undefined || document.shard !== undefined)) {
			if (!owner.shards || !owner.shards.includes(document.shard))
				fail(`${document.job} evidence names undeclared shard ${document.shard}`);
			const shardKey = document.job + '#' + document.shard;
			if (shardEvidence.has(shardKey))
				fail(`duplicate evidence document for ${document.job} shard ${document.shard}`);
			shardEvidence.add(shardKey);
		}
		if (document.scoped_out !== undefined) {
			const contract = manifest.jobs[document.job];
			if (
				document.scoped_out !== true ||
				document.job !== SCOPED_JOB ||
				Object.keys(document.subjects).length ||
				!leftOut.has(document.shard) ||
				!contract?.shards?.includes(document.shard)
			)
				fail(
					`${document.job} shard ${document.shard} is scoped out without the persisted plan leaving it out`
				);
			for (const subject of contract.shard_subjects[document.shard]) {
				const key = document.job + '/' + subject;
				if (indexedEvidence.has(key)) fail('Duplicate scoped-out evidence.');
				scopedEvidence.add(key);
			}
			continue;
		}
		const contract = manifest.jobs[document.job];
		if (!contract) fail(`evidence names unclassified job ${document.job}`);
		for (const [subject, assertions] of Object.entries(document.subjects)) {
			if (!Object.hasOwn(contract.subjects, subject)) {
				fail(`evidence names unclassified subject ${document.job}/${subject}`);
			}
			if (
				contract.shard_subjects !== undefined &&
				!contract.shard_subjects[document.shard]?.includes(subject)
			) {
				fail(`${document.job} shard ${document.shard} recorded another row's subject ${subject}`);
			}
			const key = `${document.job}/${subject}`;
			if (indexedEvidence.has(key) || scopedEvidence.has(key))
				fail(`duplicate evidence for ${key}`);
			indexedEvidence.set(key, assertions);
		}
	}

	for (const [job, contract] of Object.entries(manifest.jobs)) {
		const dependency = needs[job];
		const isRequired = contract.classification !== 'optional' && !later.jobs.has(job);
		if (!dependency) {
			if (contract.classification !== 'optional')
				fail(`mandatory job ${job} is missing from needs`);
			continue;
		}
		if (later.jobs.has(job) && dependency.result !== 'skipped')
			fail(`${job} is left to the complete run and concluded ${dependency.result}`);
		if (isRequired && dependency.result !== 'success') {
			fail(`mandatory job ${job} concluded ${dependency.result || 'without a result'}`);
		}
		if (
			contract.classification === 'optional' &&
			['failure', 'cancelled'].includes(dependency.result)
		) {
			fail(`optional job ${job} concluded ${dependency.result}`);
		}
		if (dependency.result !== 'success') continue;
		for (const shard of contract.shards ?? []) {
			if (!shardEvidence.has(job + '#' + shard))
				fail(`successful job ${job} has no evidence from shard ${shard}`);
		}
		for (const [subject, floor] of Object.entries(contract.subjects)) {
			const key = `${job}/${subject}`;
			const assertions = indexedEvidence.get(key);
			if (later.keys.has(key)) {
				if (assertions) fail(`${key} is left to the complete run and was recorded`);
				continue;
			}
			if (!assertions && scopedEvidence.has(key)) continue;
			if (!assertions) fail(`successful job ${job} has no evidence for ${subject}`);
			if (assertions < floor)
				fail(`${key} recorded ${assertions} assertion(s), expected at least ${floor}`);
		}
	}

	for (const job of Object.keys(needs)) {
		if (!manifest.jobs[job]) fail(`needs contains unclassified Linux job ${job}`);
	}
	return {
		scoped_out: [...leftOut].filter((row) => shardEvidence.has(SCOPED_JOB + '#' + row))
	};
}

/** Records that the change impact plan left this Unit group row out of the run. */
function recordScopedOut(options) {
	if (
		options.job !== SCOPED_JOB ||
		!options.output ||
		!options.sha ||
		!options.architecture ||
		options.subjects.length ||
		!SHARD.test(options.shard || '')
	)
		fail('Invalid scoped-out record request.');
	const document = {
		schema_version: 1,
		job: options.job,
		shard: options.shard,
		sha: options.sha,
		architecture: options.architecture,
		distro: 'ubuntu',
		session: 'not-run-scoped-out',
		interpreter: 'not-run-scoped-out',
		subjects: {},
		scoped_out: true
	};
	fs.mkdirSync(path.dirname(options.output), { recursive: true });
	fs.writeFileSync(options.output, JSON.stringify(document, null, 2) + '\n');
}

function record(options) {
	for (const field of [
		'job',
		'output',
		'sha',
		'architecture',
		'distro',
		'session',
		'interpreter'
	]) {
		if (!options[field]) fail(`record requires --${field.replace(/_/g, '-')}`);
	}
	const subjects = {};
	for (const specification of options.subjects) {
		const match = specification.match(/^([^=]+)=([1-9]\d*)$/);
		if (!match) fail(`invalid --subject value: ${specification}`);
		if (subjects[match[1]]) fail(`duplicate subject: ${match[1]}`);
		subjects[match[1]] = Number(match[2]);
	}
	if (Object.keys(subjects).length === 0) fail('record requires at least one --subject');
	if (options.shard !== undefined && !SHARD.test(options.shard)) fail('invalid --shard value');
	const document = {
		schema_version: 1,
		job: options.job,
		...(options.shard !== undefined ? { shard: options.shard } : {}),
		sha: options.sha,
		architecture: options.architecture,
		distro: options.distro,
		session: options.session,
		interpreter: options.interpreter,
		subjects
	};
	fs.mkdirSync(path.dirname(options.output), { recursive: true });
	fs.writeFileSync(options.output, `${JSON.stringify(document, null, 2)}\n`);
}

function loadEvidence(directory) {
	if (!fs.existsSync(directory)) fail(`evidence directory does not exist: ${directory}`);
	return fs
		.readdirSync(directory, { recursive: true })
		.filter((entry) => entry.endsWith('.json'))
		.map((entry) => readJson(path.join(directory, entry), `evidence ${entry}`));
}

function main(argv) {
	const [command, ...rest] = argv;
	const options = parseArgs(rest);
	if (command === 'record-scoped-out') {
		recordScopedOut(options);
		return;
	}
	if (command === 'record') {
		record(options);
		return;
	}
	if (command === 'verify') {
		for (const field of ['manifest', 'needs', 'evidence_dir', 'sha']) {
			if (!options[field]) fail(`verify requires --${field.replace(/_/g, '-')}`);
		}
		const result = verifyAggregate({
			manifest: readJson(options.manifest, 'manifest'),
			needs: JSON.parse(options.needs),
			evidence: loadEvidence(options.evidence_dir),
			expectedSha: options.sha,
			plan: options.plan ? require('../ci/release/publication-plan.cjs').read(options.plan) : null
		});
		if (result.scoped_out.length)
			process.stdout.write(
				'Unit rows left out by the persisted change impact plan: ' +
					result.scoped_out.join(', ') +
					'\n'
			);
		return;
	}
	fail('usage: linux-ci-evidence.cjs <record|verify> [options]');
}

if (require.main === module) {
	try {
		main(process.argv.slice(2));
	} catch (error) {
		process.stderr.write(`Linux CI evidence error: ${error.message}\n`);
		process.exitCode = 1;
	}
}

module.exports = { validateManifest, verifyAggregate, recordScopedOut };
