// tools/test/shipped_shell/lib/mlx_output.cjs

/**
 * ==============================================================================
 * MODULE: MLX Installer Output
 * DESCRIPTION:
 * The words ensure-mlx-deps.sh tells the application, and the Python it asks uv for.
 * ==============================================================================
 */

'use strict';

const REQUEST = 'cpython-3.11-macos-aarch64-none';
const BUILD = ['VENV_CREATING', 'VENV_CREATED', 'DEPS_SYNCING', 'DEPS_SYNCED', 'IMPORT_CHECKING'];
const MARKERS = ['VENV_SYNC_RAN', ...BUILD];
const lines = (names) => names.map((name) => `${name}\n`).join('');
const error = (text) => `[MLX-DEPS] ❌ ${text}\n`;
const info = (text) => `[MLX-DEPS] ${text}\n`;

module.exports = { BUILD, MARKERS, REQUEST, error, info, lines };
