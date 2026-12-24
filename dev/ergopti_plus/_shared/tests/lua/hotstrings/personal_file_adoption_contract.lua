--- _shared/tests/lua/hotstrings/personal_file_adoption_contract.lua

--- ==============================================================================
--- MODULE: Additional Personal File Adoption Contract
--- DESCRIPTION:
--- Independent lexical, physical and legacy alias decisions shared by all drivers.
--- Native registration and publication remain separate adapter tests.
--- ==============================================================================

local M = {}

--- Every copy of a file's descriptor names the same file and belongs to its owner alone.
--- @param helpers table Test helpers.
--- @param Files table The module under test.
local function assert_identity_is_kept(helpers, Files)
	local components = { "Folder", "identity-once.toml" }
	local first = Files.describe(components)
	helpers.assert_eq(first.id, "personal-file:466f6c646572:6964656e746974792d6f6e63652e746f6d6c")
	components[1], first.components[1] = "Moved", "Other"
	helpers.assert_eq(Files.is_descriptor(first), false)
	local again = Files.describe({ "Folder", "identity-once.toml" })
	helpers.assert_eq(again.id, first.id)
	helpers.assert_eq(again.components, { "Folder", "identity-once.toml" })
	helpers.assert_eq(Files.is_descriptor(Files.copy(again)), true)
	helpers.assert_eq(Files.describe({ "folder", "identity-once.toml" }).id == again.id, false)
	for _ = 1, 2 do
		helpers.assert_eq(pcall(Files.describe, { "Folder/identity-once.toml" }), false)
		helpers.assert_eq(pcall(Files.describe, { "Folder", "identity-once.txt" }), false)
		helpers.assert_eq(pcall(Files.describe, { "Folder", "bad\255.toml" }), false)
	end
end

--- Register literal expected adoption decisions without deriving them from production.
--- @param helpers table
--- @param corpus table
function M.run(helpers, corpus)
	local Scope = require("hotstrings.engine.catalogue.personal_scope")
	local Files = require("hotstrings.engine.catalogue.personal_files")
	local Priority = require("hotstrings.engine.priority")
	assert(#corpus.vectors == 7, "personal-file adoption inventory must contain seven vectors")
	helpers.describe("personal file adoption parity", function()
		for _, vector in ipairs(corpus.vectors) do
			helpers.it("(personal-file-adoption) " .. vector.name, function()
				local result, reason = Scope.plan_adoption(vector.candidates)
				helpers.assert_eq(reason, nil)
				helpers.assert_eq(result, vector.expected)
				for index, record in ipairs(result) do
					helpers.assert_true(record.source ~= vector.candidates[index].source)
					helpers.assert_true(record.source.components ~= vector.candidates[index].source.components)
					helpers.assert_eq(Priority.source_priority(record.owner), 30)
				end
			end)
		end
		helpers.it("(personal-file-adoption) policy does not expand the descriptor shape", function()
			helpers.assert_eq(Files.additional_default_enabled, true)
			helpers.assert_eq(Files.additional_default_delay_seconds, 0)
			helpers.assert_eq(Files.additional_priority_tier, "package")
			helpers.assert_eq(Files.additional_scan_max_depth, 16)
			helpers.assert_eq(Files.describe({"c.toml"}), {
				id = "personal-file:632e746f6d6c", components = {"c.toml"}, label = "c" })
			helpers.assert_eq(Priority.source_priority("personal-file:632e746F6d6c"), 10)
			helpers.assert_eq(Files.preference_default("hotstrings.groups.personal-file:632e746f6d6c"), true)
			helpers.assert_eq(Files.preference_default('hotstrings.modules."personal-file:632e746f6d6c"."é.foo"'), true)
			helpers.assert_eq(Files.preference_default("hotstrings.modules.personal-file:632e746f6d6c.é.foo"), nil)
			helpers.assert_eq(Files.preference_default("hotstrings.groups.personal-file:632e746F6d6c"), nil)
			helpers.assert_eq(Files.preference_default('hotstrings.modules."personal-file:632e746f6d6c".""'), nil)
			helpers.assert_eq(Files.preference_default("hotstrings.groups.foreign"), nil)
		end)
		-- A scoped reset copied every personal file to <stem>.backup-<stamp>.toml in
		-- the scanned folder; discovery then loaded each copy as one more source.
		helpers.it("(personal-source-identity-once) a file keeps its identity and every copy stays its owner's", function()
			assert_identity_is_kept(helpers, Files)
		end)

		helpers.it("(personal-file-backups) writer backups are never personal sources", function()
			for _, name in ipairs({ "words.backup-20261017-190645.toml",
					"words.backup-20261017-190645-1330382656.toml", "dir/WORDS.BACKUP-20260625-004901.TOML",
					"words.backup-20260625-004901.backup-20261017-190645-1330382656.toml" }) do
				helpers.assert_true(Files.is_backup(name), name)
			end
			for _, name in ipairs({ "words.toml", "backup-20261017.toml", ".backup-20261017.toml",
					"words.backup-.toml", "words.backup-notes.toml", "words.backup-2026.toml.bak",
					"words.backup-20261017.json", "my.backup-plan.toml", 42 }) do
				helpers.assert_eq(Files.is_backup(name), false, tostring(name))
			end
			local Catalogue = require("hotstrings.engine.catalogue.files")
			helpers.assert_eq(Catalogue.is_category_file("/x/words.backup-20261017-190645.toml"), false)
			helpers.assert_eq(Catalogue.is_category_file("/x/words.toml"), true)
		end)

		helpers.it("(native-backslash-components) follows POSIX and Windows separator identity", function()
			local previous = package.config
			local ok, err = pcall(function()
				local Catalogue = require("hotstrings.engine.catalogue.files")
				for _, separator in ipairs({ "/", "\\" }) do
					package.config = separator .. previous:sub(2)
					local posix = separator == "/"
					helpers.assert_eq(Catalogue.is_category_file("team\\_index.toml"), posix)
					helpers.assert_eq(Catalogue.is_category_file("team\\defaults.toml"), posix)
					helpers.assert_eq(Files.is_backup("team\\.backup-20261017.toml"), posix)
					helpers.assert_eq(Catalogue.is_category_file("team\\words.toml"), true)
					helpers.assert_eq(Catalogue.is_category_file("team\\words.backup-20261017.toml"), false)
					helpers.assert_eq(Files.is_backup("team\\words.backup-20261017.toml"), true)
					helpers.assert_eq(Catalogue.is_category_file("team/_index.toml"), false)
				end
			end)
			package.config = previous
			if not ok then error(err, 0) end
		end)
	end)
end

return M
