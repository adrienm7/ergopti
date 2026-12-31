// tools/test/svelte-site/support/video-harness.cjs

/**
 * ==============================================================================
 * MODULE: Video App Test Harness
 * DESCRIPTION:
 * Runs the Remotion sources of the video app (TS, TSX, MJS) in Node without
 * React, Remotion or a browser.
 *
 * FEATURES & RATIONALE:
 * 1. Every load reads the file from disk and compiles it with the repository's
 *    TypeScript, so an instrumented copy is what runs.
 * 2. React and Remotion are small deterministic stand-ins: the film's own
 *    arithmetic is what a test observes. The easing is a square and the spring
 *    a hyperbola, so a lost easing, delay or option changes the numbers.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require('typescript');
const repoPaths = require('../../../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SRC = repoPaths.rel('video', 'src', 'common');
const NODE = repoPaths.rel('video', 'src', 'node');
/** The folder of a source file: what runs under Node, or what the scenes share. */
const rootOf = (rel) => (rel.startsWith('scripts/') ? NODE : SRC);
const EXTENSIONS = ['', '.ts', '.tsx', '.mjs', '.js'];

process.on('unhandledRejection', (error) => {
	console.error(error);
	process.exit(1);
});

// ==========================================
// ==========================================
// ======= 1/ Loading source files ==========
// ==========================================
// ==========================================

/**
 * The import specifier a source file spells to reach a repository file.
 * @param {string} from Source file, below the video sources.
 * @param {string} target Repository-relative path of the imported file.
 */
const specifier = (from, target) =>
	path.posix.relative(path.posix.dirname(`${rootOf(from)}/${from}`), target);

/**
 * Keeps the options of a dynamic import, which CommonJS output would drop, by
 * turning `import(spec, options)` into a call of `__importWith`.
 */
const keepImportOptions = (context) => {
	const visit = (node) =>
		ts.isCallExpression(node) &&
		node.expression.kind === ts.SyntaxKind.ImportKeyword &&
		node.arguments.length === 2
			? context.factory.createCallExpression(
					context.factory.createIdentifier('__importWith'),
					undefined,
					node.arguments.map((a) => ts.visitNode(a, visit))
				)
			: ts.visitEachChild(node, visit, context);
	return (source) => ts.visitNode(source, visit);
};

/** `import(spec, options)` under Node's rule: a JSON module names its type. */
const importWith = (need) => async (spec, options) => {
	if (spec.endsWith('.json') && options?.with?.type !== 'json')
		throw new TypeError(`Module "${spec}" needs an import attribute of "type: json"`);
	return need(spec);
};

/**
 * Compiles one source file to CommonJS, keeping `import.meta.url` usable.
 * @param {string} file The source.
 * @param {boolean} awaits Whether it is a script that awaits at its top level.
 * @returns {string} The body of a function, which ends with the map to its source: the
 *   coverage of the source is read through it.
 */
function compile(file, awaits) {
	const out = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
		transformers: { before: [keepImportOptions] },
		fileName: file.replace(/\.mjs$/, '.ts'),
		compilerOptions: {
			module: ts.ModuleKind.CommonJS,
			target: ts.ScriptTarget.ES2022,
			jsx: ts.JsxEmit.ReactJSX,
			esModuleInterop: true,
			inlineSourceMap: true,
			inlineSources: true
		}
	}).outputText;
	const code = out.replace(/import\.meta\.url/g, '__importMetaUrl');
	if (!awaits) return code;
	const map = code.lastIndexOf('//# sourceMappingURL=');
	return `return (async () => {${code.slice(0, map)}\n})();\n${code.slice(map)}`;
}

/**
 * Loads a source file with every import it does not resolve itself replaced.
 * @param {string} rel Path below the video sources.
 * @param {object} options
 * @param {Record<string, any>} [options.stubs] Import specifier to module.
 * @param {Record<string, any>} [options.globals] Names the module sees as globals.
 * @param {boolean} [options.script] Whether the file is a script with top-level await.
 * @returns {any} The exports, or a promise of them for a script.
 */
function load(rel, { stubs = {}, globals = {}, script = false } = {}) {
	const cache = new Map();
	const run = (file, asScript) => {
		if (cache.has(file)) return cache.get(file).exports;
		const module = { exports: {} };
		cache.set(file, module);
		const need = (spec) => {
			if (Object.hasOwn(stubs, spec)) return stubs[spec];
			if (spec.startsWith('node:')) return require(spec);
			if (spec === 'react') return react;
			if (spec === 'react/jsx-runtime') return jsxRuntime;
			if (spec === 'remotion') return remotion;
			if (spec.startsWith('.')) {
				const base = path.resolve(path.dirname(file), spec);
				const found = EXTENSIONS.map((e) => base + e).find(
					(f) => fs.existsSync(f) && fs.statSync(f).isFile()
				);
				if (found) return run(found, false);
			}
			throw new Error(`${path.relative(ROOT, file)} imports "${spec}", which no stub provides`);
		};
		const names = [
			'require',
			'exports',
			'module',
			'__importMetaUrl',
			'__importWith',
			...Object.keys(globals)
		];
		const body = vm.compileFunction(compile(file, asScript), names, { filename: file });
		const done = body(
			need,
			module.exports,
			module,
			require('node:url').pathToFileURL(file).href,
			importWith(need),
			...Object.values(globals)
		);
		return asScript ? done.then(() => module.exports) : module.exports;
	};
	return run(path.join(ROOT, rootOf(rel), rel), script);
}

