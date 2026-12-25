// tools/test/lib/editor-mutation-compiler-emulation.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Emulation Test Fixtures
 * DESCRIPTION:
 * The records the emulation table tests write their small sources with.
 *
 * FEATURES & RATIONALE:
 * 1. Built on the compiler harness, which loads the package sources.
 * ==============================================================================
 */

'use strict';

const { Compiler, TABLES, layer } = require('./editor-mutation-compiler.cjs');

// ==========================
// ======= 1/ Records =======
// ==========================

const emulate = (source, platform) =>
	Compiler.compileEmulation(source, TABLES, platform && { platform });
const held = (id, ...keys) => ({ id, mode: 'held', keys });
const select = (required, optional = []) => ({ required, optional });
const base = layer('base', [], { KeyA: { text: 'a' } });

module.exports = { emulate, held, select, base };
