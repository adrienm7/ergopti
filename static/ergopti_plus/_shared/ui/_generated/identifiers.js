// AUTO-GENERATED from _shared/core/text/data/identifiers.json.
// DO NOT EDIT BY HAND — run `npm run codegen:identifiers` to refresh.

// Application names, bundle ids, service labels and external hosts for the
// classic-script pages. Hosts are bare names: build a URL as
// 'https://' + ERGOPTI_IDENTIFIERS.hosts.github + '/...'.
const ERGOPTI_IDENTIFIERS = Object.freeze({
	app: Object.freeze({
		name: 'ErgoptiPlus',
		ahk: 'Ergoptia.ahk',
		exe: 'Ergoptia.exe',
		bundle: 'Ergoptia.app',
		display_name: 'Ergoptia'
	}),
	bundle_ids: Object.freeze({
		launcher: 'fr.ergopti.ergoptia',
		hammerspoon: 'fr.ergopti.ergoptia.hammerspoon'
	}),
	signing_ids: Object.freeze({
		runtime_installer: 'fr.ergopti.ergoptia.runtime-installer',
		installed_physical_source: 'fr.ergopti.ergoptia.installed-physical-source',
		remap_core: 'fr.ergopti.remap.core',
		remap_console: 'fr.ergopti.remap.console',
		remap_cli: 'fr.ergopti.remap.cli'
	}),
	service_labels: Object.freeze({
		macos_core: 'fr.ergopti.runtime.core',
		macos_remap_guardian: 'fr.ergopti.remap-guardian',
		macos_virtual_hid: 'fr.ergopti.runtime.vhid'
	}),
	hosts: Object.freeze({
		github: 'github.com',
		github_api: 'api.github.com',
		huggingface: 'huggingface.co',
		ollama: 'ollama.com',
		ollama_registry: 'registry.ollama.ai'
	}),
	dev_source: Object.freeze({
		plist_key: 'ErgoptiDevSourceRoot',
		environment: 'ERGOPTI_DEV_SOURCE_ROOT'
	}),
	field_report: Object.freeze({
		branch_prefix: 'field/',
		folder: 'docs/field-reports',
		base_config_key: 'ergoptiFieldBase',
		environment: 'ERGOPTI_FIELD_RUN_ROOT'
	})
});
