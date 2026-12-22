--- tests/unit/hotstrings/engine/expander/expansion/test_app_scope.lua

--- ==============================================================================
--- MODULE: Applications With Personal Hotstrings Only (macOS)
--- DESCRIPTION:
--- The shared scope corpus, then the gates of the macOS engines: would_fire, which
--- firing, preview and cascade share, the repeat key, the dates and the @-tags.
--- The last three are no mapping and never pass would_fire, so an application of
--- hotstrings.disabled_apps used to keep them.
--- ==============================================================================

local helpers = require("tests.helpers")

local function shared_json(path)
	local file = assert(io.open(helpers.driver_root() .. "/../_shared/" .. path, "rb"))
	local raw = file:read("*a")
	file:close()
	return assert(require("core.text.engine.json").decode(raw))
end

require("tests.lua.hotstrings.app_scope_contract")(helpers, shared_json("tests/corpus/hotstrings/app_scope_vectors.json"))

local TERMINAL, EDITOR, NOTES = "com.apple.Terminal", "com.microsoft.VSCode", "com.apple.Notes"

--- Runs `body` with a terminal without hotstrings and an editor with personal ones only.
local function with_lists(body)
	local Filter = require("hotstrings.engine.expander.language_filter")
	Filter.publish({ disabled_apps = { TERMINAL }, personal_only_apps = { EDITOR } })
	local ok, err = pcall(body, Filter)
	Filter.set_front(nil)
	Filter.publish({})
	if not ok then error(err, 0) end
end

helpers.describe("macOS hotstrings: the scope of the application in front", function()
	helpers.it("(hotstrings-personal-only-apps) would_fire keeps the user's own mappings only", function()
		local Expander = require("hotstrings.engine.expander.expander")
		local function mapping(fields)
			local m = { trigger = "adr", match_mode = "exact", tlen = 3, repl = "x", plain_repl = "x", is_word = false }
			for key, value in pairs(fields) do m[key] = value end
			return m
		end
		local own, pack = mapping({ group = "personal" }), mapping({ group = "french_autocorrection" })
		local secret = mapping({ group = "dynamichotstrings", is_private = true })
		with_lists(function(Filter)
			Filter.set_front(EDITOR)
			helpers.assert_eq(Expander.would_fire(own, "adr"), "x", "a personal hotstring fires in the editor")
			helpers.assert_eq(Expander.would_fire(secret, "adr"), "x", "so does a personal prefix")
			helpers.assert_eq(Expander.would_fire(pack, "adr"), nil, "a pack stays quiet there")
			Filter.set_front(TERMINAL)
			helpers.assert_eq(Expander.would_fire(own, "adr"), nil, "nothing fires in the terminal")
			Filter.set_front(NOTES)
			helpers.assert_eq(Expander.would_fire(pack, "adr"), "x", "other applications run everything")
		end)
	end)

	helpers.it("(hotstrings-disabled-apps-dynamic) the repeat key follows the lists", function()
		with_lists(function(Filter)
			local Expander = require("hotstrings.engine.expander.expander")
			local asked = 0
			Expander.init({ buffer = "ab★", magic_key = "★", is_repeat_feature_enabled = function()
				asked = asked + 1
				return true
			end, suppress_rescan = function() end }, {}, {
				get_llm_enabled = function() return false end,
				is_runtime_available = function() return true end,
				start_timer = function() end,
			})
			for _, app in ipairs({ TERMINAL, EDITOR }) do
				Filter.set_front(app)
				helpers.assert_eq(Expander.try_repeat_feature("★", true), false, "no repeat in " .. app)
			end
			helpers.assert_eq(asked, 2, "refused by the application, not by the switch")
		end)
	end)

	helpers.it("(hotstrings-disabled-apps-dynamic) the dates and the user's code follow the lists", function()
		helpers.with_stub_scope({ "hotstrings.engine.dynamic.rules_engine", "hotstrings.engine.dynamic.core",
			"hotstrings.engine.dynamic.user_code", "metrics.engine", "metrics.engine.init" }, function()
			package.loaded["metrics.engine"], package.loaded["metrics.engine.init"] = {}, {}
			local Rules = helpers.load_with_stubs("hotstrings.engine.dynamic.rules_engine")
			local requests, emissions, interceptor, provider = 0, 0, nil, nil
			package.loaded["hotstrings.engine.dynamic.user_code"] = {
				preview = function() return "own code" end,
				request = function() requests = requests + 1 return true end,
			}
			helpers.assert_true(Rules.start({
				is_group_enabled = function() return true end, is_section_enabled = function() return true end,
				register_lua_group = function() end, set_post_load_hook = function() end,
				register_interceptor = function(fn) interceptor = fn end,
				register_preview_provider = function(fn) provider = fn end,
				dynamic_rule_within_delay = function() return true end,
				registry_transaction = function(_, mutation) return mutation() == true end,
				invalidate_hotstring_preview = function() return true end,
				inject_dynamic = function() emissions = emissions + 1 return true end,
				add = function() end, set_group_context = function() end, sort_mappings = function() end,
			}))
			local event = { getFlags = function() return {} end, getCharacters = function() return "★" end }
			local function press(buffer)
				return interceptor(event, buffer, { chars = "★", flags = {}, start_is_word_boundary = true })
			end
			local ok, err = pcall(with_lists, function(Filter)
				-- load_with_stubs may have loaded a fresh filter: the engine's own is the one asked.
				Filter = package.loaded["hotstrings.engine.expander.language_filter"]
				Filter.publish({ disabled_apps = { TERMINAL }, personal_only_apps = { EDITOR } })
				Filter.set_front(NOTES)
				helpers.assert_eq(press("date"), "consume")
				helpers.assert_eq(emissions, 1, "a date is typed elsewhere")
				Filter.set_front(EDITOR)
				helpers.assert_eq(press("date"), "consume", "only the user's code is left to answer")
				helpers.assert_eq(emissions, 1, "no date in the editor")
				helpers.assert_eq(requests, 1, "the user's own code is asked")
				helpers.assert_eq(provider("date", true).text, "own code")
				Filter.set_front(TERMINAL)
				helpers.assert_eq(press("date"), nil, "nothing answers in the terminal")
				helpers.assert_eq(provider("date", true), nil, "and nothing is offered")
				helpers.assert_eq(requests, 1)
			end)
			helpers.assert_true(Rules.stop())
			if not ok then error(err, 0) end
		end)
	end)
end)
