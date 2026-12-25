--- tests/manifests/updater.lua

--- ==============================================================================
--- MODULE: Linux Test Modules, updater
--- DESCRIPTION:
--- Test modules added for the updater.
--- ==============================================================================

return {
	"tests.unit.updater.engine.channels.test_registry_admission",
	"tests.unit.updater.engine.check.test_version_identity",
	"tests.unit.updater.engine.install.test_signature_refusals",
	"tests.unit.updater.engine.vectors.test_release_decisions",
}
