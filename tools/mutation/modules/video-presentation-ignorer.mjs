// tools/mutation/modules/video-presentation-ignorer.mjs

/**
 * ==============================================================================
 * MODULE: Video Presentation Ignorer
 * DESCRIPTION:
 * Keeps Stryker off the fixed looks and the written words of the film's scenes
 * and components, and on their logic.
 *
 * FEATURES & RATIONALE:
 * 1. Only static values are ignored: a literal, or an array or object made of
 *    literals. A style that depends on the frame, a condition or a value is
 *    still mutated.
 * 2. Only the .tsx files under scenes/ and components/ are concerned; the
 *    library and the scripts are mutated whole.
 * ==============================================================================
 */

import { declareValuePlugin, PluginKind } from '@stryker-mutator/api/plugin';

const PRESENTED =
	/[\\/]apps[\\/]video[\\/]src[\\/]common[\\/](?:scenes|components)[\\/][^\\/]+\.tsx$/;

/** Style properties and presentation attributes. */
const LOOKS = new Set(
	(
		'os accent style bodyStyle className viewBox d fill stroke strokeWidth objectFit objectPosition ' +
		'alignItems aspectRatio background backdropFilter border borderBottom borderRadius bottom ' +
		'boxShadow color display filter flex flexDirection fontFamily fontSize fontVariantNumeric ' +
		'fontWeight gap gridTemplateColumns height inset justifyContent left letterSpacing lineHeight ' +
		'margin marginLeft marginRight marginTop maxWidth minHeight minWidth opacity outline overflow ' +
		'padding paddingBottom paddingLeft placeItems pointerEvents position right textAlign ' +
		'textOverflow textTransform top transform transformOrigin whiteSpace width zIndex'
	).split(' ')
);

/** Keys and attributes that hold words shown on screen. */
const WORDS = new Set(
	'alternatives app caption chapter feature hint icon info label lines name prediction prefix sub text title'.split(
		' '
	)
);

/**
 * Whether a node's value is fixed at build time.
 * @param {any} node A Babel node.
 * @returns {boolean}
 */
function isStatic(node) {
	if (!node) return false;
	switch (node.type) {
		case 'StringLiteral':
		case 'NumericLiteral':
		case 'BooleanLiteral':
		case 'NullLiteral':
			return true;
		case 'TemplateLiteral':
			return node.expressions.length === 0;
		case 'UnaryExpression':
			return isStatic(node.argument);
		case 'ArrayExpression':
			return node.elements.every(isStatic);
		case 'ObjectExpression':
			return node.properties.every((p) => p.type === 'ObjectProperty' && isStatic(p.value));
		case 'JSXExpressionContainer':
			return isStatic(node.expression);
		default:
			return false;
	}
}

/**
 * The reason to leave a node unmutated, or undefined to mutate it.
 * @param {any} path A Babel node path.
 * @returns {string | undefined}
 */
export function shouldIgnore(path) {
	if (!PRESENTED.test(path.hub?.file?.opts?.filename ?? '')) return undefined;
	const { node } = path;
	const name =
		node.type === 'JSXAttribute'
			? node.name.name
			: node.type === 'ObjectProperty'
				? (node.key.name ?? node.key.value)
				: undefined;
	if (name === undefined || !isStatic(node.value)) return undefined;
	if (LOOKS.has(name)) return 'A fixed look, not logic';
	if (WORDS.has(name)) return 'Written content, not logic';
	return undefined;
}

export const strykerPlugins = [
	declareValuePlugin(PluginKind.Ignore, 'video-presentation', { shouldIgnore })
];
