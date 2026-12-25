// packages/layout/generator/tests/common/unit/lib/installer-nsis.cjs

/**
 * ==============================================================================
 * MODULE: NSIS Interpreter For Installer Tests
 * DESCRIPTION:
 * A small interpreter for the NSIS scripts installer.cjs emits, so that the
 * tests judge what an installer does to a machine instead of how it is spelled.
 * It runs a script as a 32-bit NSIS executable on the in-memory machine of
 * installer-fixtures.cjs.
 *
 * FEATURES & RATIONALE:
 * 1. Strict: any instruction, operator, variable, function or block it does not
 *    know is refused, as makensis would refuse or warn, so a broken script line
 *    cannot run unnoticed. Every body is compiled, run or not.
 * 2. Only the instructions the module emits are implemented.
 * ==============================================================================
 */

'use strict';

const { tokenize, split, expand, parse } = require('./installer-nsis-parse.cjs');
const { readPreamble, createRuntime, holds } = require('./installer-nsis-values.cjs');
const { commandsFor } = require('./installer-nsis-commands.cjs');

// Far above what any scenario needs: a loop reaching it never ends.
const MAX_STEPS = 200000;

const Aborted = Symbol('aborted');
const Returned = Symbol('returned');
const Broke = Symbol('broke');
const LEAVES = { Abort: Aborted, Return: Returned };

const compile = (blocks, macros) =>
	new Map([...blocks].map(([name, block]) => [name, parse(expand(block.lines, macros))]));

/** Every statement of a tree, nested ones included. */
function* walk(list) {
	for (const node of list) {
		yield node;
		if (node.op === 'if') {
			for (const branch of node.branches) yield* walk(branch.body);
			yield* walk(node.otherwise);
		} else if (node.body) yield* walk(node.body);
	}
}

/** Refuses an unknown instruction and a Call across the install and uninstall sides. */
function check(bodies, functions, commands) {
	for (const [name, tree] of bodies) {
		const uninstalls = name.startsWith('un.') || name === 'Uninstall';
		for (const node of walk(tree)) {
			if (node.op !== 'run' || Object.hasOwn(LEAVES, node.head)) continue;
			if (node.head === 'Call') {
				const [target] = node.args;
				if (!functions.has(target) || target.startsWith('un.') !== uninstalls)
					throw new Error(`nsis: ${name} cannot call ${target}`);
			} else if (!Object.hasOwn(commands, node.head))
				throw new Error(`nsis: unknown instruction ${node.head}`);
		}
	}
}

/** The executor of one run: returns the signal that left a list of statements. */
function executor(rt, functions, commands) {
	let steps = 0;
	const count = () => {
		if (++steps > MAX_STEPS) throw new Error('nsis: the script does not end');
	};
	const any = (list) => list.some(({ tokens, negate }) => holds(rt, tokens) !== negate);
	const loop = (node) => {
		for (;;) {
			count();
			if (node.op === 'while' && !holds(rt, node.test)) return undefined;
			const signal = execute(node.body);
			if (signal === Broke) return undefined;
			if (signal) return signal;
			if (node.until && holds(rt, node.until)) return undefined;
		}
	};
	const instruction = ({ head, args }) => {
		if (Object.hasOwn(LEAVES, head)) return LEAVES[head];
		if (head !== 'Call') return void commands[head](args);
		const signal = execute(functions.get(args[0]));
		return signal === Returned ? undefined : signal;
	};
	const statement = (node) => {
		if (node.op === 'break') return Broke;
		if (node.op === 'run') return instruction(node);
		if (node.op !== 'if') return loop(node);
		const branch = node.branches.find((b) => any(b.any));
		return execute(branch ? branch.body : node.otherwise);
	};
	const execute = (list) => {
		for (const node of list) {
			count();
			const signal = statement(node);
			if (signal) return signal;
		}
		return undefined;
	};
	return execute;
}

/**
 * Runs one side of a script on a machine.
 * @param {string} script
 * @param {object} host - A machine() of installer-fixtures.cjs.
 * @param {{uninstall?: boolean, exedir?: string, instdir?: string, payload?: object}} options -
 * payload maps the relative source path of a File instruction to its bytes.
 * @returns {{aborted: boolean, abortedIn: (string|undefined), vars: object, redirected: boolean}}
 */
function run(script, host, { uninstall = false, exedir = 'C:\\pkg', instdir, payload = {} } = {}) {
	const { preamble, macros, functions, sections } = split(script);
	const rt = createRuntime(host, readPreamble(preamble, tokenize), {
		uninstall,
		exedir,
		instdir,
		payload
	});
	const commands = commandsFor(rt);
	const compiledFunctions = compile(functions, macros);
	const compiledSections = compile(sections, macros);
	check([...compiledFunctions, ...compiledSections], compiledFunctions, commands);

	const init = uninstall ? 'un.onInit' : '.onInit';
	const section = uninstall ? 'Uninstall' : 'Install';
	if (!compiledFunctions.has(init) || !compiledSections.has(section))
		throw new Error(`nsis: ${init} or section ${section} is missing`);
	const execute = executor(rt, compiledFunctions, commands);
	let abortedIn;
	if (execute(compiledFunctions.get(init)) === Aborted) abortedIn = init;
	else if (execute(compiledSections.get(section)) === Aborted) abortedIn = section;
	return {
		aborted: abortedIn !== undefined,
		abortedIn,
		vars: rt.vars,
		redirected: rt.redirected
	};
}

module.exports = { tokenize, split, run };
