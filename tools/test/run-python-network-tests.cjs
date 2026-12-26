// tools/test/run-python-network-tests.cjs

/**
 * ==============================================================================
 * MODULE: Python Network Adapter Test Runner
 * DESCRIPTION:
 * Runs every unit test of the python-network folder from one command: the
 * shared proxy policy and relay readers, and the macOS adapters that talk to
 * the signed native HTTP worker. No test opens a network connection.
 *
 * FEATURES & RATIONALE:
 * 1. A file runs only where its needs exist: the macOS adapters drive a POSIX
 *    shell worker, and the Hugging Face transport needs the httpx2 package.
 *    What is left out is printed with its reason.
 * 2. A file missing from FILES, or a run that executed no test, is a failure.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');

const { pythonExecutable } = require('../lib/host/python.cjs');

const FOLDER = path.join(__dirname, 'python-network');
const PYTHON = pythonExecutable();
const run = (args) =>
	spawnSync(PYTHON, args, {
		encoding: 'utf8',
		env: { ...process.env, PYTHONIOENCODING: 'utf-8', PYTHONDONTWRITEBYTECODE: '1' }
	});

const NEEDS = {
	posix: {
		met: () => process.platform !== 'win32',
		reason: 'its scripted worker is a POSIX shell script'
	},
	httpx2: {
		met: () => run(['-c', 'import httpx2']).status === 0,
		reason: `${PYTHON} has no httpx2 package`
	}
};
const FILES = {
	'test_managed_http.py': ['posix', 'httpx2'],
	'test_native_http.py': ['posix'],
	'test_native_http_bounds.py': ['posix'],
	'test_native_ollama_api.py': ['posix'],
	'test_python_network_proxy_policy.py': [],
	'test_python_proxy_auth_relay.py': []
};

const found = fs.readdirSync(FOLDER).filter((name) => /^test_.*\.py$/.test(name));
const problems = found
	.filter((name) => !(name in FILES))
	.map((name) => `${name} is not listed in ${path.basename(__filename)}`);
let total = 0;
for (const [name, needs] of Object.entries(FILES)) {
	const missing = needs.find((need) => !NEEDS[need].met());
	if (missing) {
		console.log(`SKIP ${name}: ${NEEDS[missing].reason}`);
		continue;
	}
	const result = run([path.join(FOLDER, name)]);
	const count = Number(/^Ran (\d+) tests? in /m.exec(result.stderr || '')?.[1] ?? 0);
	if (result.error || result.status !== 0 || count === 0) {
		const reason = result.error ? result.error.message : `exit status ${result.status}`;
		problems.push(`${name}: ${reason}, ${count} test(s) run\n${result.stderr || ''}`);
		continue;
	}
	total += count;
	console.log(`OK ${name}: ${count} tests`);
}
if (problems.length > 0) {
	console.error(`\n${problems.join('\n')}`);
	process.exit(1);
}
console.log(`\n${total} Python network tests passed.`);
