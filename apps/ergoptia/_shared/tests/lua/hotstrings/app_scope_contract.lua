--- _shared/tests/lua/hotstrings/app_scope_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Application Scope Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/hotstrings/app_scope_vectors.json through
--- `hotstrings.engine.catalogue.app_scope` on macOS and Linux: the scope of an application,
--- and the owner of each source of hotstrings from the fields a loaded entry
--- carries. The driver's own suites tie its gates to the rule; the Windows suite
--- replays the same corpus through its twin.
--- ==============================================================================

--- Decodes one shared JSON file.
local function shared_json(relative)
	local file = assert(io.open(require("core.fs.engine.paths").shared(relative), "rb"))
	local decoded = assert(require("core.text.engine.json").decode(file:read("*a")))
	file:close()
	return decoded
end

--- @param helpers table Driver test helpers.
return function(helpers)
	local corpus = shared_json("tests/corpus/hotstrings/app_scope_vectors.json")
	local AppScope = require("hotstrings.engine.catalogue.app_scope")
	local Personal = require("hotstrings.engine.catalogue.personal_files")
	local extra = Personal.describe({ "work", "mail.toml" })

	-- What each source of the corpus looks like once loaded.
	local OWNER = {
		personal_file = function() return AppScope.is_personal({ group = "personal" }) end,
		extra_personal_file = function()
			helpers.assert_true(AppScope.is_personal_group(extra.id), "its group id names it")
			return AppScope.is_personal({ group = "mail", personal_source = extra })
		end,
		personal_tag = function() return AppScope.is_personal_rule("personal_info") end,
		personal_prefix = function() return AppScope.is_personal({ group = "dynamichotstrings", is_private = true }) end,
		user_code = function() return true end,
		shipped_catalogue = function() return AppScope.is_personal({ group = "rolls", is_private = false }) end,
		language_pack = function() return AppScope.is_personal({ group = "french_autocorrection" }) end,
		extension_pack = function() return AppScope.is_personal({ group = "ext:demo:phrases" }) end,
		date = function() return AppScope.is_personal_rule("date") end,
		repeat_key = function() return AppScope.is_personal({ group = "repeat_key" }) end,
	}

	helpers.describe("shared application scope vectors", function()
		for _, vector in ipairs(corpus.scopes) do
			helpers.it("(hotstrings-personal-only-apps) " .. vector.name, function()
				helpers.assert_eq(AppScope.scope(vector.disabled, vector.personal_only, vector.platform, vector.app), vector.scope)
			end)
		end
		for _, vector in ipairs(corpus.sources) do
			helpers.it("(hotstrings-personal-only-apps) the owner of " .. vector.source, function()
				local owner = assert(OWNER[vector.source], "the contract has no entry for " .. vector.source)
				helpers.assert_eq(owner(), vector.personal)
				helpers.assert_eq(AppScope.runs(AppScope.ALL, vector.personal), true)
				helpers.assert_eq(AppScope.runs(AppScope.PERSONAL, vector.personal), vector.personal)
				helpers.assert_eq(AppScope.runs(AppScope.NONE, vector.personal), false)
			end)
		end
	end)
end
