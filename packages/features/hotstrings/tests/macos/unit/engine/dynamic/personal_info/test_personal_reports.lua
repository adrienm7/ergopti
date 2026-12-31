--- tests/unit/hotstrings/engine/dynamic/personal_info/test_personal_reports.lua

--- ==============================================================================
--- MODULE: Personal Info Reports And Written File
--- DESCRIPTION:
--- The exact errors a refused start, save or expansion reports, the layout of
--- the file written, and the replacement without a metrics engine or text tools.
--- ==============================================================================

local helpers = require("tests.helpers")

local Personal = require("tests.support.hotstrings.personal_info_world")

local world = Personal.world
local started = Personal.started
local FILE = Personal.FILE

local function last_error(w) return w.errors[#w.errors] end

--- Records every debug and info line the tracker writes from now on.
local function lines_of(w)
	local lines = {}
	local logger = package.loaded["core.logger.engine.logger"]
	for _, level in ipairs({ "debug", "info" }) do
		logger[level] = function(_, format, ...) lines[#lines + 1] = level .. " " .. format:format(...) end
	end
	--- Returns the lines written since the last call, one per row.
	return function()
		local text = table.concat(lines, "\n")
		for index = #lines, 1, -1 do lines[index] = nil end
		return text
	end
end

--- Reloads the tracker while `name` fails to load with a table as its error.
local function reloaded_without(w, name, error_value)
	package.loaded[name] = nil
	package.preload[name] = function() error(error_value) end
	package.loaded["hotstrings.engine.dynamic.personal_info"] = nil
	local ok, loaded = pcall(require, "hotstrings.engine.dynamic.personal_info")
	package.preload[name] = nil
	assert(ok, loaded)
	w.info = loaded
	return w
end

helpers.describe("personal info: the written layout (personal-info-layout)", function()
	helpers.it("writes its header, then each section with sorted aliases (personal-info-layout)", function()
		local w = started()
		w.info.save_info({})
		local text = w.files["/p.toml"]
		local head = "# personal_info.toml — Personal information\n"
			.. "# Auto-managed by the personal information editor.\n"
			.. "# Do not edit manually unless you know what you are doing.\n\n[info]\n"
		helpers.assert_eq(text:sub(1, #head), head)
		local letters = text:match("\n\n%[letters%]\n(.*)$")
		helpers.assert_true(letters ~= nil, "a blank line precedes the aliases")
		local keys = {}
		for key in letters:gmatch("(%a) = ") do keys[#keys + 1] = key end
		local sorted = { table.unpack(keys) }
		table.sort(sorted)
		helpers.assert_true(#keys > 3)
		helpers.assert_eq(table.concat(keys), table.concat(sorted))
	end)

	helpers.it("writes nothing once every alias is gone (personal-info-layout)", function()
		local w = started()
		local letters = w.info.get_letters()
		for key in pairs(letters) do letters[key] = nil end
		helpers.assert_eq(w.info.save_info({}), false)
		helpers.assert_eq(w.files["/p.toml"], FILE)
	end)

	helpers.it("ignores an unknown field of the file (personal-info-layout)", function()
		local w = started(nil, '[info]\nnickname = "x"\n')
		helpers.assert_eq(w.info.get_info().nickname, nil)
	end)

	helpers.it("fences the next save as a file that exists (personal-info-layout)", function()
		local w = started()
		w.info.save_info({ city = "Lyon" })
		w.info.save_info({ city = "Nice" })
		helpers.assert_eq(w.expected.status, "ok")
	end)

	helpers.it("resolves no character that has no case (personal-info-layout)", function()
		local values = world().info._resolve_combo_for_test({ city = "Lyon" }, { ["1"] = "city" }, "1")
		helpers.assert_eq(#values, 0)
	end)

	helpers.it("lets a failing test resolution raise its own error (personal-info-layout)", function()
		local info = setmetatable({}, { __index = function() error("unreadable", 0) end })
		local ok, message = pcall(world().info._resolve_combo_for_test, info, { p = "city" }, "p")
		helpers.assert_eq(ok, false)
		helpers.assert_eq(message, "unreadable")
	end)
end)

helpers.describe("personal info: refusals reported (personal-info-reports)", function()
	helpers.it("names the callback a start could not register (personal-info-reports)", function()
		for name, stage in pairs({ register_interceptor = "interceptor registration",
			register_preview_provider = "preview-provider registration" }) do
			local w = world({ without = { name } })
			helpers.assert_eq(w.start(), false)
			helpers.assert_eq(w.errors[1], "Personal-info start requires keymap." .. name .. ".")
			helpers.assert_eq(last_error(w), "Personal info tracker start rolled back after " .. stage .. ".")
			local raising = world()
			raising.keymap[name] = function() error("secret") end
			raising.start()
			helpers.assert_eq(raising.errors[1], "Personal-info " .. name
				.. " failed (callback content withheld; terminal type: string).")
		end
	end)

	helpers.it("names the configuration stage that refused a start (personal-info-reports)", function()
		local stages = {
			["configuration load"] = function(w) w.files["/p.toml"] = "= x" end,
			["concurrent default configuration load"] = function(w)
				w.create = function(path) w.files[path] = "= x" return false, "exists" end
			end,
			["default configuration publication"] = function(w)
				w.create = function() return false, "error" end
			end,
		}
		for stage, setup in pairs(stages) do
			local w = world()
			setup(w)
			helpers.assert_eq(w.start(), false)
			helpers.assert_eq(last_error(w), "Personal info tracker start rolled back after " .. stage .. ".")
		end
	end)

	helpers.it("says why a save was refused (personal-info-reports)", function()
		local cases = {
			{ "save_info(): expected a table, got string — save refused.", nil, "text" },
			{ "Personal-info save rejected an unknown or non-string field.", nil, { nope = "x" } },
			{ "Personal-info serializer rejected a non-string schema field.",
				function(w) w.info.get_info().city = false end },
			{ "Personal-info serializer rejected a non-string letter mapping.",
				function(w) w.info.get_letters().p = 4 end },
			{ "Personal-info save refused because the keymap preview fence is unavailable.",
				function(w) w.keymap.invalidate_hotstring_preview = nil end },
			{ "Personal-info save refused because preview revocation did not commit (failure content withheld).",
				function(w) w.keymap.invalidate_hotstring_preview = function() return false end end },
			{ "Personal-info registry and atomic publication did not commit.",
				function(w) w.refuse_refresh = true end },
		}
		for _, case in ipairs(cases) do
			local w = started()
			if case[2] then case[2](w) end
			helpers.assert_eq(w.info.save_info(case[3] or {}), false, case[1])
			helpers.assert_eq(w.errors[1], case[1])
		end
	end)
end)

helpers.describe("personal info: ownership reported (personal-info-ownership)", function()
	helpers.it("says why a file was refused, without quoting it (personal-info-ownership)", function()
		for content, reason in pairs({
			["= secret"] = "contains invalid TOML",
			["[info]\nfirst_name = 3"] = "contains invalid section or field types",
		}) do
			local w = world()
			w.files["/p.toml"] = content
			w.start()
			helpers.assert_eq(w.errors[1],
				"Personal-info configuration " .. reason .. "; load refused (content withheld).")
			helpers.assert_eq(w.warns[1], "Module disabled because configuration is missing or invalid.")
		end
	end)

	helpers.it("says why a second owner or a bad key is refused (personal-info-ownership)", function()
		local w = started()
		w.info.start("/b/", {}, "/p.toml", w.refresh)
		helpers.assert_eq(last_error(w), "Personal info tracker already owns a different keymap.")
		w.info.set_trigger_char(3)
		helpers.assert_eq(last_error(w),
			"set_trigger_char(): expected a non-empty string, got number — trigger unchanged.")
		local nested = world()
		nested.keymap.register_interceptor = function() nested.start() end
		nested.start()
		helpers.assert_eq(nested.errors[1],
			"Personal info tracker start refused because another start is in progress.")
	end)

	helpers.it("files its reports under its own name (personal-info-ownership)", function()
		local w = started()
		local tags = {}
		package.loaded["core.logger.engine.logger"].error = function(tag) tags[#tags + 1] = tag end
		w.info.set_trigger_char("")
		helpers.assert_eq(table.concat(tags, ","), "personal_info")
	end)
end)

helpers.describe("personal info: replacing without tools (personal-info-fallbacks)", function()
	helpers.it("reports the fallback's own failures without a source position (personal-info-reports)", function()
		local api = "personal-info fallback requires the keymap synthetic-transaction API."
		local cases = {
			{ { without = { "inject_dynamic", "arm_synthetic" } }, "Personal data injection failed: " .. api },
			{ { without = { "inject_dynamic" }, close = "throw" }, "Personal data injection failed: "
				.. "personal-info fallback transaction close failed: shut (emission: ok)." },
		}
		for _, case in ipairs(cases) do
			local w = started(case[1])
			helpers.assert_eq(w.combo("p"), nil)
			helpers.assert_eq(last_error(w), case[2])
		end
		local w = started({ without = { "inject_dynamic" }, strokes = false })
		w.combo("p")
		local _, positions = last_error(w):gsub("%.lua:%d+:", "")
		helpers.assert_eq(positions, 1, "the dispatch failure is rethrown as it was raised")
		helpers.assert_true(last_error(w):find("fallback field could not be dispatched", 1, true) ~= nil)
	end)

	helpers.it("sends every fallback key without a delay (personal-info-fallbacks)", function()
		local w = started({ without = { "inject_dynamic" } })
		local delays = {}
		package.loaded["platform.input.synthetic_input"].emit_key_stroke = function(_, key, delay)
			delays[#delays + 1] = key .. "=" .. tostring(delay)
			return true
		end
		helpers.assert_eq(w.combo("pn"), "consume")
		helpers.assert_eq(table.concat(delays, ","), "delete=0,delete=0,delete=0,tab=0")
	end)

	helpers.it("replaces with no metrics engine at all (personal-info-fallbacks)", function()
		for _, without in ipairs({ {}, { "inject_dynamic" } }) do
			local w = started({ without = without })
			package.loaded["metrics.engine"] = nil
			package.preload["metrics.engine"] = function() error("absent") end
			package.loaded["hotstrings.engine.dynamic.personal_info"] = nil
			w.info = require("hotstrings.engine.dynamic.personal_info")
			package.preload["metrics.engine"] = nil
			helpers.assert_eq(w.start(), true)
			helpers.assert_eq(w.combo("p"), "consume")
		end
	end)

	helpers.it("counts bytes when the text tools cannot count (personal-info-fallbacks)", function()
		local w = started(nil, '[info]\nfirst_name = "Zoé"\n')
		local tools = package.loaded["core.text.engine.utils"]
		package.loaded["core.text.engine.utils"] = {}
		local answer = w.combo("p")
		package.loaded["core.text.engine.utils"] = tools
		helpers.assert_eq(answer, "consume")
		helpers.assert_eq(w.injected[1].emitted[1], #"Zoé")
	end)
end)

helpers.describe("personal info: lifecycle lines (personal-info-log)", function()
	helpers.it("says how a start read its file (personal-info-log)", function()
		local w = world()
		local said = lines_of(w)
		w.files["/p.toml"] = FILE
		helpers.assert_eq(w.start(), true)
		helpers.assert_eq(said(), "debug Starting personal info tracker…\n"
			.. "debug Loading personal info from '/p.toml'…\n"
			.. "info Personal info configuration loaded successfully.\n"
			.. "info Personal info tracker started successfully.")
		local fresh = world()
		local fresh_said = lines_of(fresh)
		helpers.assert_eq(fresh.start(), true)
		helpers.assert_eq(fresh_said(), "debug Starting personal info tracker…\n"
			.. "debug Loading personal info from '/p.toml'…\n"
			.. "info personal_info.toml not found — using default values.\n"
			.. "info Writing default personal_info.toml at '/p.toml'…\n"
			.. "info Personal info tracker started successfully.")
	end)

	helpers.it("says when it saves, expands and changes its key (personal-info-log)", function()
		local w = started()
		local said = lines_of(w)
		helpers.assert_eq(w.info.save_info({}), true)
		helpers.assert_eq(said(), "debug Saving personal info to '/p.toml'…\n"
			.. "info Personal info configuration saved successfully.")
		helpers.assert_eq(w.combo("p"), "consume")
		helpers.assert_eq(said(), "debug Injecting personal data…\ninfo Personal data injection completed.")
		helpers.assert_eq(w.info.set_trigger_char("!"), true)
		helpers.assert_eq(said(), "debug Trigger char: !.")
		w.info.open_editor()
		helpers.assert_eq(said(), "debug Opening personal info editor UI…")
	end)

	helpers.it("says when it is enabled or disabled (personal-info-log)", function()
		local w = started()
		local said = lines_of(w)
		w.info.disable()
		helpers.assert_eq(said(), "debug Disabling personal info tracking…\ninfo Personal info tracking disabled.")
		w.info.enable()
		helpers.assert_eq(said(), "debug Enabling personal info tracking…\ninfo Personal info tracking enabled.")
	end)

	helpers.it("says why a pending tag typed nothing, without its content (personal-info-log)", function()
		local w = started()
		local said = lines_of(w)
		w.key("@", "")
		w.key("p", "@")
		helpers.assert_eq(w.key(Personal.STAR, "x"), nil)
		helpers.assert_eq(said(), "debug Pending @-combo no longer matches the buffer — discarding.")
		w.keymap.dynamic_rule_within_delay = function() return false end
		helpers.assert_eq(w.combo("p"), nil)
		helpers.assert_eq(said(), "debug @-tag expired before the magic key (content withheld).")
	end)
end)

helpers.describe("personal info: a module that fails with a table (personal-info-fallbacks)", function()
	helpers.it("opens no editor whose module failed to load (personal-info-fallbacks)", function()
		local opened = 0
		local w = reloaded_without(started(), "hotstrings.ui.personal_info_editor",
			{ open = function() opened = opened + 1 end })
		w.info.open_editor()
		helpers.assert_eq(opened, 0)
		helpers.assert_eq(last_error(w), "The editor UI module is not available.")
	end)

	helpers.it("counts nothing in a metrics engine that failed to load (personal-info-fallbacks)", function()
		local counted = 0
		local w = reloaded_without(started(), "metrics.engine",
			{ log_private_hotstring = function() counted = counted + 1 end })
		helpers.assert_eq(w.start(), true)
		helpers.assert_eq(w.combo("p"), "consume")
		helpers.assert_eq(counted, 0)
	end)

	helpers.it("withholds a preview whose classifier failed to load (personal-info-fallbacks)", function()
		local w = reloaded_without(started(), "hotstrings.engine.catalogue.personal_info_fields",
			{ for_preview = function(value) return value end })
		helpers.assert_eq(w.start(), true)
		w.key("@", "")
		w.key("p", "@")
		helpers.assert_eq(w.preview("@p"), ("•"):rep(8))
		helpers.assert_eq(last_error(w), "Field classification unavailable — withholding a personal-info preview.")
	end)
end)
