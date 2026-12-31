// tools/test/shipped_shell/lib/venv_world.cjs

/**
 * ==============================================================================
 * MODULE: Virtualenv Installers World
 * DESCRIPTION:
 * A bundle or a checkout with the project of one AI runtime, and an uv that
 * really makes the folders it is asked for: what the installer then publishes,
 * keeps or puts back is read on the disk.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { plantAi, sha256 } = require('./ai_world.cjs');

const PACKAGES = ['mlx_lm', 'huggingface_hub', 'jinja2', 'safetensors', 'truststore'];
/** An uv that makes an environment, fills it, and knows one Python. */
const UV = [
	'case "$1" in',
	'	--help) echo "      --system-certs"; echo noise >&2 ;;',
	'	--version) echo "uv 0.13.17" ;;',
	'	venv) mkdir -p "$2/bin" "$2/lib/python3.12/site-packages"; cp "$PYTHON_PROGRAM" "$2/bin/python"; : > "$2/pyvenv.cfg"; echo noise ;;',
	`	sync) for name in ${PACKAGES.join(' ')}; do mkdir -p "$UV_PROJECT_ENVIRONMENT/lib/python3.12/site-packages/$name"; done; echo noise ;;`,
	'	python) case "$2" in',
	'		find) [ -e "$STORE/python-there" ] || exit 2; echo "$STORE/managed-python" ;;',
	'		install) : > "$STORE/python-there"; cp "$PYTHON_PROGRAM" "$STORE/managed-python"; echo noise ;;',
	'	esac ;;',
	'esac'
].join('\n');

/**
 * Plants one installer.
 * @param {{folder: Function, plant: Function}} cases The open cases.
 * @param {{bundle?: boolean, mtplx?: boolean, uv?: boolean}} [options] Run by the application,
 *     which cannot write in its own bundle; the MTPLX runtime; uv already there.
 */
function plantVenv(cases, { bundle = true, mtplx = false, uv = true } = {}) {
	const at = plantAi(cases);
	const { plant } = cases;
	at.name = mtplx ? 'ensure-mtplx-deps.sh' : 'ensure-mlx-deps.sh';
	at.project = mtplx ? path.join(at.engine, 'runtimes', 'mtplx_python') : at.macos;
	plant(path.join(at.project, 'pyproject.toml'), 'project\n');
	plant(path.join(at.project, 'uv.lock'), 'lock\n');
	const program = path.join(at.base, 'python-program');
	fs.writeFileSync(program, at.played('python', 'exit 0'), { mode: 0o755 });
	fs.rmSync(path.join(at.tools, 'python'));
	at.env.PYTHON_PROGRAM = program;
	at.wheel = at.releases(UV);
	at.owned = path.join(at.support, 'mlx-uv');
	at.uv = bundle ? path.join(at.owned, 'bin', 'uv') : path.join(at.home, '.local', 'bin', 'uv');
	if (uv) plant(at.uv, at.wheel, 0o755);
	const own = mtplx ? ['.venv-mtplx', 'mtplx-venv'] : ['.venv', 'mlx-venv'];
	at.venv = bundle ? path.join(at.support, own[1]) : path.join(at.macos, own[0]);
	if (bundle) at.env.ERGOPTI_CONFIG_DIR = path.join(at.home, 'config');
	fs.writeFileSync(path.join(at.env.STORE, 'python-there'), '');
	at.start = (env) => at.run(at.name, [], env);
	/** The lines meant for the application, one per step. */
	at.fingerprint = (project = 'project\n', lock = 'lock\n') => `${sha256(project)}:${sha256(lock)}`;
	/** The folders beside the environment that a run may leave. */
	at.leftovers = () => {
		const folder = path.dirname(at.venv);
		if (!fs.existsSync(folder)) return [];
		return fs.readdirSync(folder).filter((name) => /\.(bootstrap|rollback)\./.test(name));
	};
	/** An environment already installed, with a mark of its own. */
	at.installed = (hash = at.fingerprint()) => {
		plant(path.join(at.venv, 'bin', 'python'), fs.readFileSync(program, 'utf8'), 0o755);
		plant(path.join(at.venv, 'pyvenv.cfg'));
		plant(path.join(at.venv, 'mark'), 'earlier\n');
		for (const name of PACKAGES)
			fs.mkdirSync(path.join(at.venv, 'lib', 'python3.12', 'site-packages', name), {
				recursive: true
			});
		if (hash !== null) plant(path.join(at.venv, '.last_sync_hash'), hash);
	};
	at.isEarlier = () => fs.existsSync(path.join(at.venv, 'mark'));
	/** The words of uv for each of its calls but the questions. */
	at.worked = () => at.calls('uv').filter(([word]) => !word.startsWith('--'));
	/** What the Python of the environments was asked. */
	at.probed = () => at.calls('python');
	return at;
}

module.exports = { PACKAGES, plantVenv };
