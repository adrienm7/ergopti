--- tests/unit/updater/ui/menu_about/menu_about_fixture.lua

--- ==============================================================================
--- MODULE: About Submenu Fixture (macOS)
--- DESCRIPTION:
--- The About / Update builder over a recording menu renderer and recording
--- owners, so a case reads every row, getter and click without a menubar.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.unit.updater.engine.updater_log_fixture")

local M = {}

local MODULES = { "updater.ui.menu_about", "core.i18n.engine.i18n", "updater.ui.changelog", "updater.engine",
	"menu.engine.manifest_menu", "updater.adapters.update_launcher", "core.ui.engine.notifications",
	"updater.ui.update_check", "updater.engine.auto_check", "onboarding.ui.menu_start_at_login",
	"updater.engine.version_label", "updater.engine.check_notice", "updater.engine.last_check" }

--- The renderer double: keeps what each call declared.
local function renderer(world)
	return {
		template_rows = function(id)
			world.template = id
			if world.no_template then return nil end
			return { { separator = 1 }, { separator = 2 } }
		end,
		choice_row = function(id, key, actions, getters)
			local row = { choice = id, key = key, actions = actions, getters = getters }
			world.choices[id] = row
			return row
		end,
		command_row = function(menu, command, actions, getters)
			if world.no_command_row then return nil end
			return { command = command, menu = menu, action = actions[command], getters = getters }
		end,
		build = function(menu, title, a, b, context, providers)
			world.built = { menu = menu, title = title, a = a, b = b, context = context }
			return providers.about_updates()
		end,
	}
end

local function install(world)
	local loaded = package.loaded
	loaded["core.i18n.engine.i18n"] = { get = function(key) return world.strings[key] or key end }
	loaded["updater.ui.changelog"] = {
		open = function(options) world.changelogs[#world.changelogs + 1] = options end,
		pending_install = function() return world.pending end,
		complete_pending_install = function()
			world.completed = world.completed + 1
			return "completed"
		end,
	}
	loaded["updater.engine"] = {
		is_local_source = function() return world.local_source end,
		releases_page_url = function() return "https://example.test/releases" end,
		installed_channel = function() return "installed" end,
		build_identity = function() return { kind = "release", version = "1.2.3", commit = "abc" } end,
		channels = function()
			return { channel = function(id)
				if id == "dev" then return { label_key = "label.dev" } end
			end }
		end,
	}
	loaded["menu.engine.manifest_menu"] = renderer(world)
	loaded["updater.adapters.update_launcher"] = { request_install = function(channel, tag)
		world.installs[#world.installs + 1] = { channel, tag }
		if world.install then return world.install() end
		return true
	end }
	loaded["core.ui.engine.notifications"] = { notify = function(title, body, kind)
		world.notices[#world.notices + 1] = { title, body, kind }
		if world.refuse_notice then return false, "do not disturb" end
		return true
	end }
	loaded["updater.ui.update_check"] = { open = function(options)
		world.windows[#world.windows + 1] = options
		return world.window_answer
	end }
	loaded["updater.engine.auto_check"] = {
		stored_interval = function(state)
			world.stored_state = state
			return world.stored_seconds
		end,
		load_config = function() return { timing = world.timing } end,
	}
	loaded["onboarding.ui.menu_start_at_login"] = { enabled = function() return "login-state" end }
	loaded["updater.engine.version_label"] = {
		format = function(kind, version, commit) return kind .. " " .. version .. " " .. commit end,
		with_pending = function(text, tag) return tag and (text .. " > " .. tag) or text end,
	}
	loaded["updater.engine.check_notice"] = { body = function(result, get, channel_name)
		return get("body") .. " " .. result.state .. " " .. channel_name("dev") .. " " .. channel_name("gone")
	end }
	loaded["updater.engine.last_check"] = { format = function(record, to_date, get)
		world.check_record_seen = record
		return get("last") .. " " .. tostring(record) .. " " .. to_date(0).year
	end }
end

--- Runs a case over the doubles.
--- @param case function fn(world, lines); world.build(ctx, actions) builds.
function M.with_menu(case)
	Log.with_recorded_log(MODULES, function(lines)
		local world = { strings = {}, choices = {}, changelogs = {}, installs = {}, notices = {}, windows = {},
			opened = {}, completed = 0, local_source = false, window_answer = true, stored_seconds = 3600,
			timing = { default_check_interval_sec = 86400 } }
		install(world)
		local About = helpers.load_with_stubs("updater.ui.menu_about", { urlevent = { openURL = function(url)
			world.opened[#world.opened + 1] = url
		end } })
		-- The loader puts its own translation and onboarding doubles in place.
		require("core.i18n.engine.i18n").get = function(key) return world.strings[key] or key end
		package.loaded["onboarding.ui.menu_start_at_login"] = { enabled = function() return "login-state" end }
		world.owner = { get = function() return "dev" end, set = function() return true end }
		world.checks = {
			latest = function() return world.latest end,
			interval = function() return 86400 end,
			set_interval = function(seconds)
				world.interval_set = seconds
				return true
			end,
			check_record = function() return "record" end,
			check_now = function(channel, on_result)
				world.checked, world.answer = channel, on_result
				return true
			end,
		}
		function world.context(extra)
			local ctx = { channel_owner = world.owner, update_checks = world.checks }
			for key, value in pairs(extra or {}) do ctx[key] = value end
			return ctx
		end
		function world.build(ctx, actions)
			if ctx == nil then ctx = world.context() end
			world.menu = About.build(ctx or nil, actions)
			return world.menu
		end
		--- The row carrying this command, or nil.
		function world.command(command)
			for _, row in ipairs(world.menu.submenu) do
				if row.command == command then return row end
			end
		end
		function world.choice_keys()
			local keys = require("settings._generated.keys")
			return keys.COMMAND, keys.KEY
		end
		case(world, lines)
	end)
end

return M
