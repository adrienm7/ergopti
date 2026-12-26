// tools/test/tools-codegen/m-s/managed-bootstrap-lower-bounds.test.cjs

/**
 * ==============================================================================
 * MODULE: Managed Bootstrap Policy Lower Bounds
 * DESCRIPTION:
 * Every numeric budget of the signed native image must accept one, the smallest
 * positive value. Each is set alone on the committed policy pair.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { render } = require('../../../codegen/network/codegen-managed-bootstrap.cjs');

const SHARED = path.join(require('#paths').REPO_ROOT, repoPath('{ergoptia.shared}'));

const committed = (file) => JSON.parse(fs.readFileSync(path.join(SHARED, file), 'utf8'));

const CASES = [
	['bootstrap', 'maximum_metadata_bytes', 'maximumMetadataBytes'],
	['bootstrap', 'maximum_certificate_bytes', 'maximumCertificateBytes'],
	['bootstrap', 'maximum_certificate_files', 'maximumCertificateFiles'],
	['proxy', 'max_proxy_bytes', 'maximumProxyBytes'],
	['proxy', 'native_pac.max_script_bytes', 'maximumPACSourceBytes'],
	['proxy', 'redirects.max_hops', 'maximumPACRedirects']
];

for (const [side, place, constant] of CASES)
	test(`a policy may set ${place} to one`, () => {
		const pair = {
			bootstrap: committed('ai/data/managed_ollama_bootstrap.json'),
			proxy: committed('core/network/data/proxy_policy.json')
		};
		const parts = place.split('.');
		const field = parts.pop();
		parts.reduce((node, part) => node[part], pair[side])[field] = 1;
		const swift = render(
			Buffer.from(JSON.stringify(pair.bootstrap)),
			Buffer.from(JSON.stringify(pair.proxy))
		);
		assert.ok(swift.includes(`\tstatic let ${constant} = 1\n`), swift);
	});
