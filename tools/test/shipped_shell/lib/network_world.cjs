// tools/test/shipped_shell/lib/network_world.cjs

/**
 * ==============================================================================
 * MODULE: Network Policy World
 * DESCRIPTION:
 * The real network-retry.sh, a launcher of the application a case plays, and what
 * a program started after the policy would find in its environment.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { plantAi } = require('./ai_world.cjs');
const { DISPLAY } = require('./product_names.cjs');

const NAMES = ['http_proxy', 'HTTP_PROXY', 'https_proxy', 'HTTPS_PROXY', 'all_proxy', 'ALL_PROXY'];
const RELAY = 'http://relay.example:3128';
const SHOWN = [
	...NAMES,
	'NO_PROXY',
	'no_proxy',
	'UV_SYSTEM_CERTS',
	'SSL_CERT_FILE',
	'SSL_CERT_DIR'
];
/** What a program started afterwards would find in its environment. */
const SHOW = `env | grep -E '^(${SHOWN.join('|')})=' | sort`;

/**
 * Plants the policy; the network and the waits are played.
 * @param {{folder: Function, plant: Function}} cases The open cases.
 */
function plantPolicy(cases) {
	const { plant } = cases;
	const at = plantAi(cases);
	at.policy = (lines, env = {}) => at.source(['network-retry.sh'], lines, env);
	/** The environment a child gets once these lines have run, and the status of the last. */
	at.child = (lines, env = {}) => {
		const run = at.policy(`${lines}; status=$?; ${SHOW}; exit "$status"`, env);
		const given = Object.fromEntries(
			run.stdout
				.split('\n')
				.filter(Boolean)
				.map((line) => [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1)])
		);
		return { status: run.status, given, said: run.stderr };
	};
	/** The launcher of the application, as it names itself to its scripts. */
	at.launcher = (body = 'exit 0', place = `Contents/MacOS/${DISPLAY}`) => {
		const file = path.join(at.base, place);
		plant(file, `#!/bin/bash\n${body}\n`);
		fs.chmodSync(file, 0o755);
		const { dev, ino } = fs.statSync(file);
		return {
			ERGOPTI_LAUNCHER_EXECUTABLE: file,
			ERGOPTI_LAUNCHER_DEVICE: `${dev}`,
			ERGOPTI_LAUNCHER_INODE: `${ino}`
		};
	};
	return at;
}
const both = (value) => ({ HTTPS_PROXY: value, https_proxy: value });

module.exports = { NAMES, RELAY, both, plantPolicy };
