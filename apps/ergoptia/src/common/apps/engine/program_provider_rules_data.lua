--- common/apps/engine/program_provider_rules_data.lua
--- AUTO-GENERATED from actions/catalog/common/program_provider_rules.json.
--- DO NOT EDIT BY HAND — run `npm run codegen:program-provider-rules` to refresh.

return { texts = { provider_id = "^[a-z_][a-z_]*$", command = "^[A-Za-z0-9_.-][A-Za-z0-9_.-]*$", extension = "^[a-z][a-z0-9]*$" }, counts = { folder_entries = 256, choices = 64, path_folders = 128 }, ports = { "route", "identity", "interpreter", "list" } }
