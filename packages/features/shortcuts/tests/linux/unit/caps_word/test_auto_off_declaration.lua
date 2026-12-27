--- tests/unit/shortcuts/caps_word/test_auto_off_declaration.lua

--- ==============================================================================
--- MODULE: CapsWord Settings Against Their Declaration And Their Session
--- DESCRIPTION:
--- The manifest is read once, a declaration that cannot be followed stops with the
--- fault it holds, and a change is told to the shortcuts manager in place once it
--- is written, not to the one a reload replaced meanwhile.
--- ==============================================================================

local helpers = require("tests.helpers")
local Config = require("tests.unit.shortcuts.caps_word.auto_off_config")
local Writer = require("core.text.engine.toml_codec.writer")

local assert_eq = helpers.assert_eq
local POINTER_SECTION = "shortcuts.caps_word.pointer"

local function kept(entry) return entry end

helpers.describe("CapsWord settings and the manifest", function()
	helpers.it("reads the declared pointer kinds once a session", function()
		local manifest = Config.manifest(kept)
		local features, reads = manifest.features, 0
		manifest.features = function()
			reads = reads + 1
			return features()
		end
		Config.with({ manifest = manifest }, function(case)
			local kinds = case.auto_off.pointer_kinds()
			assert_eq(reads, 1)
			assert_eq({ case.auto_off.pointer_kinds(), reads }, { kinds, 1 }, "the list is kept")
			case.auto_off.reset_for_tests()
			case.auto_off.pointer_kinds()
			assert_eq(reads, 2, "a new session reads its own")
		end)
	end)

	helpers.it("names the kind that is missing when only one is declared", function()
		local manifest = Config.manifest(function(entry)
			if entry.section ~= POINTER_SECTION or entry.id == "gesture" then return entry end
		end)
		Config.with({ manifest = manifest }, function(case)
			local ok, problem = pcall(case.auto_off.pointer_kinds)
			assert_eq(ok, false)
			helpers.assert_contains(tostring(problem), "the Linux pointer map names the undeclared CapsWord kind ")
		end)
	end)

	helpers.it("stops on a declared default the rule refuses, and says why", function()
		local manifest = Config.manifest(kept)
		local default_for = manifest.default_for
		manifest.default_for = function(path)
			if path == "shortcuts.caps_word.idle_timeout_seconds" then return -1 end
			return default_for(path)
		end
		Config.with({ manifest = manifest }, function(case)
			local ok, problem = pcall(case.auto_off.settings)
			assert_eq(ok, false)
			helpers.assert_contains(tostring(problem), "resolved CapsWord settings must compile: ")
		end)
	end)
end)




helpers.describe("CapsWord settings and a reloaded session", function()
	helpers.it("tells the change to the manager in place once it is written", function()
		local told = {}
		local function manager(name)
			return { caps_word_policy_published = function(policy) told[#told + 1] = { name, policy.idle_ms } end }
		end
		Config.with({ manager = manager("old") }, function(case)
			local write = Writer.batch_write
			Writer.batch_write = function(...)
				package.loaded[Config.MANAGER] = manager("new")
				return write(...)
			end
			local called, committed = pcall(case.auto_off.set_idle_timeout_seconds, 3)
			Writer.batch_write = write
			assert_eq({ called, committed, case.stored().idle_timeout_seconds }, { true, true, 3 })
			assert_eq(told, { { "new", 3000 } })
		end)
	end)
end)
