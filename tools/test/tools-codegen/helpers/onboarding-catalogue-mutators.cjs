// tools/test/tools-codegen/helpers/onboarding-catalogue-mutators.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Catalogue Mutators
 * ==============================================================================
 */

'use strict';

const pages = (data) => data.manifest.onboarding.pages;

const feature = (data, id) => data.manifest.entries.find((e) => e.id === id);

const control = (data, index) => pages(data).privacy.controls[index];

const magic = (data) => pages(data).hotstrings.magic_key;

module.exports = {
	pages,
	feature,
	control,
	magic
};
