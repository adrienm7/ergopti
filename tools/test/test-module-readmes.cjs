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
 * README must pass. A package also has its README in French, which the site
 * shows: part by part, it must be faithful and written from today's English.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const modules = require('../lib/modules/modules.cjs');
const readme = require('../lib/modules/module-readme.cjs');
const { readmeParts } = require('../lib/site/site-content.cjs');
const { pairReadme, printOf } = require('../lib/modules/readme-translation.cjs');
const { checkFrenchMarkdown } = require('./lib/learn-translation-check.cjs');

/**
 * The problems of a translated README, part by part.
 * @param {object} english The parts of README.md.
 * @param {string} text The translation.
 * @param {string} where Its path.
 * @returns {string[]} What is stale, unfaithful or badly written.
 */
function readmeProblems(english, text, where) {
	return pairReadme(english, text, where).flatMap(({ english: part, translated }) => {
		const name = part.heading || 'the description';
		const print = printOf(part);
		return [
			...(translated.print === print
				? []
				: [
						`« ${name} » of README.md has changed; read it again, then write <!-- translates: ${print} -->`
					]),
			...checkFrenchMarkdown(part.markdown, translated.markdown).map((p) => `« ${name} »: ${p}`)
		];
	});
}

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

// Every package has its README in French, as the site shows it, and none is stale.
const where = 'zz/README.fr.md';
const planted = { summary: 'Two keys.', sections: [{ heading: 'Data', markdown: 'In `a.json`.' }] };
const [said, data] = [{ heading: '', markdown: 'Two keys.' }, planted.sections[0]].map(printOf);
const french = `# @ergopti/zz\n\n<!-- translates: ${said} -->\n\nDeux touches.\n\n## Données\n\n<!-- translates: ${data} -->\n\nDans \`a.json\`.\n`;
assert.deepEqual(readmeProblems(planted, french, where), []);
assert.match(
	readmeProblems(planted, french.replace(data, '0a0a0a0a0a0a'), where)[0],
	/« Data » of README\.md has changed; read it again, then write <!-- translates: /
);
assert.match(
	readmeProblems(planted, french.replace('Dans', 'Voyez votre'), where)[0],
	/addresses the reader/
);
assert.throws(
	() => readmeProblems(planted, french.split('\n## ')[0], where),
	/0 sections, where README\.md has 1 to translate/
);
const stale = registry
	.filter(({ kind }) => kind === 'package')
	.flatMap(({ dir }) => {
		const [english, translated] = ['README.md', 'README.fr.md'].map((name) =>
			path.join(repoPaths.REPO_ROOT, dir, name)
		);
		if (!fs.existsSync(translated)) return [`${dir}/README.fr.md: missing`];
		const parts = readmeParts(fs.readFileSync(english, 'utf8'), `${dir}/README.md`);
		const text = fs.readFileSync(translated, 'utf8');
		return readmeProblems(parts, text, `${dir}/README.fr.md`).map(
			(p) => `${dir}/README.fr.md: ${p}`
		);
	});
assert.deepEqual(stale, [], `French READMEs:\n  ${stale.join('\n  ')}`);
console.log(`module READMEs: ok (${registry.length} modules, ${sections.length} sections)`);
