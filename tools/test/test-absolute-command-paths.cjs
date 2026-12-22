// tools/test/test-absolute-command-paths.cjs

/**
 * ==============================================================================
 * MODULE: Every External Command Is Named by Its Absolute Path
 * DESCRIPTION:
 * A user's shell aliases and PATH must never change what Ergopti runs. A field
 * report (macOS, 2026-12-20) came from a maintainer whose `ls` is an eza-style
 * replacement and whose PATH can hold Homebrew coreutils named `ls`, `rm` or
 * `find`: a child started by a bare name runs whatever that PATH finds first,
 * and an option the replacement reads differently fails, or succeeds at
 * something else, with no sign in the driver.
 *
 * WHAT THIS HOLDS, on Windows, macOS and Linux:
 * 1. Every process the shipped drivers, installers and helper scripts start is
 *    named by an absolute path (/bin/ls, /usr/bin/defaults, a %SystemRoot%
 *    System32 path, ...): the executable of hs.task.new, the first word of each
 *    command an io.popen, os.execute or hs.execute shell runs, the subprocess
 *    argv of the Python scripts the Lua embeds, AHK Run/RunWait and WScript.Shell
 *    commands, PowerShell Start-Process and call operators, Swift Process
 *    executables and every external command of the shipped shell scripts.
 * 2. No command runs through a login or interactive shell (sh/bash/zsh with -l,
 *    -i or --login), which would read the user's profile and its aliases.
 *
 * ALLOWLIST: `absolute-command-paths-allowlist.json` holds only what truly
 * cannot be absolute, each entry with its reason. A stale entry fails the
 * check, so the list can only shrink with the code.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const repoPaths = require('../lib/repo-paths.cjs');
const { programVocabulary, bareProgramUses } = require('./lib/linux-bare-programs.cjs');

const ROOT = repoPaths.REPO_ROOT;
const DRIVERS = path.join(ROOT, repoPaths.expand('{ergoptia}'));
const ALLOWLIST_PATH = repoPaths.abs('tools.test', 'absolute-command-paths-allowlist.json');

// Floors per language: a walk that finds nothing would report nothing and pass.
const MIN_FILES = { lua: 800, ahk: 300, ps1: 15, sh: 25, swift: 50 };
// Floor of recognised spawn sites: a scanner that stopped recognising calls
// would pass every file.
const MIN_SPAWN_SITES = 150;
// Floor of the program names the Linux driver asks its resolver about.
const MIN_LINUX_PROGRAMS = 60;

// Folders that hold no shipped code: tests, fixtures and the archived tree.
const SKIPPED_DIRS = new Set(['tests', 'Tests', 'old', 'node_modules', '.build', 'fixtures']);

// Shell words that are not external programs.
const SHELL_BUILTINS = new Set([
	'.',
	':',
	'[',
	'[[',
	'alias',
	'break',
	'builtin',
	'case',
	'cd',
	'command',
	'continue',
	'declare',
	'do',
	'done',
	'echo',
	'elif',
	'else',
	'esac',
	'eval',
	'exec',
	'exit',
	'export',
	'false',
	'fi',
	'for',
	'function',
	'getopts',
	'hash',
	'if',
	'in',
	'kill',
	'let',
	'local',
	'printf',
	'pwd',
	'read',
	'readonly',
	'return',
	'set',
	'shift',
	'source',
	'test',
	'then',
	'time',
	'trap',
	'true',
	'type',
	'typeset',
	'ulimit',
	'umask',
	'unset',
	'until',
	'wait',
	'while',
	'{',
	'}',
	'!',
	'((',
	'select',
	'mapfile',
	'readarray',
	'shopt',
	'disown',
	'jobs',
	'fg',
	'bg',
	'pushd',
	'popd',
	'dirs',
	'caller',
	'enable',
	'complete',
	'compgen',
	'coproc'
]);

// Words that open a compound command; the word after them is the command.
const SHELL_PREFIX_WORDS = new Set([
	'if',
	'then',
	'do',
	'else',
	'elif',
	'while',
	'until',
	'!',
	'exec',
	'{',
	'time'
]);

// Programs that run another program named by a later word, through PATH:
// the operands each takes before that program, after its options.
const WRAPPER_OPERANDS = new Map([
	['timeout', 1],
	['flock', 1],
	['env', 0],
	['nice', 0],
	['nohup', 0],
	['xargs', 0],
	['setsid', 0],
	['stdbuf', 0],
	['sudo', 0],
	['pkexec', 0],
	['ionice', 0]
]);

// External programs the shipped shell scripts and command strings run. A word
// in this list in command position must be absolute; a word not in it is a
// function the script defines or a builtin.
const KNOWN_EXTERNALS = new Set([
	'awk',
	'base64',
	'basename',
	'bash',
	'brew',
	'bsdtar',
	'bunzip2',
	'bzip2',
	'cat',
	'chgrp',
	'chmod',
	'chown',
	'cksum',
	'cmp',
	'codesign',
	'column',
	'comm',
	'cp',
	'csrutil',
	'curl',
	'cut',
	'date',
	'dbus-send',
	'dd',
	'defaults',
	'df',
	'diff',
	'dirname',
	'diskutil',
	'ditto',
	'dpkg',
	'du',
	'env',
	'expr',
	'file',
	'find',
	'flock',
	'gdbus',
	'getconf',
	'getent',
	'gio',
	'git',
	'gpg',
	'grep',
	'groups',
	'gsettings',
	'gunzip',
	'gzip',
	'hdiutil',
	'head',
	'hostname',
	'iconv',
	'id',
	'install',
	'installer',
	'ioreg',
	'kextstat',
	'kill',
	'killall',
	'launchctl',
	'ldd',
	'ln',
	'locale',
	'logger',
	'lipo',
	'loginctl',
	'ls',
	'lsof',
	'lsregister',
	'md5',
	'md5sum',
	'mdfind',
	'mdls',
	'mkdir',
	'mkfifo',
	'mktemp',
	'mount',
	'mv',
	'nc',
	'networksetup',
	'nice',
	'nohup',
	'nproc',
	'od',
	'open',
	'openssl',
	'osascript',
	'otool',
	'perl',
	'pgrep',
	'pkexec',
	'pkgutil',
	'pkill',
	'plutil',
	'ps',
	'python',
	'python3',
	'readlink',
	'realpath',
	'renice',
	'rm',
	'rmdir',
	'rsync',
	'say',
	'scutil',
	'sed',
	'seq',
	'setfacl',
	'sh',
	'sha256sum',
	'shasum',
	'sleep',
	'sort',
	'spctl',
	'sqlite3',
	'stat',
	'stty',
	'su',
	'sudo',
	'sw_vers',
	'swift',
	'swiftc',
	'sync',
	'sysctl',
	'systemctl',
	'systemd-run',
	'tail',
	'tar',
	'tee',
	'timeout',
	'touch',
	'tr',
	'truncate',
	'tty',
	'udevadm',
	'uname',
	'uniq',
	'unzip',
	'usermod',
	'wc',
	'which',
	'whoami',
	'xargs',
	'xattr',
	'xdg-open',
	'xdotool',
	'xkbcomp',
	'xprop',
	'xset',
	'ydotool',
	'ydotoold',
	'zip',
	'zsh',
	'setxkbmap',
	'localectl',
	'notify-send',
	'pactl',
	'pgrep',
	'xclip',
	'xsel',
	'wl-copy',
	'wl-paste',
	'gnome-extensions',
	'qdbus',
	'kwriteconfig5',
	'kwriteconfig6',
	'kreadconfig5',
	'kreadconfig6',
	'busctl',
	'evtest',
	'modprobe',
	'setcap',
	'getcap',
	'getfacl',
	'newgrp',
	'runuser',
	'chattr',
	'lsattr',
	'sha1sum',
	'shuf',
	'split',
	'strings',
	'paste',
	'fold',
	'rev',
	'yes',
	'printenv',
	'screencapture',
	'sips',
	'pmset',
	'caffeinate',
	'systemextensionsctl',
	'tccutil',
	'security',
	'xcrun',
	'xcode-select',
	'pbcopy',
	'pbpaste',
	'afplay',
	'iconutil',
	'textutil',
	'mdutil',
	'sqlite',
	'uv',
	'pip',
	'pip3',
	'ollama',
	'node',
	'npm',
	'lua',
	'luajit',
	'make',
	'cc',
	'gcc',
	'clang',
	'pkg-config',
	'jq',
	'wget',
	'unxz',
	'xz',
	'zstd',
	'cpio',
	'mkfs',
	'chroot',
	'nm',
	'strip',
	'install_name_tool'
]);

// Desktop and session tools of the Linux driver.
for (const name of [
	'xwininfo',
	'xrandr',
	'wmctrl',
	'xinput',
	'swaymsg',
	'hyprctl',
	'gtk-launch',
	'secret-tool',
	'tesseract',
	'grim',
	'slurp',
	'wtype',
	'dconf',
	'kdialog',
	'zenity',
	'yad',
	'canberra-gtk-play',
	'paplay',
	'aplay'
])
	KNOWN_EXTERNALS.add(name);

// Windows programs a PowerShell script or AHK command might name bare.
const WINDOWS_EXTERNALS = new Set([
	'attrib',
	'bitsadmin',
	'certutil',
	'cmd',
	'conhost',
	'curl',
	'explorer',
	'icacls',
	'ipconfig',
	'klist',
	'msiexec',
	'net',
	'netsh',
	'notepad',
	'powershell',
	'pwsh',
	'reg',
	'regedit',
	'robocopy',
	'rundll32',
	'sc',
	'schtasks',
	'setx',
	'shutdown',
	'takeown',
	'tar',
	'taskkill',
	'tasklist',
	'timeout',
	'where',
	'whoami',
	'wmic',
	'wscript',
	'cscript',
	'xcopy',
	'ollama',
	'git',
	'mshta',
	'control',
	'ms-settings',
	'tzutil',
	'chcp',
	'findstr',
	'find',
	'sort',
	'more',
	'tree',
	'fc',
	'comp',
	'expand',
	'mountvol',
	'mklink',
	'wsl',
	'winget',
	'choco',
	'scoop',
	'python',
	'python3',
	'py',
	'node',
	'npm'
]);

const errors = [];
const MOUNT_SOURCES = new Map(
	require('../build/build-module-mounts.cjs')
		.mountFiles()
		.map((entry) => [entry.mount, entry.source])
);
const allowlist = JSON.parse(fs.readFileSync(ALLOWLIST_PATH, 'utf8'));
const allowUsed = new Set();
// Files whose conversion is a later pass: a shipped shell script whose tests
// inject fakes through PATH, or a Linux Lua source waiting for the system
// command resolver (NixOS has no /usr/bin tools). Each records its exact count
// of findings: a new one fails, a fixed one must lower the count.
// Entries name their files from a manifest id in braces, so a
// moved folder needs no edit here.
const pendingFiles = new Map(
	allowlist.pending.map((entry) => [repoPaths.expand(entry.file), entry])
);
const pendingSeen = new Map();
const LINUX_DRIVER = `${repoPaths.rel('ergoptia.linux')}/`;
/** Whether a file may wait for a later pass: a shell script or a Linux Lua source. */
const pendingEligible = (file) =>
	file.endsWith('.sh') || (file.startsWith(LINUX_DRIVER) && file.endsWith('.lua'));
