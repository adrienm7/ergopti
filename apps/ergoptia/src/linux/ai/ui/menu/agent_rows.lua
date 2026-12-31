--- ai/ui/menu/agent_rows.lua

--- ==============================================================================
--- MODULE: AI Agent Menu (Linux tray)
--- DESCRIPTION:
--- The top-level « AI agent » submenu the manifest declares (menu.agent_menu):
--- the agent's mode, the backend and model of System 1 and System 2, and the
--- applications the automatic mode ignores.
---
--- FEATURES & RATIONALE:
--- 1. Row data only: the shared renderer draws it, like every other submenu.
--- 2. A system's backend list is the local server, then the providers of
---    api_providers.json that serve it in catalogue order (System 1 also
---    offers Jev, System 2 only chat models); the model row shows the model
---    the system runs and asks for another in a text prompt, empty for the
---    default.
--- 3. The mode goes through the prediction engine, which refuses the automatic
---    mode without System 1 and System 2 and tells the user why.
--- 4. Dialogs are handed in by the menu builder, so this module never opens a
---    window the keyboard grab would starve (core/ui/ui/modal.lua).
--- ==============================================================================

local M = {}
local TextUtils = require("core.text.engine.utils_core")

local Logger = require("core.logger.engine.shim")
local AgentSettings = require("ai.engine.settings.agent_settings")
local AppIdentity = require("ai.engine.policy.app_identity")
local COMMAND = require("settings._generated.keys").COMMAND
local SaveFailure = require("settings.engine.publication.save_failure")

local LOG = "ai.ui.menu.agent_rows"

--- A translated string, or its key when the catalogue cannot answer.
--- @param key string
--- @return string
local function tr(key)
	local ok, i18n = pcall(require, "core.i18n.engine.i18n")
	local value = ok and type(i18n.get) == "function" and i18n.get(key) or nil
	return type(value) == "string" and value ~= "" and value or key
end

--- Replaces {1}, {2}, … with values, without reading "%" in them.
--- @param template string
--- @param values table
--- @return string
local function fill(template, values)
	return (template:gsub("{(%d+)}", function(index) return tostring(values[tonumber(index)] or "") end))
end




-- =========================================
-- =========================================
-- ======= 1/ Systems ======================
-- =========================================
-- =========================================

