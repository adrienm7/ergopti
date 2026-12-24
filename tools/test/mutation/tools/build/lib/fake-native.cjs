// tools/test/mutation/tools/build/lib/fake-native.cjs

/**
 * ==============================================================================
 * MODULE: Fake macOS Archive Tools
 * DESCRIPTION:
 * Stands for codesign, ditto, tar and xattr inside temporary directories. A
 * fake archive holds the path of the folder it was made from, so extracting it
 * copies that folder back. Nothing native is run.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

/**
 * One fake tool invocation.
 * @param {string} executable Absolute tool path the producer asked for.
 * @param {string[]} args Its arguments.
 * @returns {{stdout: string, stderr: string}}
 */
function fakeTool(executable, args) {
	const tool = path.basename(executable);
	if (tool === 'codesign') {
		return args[0] === '-d'
			? { stdout: 'designated => anchor test\n', stderr: 'Executable=x\n' }
			: { stdout: '', stderr: '' };
	}
	if (tool === 'xattr') return { stdout: '', stderr: '' };
	const extracting = args[0] === '-x' || args[0] === '-xJpf';
	if (!extracting) {
		const zip = tool === 'ditto';
		const app = zip ? args[args.length - 2] : path.join(args[5], args[7]);
		const payload = zip ? args[args.length - 1] : args[1];
		fs.writeFileSync(payload, `${tool}\n${app}`);
	} else {
		const zip = args[0] === '-x';
		const payload = zip ? args[2] : args[1];
		const into = args[3];
		const app = fs.readFileSync(payload, 'utf8').split('\n')[1];
		fs.cpSync(app, path.join(into, path.basename(app)), {
			recursive: true,
			verbatimSymlinks: true
		});
	}
	return { stdout: '', stderr: '' };
}

module.exports = { fakeTool };
