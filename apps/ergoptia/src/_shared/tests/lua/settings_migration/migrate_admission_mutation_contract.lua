--- _shared/tests/lua/settings_migration/migrate_admission_mutation_contract.lua

--- ==============================================================================
--- MODULE: Migration Admission Contract
--- DESCRIPTION:
--- Who may read and write a configuration the boot versioned: only the driver's
--- own file adapter and the shared writer, only while the file is at this
--- build's schema, and never through a method replaced since the boot.
--- ==============================================================================

return function(helpers, driver)
	local fx = require("tests.lua.settings_migration.migrate_admission.fixture")(helpers, driver)
	for _, part in ipairs({ "adapter_part", "after_boot_part", "writer_part", "run_part", "permit_part" }) do
		require("tests.lua.settings_migration.migrate_admission." .. part)(fx)
	end
end
