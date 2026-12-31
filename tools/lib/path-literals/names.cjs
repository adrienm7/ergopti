// tools/lib/path-literals/names.cjs

/**
 * ==============================================================================
 * MODULE: Names Of The Path Ids
 * DESCRIPTION:
 * Spells a path id the way each language names a constant. The generator writes
 * the constants with these names and the codemod reads them, so the two agree.
 * ==============================================================================
 */

'use strict';

const words = (id) => id.split(/[^A-Za-z0-9]+/).filter(Boolean);
const capital = (word) => word[0].toUpperCase() + word.slice(1);

/** An environment variable or a Java constant: "tools.test" -> "TOOLS_TEST". */
const upperName = (id) => id.toUpperCase().replace(/[^A-Z0-9]/g, '_');
/** An exported Go name: "tools.test" -> "ToolsTest". */
const pascalName = (id) => words(id).map(capital).join('');
/** A Swift constant: "tools.test" -> "toolsTest". */
const camelName = (id) => words(id)[0] + words(id).slice(1).map(capital).join('');

module.exports = { camelName, pascalName, upperName };
