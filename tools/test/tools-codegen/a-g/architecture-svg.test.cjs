// tools/test/tools-codegen/a-g/architecture-svg.test.cjs

/**
 * ==============================================================================
 * MODULE: Module Architecture Diagram Behaviour
 * DESCRIPTION:
 * Renders planted graphs through gen-architecture-svg.cjs and reads the boxes
 * and arrows back by their coordinates, then runs its command line on a small
 * temporary repository to check writing and --check.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const { isolatedGitEnv } = require('../../lib/isolated-git-env.cjs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const diagram = require('../../../codegen/repository/gen-architecture-svg.cjs');
const { withSandbox } = require('../helpers/script-tree-apps.cjs');

const app = (name) => ({ name, kind: 'app', dir: `apps/${name}` });
const pkg = (name, group) => ({
	name,
	kind: 'package',
	dir: path.posix.join('packages', group, name)
});
const catalog = (name, group) => ({
	name,
	kind: 'catalog',
	dir: path.posix.join('packages', group, 'x', 'catalog')
});
const edge = (from, to) => ({ from, to, file: `${from}.js`, spec: `@x/${to}` });

// ==========================================
// ==========================================
// ======= 1/ Readers =======================
// ==========================================
// ==========================================

/** Box corner, fill and size by module name. */
function boxes(svg) {
	const out = {};
	for (const m of svg.matchAll(
		/<g><rect x="(\d+)" y="(\d+)" width="(\d+)" height="(\d+)" rx="6" fill="(#\w+)"[^>]*\/><text x="(\d+)" y="(\d+)"[^>]*>([^<]*)<\/text><\/g>/g
	)) {
		const [, x, y, width, height, fill, tx, ty, name] = m;
		out[name] = { x: +x, y: +y, width: +width, height: +height, fill, label: [+tx, +ty] };
	}
	return out;
}

/** Each arrow's path and tooltip. */
const arrows = (svg) =>
	[
		...svg.matchAll(
			/<path d="(M[^"]+C[^"]+)"[^>]*marker-end="url\(#arrow\)"><title>([^<]*)<\/title>/g
		)
	].map(([, d, title]) => ({ d, title }));

// ==========================================
// ==========================================
// ======= 2/ Layout ========================
// ==========================================
// ==========================================

const GRAPH = {
	nodes: [
		app('app1'),
		app('app2'),
		pkg('ana', 'analysis'),
		pkg('core1', 'core'),
		pkg('feat', 'features'),
		catalog('cat', 'features'),
		pkg('lay', 'layout'),
		pkg('serv', 'services')
	],
	edges: [edge('app1', 'feat'), edge('serv', 'ana'), edge('feat', 'cat'), edge('app2', 'app1')]
};

test('one column per group, apps first, boxes stacked in graph order', () => {
	const svg = diagram.render(GRAPH);
	const at = boxes(svg);
	const positions = Object.fromEntries(Object.entries(at).map(([n, b]) => [n, [b.x, b.y]]));
	assert.deepEqual(positions, {
		app1: [30, 96],
		app2: [30, 144],
		ana: [280, 96],
		core1: [530, 96],
		feat: [780, 96],
		cat: [780, 144],
		lay: [1030, 96],
		serv: [1280, 96]
	});
	for (const b of Object.values(at)) {
		assert.deepEqual([b.width, b.height], [180, 34]);
		assert.deepEqual(b.label, [b.x + 10, b.y + 22]);
	}
	const headings = [...svg.matchAll(/<text x="(\d+)" y="84"[^>]*>([^<]+)<\/text>/g)].map((m) => [
		+m[1],
		m[2]
	]);
	assert.deepEqual(headings, [
		[30, 'apps'],
		[280, 'analysis'],
		[530, 'core'],
		[780, 'features'],
		[1030, 'layout'],
		[1280, 'services']
	]);
});

test('apps, packages and catalogs are filled apart on a white canvas', () => {
	const svg = diagram.render(GRAPH);
	const at = boxes(svg);
	assert.equal(at.app1.fill, '#ddf4ff');
	assert.equal(at.feat.fill, '#dafbe1');
	assert.equal(at.cat.fill, '#fff8c5');
	assert.ok(svg.includes('<rect width="1490" height="252" fill="#ffffff"/>'));
});

test('the canvas fits the six columns and the tallest one', () => {
	const size = (graph) =>
		diagram
			.render(graph)
			.match(/width="(\d+)" height="(\d+)" viewBox="0 0 (\d+) (\d+)"/)
			.slice(1);
	assert.deepEqual(size(GRAPH), ['1490', '252', '1490', '252']);
	assert.deepEqual(size({ nodes: [], edges: [] }), ['1490', '204', '1490', '204']);
	const tall = { nodes: ['a', 'b', 'c'].map((n) => pkg(n, 'layout')), edges: [] };
	assert.deepEqual(size(tall), ['1490', '300', '1490', '300']);
});

