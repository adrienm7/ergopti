// _shared/ui/hotstring_import/core/dependencies.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Dependencies
 * DESCRIPTION:
 * The scripts the library needs beside its own: the YAML and ZIP readers, the
 * catalogue of the source tools and the shared template engine, each read when
 * it is first used.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS, jsyaml, fflate, HOTSTRING_IMPORT_SOURCES, HOTSTRING_TEMPLATE, HOTSTRING_TEMPLATE_REGISTRY, HOTSTRING_TEMPLATE_RESULTS */
(function (parts) {
	'use strict';

	/**
	 * Reads a dependency the page loads as a classic script before this one
	 * (the command line loads the same scripts in the same order in a vm
	 * context, hotstring-import.cjs). A page's top-level const is no
	 * property of window, so each binding is read through its own typeof guard.
	 * @param {function(): *} read - Reads the binding, or undefined.
	 * @param {string} name - The binding, for the error.
	 * @returns {*} The module.
	 */
	function dependency(read, name) {
		const value = read();
		if (value === undefined) throw new Error(`hotstring import: the page must load ${name} first`);
		return value;
	}

	const deps = {
		yaml: () => dependency(() => (typeof jsyaml !== 'undefined' ? jsyaml : undefined), 'jsyaml'),
		zip: () => dependency(() => (typeof fflate !== 'undefined' ? fflate : undefined), 'fflate'),
		sources: () =>
			dependency(
				() =>
					typeof HOTSTRING_IMPORT_SOURCES !== 'undefined' ? HOTSTRING_IMPORT_SOURCES : undefined,
				'HOTSTRING_IMPORT_SOURCES'
			),
		template: () =>
			dependency(
				() => (typeof HOTSTRING_TEMPLATE !== 'undefined' ? HOTSTRING_TEMPLATE : undefined),
				'HOTSTRING_TEMPLATE'
			).create(
				dependency(
					() =>
						typeof HOTSTRING_TEMPLATE_REGISTRY !== 'undefined'
							? HOTSTRING_TEMPLATE_REGISTRY
							: undefined,
					'HOTSTRING_TEMPLATE_REGISTRY'
				)
			),
		results: () =>
			dependency(
				() =>
					typeof HOTSTRING_TEMPLATE_RESULTS !== 'undefined'
						? HOTSTRING_TEMPLATE_RESULTS
						: undefined,
				'HOTSTRING_TEMPLATE_RESULTS'
			)
	};

	Object.assign(parts, { dependency, deps });
})(HOTSTRING_IMPORT_PARTS);
