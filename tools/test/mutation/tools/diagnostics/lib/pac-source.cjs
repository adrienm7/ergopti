// tools/test/mutation/tools/diagnostics/lib/pac-source.cjs

/**
 * ==============================================================================
 * MODULE: PAC Source Cohort Fixtures
 * DESCRIPTION: The frozen ten-case source cohort and its passing transcript.
 * ==============================================================================
 */
'use strict';

const h = require('./harness.cjs');
const { PAC_SOURCE: METHODS } = require('./scopes.cjs');
const pac = h.fresh('macos/xctest/native_pac_source_evidence.cjs');

const CLASS = 'ManagedPACSourceTests';
const NAMES = METHODS.map((m) => h.caseName(CLASS, m));
const PASSING = () => h.run({ [CLASS]: METHODS });
const judge = (lines, swift = 0, capture = 0) => pac.evaluate(h.text(lines), swift, capture);

module.exports = { pac, CLASS, METHODS, NAMES, PASSING, judge };