// ======================================
// ======================================
// ======= 2/ React stand-in ============
// ======================================
// ======================================

const Fragment = Symbol('Fragment');
const element = (type, props, key) => ({ $el: true, type, props: props ?? {}, key });
const jsxRuntime = { __esModule: true, jsx: element, jsxs: element, Fragment };

/** The component instance being rendered, set by expand(). */
let instance = null;

/** The next hook slot of the rendering instance. */
function slot() {
	if (!instance) throw new Error('A hook ran outside a render');
	const at = instance.cursor++;
	return [instance.slots, at];
}

const sameDeps = (a, b) => a.length === b.length && a.every((v, i) => Object.is(v, b[i]));

function useMemo(make, deps) {
	const [slots, at] = slot();
	if (!slots[at] || !sameDeps(slots[at].deps, deps)) slots[at] = { value: make(), deps };
	return slots[at].value;
}

const react = {
	__esModule: true,
	createElement: (type, props, ...children) =>
		element(type, { ...props, ...(children.length ? { children } : {}) }),
	Fragment,
	useMemo,
	useCallback: (fn, deps) => useMemo(() => fn, deps),
	useState(initial) {
		const [slots, at] = slot();
		if (!slots[at]) {
			const cell = { value: typeof initial === 'function' ? initial() : initial };
			cell.set = (next) => (cell.value = next);
			slots[at] = cell;
		}
		return [slots[at].value, slots[at].set];
	},
	useRef(initial) {
		const [slots, at] = slot();
		slots[at] ??= { current: initial };
		return slots[at];
	},
	useLayoutEffect(effect, deps) {
		const [slots, at] = slot();
		if (!slots[at] || !sameDeps(slots[at].deps, deps)) {
			slots[at] = { deps };
			instance.effects.push(effect);
		}
	}
};
react.default = react;

// =========================================
// =========================================
// ======= 3/ Remotion stand-in ============
// =========================================
// =========================================

/** What the hooks answer for the frame being rendered. */
const env = { frame: 0, fps: 30, durationInFrames: 150 };

const calls = { spring: [], bezier: [], registerRoot: [] };

/** Deterministic noise in [0, 1) from a seed string. */
function random(seed) {
	let h = 2166136261;
	for (const ch of String(seed)) h = Math.imul(h ^ ch.charCodeAt(0), 16777619) >>> 0;
	return h / 4294967296;
}

/** The extrapolation modes of a call, after refusing what Remotion refuses. */
function checkedModes(input, output, options) {
	if (input.length !== output.length || input.length < 2)
		throw new Error('interpolate: bad ranges');
	for (let i = 1; i < input.length; i++)
		if (!(input[i] > input[i - 1])) throw new Error(`interpolate: range ${input} must increase`);
	const left = options.extrapolateLeft ?? 'extend';
	const right = options.extrapolateRight ?? 'extend';
	for (const mode of [left, right])
		if (mode !== 'clamp' && mode !== 'extend') throw new Error(`interpolate: mode "${mode}"`);
	return { left, right };
}

function interpolate(value, input, output, options = {}) {
	const { left, right } = checkedModes(input, output, options);
	let i = 1;
	while (i < input.length - 1 && value > input[i]) i++;
	let t = (value - input[i - 1]) / (input[i] - input[i - 1]);
	if (value < input[0] && left === 'clamp') t = 0;
	if (value > input[input.length - 1] && right === 'clamp') t = 1;
	if (options.easing) t = options.easing(t);
	return output[i - 1] + t * (output[i] - output[i - 1]);
}

function spring(options) {
	calls.spring.push(options);
	const { frame, fps, config } = options;
	const lag = (fps * config.damping * (config.mass ?? 1)) / config.stiffness;
	return frame <= 0 ? 0 : frame / (frame + lag);
}

const host = (name) => Object.assign(() => null, { host: name });

const remotion = {
	__esModule: true,
	Easing: {
		bezier: (...points) => {
			calls.bezier.push(points);
			return (t) => t * t;
		}
	},
	interpolate,
	spring,
	random,
	useCurrentFrame: () => env.frame,
	useVideoConfig: () => ({ fps: env.fps, durationInFrames: env.durationInFrames }),
	staticFile: (file) => `static:/${file}`,
	registerRoot: (root) => calls.registerRoot.push(root),
	AbsoluteFill: 'AbsoluteFill',
	Audio: 'Audio',
	Composition: 'Composition',
	Folder: 'Folder',
	IFrame: 'IFrame',
	Img: 'Img',
	OffthreadVideo: 'OffthreadVideo',
	Sequence: 'Sequence'
};

