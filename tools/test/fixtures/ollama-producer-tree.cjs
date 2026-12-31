// tools/test/fixtures/ollama-producer-tree.cjs

/**
 * ==============================================================================
 * MODULE: Planted Managed Ollama Producer Output
 * DESCRIPTION:
 * What one managed Ollama build cell leaves behind, complete and consistent
 * with this checkout, for the tests of the handoff.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const CONTRACT_BYTES = fs.readFileSync(
	path.join(ROOT, repoPaths.rel('ai', 'data/managed_ollama_runtime.json'))
);
const CONTRACT = JSON.parse(CONTRACT_BYTES.toString('utf8'));
const sha256 = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const SOURCES = Object.fromEntries(
	CONTRACT.source_fingerprint_paths.map((relative) => [
		relative,
		sha256(fs.readFileSync(path.join(ROOT, repoPaths.expandData(relative))))
	])
);

/** Writes one complete, internally consistent producer output tree. */
function producerTree(scratch, context) {
	const asset = CONTRACT.assets['macos-' + context.architecture].filename;
	const assets = path.join(scratch, 'build', 'assets');
	fs.mkdirSync(assets, { recursive: true });
	const assetBytes = Buffer.from('clean native asset ' + context.architecture);
	fs.writeFileSync(path.join(assets, asset), assetBytes);
	const provenance = {
		schema_version: 1,
		capability: CONTRACT.capability,
		version: CONTRACT.version,
		runtime_contract_sha256: sha256(CONTRACT_BYTES),
		repository_source_sha256: SOURCES,
		repository_commit: context.sha,
		platform: 'darwin',
		source_commit: CONTRACT.source_commit,
		go_version: CONTRACT.go_version,
		architecture: context.architecture,
		filename: asset,
		sha256: sha256(assetBytes),
		bytes: assetBytes.length
	};
	const provenanceBytes = Buffer.from(JSON.stringify(provenance, null, 2) + '\n');
	fs.writeFileSync(path.join(assets, asset + '.provenance.json'), provenanceBytes);
	fs.writeFileSync(path.join(assets, asset + '.go-tests.jsonl'), '{"Action":"pass"}\n');
	fs.writeFileSync(path.join(assets, asset + '.go-tests.stderr.txt'), '');
	fs.writeFileSync(
		path.join(assets, asset + '.go-tests.receipt.json'),
		JSON.stringify({
			schema_version: 1,
			repository_commit: context.sha,
			repository_source_sha256: SOURCES,
			runtime_contract_sha256: sha256(CONTRACT_BYTES),
			source_commit: CONTRACT.source_commit,
			go_version: CONTRACT.go_version,
			platform: 'darwin',
			architecture: context.architecture,
			native_execution: true
		})
	);
	const catalogue = path.join(scratch, 'build', 'staged', 'managed_ollama_release.json');
	fs.mkdirSync(path.dirname(catalogue), { recursive: true });
	fs.writeFileSync(
		catalogue,
		JSON.stringify({
			schema_version: 1,
			repository_commit: context.sha,
			runtime_contract_sha256: sha256(CONTRACT_BYTES),
			repository_source_sha256: SOURCES,
			assets: {
				['darwin-' + context.architecture]: {
					filename: asset,
					sha256: provenance.sha256,
					bytes: provenance.bytes,
					provenance_sha256: sha256(provenanceBytes)
				}
			}
		})
	);
	fs.writeFileSync(path.join(scratch, 'build', 'official-input-receipt.json'), '{}\n');
	fs.writeFileSync(path.join(scratch, 'managed-ollama-producer-build.log'), 'built\n');
	return {
		ERGOPTI_OLLAMA_ASSET: path.join(assets, asset),
		ERGOPTI_OLLAMA_CATALOGUE: catalogue,
		ERGOPTI_OLLAMA_BUILD_ROOT: path.join(scratch, 'build'),
		RUNNER_TEMP: scratch
	};
}

module.exports = { CONTRACT, CONTRACT_BYTES, SOURCES, sha256, producerTree };