let spawnSites = 0;

/**
 * Records a violation unless an allowlist entry covers it.
 * @param {string} file Repository-relative path.
 * @param {number} line 1-based line.
 * @param {string} word The offending command word or flag.
 * @param {string} why What rule it breaks.
 */
function report(file, line, word, why) {
	const index = allowlist.entries.findIndex(
		(entry) => repoPaths.expand(entry.file) === file && entry.command === word
	);
	if (index >= 0) {
		allowUsed.add(index);
		return;
	}
	if (pendingFiles.has(file) && !why.startsWith('login')) {
		if (!pendingSeen.has(file)) pendingSeen.set(file, new Set());
		pendingSeen.get(file).add(`${line}:${word}`);
		return;
	}
	// A module mount is a generated copy: the fix goes to its package source,
	// or the mount generator puts the bare name back.
	const mount = MOUNT_SOURCES.get(file);
	const message = `${file}:${line}: ${why}: ${JSON.stringify(word)}${mount ? ` (a module mount: edit ${mount})` : ''}`;
	if (!errors.includes(message)) errors.push(message);
}

/**
 * Every shipped source of one extension under a folder.
 * @param {string} dir Absolute folder.
 * @param {string} ext Extension with its dot.
 * @returns {string[]} Absolute paths.
 */
function walk(dir, ext) {
	const out = [];
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		if (SKIPPED_DIRS.has(entry.name)) continue;
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) out.push(...walk(full, ext));
		else if (entry.name.endsWith(ext) && !/^test_|_test\.|\.test\./.test(entry.name))
			out.push(full);
	}
	return out;
}

/**
 * 1-based line of an offset.
 * @param {string} text Whole file.
 * @param {number} offset Character offset.
 * @returns {number}
 */
function lineOf(text, offset) {
	let line = 1;
	for (let i = 0; i < offset && i < text.length; i++) if (text.charCodeAt(i) === 10) line++;
	return line;
}

// ====================================
// ====================================
// ======= 1/ Shell Command Text =======
// ====================================
// ====================================

/**
 * Splits shell text into the words in command position, skipping quoted text,
 * comments, heredoc bodies, assignments, case patterns and compound keywords.
 * A command substitution, quoted or not, is scanned as commands of its own.
 * @param {string} text Shell source or command string.
 * @returns {{word: string, offset: number}[]} Command words with their offsets.
 */