// =============================
// =============================
// ======= 4/ Rendering ========
// =============================
// =============================

/** Runs one component with its own hook slots, then expands what it returns. */
function expandComponent({ type, props, key }, frame, instances, at) {
	const id = `${at}/${type.name}:${key ?? ''}`;
	if (!instances.has(id)) instances.set(id, { slots: [], effects: [] });
	const current = instances.get(id);
	current.cursor = 0;
	env.frame = frame;
	instance = current;
	const out = type(props);
	instance = null;
	return expand(out, frame, instances, id);
}

/** The trees of sibling elements, each kept apart by its key or index. */
const expandList = (list, frame, instances, at) =>
	list.flatMap((child, i) => expand(child, frame, instances, `${at}.${child?.key ?? i}`));

/** One host node and the trees of its children. */
function expandHost({ type, props, key }, frame, instances, at) {
	const name = typeof type === 'string' ? type : type?.host;
	if (!name) throw new Error(`Unknown element type at ${at}`);
	// A Sequence shifts the frame its children see.
	const inner = name === 'Sequence' ? frame - (props.from ?? 0) : frame;
	return [
		{
			type: name,
			props,
			key,
			children: expand(props.children, inner, instances, `${at}/${name}:${key ?? ''}`)
		}
	];
}

/** Turns elements into a tree of host nodes, running every component. */
function expand(node, frame, instances, at) {
	if (node === null || node === undefined || typeof node === 'boolean') return [];
	if (typeof node === 'string' || typeof node === 'number') return [String(node)];
	if (Array.isArray(node)) return expandList(node, frame, instances, at);
	if (!node.$el) throw new Error(`Not an element at ${at}: ${String(node)}`);
	const { type, props, key } = node;
	if (type === Fragment) return expand(props.children, frame, instances, `${at}/f`);
	if (typeof type === 'function' && !type.host) return expandComponent(node, frame, instances, at);
	return expandHost(node, frame, instances, at);
}

/**
 * A component kept mounted, so hooks keep their state between frames.
 * @param {Function} Component
 * @param {object} [props]
 */
function mount(Component, props = {}) {
	const instances = new Map();
	return {
		/** The tree at a frame; `config` overrides fps or durationInFrames. */
		at(frame, config = {}) {
			Object.assign(env, { fps: 30, durationInFrames: 150 }, config);
			return expand(element(Component, props), frame, instances, '');
		},
		/** Runs the layout effects queued since the last call. */
		flush() {
			for (const one of instances.values()) for (const effect of one.effects.splice(0)) effect();
		}
	};
}

/** The tree of a component at a frame, freshly mounted. */
const render = (Component, frame = 0, props = {}, config = {}) =>
	mount(Component, props).at(frame, config);

/** Every node of a tree, depth first. */
function nodes(tree) {
	const out = [];
	const walk = (n) => {
		if (typeof n === 'string') return;
		out.push(n);
		n.children.forEach(walk);
	};
	tree.forEach(walk);
	return out;
}

const all = (tree, type) => nodes(tree).filter((n) => n.type === type);

/** The one node of a type; fails when there is none or several. */
function one(tree, type) {
	const found = all(tree, type);
	if (found.length !== 1) throw new Error(`Expected one ${type}, found ${found.length}`);
	return found[0];
}

/** The text a node shows. */
const text = (n) =>
	typeof n === 'string' ? n : Array.isArray(n) ? n.map(text).join('') : text(n.children);

/** The innermost node whose text is exactly `value`. */
function byText(tree, value) {
	const found = nodes(tree).filter((n) => text(n) === value);
	if (found.length === 0) throw new Error(`No node reads "${value}"`);
	return found[found.length - 1];
}

/** The first node whose style satisfies a predicate. */
const styled = (tree, test) => nodes(tree).filter((n) => n.props.style && test(n.props.style));

/** name, at and volume of every Sfx of a tree. */
const sfx = (tree) => all(tree, 'Sfx').map((n) => [n.props.name, n.props.at, n.props.volume]);

// =====================================
// =====================================
// ======= 5/ Numbers ==================
// =====================================
// =====================================

/** The stand-in's progress(frame, start, duration): a clamped square. */
const ramp = (frame, start, duration) => Math.min(1, Math.max(0, (frame - start) / duration)) ** 2;

/** The stand-in's pop(frame, fps, delay). */
const popped = (frame, delay = 0, fps = 30) => {
	const t = frame - delay;
	return t <= 0 ? 0 : t / (t + (fps * 14 * 0.7) / 120);
};

module.exports = {
	load,
	specifier,
	host,
	react,
	remotion,
	calls,
	env,
	random,
	mount,
	render,
	nodes,
	all,
	one,
	text,
	byText,
	styled,
	sfx,
	ramp,
	popped
};
