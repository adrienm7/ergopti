// _shared/ui/hotstring_import/adapters/autocorrect.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — AutoCorrect lists
 * DESCRIPTION:
 * Reads the AutoCorrect replacement lists of the office suites:
 * LibreOffice's acor_<language>.dat (a ZIP holding DocumentList.xml, on the
 * three OS) and Microsoft Office's list exported to a two-column text file by
 * the macro of the how-to page (the .acl file itself is an undocumented
 * binary format, read by no tool but Office).
 *
 * FEATURES & RATIONALE:
 * 1. An AutoCorrect entry fires at a word boundary and keeps the case of the
 *    typed word: Ergoptia's word trigger without case sensitivity.
 * 2. The language of the list becomes the category (« AutoCorrect fr-FR »).
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerFormat({
	id: 'autocorrect',

	detect(source) {
		if (
			source.files.some(
				(file) => /(^|\/)DocumentList\.xml$/i.test(file.path) && /block-list:block/.test(file.text)
			)
		)
			return 0.98;
		return source.files.some((file) => /^\s*\uFEFF?#\s*Office AutoCorrect/i.test(file.text))
			? 0.97
			: 0;
	},

	parse(source, ctx, collect) {
		const language = (/acor_([A-Za-z-]+)/.exec(source.name) || [])[1];
		const category = [language ? `AutoCorrect ${language}` : 'AutoCorrect'];
		const flags = { is_word: true, auto_expand: false };
		const attribute = (element, name) => {
			const match = new RegExp(`block-list:${name}="([^"]*)"`).exec(element);
			return match ? ctx.htmlToText(match[1]) : '';
		};
		for (const file of source.files) {
			if (/(^|\/)DocumentList\.xml$/i.test(file.path)) {
				let index = 0;
				for (const match of file.text.matchAll(/<block-list:block\s[^>]*>/g)) {
					index++;
					const element = match[0];
					const output = attribute(element, 'name');
					// A formatted entry keeps its text in a separate document.
					if (
						/block-list:package-name/.test(element) &&
						/block-list:unformatted-text="false"/.test(element)
					) {
						collect.skip(
							ctx.SKIP.UNSUPPORTED_KIND,
							attribute(element, 'abbreviated-name'),
							`${file.path}#${index}`
						);
						continue;
					}
					collect.item({
						trigger: attribute(element, 'abbreviated-name'),
						builder: ctx.output().text(output),
						flags,
						category,
						where: `${file.path}#${index}`
					});
				}
			} else if (/^\s*\uFEFF?#\s*Office AutoCorrect/i.test(file.text)) {
				// The header line stays an empty line, so line numbers stay the file's.
				const body = file.text.replace(/^\s*\uFEFF?#[^\n]*\n/, '\n');
				ctx.readTable({ path: file.path, text: body }, collect, {
					positional: ['trigger', 'output'],
					flags,
					category
				});
			}
		}
	}
});
