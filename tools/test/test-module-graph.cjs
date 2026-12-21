// tools/test/test-module-graph.cjs

/**
 * ==============================================================================
 * MODULE: Module Graph Gate
 * DESCRIPTION:
 * Refuses a dependency cycle between the repository's modules and every
 * forbidden edge (tools/lib/module-graph.cjs: a package reading an app, a
 * catalog importing a module), and keeps docs/architecture.svg drawn from
 * the current graph. The rules are proven first on planted graphs: a
 * three-module cycle, a self-contained module, a relative import into
 * another module, a scoped import and a package.json dependency.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const graphLib = require('../lib/module-graph.cjs');
const diagram = require('../codegen/gen-architecture-svg.cjs');

const ROOT = path.resolve(__dirname, '..', '..');

const node = (name, kind, dir) => ({ name, kind, dir, packageName: `@ergopti/${name}` });
const registry = [
	node('app-one', 'app', 'apps/app-one'),
	node('alpha', 'package', 'packages/features/alpha'),
	node('beta', 'package', 'packages/features/beta'),
	node('gamma', 'package', 'packages/layout/gamma'),
	node('alpha-catalog', 'catalog', 'packages/features/alpha/catalog')
];
const files = {
	'packages/features/alpha/src/common/index.js':
		"const b = require('@ergopti/beta');\nconst self = require('./x.js');",
	'packages/features/beta/src/common/index.js':
		"import g from '../../../../layout/gamma/src/common/index.js';",
	'packages/layout/gamma/package.json': JSON.stringify({
		dependencies: { '@ergopti/alpha': '*', left: '1' }
	}),
	'packages/features/alpha/catalog/common/load.js': "import a from '../../src/common/index.js';",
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
	['packages/features/beta/src/common/x.js'],
	() => "require('../../../../../apps/app-one/src/web/main.js')"
);
assert.deepEqual(
	graphLib.forbiddenEdges(toApp).map((r) => r.reason),
	[graphLib.FORBIDDEN.find((rule) => rule.to === 'app').reason]
);
assert.match(
	diagram.render({ nodes: [node('a<b', 'package', 'packages/layout/a')], edges: [] }),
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
