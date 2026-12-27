// tools/test/test-quiet-grep-pipes.cjs

/**
 * ==============================================================================
 * MODULE: No Command Is Piped Into A Quiet grep Under pipefail
 * DESCRIPTION:
 * Reads every tracked bash script and workflow that sets pipefail and refuses
 * `command | grep -q word`, which answers « absent » now and then for a word
 * that is there. `grep -q word <<< "$(command)"` reads the output whole.
 *
 * ROOT CAUSE ENCODED:
 * The Linux layout installer asked find for its own files that way. On Alpine
 * it sometimes saw none, and downloaded another version instead.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { quietGrepPipes } = require('./lib/quiet-grep-pipes.cjs');

const HEAD = 'set -euo pipefail\n';

const REFUSED = [
	"if find . -name 'v*' -print 2>/dev/null | grep -q .; then",
	"if ! list | grep -qx 'one'; then",
	'ready && list | grep -Fxq "one"',
	'printf "%s" "$a" && list | grep -q one',
	"list | tr ' ' '\\n' | grep -qx one",
	'list | grep -v two | grep -q one',
	'list | LC_ALL=C grep -i -q one',
	'list | grep --quiet one',
	'list \\\n\t| grep -q one',
	'list |\n\tgrep -q one'
];

const ACCEPTED = [
	'grep -q one <<< "$(list)"',
	'grep -q one file || grep -q two file',
	'[ -n "$(list | grep one)" ]',
	'list | grep one > found',
	'printf \'%s\\n\' "$text" | grep -q one',
	"if ! printf '%s' \"$text\" | tr 'A' 'a' | grep -q one; then",
	'ready && echo "$text" | grep -q one',
	'# list | grep -q one',
	'bash -c "list | grep -q one"'
];

for (const line of REFUSED)
	assert.equal(quietGrepPipes(`${HEAD}${line}\n`).length, 1, `must be refused: ${line}`);
for (const line of ACCEPTED)
	assert.deepEqual(quietGrepPipes(`${HEAD}${line}\n`), [], `must be accepted: ${line}`);
assert.deepEqual(quietGrepPipes('set -eu\nlist | grep -q one\n'), [], 'pipefail makes the fault');
assert.deepEqual(quietGrepPipes(`${HEAD}\n\nlist | grep -q one\n`), [4], 'the line is named');

const read = (file) => fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8');
const scripts = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z', '--', '*.sh', '*.yml']).filter(
	(file) => fs.existsSync(path.join(repoPaths.REPO_ROOT, file))
);
const judged = scripts.map((file) => ({ file, text: read(file) }));
const strict = judged.filter(({ text }) => text.includes('pipefail'));
assert.ok(strict.length > 0, 'the scan must find the scripts that set pipefail');

assert.deepEqual(
	strict.flatMap(({ file, text }) => quietGrepPipes(text).map((line) => `${file}:${line}`)),
	[],
	'write grep -q word <<< "$(command)": through a pipe the word can be missed'
);
console.log(
	`[OK] None of the ${strict.length} scripts with pipefail pipes a command into grep -q.`
);
