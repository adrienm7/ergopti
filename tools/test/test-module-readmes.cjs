// tools/test/test-module-readmes.cjs

/**
 * ==============================================================================
 * MODULE: Module README Gate
 * DESCRIPTION:
 * Every module (a folder with a module.json) has a README with the sections
 * of the module-readme.md template, in the template's order, so a reader
 * finds the purpose, public API, data, tests and recipes at the same place in
 * every module. The self-tests prove that a missing or reordered section is
 * refused, that a heading inside a code fence does not count, and that the
 * template renders with every placeholder filled; then every real module
 * README must pass.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const modules = require('../lib/modules.cjs');
const readme = require('../lib/module-readme.cjs');

const sections = readme.requiredSections();
assert.ok(sections.length >= 5, `${readme.TEMPLATE_REL} lost its sections: ${sections.join(', ')}`);

// The rendered template passes, with every placeholder filled.
const rendered = readme.renderReadme('zz/README.md', {
	package: '@ergopti/zz',
	description: 'A planted module.',
	entry: modules.DEFAULT_ENTRY,
	test: 'node --test'
});
assert.match(rendered, /^<!-- zz\/README.md -->\n/);
assert.doesNotMatch(rendered, /\{\{/);
assert.deepEqual(readme.checkReadme(rendered, sections), []);
assert.throws(() => readme.renderReadme('zz/README.md', {}), /no value for/);

// A missing section, a reordered one and a fenced heading are refused.
const without = rendered.replace(`## ${sections[1]}\n`, '');
assert.deepEqual(readme.checkReadme(without, sections), [
	`missing the « ## ${sections[1]} » section`
]);
const swapped = rendered
	.replace(`## ${sections[0]}\n`, '## @@first\n')
	.replace(`## ${sections[1]}\n`, `## ${sections[0]}\n`)
	.replace('## @@first\n', `## ${sections[1]}\n`);
assert.match(readme.checkReadme(swapped, sections)[0], /must follow the template order/);
const fenced = without.replace('\n## ', `\n\`\`\`md\n## ${sections[1]}\n\`\`\`\n\n## `);
assert.deepEqual(readme.checkReadme(fenced, sections), [
	`missing the « ## ${sections[1]} » section`
]);

// Every module README conforms.
const problems = [];
const registry = modules.loadModules();
for (const m of registry) {
	const rel = `${m.dir}/README.md`;
	const text = fs.readFileSync(path.join(repoPaths.REPO_ROOT, rel), 'utf8');
	for (const p of readme.checkReadme(text, sections)) problems.push(`${rel}: ${p}`);
}
assert.deepEqual(problems, [], `module READMEs break the template:\n  ${problems.join('\n  ')}`);
console.log(`module READMEs: ok (${registry.length} modules, ${sections.length} sections)`);
