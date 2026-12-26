// tools/build/mounts/build-generated-mounts.cjs

/**
 * ==============================================================================
 * MODULE: Generated Module Mounts
 * DESCRIPTION:
 * The second pass of the module mounts (build-module-mounts.cjs): it copies
 * the mounts manifest/paths.json marks `generated`, whose sources a generator
 * writes (a package's _generated/ folder). The registry runs it after every
 * other generator, so a mount never copies an output its generator has not
 * written yet in the same `npm run gen`.
 *
 * USAGE:  npm run gen (the registry runs this file), or node this file
 * ==============================================================================
 */

'use strict';

const { runPass } = require('./build-module-mounts.cjs');

runPass('generated');