test('arrows leave and reach the facing sides of their boxes', () => {
	const by = Object.fromEntries(
		arrows(diagram.render(GRAPH)).map((a) => [a.title.split(' (')[0], a.d])
	);
	assert.deepEqual(by, {
		// Rightwards: from the right side to the left side.
		'app1 -&gt; feat': 'M210,113 C495,113 495,113 780,113',
		// Leftwards: from the left side to the right side.
		'serv -&gt; ana': 'M1280,113 C870,113 870,113 460,113',
		// Same column: both on the right side, bowed out.
		'feat -&gt; cat': 'M960,113 C1000,113 1000,161 960,161',
		'app2 -&gt; app1': 'M210,161 C250,161 250,113 210,113'
	});
});

test('each arrow names the import that makes it, and the counts are stated', () => {
	const svg = diagram.render(GRAPH);
	assert.equal(arrows(svg)[0].title, 'app1 -&gt; feat (app1.js: @x/feat)');
	assert.ok(svg.includes('>8 modules, 4 edges; an arrow points from a module'));
	// Boxes come first so an arrow crossing a column stays visible.
	assert.ok(svg.lastIndexOf('<g>') < svg.indexOf('marker-end'));
});

test('the document is labelled, marked as generated and escaped', () => {
	const svg = diagram.render({
		nodes: [pkg('a<b>&c', 'layout'), pkg('d', 'layout')],
		edges: [{ from: 'a<b>&c', to: 'd', file: 'f&.js', spec: '<s>' }]
	});
	assert.ok(svg.startsWith('<svg xmlns="http://www.w3.org/2000/svg" '));
	assert.ok(svg.endsWith('</svg>\n'));
	assert.ok(svg.includes('role="img" aria-labelledby="title"'));
	assert.ok(svg.includes('<title id="title">Ergopti module dependency graph</title>'));
	assert.ok(
		svg.includes(
			`<!-- ${diagram.OUT_REL}: generated by ${repoPath('{tools.codegen}')}/repository/gen-architecture-svg.cjs (npm run gen); do not edit by hand. -->`
		)
	);
	assert.ok(svg.includes('>a&lt;b&gt;&amp;c</text>'));
	assert.equal(arrows(svg)[0].title, 'a&lt;b&gt;&amp;c -&gt; d (f&amp;.js: &lt;s&gt;)');
});

test('a module outside the known groups is refused by name', () => {
	const graph = { nodes: [pkg('odd', 'extras')], edges: [] };
	assert.throws(() => diagram.render(graph), /module odd: unknown column « extras »/);
});

// ==========================================
// ==========================================
// ======= 3/ Command line ==================
// ==========================================
// ==========================================

const SCRIPT = `${repoPath('{tools.codegen}')}/repository/gen-architecture-svg.cjs`;

/** A repository of one app importing one package. */
function repository() {
	const manifest = (name, kind) =>
		JSON.stringify({
			schema: 1,
			name,
			kind,
			description: 'A planted module.',
			entry: path.posix.join('src', 'index.js'),
			test: 'true',
			platforms: { windows: true, macos: true, linux: true, web: true }
		});
	const files = {
		[`${repoPath('{docs}')}/.keep`]: ''
	};
	for (const [dir, name, kind, source] of [
		['apps/demo', 'demo', 'app', "require('@ergopti/thing');\n"],
		[`${repoPath('{packages}')}/layout/thing`, 'thing', 'package', '\n']
	]) {
		files[`${dir}/module.json`] = manifest(name, kind);
		files[`${dir}/package.json`] = JSON.stringify({ name: `@ergopti/${name}` });
		files[`${dir}/README.md`] = '#\n';
		files[`${dir}/src/index.js`] = source;
	}
	return {
		copy: [
			SCRIPT,
			`${repoPath('{tools.lib}')}/modules/modules.cjs`,
			`${repoPath('{tools.lib}')}/modules/module-graph.cjs`,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			`${repoPath('{tools.lib}')}/host/git-paths.cjs`,
			'manifest/paths.json',
			'manifest/module.schema.json'
		],
		files: { ...files, '.gitignore': 'node_modules\n' }
	};
}

test('running it writes the diagram of the checkout, and --check guards it', () => {
	withSandbox(repository(), (box) => {
		// A repository of the temporary tree only: the file list comes from Git.
		execFileSync('git', ['init', '-q'], { cwd: box.root, env: isolatedGitEnv() });
		const out = diagram.OUT_REL;
		const missing = box.run(SCRIPT, ['--check']);
		assert.equal(missing.status, 1);
		assert.ok(missing.stderr.includes(`${out} is stale: run npm run gen`), missing.stderr);
		assert.ok(!box.exists(out));

		const written = box.run(SCRIPT);
		assert.equal(written.status, 0, written.stderr);
		assert.ok(written.stdout.includes(`wrote ${out}`));
		const svg = box.read(out);
		assert.deepEqual(Object.keys(boxes(svg)).sort(), ['demo', 'thing']);
		assert.deepEqual(
			arrows(svg).map((a) => a.title),
			['demo -&gt; thing (apps/demo/src/index.js: @ergopti/thing)']
		);

		const fresh = box.run(SCRIPT, ['--check']);
		assert.equal(fresh.status, 0, fresh.stderr);
		assert.ok(fresh.stdout.includes(`${out}: up to date`));

		box.write(out, `${svg} `);
		assert.equal(box.run(SCRIPT, ['--check']).status, 1);
		assert.equal(box.read(out), `${svg} `, 'the check does not repair');
	});
});
