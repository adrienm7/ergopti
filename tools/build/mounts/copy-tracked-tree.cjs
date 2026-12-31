// tools/build/mounts/copy-tracked-tree.cjs

/** Copies current tracked bytes without launching a process for each file. */
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const [rootArgument, sourceArgument, destinationArgument, ...options] = process.argv.slice(2);
if (!rootArgument || !sourceArgument || !destinationArgument) {
	throw new Error('Expected repository root, source directory, and destination directory');
}
const root = fs.realpathSync(rootArgument);
const source = path.resolve(sourceArgument);
const destination = path.resolve(destinationArgument);
const exclusions = [];
// The tree the destination must stay inside: the repository by default, or the build directory a
// caller owns (ERGOPTI_COPY_DESTINATION_ROOT), so builds that run side by side never share one folder.
const destinationOwner = process.env.ERGOPTI_COPY_DESTINATION_ROOT
	? fs.realpathSync(process.env.ERGOPTI_COPY_DESTINATION_ROOT)
	: root;
// Named exclusion groups of a package manifest (--exclude-groups <manifest>), and the folder
// this tree takes in the package (--target), which the manifest's patterns are written against.
let groupsManifest = '';
let target = '';
for (let index = 0; index < options.length; index += 2) {
	const value = options[index + 1];
	if (!value) throw new Error('Invalid exclusion arguments');
	if (options[index] === '--exclude') exclusions.push(value);
	else if (options[index] === '--exclude-groups') groupsManifest = value;
	else if (options[index] === '--target') target = value;
	else throw new Error('Invalid exclusion arguments');
}
if ((groupsManifest === '') !== (target === ''))
	throw new Error('Exclusion groups need the target folder their patterns name, and only they do');
// Loaded only when asked for: the plain copy stays a single self-contained file.
const PayloadExclusions = groupsManifest ? require('../../lib/host/payload-exclusions.cjs') : null;
const groups = PayloadExclusions
	? PayloadExclusions.compileExclusionGroups(
			JSON.parse(fs.readFileSync(groupsManifest, 'utf8')).exclude
		)
	: [];

function relativeWithin(parent, child) {
	const relative = path.relative(parent, child);
	if (
		!relative ||
		relative === '..' ||
		relative.startsWith(`..${path.sep}`) ||
		path.isAbsolute(relative)
	) {
		throw new Error(`Copy path is not strictly inside its owner: ${child}`);
	}
	return relative;
}

const relativeSource = relativeWithin(root, source).split(path.sep).join('/');
relativeWithin(destinationOwner, destination);
if (
	destination === source ||
	destination.startsWith(source + path.sep) ||
	source.startsWith(destination + path.sep)
) {
	throw new Error('Source and destination trees must not overlap');
}
const inventory = execFileSync('git', ['-C', root, 'ls-files', '-z', '--', relativeSource], {
	encoding: 'utf8',
	maxBuffer: 16 * 1024 * 1024
})
	.split('\0')
	.filter(Boolean);
const directories = new Set();

function ensureDirectory(directory) {
	if (directories.has(directory)) return;
	if (directory !== root && directory !== destinationOwner)
		ensureDirectory(path.dirname(directory));
	if (!fs.existsSync(directory)) fs.mkdirSync(directory);
	const stat = fs.lstatSync(directory);
	if (!stat.isDirectory() || stat.isSymbolicLink())
		throw new Error(`Unsafe copy directory: ${directory}`);
	directories.add(directory);
}

// Tracked directory names are not Git objects. A replaced parent link must
// not redirect the copy to unrelated files that happen to share tracked names.
function admitSourceParents(file) {
	let directory = path.dirname(file);
	while (directory !== root) {
		const stat = fs.lstatSync(directory);
		if (!stat.isDirectory() || stat.isSymbolicLink())
			throw new Error(`Unsafe copy source directory: ${directory}`);
		directory = path.dirname(directory);
	}
}

let copied = 0;
const staged = [];
const patternHits = new Set();
for (const tracked of inventory) {
	if (!tracked.startsWith(relativeSource + '/'))
		throw new Error(`Unexpected tracked path: ${tracked}`);
	const relative = tracked.slice(relativeSource.length + 1);
	if (exclusions.some((excluded) => relative === excluded || relative.startsWith(excluded + '/')))
		continue;
	if (PayloadExclusions) {
		const excluded = PayloadExclusions.exclusionFor(groups, `${target}/${relative}`);
		if (excluded) {
			patternHits.add(excluded.pattern);
			continue;
		}
		staged.push(`${target}/${relative}`);
	}
	const from = path.resolve(root, tracked);
	const to = path.resolve(destination, relative);
	relativeWithin(source, from);
	relativeWithin(destination, to);
	ensureDirectory(path.dirname(to));
	admitSourceParents(from);
	const stat = fs.lstatSync(from);
	if (fs.existsSync(to) || fs.lstatSync(to, { throwIfNoEntry: false })) {
		throw new Error(`Copy destination already exists: ${to}`);
	}
	if (stat.isSymbolicLink()) {
		fs.symlinkSync(fs.readlinkSync(from), to);
		fs.lutimesSync(to, stat.atime, stat.mtime);
	} else if (stat.isFile()) {
		fs.copyFileSync(from, to, fs.constants.COPYFILE_EXCL);
		fs.chmodSync(to, stat.mode);
		fs.utimesSync(to, stat.atime, stat.mtime);
	} else {
		throw new Error(`Tracked copy source is not a file or link: ${from}`);
	}
	copied += 1;
}
if (copied === 0) throw new Error(`No tracked files found below ${relativeSource}`);
if (PayloadExclusions) {
	// A pattern of another tree of the same manifest cannot match here. One that may
	// (it starts with a wildcard) is judged by the package's own guard over every tree.
	const own = groups.map((group) => ({
		...group,
		matchers: group.matchers.filter((matcher) => matcher.pattern.startsWith(`${target}/`)),
		exceptMatchers: group.exceptMatchers.filter((matcher) =>
			matcher.pattern.startsWith(`${target}/`)
		)
	}));
	PayloadExclusions.requireLiveExclusions(own, patternHits, staged);
}
