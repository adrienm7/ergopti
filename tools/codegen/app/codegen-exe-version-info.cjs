// tools/codegen/app/codegen-exe-version-info.cjs

/**
 * ==============================================================================
 * MODULE: Windows Exe Version Resource Codegen
 * DESCRIPTION:
 * Writes {ergoptia.windows}/_generated/exe_version_info.ahk, the
 * Ahk2Exe directives that give Ergoptia.exe its product name, publisher,
 * description, copyright and links (file Properties > Details).
 *
 * WHY THIS EXISTS:
 * The directives were typed in Ergoptia.ahk, so the exe's copyright, the
 * macOS Info.plist and the Linux packages each spelled their own notice. The
 * values now come from {tools.lib}/product/app-metadata.cjs through
 * {tools.ci}/windows/windows-exe-version-info.cjs, which the CI check of the compiled
 * exe reads too.
 *
 * USAGE:  node <this file>
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { INCLUDE, renderInclude } = require('../../ci/windows/windows-exe-version-info.cjs');

const ROOT = require('../../lib/repo-paths.cjs').REPO_ROOT;
const output = path.join(ROOT, INCLUDE);
fs.mkdirSync(path.dirname(output), { recursive: true });
fs.writeFileSync(output, renderInclude(), 'utf8');
console.log(`[OK] wrote ${INCLUDE}`);
