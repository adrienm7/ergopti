// tools/prototypes/shared-core/core-tap-hold/tests/web/engine_cases.mjs

/**
 * ==============================================================================
 * MODULE: Web Engine Cases
 * DESCRIPTION:
 * Writes what the browser tap-hold engine answers to random sequences of keys
 * over random bindings, event for event, one JSON line each, for the core's
 * parity replay (web_engine_parity.rs) while both engines exist.
 *
 * FEATURES & RATIONALE:
 * 1. The shared vectors say what is right; the random sequences find where the
 *    core differs from the engine it replaces in a corner no vector names.
 *    Their seed is fixed: a red is the same again.
 * 2. The sequences are those of hands: a key goes up only after it went down,
 *    and the time runs forward, across every threshold.
 *
 * USAGE: node engine_cases.mjs <output file> <sequences>
 * ==============================================================================
 */

import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const require = createRequire(path.join(here, '..', '..', '..', '..', 'package.json'));
const repoPaths = require('#paths');
const { answeredLines, randomSequences } = await import(
	repoPaths.abs('tap_hold.package', 'tests', 'web', 'unit', 'engine_cases.js')
);

const [file, count] = process.argv.slice(2);
fs.writeFileSync(file, answeredLines(randomSequences(Number(count))));
