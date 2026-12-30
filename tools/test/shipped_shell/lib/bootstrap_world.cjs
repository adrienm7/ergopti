// tools/test/shipped_shell/lib/bootstrap_world.cjs

/**
 * ==============================================================================
 * MODULE: Bootstrap World
 * DESCRIPTION:
 * A Mac without a Python, where the pinned uv and the pinned interpreter are played
 * and served by the played network.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { plantAi, quote } = require('./ai_world.cjs');

const BOOTSTRAP = ['network-retry.sh', 'native_python_bootstrap.sh'];
const stages = (text, tag) =>
	[...text.matchAll(new RegExp(`^\\[${tag}\\] stage: (.*)$`, 'gm'))].map(([, name]) => name);

/** An uv that installs a Python where it is told, and says where. */
const UV = [
	'case "$1 $2" in',
	'"python install") mkdir -p "$UV_PYTHON_INSTALL_DIR/found/bin"; cp "$PYTHON_PROGRAM" "$UV_PYTHON_INSTALL_DIR/found/bin/python3"',
	'	ls "$UV_PYTHON_CACHE_DIR" > "$STORE/cached"; echo noise ;;',
	'"python find") echo "$UV_PYTHON_INSTALL_DIR/found/bin/python3" ;;',
	'esac'
].join('\n');

/** A Mac whose archives are served, and a Python that notes what it is asked. */
function plantMac(cases, python = 'exit 0') {
	const at = plantAi(cases);
	at.wheel = at.releases(UV);
	const program = path.join(at.base, 'python-program');
	fs.writeFileSync(program, at.played('python3', python), { mode: 0o755 });
	fs.rmSync(path.join(at.tools, 'python3'));
	at.env.PYTHON_PROGRAM = program;
	at.root = path.join(at.support, 'native-bootstrap');
	at.python = path.join(at.root, 'python', 'found', 'bin', 'python3');
	/** Runs the bootstrap and prints what it exported. */
	at.bootstrap = (env, { root = at.root, before = '', after = '' } = {}) =>
		at.source(
			BOOTSTRAP,
			`${before}\nnative_bootstrap_python ${quote(root)}; status=$?\n${after}\nprintf '%s' "\${ERGOPTI_BOOTSTRAP_PYTHON-none}"; exit "$status"`,
			env
		);
	return at;
}

const python = (at) =>
	at
		.pin('managed-python-release.sh', 'MANAGED_PYTHON_URL')
		.replace('${ERGOPTI_HOST_GITHUB}', 'github.com');

module.exports = { BOOTSTRAP, plantMac, python, stages };