--- The rows of one system: Off, every backend, then its model.
--- @param system string "system1" or "system2".
--- @param dialogs table { prompt(title, text, initial, hidden, choices, on_answer) -> opened, asynchronous }
--- @param changed function Redraws the menu.
--- @return string current The current backend's label.
--- @return table rows
local function system_rows(system, dialogs, changed)
	local ManifestMenu = require("menu.engine.manifest_menu")
	local spec = AgentSettings.get_spec(system)
	local parsed = spec ~= "" and require("ai.engine.prediction.vision").parse(spec) or nil
	local choices = AgentSettings.backend_choices(system)
	local current_label = tr("menu.agent.off")
	local current_choice = nil
	for _, choice in ipairs(choices) do
		if parsed and choice.value == parsed.backend then
			current_label, current_choice = choice.label, choice
		end
	end
	if parsed and not current_choice then current_label = parsed.backend end

	local function store(value)
		if AgentSettings.set_spec(system, value) ~= true then
			SaveFailure.present(tr, dialogs.error)
			return false
		end
		changed()
		return true
	end
	local off = require("menu.engine.manifest_menu").check_row("agent_system_controls", require("settings._generated.keys").COMMAND.AGENT_SYSTEM_OFF, {
		agent_system_off = function() return store("") end,
	}, {
		agent_system_is_off = function() return AgentSettings.get_spec(system) == "" end,
		agent_system_off_ready = function() return type(AgentSettings.set_spec) == "function" end,
	})
	if not off then return current_label, nil end
	local backend_rows = {}
	for _, choice in ipairs(choices) do
		local value, label = choice.value, choice.label
		local record = ManifestMenu.template_rows("agent_linux_system_backend_record", {
			-- A new backend starts on its default model.
			[require("settings._generated.keys").COMMAND.AGENT_SYSTEM_BACKEND] = function() store(value) end,
		}, {
			agent_system_backend_label = function() return label end,
			agent_system_backend_selected = function() return parsed ~= nil and parsed.backend == value end,
		})
		if not record then return current_label, nil end
		for _, row in ipairs(record) do backend_rows[#backend_rows + 1] = row end
	end
	local resolved = AgentSettings.resolve(system)
	local model = resolved and resolved.model or (parsed and parsed.model) or ""
	local model_rows = ManifestMenu.template_rows("agent_system_model_controls", {
		[require("settings._generated.keys").COMMAND.AGENT_SYSTEM_MODEL] = function()
			if not parsed then return end
			local backend = parsed.backend
			-- Asynchronous: the emulation types the model name in the dialog.
			return dialogs.prompt(tr("menu.agent.title"),
				fill(tr("dialog.agent.model_prompt"), { current_label }), parsed.model or "", false, nil,
				function(answer)
					if answer == nil then return end
					answer = TextUtils.trim(answer)
					local value = answer == "" and backend or (backend .. "|" .. answer)
					if not AgentSettings.is_valid_spec(value) then
						Logger.warn(LOG, "Agent %s model refused: not a model name.", system)
						dialogs.error(tr("dialog.gestures.param_err_llm_vision"))
						return
					end
					store(value)
				end) == true
		end,
	}, {
		agent_system_model_ready = function() return parsed ~= nil end,
		agent_system_model_caption = function() return model end,
	})
	if not model_rows then return current_label, nil end
	local rows = ManifestMenu.template_rows("agent_linux_system_children", {}, {}, {
		["agent_system_off_rows"] = function() return { off } end,
		["agent_system_backend_rows"] = function() return backend_rows end,
		["agent_system_model_rows"] = function() return model_rows end,
	})
	return current_label, rows
end




-- =========================================
-- =========================================
-- ======= 2/ Excluded applications ========
-- =========================================
-- =========================================

--- The applications a user may exclude without typing their identifier: the
--- ones with a window on screen, when the session can list them.
--- @param excluded table Set of excluded identifiers.
--- @return table Array of identifiers.
local function running_apps(excluded)
	local ok, WindowInfo = pcall(require, "platform.focus.window_info")
	if not ok then return {} end
	local list, seen = {}, {}
	for _, info in ipairs(WindowInfo.getAll()) do
		local app = type(info) == "table" and info.appId or nil
		local key = AppIdentity.normalize(app)
		if key and not seen[key] and not excluded[key] then
			seen[key] = true
			list[#list + 1] = app
		end
	end
	table.sort(list)
	return list
end

--- The rows of the excluded applications: each one (clicking removes it), the
--- application last typed in, then any other.
--- @param llm table|nil The prediction engine.
--- @param dialogs table { prompt(title, text, initial, hidden, choices, on_answer) -> opened, asynchronous }
--- @param changed function Redraws the menu.
--- @return integer count, table rows
local function disabled_app_rows(llm, dialogs, changed)
	local ManifestMenu = require("menu.engine.manifest_menu")
	local apps = AgentSettings.get_disabled_apps()
	local excluded = {}
	for _, app in ipairs(apps) do
		local key = AppIdentity.normalize(app)
		if key then excluded[key] = true end
	end
	local function store(list)
		if AgentSettings.set_disabled_apps(list) then changed()
		else SaveFailure.present(tr, dialogs.error) end
	end
	-- Read again at click time: the list may have changed since the menu was built.
	local function add(app)
		local list = AgentSettings.get_disabled_apps()
		local key = AppIdentity.normalize(app)
		if not key then return end
		for _, existing in ipairs(list) do if AppIdentity.normalize(existing) == key then return end end
		list[#list + 1] = app
		store(list)
	end
	local removed = {}
	for _, app in ipairs(apps) do
		local rows = ManifestMenu.template_rows("agent_linux_disabled_app_remove", {
			[require("settings._generated.keys").COMMAND.AGENT_DISABLED_APP_REMOVE] = function()
				local list = {}
				for _, existing in ipairs(AgentSettings.get_disabled_apps()) do
					if existing ~= app then list[#list + 1] = existing end
				end
				store(list)
			end,
		}, { agent_disabled_app_caption = function() return app end })
		if not rows then return #apps, nil end
		for _, row in ipairs(rows) do removed[#removed + 1] = row end
	end
	local last = llm and type(llm.get_agent_last_app) == "function" and llm.get_agent_last_app() or nil
	local rows = ManifestMenu.template_rows("agent_linux_disabled_apps_children", {
		[require("settings._generated.keys").COMMAND.AGENT_DISABLED_APP_CURRENT] = function() add(last) end,
		[require("settings._generated.keys").COMMAND.AGENT_DISABLED_APP_ADD] = function()
			return dialogs.prompt(tr("menu.agent.title"), tr("app_picker.search_placeholder"), "", false,
				running_apps(excluded), function(answer)
					if answer == nil then return end
					answer = TextUtils.trim(answer)
					if answer == "" then return end
					add(answer)
				end) == true
		end,
	}, {
		agent_disabled_apps_present = function() return #apps > 0 end,
		agent_disabled_app_current_present = function()
			local key = AppIdentity.normalize(last)
			return key ~= nil and not excluded[key]
		end,
		agent_disabled_app_current_caption = function() return last end,
	}, {
		["agent_disabled_app_records"] = function() return removed end,
	})
	return #apps, rows
end




-- =========================================
-- =========================================
-- ======= 3/ The submenu ==================
-- =========================================
-- =========================================

--- Builds the agent's top-level row.
--- @param ctx table Menu context { llm, on_menu_changed }.
--- @param dialogs table { prompt(title, text, initial, hidden, choices, on_answer) -> opened, asynchronous;
---   error(text) }
--- @return table Row data { label, submenu }.
function M.build(ctx, dialogs)
	local ManifestMenu = require("menu.engine.manifest_menu")
	local NativeParent = require("ai.ui.menu.parent")
	local parent = NativeParent.begin(ManifestMenu, "agent", ctx, AgentSettings)
	if not parent then return nil end
	local llm = ctx.llm
	local function changed()
		if type(ctx.on_menu_changed) == "function" then ctx.on_menu_changed() end
	end
	local providers = {}
	-- The three rows are declared `list` rows: each provider returns the row
	-- DATA of its declared frame and the shared renderer draws it in place.
	for _, system in ipairs({ "system1", "system2" }) do
		providers["agent_" .. system] = function()
			local current, rows = system_rows(system, dialogs, changed)
			if not rows then return {} end
			local frame
			if system == "system1" then
				frame = ManifestMenu.template_rows("agent_linux_system1_frame", {}, {
					agent_system_backend_current_caption = function() return current end,
				}, {
					[require("settings._generated.keys").LEAF.AGENT_SYSTEM1] = function() return rows end,
				})
			else
				frame = ManifestMenu.template_rows("agent_linux_system2_frame", {}, {
					agent_system_backend_current_caption = function() return current end,
				}, {
					[require("settings._generated.keys").LEAF.AGENT_SYSTEM2] = function() return rows end,
				})
			end
			return frame or {}
		end
	end
	providers[require("settings._generated.keys").COMMAND.AGENT_DISABLED_APPS] = function()
		local count, rows = disabled_app_rows(llm, dialogs, changed)
		if not rows then return {} end
		local frame = ManifestMenu.template_rows("agent_linux_disabled_apps_frame", {}, {
			agent_disabled_apps_count = function() return tostring(count) end,
		}, {
			[require("settings._generated.keys").LEAF.AGENT_DISABLED_APPS] = function() return rows end,
		})
		return frame or {}
	end
	local menu_ctx = {
		commands = {
			[COMMAND.AGENT_MODE] = function(id)
				if not llm or type(llm.set_agent_mode) ~= "function" then return false end
				local committed = llm.set_agent_mode(id) == true
				if committed then changed() end
				return committed
			end,
		},
		state_getters = {
			[require("settings._generated.keys").KEY.LLM_AGENT_MODE] = AgentSettings.get_mode,
			agent_mode_ready = function() return llm ~= nil and type(llm.set_agent_mode) == "function" end,
		},
	}
	local children = ManifestMenu.build("agent_menu", "Agent", nil, nil, menu_ctx, providers)
	return NativeParent.finish(parent, children)
end

return M
