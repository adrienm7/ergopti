// tools/test/test-module-graph.cjs

/**
 * ==============================================================================
 * MODULE: Module Graph Gate
 * DESCRIPTION:
 * Refuses a dependency cycle between the repository's modules and every
 * forbidden edge (module-graph.cjs: a package reading an app, a
 * catalog importing a module), and keeps architecture.svg drawn from
 * the current graph. The rules are proven first on planted graphs: a
 * three-module cycle, a self-contained module, a relative import into
 * another module, a scoped import and a package.json dependency.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const graphLib = require('../lib/modules/module-graph.cjs');
const diagram = require('../codegen/repository/gen-architecture-svg.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const PACKAGES = repoPaths.rel('packages');

/** The relative specifier a file of the planted graph imports another by. */
const from = (file, target) => path.posix.relative(path.posix.dirname(file), target);

const node = (name, kind, dir) => ({ name, kind, dir, packageName: `@ergopti/${name}` });
const registry = [
	node('app-one', 'app', 'apps/app-one'),
	node('alpha', 'package', `${PACKAGES}/features/alpha`),
	node('beta', 'package', `${PACKAGES}/features/beta`),
	node('gamma', 'package', `${PACKAGES}/layout/gamma`),
	node('alpha-catalog', 'catalog', `${PACKAGES}/features/alpha/catalog`)
];
const files = {
	[`${PACKAGES}/features/alpha/src/common/index.js`]:
		"const b = require('@ergopti/beta');\nconst self = require('./x.js');",
	[`${PACKAGES}/features/beta/src/common/index.js`]: `import g from '${from(`${PACKAGES}/features/beta/src/common/index.js`, `${PACKAGES}/layout/gamma/src/common/index.js`)}';`,
	[`${PACKAGES}/layout/gamma/package.json`]: JSON.stringify({
		dependencies: { '@ergopti/alpha': '*', left: '1' }
	}),
	[`${PACKAGES}/features/alpha/catalog/common/load.js`]: `import a from '${from(`${PACKAGES}/features/alpha/catalog/common/load.js`, `${PACKAGES}/features/alpha/src/common/index.js`)}';`,
	'apps/app-one/src/web/main.js': "import { x } from '@ergopti/alpha/sub';"
};
const planted = graphLib.buildGraph(registry, Object.keys(files), (rel) => files[rel]);
assert.deepEqual(
	planted.edges.map((e) => `${e.from}>${e.to}`),
	['alpha>beta', 'alpha-catalog>alpha', 'app-one>alpha', 'beta>gamma', 'gamma>alpha']
);
assert.deepEqual(graphLib.findCycles(planted), [['alpha', 'beta', 'gamma']]);
assert.deepEqual(
	graphLib.forbiddenEdges(planted).map((r) => `${r.edge.from}>${r.edge.to}`),
	['alpha-catalog>alpha']
);
const toApp = graphLib.buildGraph(
	registry,
	[`${PACKAGES}/features/beta/src/common/x.js`],
	(file) => `require('${from(file, 'apps/app-one/src/web/main.js')}')`
);
assert.deepEqual(
	graphLib.forbiddenEdges(toApp).map((r) => r.reason),
	[graphLib.FORBIDDEN.find((rule) => rule.to === 'app').reason]
);
assert.match(
	diagram.render({ nodes: [node('a<b', 'package', `${PACKAGES}/layout/a`)], edges: [] }),
	/a&lt;b/
);

const graph = diagram.currentGraph();
assert.ok(
	graph.nodes.length >= 10,
	`only ${graph.nodes.length} module(s): the registry was not read`
);
const failures = [];
for (const cycle of graphLib.findCycles(graph))
	failures.push(`dependency cycle: ${cycle.join(' -> ')} -> ${cycle[0]}`);
for (const { edge, reason } of graphLib.forbiddenEdges(graph))
	failures.push(
		`forbidden edge ${edge.from} -> ${edge.to} (${edge.file}: ${edge.spec}): ${reason}`
	);
const svg = fs.readFileSync(path.join(ROOT, diagram.OUT_REL), 'utf8');
if (svg !== diagram.render(graph)) failures.push(`${diagram.OUT_REL} is stale: run npm run gen`);

if (failures.length > 0) {
	for (const failure of failures) console.error(`FAIL ${failure}`);
	process.exit(1);
}
console.log(
	`module graph: ok (${graph.nodes.length} modules, ${graph.edges.length} edges, no cycle, no forbidden edge)`
);
