// packages/layout/generator/tests/common/unit/lib/installer-nsis-values.cjs

/**
 * ==============================================================================
 * MODULE: NSIS Runtime Values For Installer Tests
 * DESCRIPTION:
 * The state of one run of a script (variables, error flag, registry view,
 * file-system redirection), how a token expands, how NSIS reads an integer and
 * how a LogicLib condition is judged. An unknown variable, directive,
 * condition or operator is refused.
 * ==============================================================================
 */

'use strict';

const WINDIR = 'C:\\Windows';
const BUILTINS = ['WINDIR', 'PROGRAMFILES', 'INSTDIR', 'OUTDIR', 'EXEDIR'];
const REGISTERS = [...Array(10).keys()].flatMap((n) => [`${n}`, `R${n}`]);
const IGNORED_DIRECTIVES =
	/^(Unicode|ManifestDPIAware|Name|OutFile|RequestExecutionLevel|ShowInstDetails|ShowUninstDetails|Page|UninstPage)$/;

/** NSIS's integer reading: hexadecimal after 0x, octal after 0, else decimal, 0 for none. */
function toInt(text) {
	const match = /^(-?)(0[xX][0-9a-fA-F]+|0[0-7]+|\d+)/.exec(text);
	if (!match) return 0;
	const digits = match[2];
	const radix = /^0x/i.test(digits) ? 16 : /^0\d/.test(digits) ? 8 : 10;
	return (match[1] ? -1 : 1) * parseInt(digits.replace(/^0x/i, ''), radix);
}

/** Expands the `$` sequences of one token with the current variables. */
function expandToken(vars, token) {
	const names = Object.keys(vars).sort((a, b) => b.length - a.length);
	const escapes = { r: '\r', n: '\n', t: '\t', '"': '"' };
	let out = '';
	for (let i = 0; i < token.length; ) {
		if (token[i] !== '$') out += token[i++];
		else if (token[i + 1] === '$') {
			out += '$';
			i += 2;
		} else if (token[i + 1] === '\\') {
			if (!Object.hasOwn(escapes, token[i + 2])) throw new Error(`nsis: escape in ${token}`);
			out += escapes[token[i + 2]];
			i += 3;
		} else {
			const name = names.find((n) => token.startsWith(n, i + 1));
			if (name === undefined) throw new Error(`nsis: unknown variable in ${token}`);
			out += vars[name];
			i += 1 + name.length;
		}
	}
	return out;
}

/** Reads the top-level directives: declared variables, includes and libraries. */
function readPreamble(lines, tokenize) {
	const found = { variables: [], includes: new Set(), libraries: new Set(), installDir: '' };
	for (const line of lines) {
		const [head, arg] = tokenize(line);
		if (head === 'Var') found.variables.push(arg);
		else if (head === '!include') found.includes.add(arg);
		else if (head === '${StrCase}' || head === '${UnStrCase}') found.libraries.add(head);
		else if (head === 'InstallDir') found.installDir = arg;
		else if (!IGNORED_DIRECTIVES.test(head)) throw new Error(`nsis: unknown directive ${line}`);
	}
	return found;
}

/** The state of one run on a machine. */
function createRuntime(host, preamble, { uninstall, exedir, instdir, payload }) {
	const names = [...REGISTERS, ...BUILTINS, ...preamble.variables];
	const vars = Object.fromEntries(names.map((name) => [name, '']));
	const rt = {
		host,
		vars,
		uninstall,
		payload,
		includes: preamble.includes,
		libraries: preamble.libraries,
		errors: false,
		view: 32,
		redirected: true,
		handles: [],
		stack: []
	};
	rt.text = (token) => expandToken(vars, token);
	rt.set = (token, value) => {
		const name = token.slice(1);
		if (token[0] !== '$' || !Object.hasOwn(vars, name))
			throw new Error(`nsis: cannot assign ${token}`);
		vars[name] = String(value);
	};
	rt.need = (file) => {
		if (!rt.includes.has(file)) throw new Error(`nsis: ${file} is not included`);
	};
	// The path a 32-bit process really reaches on 64-bit Windows.
	rt.real = (path) => {
		if (!host.wide || !rt.redirected) return path;
		return path.replace(/^C:\\Windows\\System32(?=\\|$)/i, `${WINDIR}\\SysWOW64`);
	};
	vars.WINDIR = WINDIR;
	vars.PROGRAMFILES = host.programFiles;
	vars.EXEDIR = exedir;
	vars.INSTDIR = instdir ?? rt.text(preamble.installDir);
	return rt;
}

const FLAGS = {
	'${Errors}': (rt) => {
		const was = rt.errors;
		rt.errors = false;
		return was;
	},
	'${RunningX64}': (rt) => (rt.need('x64.nsh'), rt.host.wide),
	'${IsNativeARM64}': (rt) => (rt.need('x64.nsh'), rt.host.arch === 'arm64'),
	'${AtLeastWin10}': (rt) => (rt.need('WinVer.nsh'), rt.host.windows >= 10)
};

// == and != ignore case, S== does not, < and > compare integers.
const OPERATORS = {
	'==': (a, b) => a.toLowerCase() === b.toLowerCase(),
	'!=': (a, b) => a.toLowerCase() !== b.toLowerCase(),
	'S==': (a, b) => a === b,
	'<': (a, b) => toInt(a) < toInt(b),
	'>': (a, b) => toInt(a) > toInt(b)
};

/** Judges one LogicLib condition. */
function holds(rt, tokens) {
	rt.need('LogicLib.nsh');
	const [first, second, third] = tokens;
	if (tokens.length === 1 && Object.hasOwn(FLAGS, first)) return FLAGS[first](rt);
	if (tokens.length === 2 && first === '${FileExists}')
		return rt.host.files.exists(rt.real(rt.text(second)));
	if (tokens.length !== 3 || !Object.hasOwn(OPERATORS, second))
		throw new Error(`nsis: unknown condition ${tokens.join(' ')}`);
	return OPERATORS[second](rt.text(first), rt.text(third));
}

module.exports = { WINDIR, toInt, readPreamble, createRuntime, holds };
