// tools/test/mutation/tools/mutation-lanes/video-ignorer.test.js

/**
 * ==============================================================================
 * MODULE: What Stryker Leaves Alone In The Film
 * DESCRIPTION:
 * The fixed looks and the written words of a scene are not judged, and everything
 * that is computed is: an ignorer that takes too much would hide a mutant.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

import { strykerPlugins } from '../../../../mutation/modules/video-presentation-ignorer.mjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { parse } = createRequire(import.meta.url)('@babel/parser');
const [{ kind, name, value: ignorer }] = strykerPlugins;
const COMMON = path.join(repoPaths.REPO_ROOT, repoPaths.rel('video'), 'src', 'common');
const SCENE = path.join(COMMON, 'scenes/Opening.tsx');
const LOOK = 'A fixed look, not logic';
const WORD = 'Written content, not logic';

/** Every node of a Babel tree, parents first. */
function* walk(node) {
	if (Array.isArray(node)) for (const child of node) yield* walk(child);
	else if (node && typeof node.type === 'string') {
		yield node;
		for (const child of Object.values(node))
			if (child && typeof child === 'object') yield* walk(child);
	}
}

/** What the ignorer says of the first node of a type in some code. */
function reason(code, type, filename = SCENE) {
	const { program } = parse(code, { sourceType: 'module', plugins: ['jsx', 'typescript'] });
	const node = [...walk(program)].find((one) => one.type === type);
	return ignorer.shouldIgnore({ node, hub: { file: { opts: { filename } } } });
}
const attribute = (code, file) => reason(`<A ${code} />`, 'JSXAttribute', file);
const property = (code, file) => reason(`({ ${code} })`, 'ObjectProperty', file);

test('it is an ignorer Stryker finds by its name', () => {
	assert.deepEqual([kind, name], ['Ignore', 'video-presentation']);
});

test('a fixed look is left alone, whatever literals it is made of', () => {
	const fixed = ["'red'", '4', 'true', 'null', '`red`', '-4', "[1, 'a']", '{ a: 1, b: [2] }'];
	for (const value of fixed) assert.equal(property(`color: ${value}`), LOOK, value);
	assert.equal(attribute('color="red"'), LOOK);
	assert.equal(attribute('style={{ top: 4 }}'), LOOK);
	assert.equal(property("'width': 4"), LOOK, 'a quoted name is the same name');
});

test('a value that is computed is judged', () => {
	const computed = [
		'frame',
		'`${frame}px`',
		'-frame',
		'[1, frame]',
		'{ a: 1, b: frame }',
		'{ ...base }',
		'{ a() {} }',
		'[1, , 2]',
		'frame > 3 ? 1 : 2'
	];
	for (const value of computed) assert.equal(property(`color: ${value}`), undefined, value);
	assert.equal(attribute('style={{ top: frame }}'), undefined);
	assert.equal(attribute('hidden'), undefined);
	assert.equal(attribute('color'), undefined, 'a flag has no value to leave alone');
});

test('the looks are those of a style and of a drawing, the words those shown', () => {
	const looks =
		'os objectFit objectPosition alignItems backdropFilter boxShadow color fontWeight gap ' +
		'margin marginLeft padding paddingBottom textOverflow zIndex';
	for (const look of looks.split(' ')) assert.equal(property(`${look}: 1`), LOOK, look);
	for (const word of ['alternatives', 'caption', 'title'])
		assert.equal(property(`${word}: 'A'`), WORD, word);
	assert.equal(attribute('title="A"'), WORD);
	assert.equal(property('duration: 30'), undefined, 'a time is logic');
	assert.equal(reason("a = 'red'", 'StringLiteral'), undefined, 'so is a value of no name');
});

test('only the scenes and the components are presentation', () => {
	const asked = (file) => property('color: 1', file);
	assert.equal(asked(path.join(COMMON, 'components/Bar.tsx')), LOOK);
	assert.equal(asked(SCENE.replaceAll('/', '\\')), LOOK, 'a path of Windows');
	for (const file of ['scenes/time.ts', 'scenes/a/Deep.tsx', 'lib/Bar.tsx', 'scenes/A.tsx.bak'])
		assert.equal(asked(path.join(COMMON, file)), undefined, file);
	const { node } = { node: { type: 'ObjectProperty' } };
	for (const hub of [undefined, {}, { file: {} }, { file: { opts: {} } }])
		assert.equal(ignorer.shouldIgnore({ node, hub }), undefined);
});
