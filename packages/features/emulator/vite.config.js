// packages/features/emulator/vite.config.js

/**
 * ==============================================================================
 * MODULE: Emulator Demo Server
 * DESCRIPTION:
 * Serves the framework-free demo page of this package with Vite, which the
 * repository already uses: it resolves the workspace packages by name and
 * compiles @ergopti/hotstrings-web's TypeScript, which a browser cannot load
 * as is. Run from the repository root: npm run demo:emulator.
 *
 * FEATURES & RATIONALE:
 * 1. The demo reads the shipped files (registry layouts, the hotstring
 *    catalogue projection, the metrics and analyser classic scripts) through
 *    aliases built from the repository path ids, never through spelled folders.
 * 2. The site embeds the same modules the same way: it needs the
 *    @ergopti/hotstrings-web alias below, since that package is outside the
 *    npm workspaces.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const MARKER = path.join('manifest', 'paths.json');
let root = HERE;
while (!fs.existsSync(path.join(root, MARKER))) {
	const parent = path.dirname(root);
	if (parent === root) throw new Error('no repository above the emulator demo');
	root = parent;
}
const repoPaths = createRequire(path.join(root, 'package.json'))('#paths');

export default {
	root: path.join(HERE, 'src', 'web', 'demo'),
	resolve: {
		alias: {
			'@ergopti/hotstrings-web': repoPaths.abs('hotstrings_web', 'src', 'web', 'index.ts'),
			'#layouts-registry': repoPaths.abs('layouts.registry'),
			'#hotstrings-catalogue': repoPaths.abs('hotstrings', '_generated', 'web', 'catalogue'),
			'#hotstrings-data': repoPaths.abs('hotstrings.catalog', 'common'),
			'#metrics-web': repoPaths.abs('metrics', 'src', 'web'),
			'#metrics-generated': repoPaths.abs('metrics', '_generated', 'web'),
			'#analyzer': repoPaths.abs('analyzer'),
			'#shared-ui': repoPaths.abs('lab.ui'),
			'#emulator-languages': path.join(HERE, 'catalog', 'languages')
		}
	},
	server: { fs: { allow: [root] } }
};