function shellCommandWords(text) {
	const words = [];
	let atCommand = true;
	// Operands left before a wrapper's program (timeout's duration), or -1.
	let wrapped = -1;
	// 0: not in a case; 1: before `in`; 2: reading a pattern; 3: in an arm body.
	let caseState = 0;
	let i = 0;
	const heredocs = [];
	const substitution = (open) => {
		const inner = matchParen(text, open);
		for (const w of shellCommandWords(inner))
			words.push({ word: w.word, offset: w.offset + open + 1 });
		return inner.length + 2;
	};
	while (i < text.length) {
		const c = text[i];
		if (c === '\\' && text[i + 1] === '\n') {
			i += 2;
			continue;
		} // a line continuation
		if (c === '\n') {
			// A heredoc body is data, not commands.
			if (heredocs.length > 0) {
				const tag = heredocs.shift();
				const end = new RegExp(
					`\\n[\\t ]*${tag.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}[\\t ]*(?=\\n|$)`,
					'g'
				);
				end.lastIndex = i;
				const match = end.exec(text);
				i = match ? match.index + match[0].length : text.length;
				heredocs.length = 0;
				atCommand = caseState !== 2;
				continue;
			}
			if (caseState !== 2) atCommand = true;
			wrapped = -1;
			i++;
			continue;
		}
		if (c === ' ' || c === '\t') {
			i++;
			continue;
		}
		if (c === '#' && (i === 0 || /\s/.test(text[i - 1]))) {
			while (i < text.length && text[i] !== '\n') i++;
			continue;
		}
		if (c === ';' && text[i + 1] === ';') {
			// The end of a case arm: a pattern follows.
			if (caseState === 3) caseState = 2;
			atCommand = false;
			i += 2;
			continue;
		}
		if (caseState === 2 && c === ')') {
			caseState = 3;
			atCommand = true;
			i++;
			continue;
		}
		if (c === ';' || c === '|' || c === '&' || c === '`') {
			if (caseState === 2 && c === '|') {
				i++;
				continue;
			} // pattern alternatives
			atCommand = true;
			wrapped = -1;
			i++;
			continue;
		}
		if (c === '$' && text[i + 1] === '(') {
			if (text[i + 2] === '(') {
				i += 2 + matchParen(text, i + 1).length + 2;
				continue;
			} // arithmetic
			i += 1 + substitution(i + 1);
			continue;
		}
		if (c === '(') {
			if (text[i + 1] === '(') {
				i += matchParen(text, i).length + 2;
				continue;
			} // arithmetic
			if (caseState === 2) {
				i++;
				continue;
			}
			atCommand = true;
			i++;
			continue;
		}
		if (c === ')') {
			atCommand = false;
			i++;
			continue;
		}
		if (c === '<' && text[i + 1] === '<') {
			const match = /^<<-?\s*(['"]?)([A-Za-z_][A-Za-z0-9_]*)\1/.exec(text.slice(i));
			if (match) {
				heredocs.push(match[2]);
				i += match[0].length;
				continue;
			}
		}
		if ((c === '<' || c === '>') && text[i + 1] === '(') {
			i += 1 + substitution(i + 1);
			continue;
		} // process substitution
		// One word, with its quoted parts.
		const start = i;
		let word = '';
		let quoted = false;
		while (i < text.length && !/[\s;|&()`<>]/.test(text[i])) {
			if (text[i] === '\\') {
				word += text.slice(i, i + 2);
				i += 2;
				continue;
			}
			if (text[i] === "'") {
				quoted = true;
				const end = text.indexOf("'", i + 1);
				word += text.slice(i + 1, end < 0 ? text.length : end);
				i = end < 0 ? text.length : end + 1;
			} else if (text[i] === '"') {
				quoted = true;
				let j = i + 1;
				while (j < text.length && text[j] !== '"') {
					if (text[j] === '\\') {
						j += 2;
						continue;
					}
					if (text[j] === '$' && text[j + 1] === '(' && text[j + 2] !== '(') {
						j += 1 + substitution(j + 1);
						continue;
					}
					j++;
				}
				word += text.slice(i + 1, j);
				i = j + 1;
			} else if (text[i] === '$' && text[i + 1] === '(') {
				word += '$(...)';
				i += 1 + substitution(i + 1);
			} else if (text[i] === '$' && text[i + 1] === '{') {
				const end = text.indexOf('}', i);
				word += text.slice(i, end < 0 ? text.length : end + 1);
				i = end < 0 ? text.length : end + 1;
			} else {
				word += text[i];
				i++;
			}
		}
		if (i === start) {
			i++;
			continue;
		}
		if (caseState === 1) {
			if (word === 'in') {
				caseState = 2;
				atCommand = false;
			}
			continue;
		}
		if (word === 'esac') {
			caseState = 0;
			atCommand = false;
			continue;
		}
		if (caseState === 2) continue;
		if (wrapped >= 0) {
			// After a wrapper: its options and assignments, then its operands,
			// then the program it runs, which is a command word too.
			if (word.startsWith('-') || /^[A-Za-z_][A-Za-z0-9_]*=/.test(word)) continue;
			if (wrapped > 0) {
				wrapped--;
				continue;
			}
			wrapped = -1;
			// A wrapped program is looked up on PATH even when a shell has a
			// builtin of that name (xargs kill runs the PATH kill).
			words.push({ word, offset: start, wrapped: true });
			if (WRAPPER_OPERANDS.has(word.replace(/^.*\//, '')))
				wrapped = WRAPPER_OPERANDS.get(word.replace(/^.*\//, ''));
			continue;
		}
		if (!atCommand) continue;
		if (/^[A-Za-z_][A-Za-z0-9_]*(\[[^\]]*\])?\+?=/.test(word) && !quoted) continue; // assignment prefix
		if (SHELL_PREFIX_WORDS.has(word)) continue;
		if (word === 'case') {
			caseState = 1;
			atCommand = false;
			continue;
		}
		// A function definition names no program.
		if (word === 'function' || /^\s*\(\s*\)/.test(text.slice(i, i + 6))) {
			atCommand = false;
			continue;
		}
		words.push({ word, offset: start });
		atCommand = false;
		const base = word.replace(/^.*\//, '');
		if (WRAPPER_OPERANDS.has(base)) wrapped = WRAPPER_OPERANDS.get(base);
	}
	return words;
}

/**
 * Names the text defines as shell functions: a call to one is no program.
 * @param {string} text Shell source.
 * @returns {Set<string>}
 */
function shellFunctions(text) {
	const names = new Set();
	for (const match of text.matchAll(
		/(?:^|[\s;{])(?:function\s+)?([A-Za-z_][\w-]*)\s*\(\s*\)\s*\{?/gm
	))
		names.add(match[1]);
	for (const match of text.matchAll(/(?:^|[\s;])function\s+([A-Za-z_][\w-]*)/gm))
		names.add(match[1]);
	return names;
}

/**
 * The text inside the parentheses that open at `open`.
 * @param {string} text Source.
 * @param {number} open Offset of the '('.
 * @returns {string} Inner text.
 */
function matchParen(text, open) {
	let depth = 0;
	for (let j = open; j < text.length; j++) {
		if (text[j] === '(') depth++;
		else if (text[j] === ')') {
			depth--;
			if (depth === 0) return text.slice(open + 1, j);
		} else if (text[j] === "'") {
			const end = text.indexOf("'", j + 1);
			if (end < 0) break;
			j = end;
		}
	}
	return text.slice(open + 1);
}

/**
 * Whether a command word is acceptable: absolute, a builtin, an expansion the
 * check cannot see through, or a name no known external program uses.
 * @param {string} word Command word.
 * @param {boolean} strict Whether any bare word is refused (an executable argument).
 * @returns {boolean}
 */
function commandWordAllowed(word, strict) {
	if (word.startsWith('/')) return true;
	if (/^[$%{]/.test(word) || word.includes('$(')) return true; // a variable or a format placeholder
	if (word.startsWith('./') || word.startsWith('../')) return true; // the script's own sibling
	if (SHELL_BUILTINS.has(word)) return true;
	if (strict) return false;
	return !KNOWN_EXTERNALS.has(word);
}

/**
 * Login and interactive shell invocations inside shell text.
 * @param {string} text Shell text.
 * @returns {{word: string, offset: number}[]}
 */
function loginShellUses(text) {
	const out = [];
	const re =
		/(^|[\s;|&("'`])((?:\/\S*\/)?(?:ba|z|k|da|fi)?sh)\s+(-[ceilmnuvx]*[li][ceilmnuvx]*|--login|--interactive)(?=[\s"'`]|$)/g;
	let match;
	while ((match = re.exec(text)) !== null) {
		const flag = match[3];
		if (flag.startsWith('--') || /^-[A-Za-z]*$/.test(flag))
			out.push({ word: `${match[2]} ${flag}`, offset: match.index });
	}
	return out;
}

/**
 * Checks one shell command string.
 * @param {string} file Relative path.
 * @param {string} source Whole file, for line numbers.
 * @param {number} base Offset of the text in the file.
 * @param {string} text Command text.
 * @param {boolean} fragment Whether the text is a leading fragment (only its first word is in command position).
 */
function checkShellText(file, source, base, text, fragment) {
	const at = (offset) => (typeof base === 'number' ? base + offset : sourceOffset(base, offset));
	const words = shellCommandWords(text);
	const functions = shellFunctions(source);
	for (const { word, offset, wrapped } of fragment ? words.slice(0, 1) : words) {
		if (functions.has(word)) continue;
		const builtinRun = wrapped && SHELL_BUILTINS.has(word) && !['exec', 'command'].includes(word);
		if (builtinRun || !commandWordAllowed(word, false))
			report(file, lineOf(source, at(offset)), word, 'bare command name in a shell command');
	}
	for (const { word, offset } of loginShellUses(text)) {
		report(file, lineOf(source, at(offset)), word, 'login or interactive shell');
	}
}

/**
 * Checks the subprocess argv lists of an embedded Python script.
 * @param {string} file Relative path.
 * @param {string} source Whole file.
 * @param {number} base Offset of the script in the file.
 * @param {string} text Script text.
 */
function checkPythonText(file, source, base, text) {
	const re =
		/(?:run_child|subprocess\.(?:run|Popen|call|check_call|check_output)|Popen|run_bounded|_run)\(\s*\[\s*(["'])([^"']+)\1/g;
	let match;
	while ((match = re.exec(text)) !== null) {
		spawnSites++;
		if (!match[2].startsWith('/'))
			report(
				file,
				lineOf(source, base + match.index),
				match[2],
				'bare executable in a Python subprocess argv'
			);
	}
	const shellRe = /subprocess\.\w+\(\s*(["'])([^"']+)\1[^)]*shell\s*=\s*True/g;
	while ((match = shellRe.exec(text)) !== null)
		checkShellText(file, source, base + match.index, match[2], false);
}

// ====================================
// ====================================
// ======= 2/ Lua Sources =======
// ====================================
// ====================================

/**
 * Tokenises Lua: strings (with value and offset), names, numbers, punctuation;
 * comments dropped.
 * @param {string} text Lua source.
 * @returns {{type: string, value: string, offset: number}[]}
 */
function luaTokens(text) {
	const tokens = [];
	let i = 0;
	while (i < text.length) {
		const c = text[i];
		if (/\s/.test(c)) {
			i++;
			continue;
		}
		if (c === '-' && text[i + 1] === '-') {
			const long = /^--\[(=*)\[/.exec(text.slice(i, i + 20));
			if (long) {
				const close = text.indexOf(`]${long[1]}]`, i);
				i = close < 0 ? text.length : close + long[1].length + 2;
			} else {
				while (i < text.length && text[i] !== '\n') i++;
			}
			continue;
		}
		const longString = /^\[(=*)\[/.exec(text.slice(i, i + 20));
		if (longString) {
			const close = text.indexOf(`]${longString[1]}]`, i);
			const end = close < 0 ? text.length : close;
			let value = text.slice(i + longString[0].length, end);
			let contentOffset = i + longString[0].length;
			if (value.startsWith('\n')) {
				value = value.slice(1);
				contentOffset++;
			}
			tokens.push({ type: 'string', value, offset: contentOffset, long: true });
			i = end + longString[1].length + 2;
			continue;
		}
		if (c === '"' || c === "'") {
			let j = i + 1;
			let value = '';
			while (j < text.length && text[j] !== c && text[j] !== '\n') {
				if (text[j] === '\\') {
					const next = text[j + 1];
					value += next === 'n' ? '\n' : next === 't' ? '\t' : next;
					j += 2;
				} else {
					value += text[j];
					j++;
				}
			}
			tokens.push({ type: 'string', value, offset: i + 1 });
			i = j + 1;
			continue;
		}
		const name = /^[A-Za-z_][A-Za-z0-9_]*/.exec(text.slice(i, i + 200));
		if (name) {
			tokens.push({ type: 'name', value: name[0], offset: i });
			i += name[0].length;
			continue;
		}
		const number = /^\d[\dA-Fa-fxX.]*/.exec(text.slice(i, i + 40));
		if (number) {
			tokens.push({ type: 'number', value: number[0], offset: i });
			i += number[0].length;
			continue;
		}
		const punct = /^(\.\.\.|\.\.|==|~=|<=|>=|::|[^\s])/.exec(text.slice(i, i + 3));
		tokens.push({ type: 'punct', value: punct[0], offset: i });
		i += punct[0].length;
	}
	return tokens;
}

// Calls whose first argument is a shell command string.
const LUA_SHELL_CALLS = [
	'io.popen',
	'os.execute',
	'hs.execute',
	'ShellRunner.exec',
	'shell_runner.exec',
	'ShellRunner.exec_checked',
	'ShellRunner.exec_line',
	'ShellRunner.exec_stdin',
	'ShellRunner.exec_exact_stdin',
	'ShellRunner.with_stdin',
	'ShellRunner.with_exact_stdin'
];
// Linux spellings of the shell-command calls.
const LINUX_SHELL_CALLS = [
	'ShellRunner.run',
	'Shell.run',
	'Shell.exec',
	'Shell.exec_checked',
	'Shell.exec_line',
	'Shell.exec_stdin',
	'Runner.run',
	'Runner.exec',
	'Runner.exec_checked',
	'Runner.exec_line',
	// The machine readers' two ways of running a command (metrics/engine/system/metrics.lua).
	'ask.line',
	'ask.text'
];
// Calls whose first argument is an executable path.
const LUA_EXEC_CALLS = [
	'hs.task.new',
	'ShellRunner.spawn',
	'shell_runner.spawn',
	'ShellRunner.run_async',
	'ShellRunner.spawn_private',
	'run_bounded_process'
];

/**
 * The tokens of a call's argument list, split at top-level commas.
 * @param {object[]} tokens All tokens.
 * @param {number} open Index of the '('.
 * @returns {object[][]} Arguments.
 */
function callArguments(tokens, open) {
	const args = [[]];
	let depth = 0;
	for (let k = open; k < tokens.length; k++) {
		const t = tokens[k];
		if (t.type === 'punct' && (t.value === '(' || t.value === '{' || t.value === '[')) {
			depth++;
			if (depth === 1) continue;
		} else if (t.type === 'punct' && (t.value === ')' || t.value === '}' || t.value === ']')) {
			depth--;
			if (depth === 0) break;
		} else if (depth === 1 && t.type === 'punct' && t.value === ',') {
			args.push([]);
			continue;
		}
		args[args.length - 1].push(t);
	}
	return args;
}

/**
 * The literal parts of a concatenation chain starting at `start`: string
 * literals, names, dotted names and calls joined by `..`.
 * @param {object[]} tokens All tokens.
 * @param {number} start Index of the chain's first operand.
 * @returns {{strings: object[], names: string[], length: number}}
 */
function concatChain(tokens, start) {
	const strings = [];
	const names = [];
	let k = start;
	for (;;) {
		const t = tokens[k];
		if (!t) break;
		if (t.type === 'string') {
			strings.push(t);
			k++;
		} else if (resolverCall(tokens, k)) {
			// The trusted resolver's answer is an absolute path: keep it as one
			// word, so a wrapper it names (timeout, xargs) still shows its program.
			const call = resolverCall(tokens, k);
			strings.push({
				type: 'string',
				value: `/trusted/${call.name}`,
				offset: t.offset,
				resolved: true
			});
			k = call.end;
		} else if (t.type === 'name' || t.type === 'number') {
			let name = t.value;
			k++;
			while (
				(tokens[k]?.value === '.' || tokens[k]?.value === ':') &&
				tokens[k + 1]?.type === 'name'
			) {
				name += tokens[k].value + tokens[k + 1].value;
				k += 2;
			}
			if (tokens[k]?.value === '(') {
				let depth = 0;
				const callStart = k;
				for (; k < tokens.length; k++) {
					if (tokens[k].value === '(') depth++;
					else if (tokens[k].value === ')' && --depth === 0) {
						k++;
						break;
					}
				}
				// string.format(template, ...) contributes its template, itself
				// possibly a concatenation.
				if (name === 'string.format') strings.push(...concatChain(tokens, callStart + 1).strings);
			} else {
				names.push(name);
			}
		} else if (t.value === '(') {
			let depth = 0;
			for (; k < tokens.length; k++) {
				if (tokens[k].value === '(') depth++;
				else if (tokens[k].value === ')' && --depth === 0) {
					k++;
					break;
				}
			}
		} else break;
		if (tokens[k]?.value !== '..') break;
		k++;
	}
	return { strings, names, length: k - start };
}

/**
 * Recognises `require("core.process.engine.system_commands").path("name")`
 * (or a local alias `SystemCommands.path("name")`) starting at `k`.
 * @param {object[]} tokens All tokens.
 * @param {number} k Index of the first token.
 * @returns {{name: string, end: number}|null} The program and the index after the call.
 */
function resolverCall(tokens, k) {
	let j = k;
	if (
		tokens[j]?.value === 'require' &&
		tokens[j + 1]?.value === '(' &&
		tokens[j + 2]?.value === 'core.process.engine.system_commands' &&
		tokens[j + 3]?.value === ')'
	)
		j += 4;
	else if (tokens[j]?.value === 'SystemCommands') j += 1;
	else return null;
	if (
		tokens[j]?.value !== '.' ||
		tokens[j + 1]?.value !== 'path' ||
		tokens[j + 2]?.value !== '(' ||
		tokens[j + 3]?.type !== 'string' ||
		tokens[j + 4]?.value !== ')'
	)
		return null;
	return { name: tokens[j + 3].value, end: j + 5 };
}

/**
 * Joins the literals of one concatenation into a single command text, a
 * placeholder word standing for each value between them, so a quote opened in
 * one literal and closed in the next keeps its meaning. Offsets map back to
 * the literal each part came from.
 * @param {object[]} strings Literal tokens of the chain.
 * @returns {object[]} One synthetic token, or none.
 */
function joinedChain(strings) {
	if (strings.length === 0) return [];
	if (strings.length === 1) return strings;
	let value = '';
	const parts = [];
	strings.forEach((token, index) => {
		// A value stands between two literals; the resolver's answer is itself
		// the text.
		if (index > 0 && !token.resolved && !strings[index - 1].resolved) value += '${VALUE}';
		parts.push({ start: value.length, token });
		value += token.value;
	});
	return [{ type: 'string', value, offset: strings[0].offset, parts }];
}

/**
 * The source offset of a position inside a (possibly joined) literal.
 * @param {object} token Literal token.
 * @param {number} position Offset inside its value.
 * @returns {number}
 */
function sourceOffset(token, position) {
	if (!token.parts) return token.offset + position;
	let part = token.parts[0];
	for (const candidate of token.parts) if (candidate.start <= position) part = candidate;
	return part.token.offset + Math.max(0, position - part.start);
}

/**
 * The command texts an expression builds: every literal of its concatenation
 * chain, and the literals a lone name is assigned in the file.
 * @param {object[]} expr Expression tokens.
 * @param {Map<string, object[]>} assigned Name → literal tokens assigned to it.
 * @returns {{token: object, fragment: boolean}[]}
 */
function leadingStrings(expr, assigned) {
	if (expr.length === 0) return [];
	const chain = concatChain(expr, 0);
	const out = joinedChain(chain.strings).map((token, index) => ({
		token,
		fragment: false,
		first: index === 0 && expr[0] === chain.strings[0]
	}));
	if (
		expr[0].type === 'name' &&
		chain.names[0] !== undefined &&
		expr[0].value === chain.names[0].split(/[.:]/)[0] &&
		!chain.names[0].includes('.')
	) {
		for (const entry of assigned.get(chain.names[0]) || []) out.push({ ...entry, first: true });
	}
	return out;
}

/**
 * Every literal a name is assigned in the file (local or not), with each
 * literal of a concatenation or string.format template.
 * @param {object[]} tokens All tokens.
 * @returns {Map<string, {token: object, fragment: boolean, first: boolean}[]>}
 */
function literalAssignments(tokens) {
	const out = new Map();
	for (let k = 0; k + 2 < tokens.length; k++) {
		if (tokens[k].type !== 'name' || tokens[k + 1].value !== '=') continue;
		if (k > 0 && tokens[k - 1].value === '.') continue;
		const chain = concatChain(tokens, k + 2);
		if (chain.strings.length === 0) continue;
		if (!out.has(tokens[k].value)) out.set(tokens[k].value, []);
		joinedChain(chain.strings).forEach((token) => {
			out
				.get(tokens[k].value)
				.push({ token, fragment: false, first: tokens[k + 2] === chain.strings[0] });
		});
	}
	return out;
}

/**
 * Checks one Lua file.
 * @param {string} abs Absolute path.
 */
function checkLua(abs) {
	const file = path.relative(ROOT, abs).split(path.sep).join('/');
	const source = fs.readFileSync(abs, 'utf8');
	const tokens = luaTokens(source);
	const assigned = literalAssignments(tokens);
	const executableNames = new Set();
	const linux = file.startsWith(`${repoPaths.rel('ergoptia.linux')}/`);
	for (let k = 0; k < tokens.length; k++) {
		// A dotted call name ending here.
		if (tokens[k].type !== 'name') continue;
		let name = tokens[k].value;
		let j = k;
		while (tokens[j + 1]?.value === '.' && tokens[j + 2]?.type === 'name') {
			name += `.${tokens[j + 2].value}`;
			j += 2;
		}
		if (k > 0 && (tokens[k - 1].value === '.' || tokens[k - 1].value === ':')) continue;
		const open = j + 1;
		// The Linux ShellRunner.run takes a shell command (macOS takes a program
		// and its arguments), and Linux code often holds the adapter as Shell.
		const isShell = LUA_SHELL_CALLS.includes(name) || (linux && LINUX_SHELL_CALLS.includes(name));
		const isExec = LUA_EXEC_CALLS.includes(name);
		if (!isShell && !isExec) continue;
		let args;
		let exprIndex = name === 'run_bounded_process' ? 1 : 0;
		if (tokens[open]?.value === ',' && isShell) {
			// The function passed as a value (pcall(os.execute, cmd)): the next argument is its command.
			const rest = [];
			let depth = 0;
			for (let m = open + 1; m < tokens.length; m++) {
				const t = tokens[m];
				if (t.value === '(' || t.value === '{' || t.value === '[') depth++;
				else if (t.value === ')' || t.value === '}' || t.value === ']') {
					if (depth === 0) break;
					depth--;
				} else if (t.value === ',' && depth === 0) break;
				rest.push(t);
			}
			args = [rest];
			exprIndex = 0;
		} else if (tokens[open]?.value !== '(') continue;
		// A definition (`function M.spawn(`) is not a call.
		if (k > 0 && tokens[k - 1].value === 'function') continue;
		spawnSites++;
		if (!args) args = callArguments(tokens, open);
		for (const { token, fragment, first } of leadingStrings(args[exprIndex] || [], assigned)) {
			if (isShell) checkShellText(file, source, token, token.value, fragment);
			else if (first) {
				const word = token.value.split(/\s/)[0];
				if (!commandWordAllowed(word, true))
					report(
						file,
						lineOf(source, token.offset),
						word,
						'bare executable passed to a process API'
					);
				if (/(^|\/)(ba|z|k|da)?sh$/.test(word)) executableNames.add(k);
			}
		}
	}
	// Literal shell executables named without a path anywhere in an argv table.
	for (let k = 0; k < tokens.length; k++) {
		const t = tokens[k];
		if (t.type !== 'string') continue;
		// Login or interactive flags next to a shell in one argument list.
		if (/^(-[ceilmnuvx]*[li][ceilmnuvx]*|--login|--interactive)$/.test(t.value)) {
			const window = tokens
				.slice(Math.max(0, k - 4), k)
				.filter((x) => x.type === 'string' || x.type === 'name');
			if (
				window.some(
					(x) =>
						/(^|\/)(ba|z|k|da)?sh$/.test(x.value) ||
						/^(SH|BASH|ZSH|SHELL)(_BIN|_PATH|_EXE)?$/i.test(x.value)
				)
			) {
				report(file, lineOf(source, t.offset), t.value, 'login or interactive shell flag');
			}
		}
		// A login flag right before -c, in one argv table or one command text.
		if (
			/^-(l|i|il|li)$/.test(t.value) &&
			tokens[k + 1]?.value === ',' &&
			tokens[k + 2]?.value === '-c'
		) {
			report(file, lineOf(source, t.offset), t.value, 'login or interactive shell flag');
		}
		if (/(^|\s)-(l|i|il|li)\s+-c(\s|$)/.test(t.value)) {
			report(file, lineOf(source, t.offset), t.value.trim(), 'login or interactive shell flag');
		}
		// A long string that starts like a shell script is one, wherever it goes.
		if (t.long && /^\s*(#!\/bin\/(ba)?sh|set -[a-z]+\b)/.test(t.value)) {
			checkShellText(file, source, t.offset, t.value, false);
		}
		// Every embedded script: Python argv and shell login flags.
		if (t.long || t.value.includes('\n')) {
			if (/\bimport\s+\w/.test(t.value)) checkPythonText(file, source, t.offset, t.value);
		}
	}
	// `-c` script arguments of a shell call: the whole script is commands.
	for (let k = 0; k + 2 < tokens.length; k++) {
		if (tokens[k].type !== 'string' || tokens[k].value !== '-c' || tokens[k + 1].value !== ',')
			continue;
		const scriptTokens = [tokens[k + 2]];
		if (tokens[k + 3]?.value === '..') scriptTokens.push(tokens[k + 4]);
		for (const { token } of leadingStrings(scriptTokens.filter(Boolean).slice(0, 1), assigned)) {
			if (/\bimport\s+\w/.test(token.value) || /^\s*(import|from)\s/.test(token.value)) continue; // Python, checked above
			checkShellText(file, source, token, token.value, false);
		}
	}
	// A shell script the file writes line by line (`f:write("#!/bin/bash\n")`
	// then one write per line): each written literal is shell text.
	const scriptWriters = new Set(
		[...source.matchAll(/(\w+):write\(\s*"#!\/bin\/(?:ba)?sh/g)].map((m) => m[1])
	);
	if (scriptWriters.size > 0) {
		for (let k = 1; k + 2 < tokens.length; k++) {
			if (tokens[k].value !== ':' || tokens[k + 1].value !== 'write' || tokens[k + 2].value !== '(')
				continue;
			if (!scriptWriters.has(tokens[k - 1].value)) continue;
			const args = callArguments(tokens, k + 2);
			for (const { token } of leadingStrings(args[0] || [], new Map()))
				checkShellText(file, source, token, token.value, false);
		}
	}
	for (const match of source.matchAll(/os\.getenv\(\s*["']SHELL["']\s*\)/g)) {
		report(file, lineOf(source, match.index), 'os.getenv("SHELL")', "runs the user's own shell");
	}
}

/**
 * Reports the programs the Linux Lua sources start by a bare name, whatever
 * table, constant or wrapper the name goes through (lib/linux-bare-programs.cjs).
 * @param {string[]} luaFiles Absolute paths of every Lua source.
 */
function checkLinuxPrograms(luaFiles) {
	const sources = luaFiles
		.map((abs) => ({ file: path.relative(ROOT, abs).split(path.sep).join('/'), abs }))
		// install/ runs before the resolver can load: its files keep the exact
		// pending counts of the installer pass (linux-installer).
		.filter(
			({ file }) => file.startsWith(LINUX_DRIVER) && !file.startsWith(`${LINUX_DRIVER}install/`)
		)
		.map(({ file, abs }) => {
			const source = fs.readFileSync(abs, 'utf8');
			return { file, source, tokens: luaTokens(source) };
		});
	const vocabulary = programVocabulary(sources.map(({ tokens }) => tokens));
	if (!vocabulary.has('xdotool') || vocabulary.size < MIN_LINUX_PROGRAMS)
		errors.push(`only ${vocabulary.size} Linux program name(s) read from the resolver's callers`);
	const isProgram = (word) =>
		(vocabulary.has(word) || KNOWN_EXTERNALS.has(word)) && !SHELL_BUILTINS.has(word);
	for (const { file, source, tokens } of sources)
		for (const { token, offset, word } of bareProgramUses(tokens, shellCommandWords, isProgram))
			report(
				file,
				lineOf(source, token.offset + offset),
				word,
				'program started by a bare name: use SystemCommands.path, or @{name} in a constant'
			);
	proveLinuxPrograms(isProgram);
}

/** Proves the Linux rules on one planted source per launch form. */
function proveLinuxPrograms(isProgram) {
	const words = (source) =>
		bareProgramUses(luaTokens(source), shellCommandWords, isProgram).map(({ word }) => word);
	const planted = {
		'a constant shell text': ['local GET = "gsettings get org.x mode 2>/dev/null"', 'gsettings'],
		'a table field': ['local T = { up = { tool = "playerctl next" } }', 'playerctl'],
		'a program outside the fixed list': ['Shell.exec_line("iwgetid -r")', 'iwgetid'],
		'an environment prefix': ['Shell.exec("LC_ALL=C amixer sget Master")', 'amixer'],
		'a command substitution': [`local S = 'grim -g "$(slurp)"'`, 'grim,slurp'],
		'a local wrapper': ['checked_json("lswt")', ''],
		'a wrapper with an argument': ['checked_json("lswt -j")', 'lswt'],
		'a joined prefix': ['os.execute("xdg-open " .. quote(url))', 'xdg-open'],
		'a direct libuv spawn': ['uv.spawn("gdbus", { args = {} }, done)', 'gdbus'],
		'a protected libuv spawn': ['pcall(luv.spawn, "sha256sum", {})', 'sha256sum'],
		'a joined argument list': ['local words = { "gdbus" } run(table.concat(words, " "))', 'gdbus'],
		'a later literal of a concatenation': [`local S = 'exit 1; ' .. 'maim -s "$f"'`, 'maim'],
		'a subcommand of a resolved program': ['run(openssl .. " base64 -d -A")', ''],
		'a filled constant': ['local GET = "@{gsettings} get org.x mode 2>/dev/null"', ''],
		'a resolved program': ['Shell.exec(SystemCommands.path("xdotool") .. " key a")', ''],
		'a log line': ['Logger.warn(LOG, "wl-paste --watch ended")', ''],
		'a refusal': ['return nil, "swaymsg -t get_inputs is not JSON"', '']
	};
	for (const [form, [source, expected]] of Object.entries(planted)) {
		const found = words(source).join(',');
		if (found !== expected)
			errors.push(`the Linux rules read ${form} as « ${found} », expected « ${expected} »`);
	}
}

// ====================================
// ====================================
// ======= 3/ AutoHotkey Sources =======
// ====================================
// ====================================

/**
 * Whether a Windows command word is absolute or built from a system folder.
 * @param {string} word The leading text of the command.
 * @returns {boolean}
 */
function windowsWordAllowed(word) {
	if (/^[A-Za-z]:[\\/]/.test(word) || word.startsWith('\\\\')) return true;
	if (/^(https?|mailto|ms-settings|file|shell):/i.test(word)) return true; // a URL or shell location, not a program
	if (/^%[A-Za-z]+%/.test(word)) return true;
	const bare = word
		.replace(/^"|"$/g, '')
		.toLowerCase()
		.replace(/\.(exe|com|bat|cmd)$/, '');
	return !WINDOWS_EXTERNALS.has(bare);
}

/**
 * Checks one AutoHotkey v2 file: Run, RunWait and WScript.Shell Run/Exec
 * commands whose leading literal names a program.
 * @param {string} abs Absolute path.
 */
function checkAhk(abs) {
	const file = path.relative(ROOT, abs).split(path.sep).join('/');
	const source = fs.readFileSync(abs, 'utf8').replace(/^\uFEFF/, '');
	const re = /(?:^|[^\w.])(Run|RunWait)\(\s*|\.(Run|Exec)\(\s*/gm;
	let match;
	while ((match = re.exec(source)) !== null) {
		const lineStart = source.lastIndexOf('\n', match.index) + 1;
		const before = source.slice(lineStart, match.index);
		if (/^\s*;/.test(before) || /^\s*\*/.test(before)) continue;
		spawnSites++;
		const rest = source.slice(match.index + match[0].length, match.index + match[0].length + 400);
		const literal = /^(["'])((?:(?!\1).)*)\1/.exec(rest);
		if (!literal) continue;
		const word = literal[2].trim().replace(/^"/, '').split(/[\s"]/)[0];
		if (word === '') continue;
		if (!windowsWordAllowed(word))
			report(
				file,
				lineOf(source, match.index),
				word,
				'bare program name in an AutoHotkey Run command'
			);
	}
	for (const shell of source.matchAll(
		/(["'])\s*(?:\S*\\)?(powershell|pwsh)(\.exe)?\s[^"']*-(NoExit)\b/gi
	)) {
		report(file, lineOf(source, shell.index), shell[2], 'interactive PowerShell');
	}
}

// ====================================
// ====================================
// ======= 4/ PowerShell Sources =======
// ====================================
// ====================================

/**
 * Checks one PowerShell script: Start-Process, the call operator, a
 * ProcessStartInfo FileName and bare Windows programs in command position.
 * @param {string} abs Absolute path.
 */
function checkPowerShell(abs) {
	const file = path.relative(ROOT, abs).split(path.sep).join('/');
	const source = fs.readFileSync(abs, 'utf8').replace(/^\uFEFF/, '');
	const code = source.replace(/<#[\s\S]*?#>/g, (block) => block.replace(/[^\n]/g, ' '));
	const lines = code.split('\n');
	lines.forEach((raw, index) => {
		const text = raw.replace(/(^|\s)#.*$/, '$1');
		const checks = [
			/\bStart-Process\s+(?:-FilePath\s+)?(["']?)([^\s"']+)\1/gi,
			/(?:^|[;({|]\s*|=\s*)&\s*(["']?)([^\s"'$({]+)\1/g,
			/\bFileName\s*=\s*(["'])([^"']+)\1/g,
			/ProcessStartInfo\]::new\(\s*(["'])([^"']+)\1/g
		];
		for (const re of checks) {
			let match;
			while ((match = re.exec(text)) !== null) {
				spawnSites++;
				const word = match[2];
				if (word.startsWith('$') || word.startsWith('(')) continue;
				if (!/^[A-Za-z]:[\\/]/.test(word) && !word.startsWith('\\\\')) {
					report(file, index + 1, word, 'PowerShell starts a program by a bare name');
				}
			}
		}
		const bare = /(?:^|[;|{(]\s*|=\s*)([A-Za-z][\w-]*)(\.exe)?(?=\s|$)/g;
		let match;
		while ((match = bare.exec(text)) !== null) {
			const name = match[1].toLowerCase();
			if (
				!WINDOWS_EXTERNALS.has(name) ||
				([
					'sort',
					'find',
					'more',
					'tree',
					'where',
					'timeout',
					'expand',
					'control',
					'net',
					'sc',
					'fc',
					'comp'
				].includes(name) &&
					!match[2])
			)
				continue;
			spawnSites++;
			report(
				file,
				index + 1,
				match[1] + (match[2] || ''),
				'PowerShell runs a Windows program by a bare name'
			);
		}
	});
}

// ====================================
// ====================================
// ======= 5/ Swift Sources =======
// ====================================
// ====================================

/**
 * Checks one Swift file: Process executables named by a literal path.
 * @param {string} abs Absolute path.
 */
function checkSwift(abs) {
	const file = path.relative(ROOT, abs).split(path.sep).join('/');
	const source = fs.readFileSync(abs, 'utf8');
	const res = [
		/executableURL\s*=\s*URL\(\s*fileURLWithPath:\s*"([^"]+)"/g,
		/launchPath\s*=\s*"([^"]+)"/g,
		/Process\.run\(\s*URL\(\s*fileURLWithPath:\s*"([^"]+)"/g
	];
	for (const re of res) {
		let match;
		while ((match = re.exec(source)) !== null) {
			spawnSites++;
			if (!match[1].startsWith('/'))
				report(file, lineOf(source, match.index), match[1], 'Swift Process runs a bare name');
		}
	}
	for (const match of source.matchAll(
		/"(?:\/bin\/|\/usr\/bin\/)?(?:ba|z|k)?sh"\s*,?\s*(?:arguments:\s*)?\[?\s*"(-[A-Za-z]*[li][A-Za-z]*|--login)"/g
	)) {
		report(file, lineOf(source, match.index), match[1], 'login or interactive shell flag');
	}
	for (const match of source.matchAll(/\["(-[A-Za-z]*[li][A-Za-z]*c?|--login)",\s*"/g)) {
		const before = source.slice(Math.max(0, match.index - 160), match.index);
		if (
			/(?:ba|z|k)?sh"\s*\)?\s*\n?\s*\w*\.?arguments\s*=\s*$/.test(before) ||
			/sh"\)\s*$/.test(before)
		) {
			report(file, lineOf(source, match.index), match[1], 'login or interactive shell flag');
		}
	}
}

// ====================================
// ====================================
// ======= 6/ Shell Scripts =======
// ====================================
// ====================================

/**
 * Checks one shipped shell script.
 * @param {string} abs Absolute path.
 */
function checkShellScript(abs) {
	const file = path.relative(ROOT, abs).split(path.sep).join('/');
	const source = fs.readFileSync(abs, 'utf8');
	spawnSites++;
	checkShellText(file, source, 0, source, false);
}

// ====================================
// ====================================
// ======= 7/ Run =======
// ====================================
// ====================================

const files = {
	lua: ['{ergoptia.macos}', '{ergoptia.linux}', '{ergoptia.shared}'].flatMap((id) =>
		walk(repoPaths.abs(id.slice(1, -1)), '.lua')
	),
	ahk: walk(repoPaths.abs('ergoptia.windows'), '.ahk'),
	ps1: walk(DRIVERS, '.ps1'),
	sh: walk(DRIVERS, '.sh'),
	swift: walk(repoPaths.abs('ergoptia.macos'), '.swift')
};
for (const [lang, list] of Object.entries(files)) {
	if (list.length < MIN_FILES[lang])
		errors.push(
			`only ${list.length} ${lang} file(s) scanned (floor ${MIN_FILES[lang]}): the walk lost its sources`
		);
}
files.lua.forEach(checkLua);
checkLinuxPrograms(files.lua);
files.ahk.forEach(checkAhk);
files.ps1.forEach(checkPowerShell);
files.sh.forEach(checkShellScript);
files.swift.forEach(checkSwift);
if (spawnSites < MIN_SPAWN_SITES)
	errors.push(
		`only ${spawnSites} spawn site(s) recognised (floor ${MIN_SPAWN_SITES}): the scanner stopped seeing calls`
	);

allowlist.entries.forEach((entry, index) => {
	if (typeof entry.reason !== 'string' || entry.reason.trim().length < 20) {
		errors.push(`allowlist entry ${index} (${entry.file} ${entry.command}) needs a reason`);
	}
	if (!allowUsed.has(index))
		errors.push(`allowlist entry ${index} (${entry.file} ${entry.command}) is stale: remove it`);
});

for (const entry of allowlist.pending) {
	if (!pendingEligible(repoPaths.expand(entry.file)))
		errors.push(
			`pending entry ${entry.file} is not a shell script or a Linux Lua source: fix it now`
		);
	if (typeof allowlist.pendingReasons[entry.reason] !== 'string')
		errors.push(`pending entry ${entry.file} names an unknown reason '${entry.reason}'`);
	const seen = pendingSeen.get(repoPaths.expand(entry.file))?.size || 0;
	if (seen > entry.count)
		errors.push(
			`${entry.file}: ${seen - entry.count} new bare command name(s) beyond its pending count ${entry.count}`
		);
	if (seen < entry.count)
		errors.push(`${entry.file}: pending count ${entry.count} is stale, now ${seen}: lower it`);
}

if (process.argv.includes('--print-pending')) {
	// Regenerates the pending counts after a conversion pass lowered them.
	console.log(
		JSON.stringify(
			[...pendingSeen].map(([file, found]) => ({
				file: pendingFiles.get(file).file,
				count: found.size,
				reason: pendingFiles.get(file).reason
			})),
			null,
			'\t'
		)
	);
}

if (errors.length > 0) {
	console.error(`absolute command paths: ${errors.length} problem(s)`);
	for (const error of errors) console.error(`  ${error}`);
	console.error(
		'Name every external command by its absolute path (decision-absolute-command-paths in the maintainer decisions of the project memory).'
	);
	process.exit(1);
}
console.log(
	`absolute command paths: OK (${Object.values(files).reduce((n, l) => n + l.length, 0)} files, ${spawnSites} spawn sites)`
);
