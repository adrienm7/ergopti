--- common/tests/lua/menu/capability_gate_contract.lua

--- ==============================================================================
--- MODULE: Capability Gate Contract
--- DESCRIPTION:
--- Asserts the maintainer's rule of 2026-12-20 on every manifest menu whose
--- enable row `requires` a capability this platform probes, through a Lua
--- driver's bound renderer. While the probe answers false, every row is greyed
--- with the head of the capability's reason, unticked and inert, the switch
--- included, the category-off reason never shown, and only the rows declaring
--- `fixes` for it stay clickable. With the probe answering true, nil, or no
--- probe registered, the menu is as built.
---
--- ROOT CAUSE ENCODED: on a Mac whose remap runtime the capture refused, the
--- Tap-Holds submenu and the key combinations stayed fully usable, because the
--- only greying was a hand-written rule for blocks this menu could fix.
--- ==============================================================================

local M = {}

-- Rows whose rendering needs driver modules become a clickable probe list at
-- the same position: what the rule greys depends only on the declarations.
local NEEDS_DRIVER = { feature = true, group = true, letter_picker = true, action = true,
	include = true, native_content = true }

local PROBE = "_test_capability_gate_probe"

--- Whether a manifest row or capability is for this platform.
--- @param entry table
--- @param platform string
--- @return boolean
local function for_platform(entry, platform)
	if entry.platforms == nil then return true end
	for _, token in ipairs(entry.platforms) do if token == platform then return true end end
	return false
end

--- The head of a translated reason, as the renderer draws it.
--- @param text string
--- @return string
local function head_of(text)
	local cut = text:find(":", 1, true) or text:find("\239\188\154", 1, true)
	return (cut and text:sub(1, cut - 1) or text):match("^%s*(.-)%s*$")
end

--- Every declared row that fixes a capability on this platform.
--- @param root table Manifest root.
--- @param name string Capability name.
--- @param platform string
--- @return table fixes { key, row } pairs.
local function fix_rows(root, name, platform)
	local fixes = {}
	for key, rows in pairs(root) do
		if type(rows) == "table" and rows[1] ~= nil then
			for _, row in ipairs(rows) do
				if type(row) == "table" and type(row.fixes) == "table" and for_platform(row, platform) then
					for _, fixed in ipairs(row.fixes) do
						if fixed == name then fixes[#fixes + 1] = { key = key, row = row } end
					end
				end
			end
		end
	end
	return fixes
end

--- Builds one gated menu through the real renderer, its switch reading `on`,
--- with every fix row of the capability appended as the template rows a
--- driver's provider hands over.
--- @param renderer table The driver's bound shared renderer.
--- @param key string Manifest menu key.
--- @param enable table Its enable row.
--- @param fixes table The capability's fix rows.
--- @param on boolean The switch state.
--- @return table rows
local function build_probe(renderer, key, enable, fixes, on)
	local root = renderer.get_root()
	local probe, providers, commands, getters = {}, {}, {}, {}
	for index, item in ipairs(root[key]) do
		local copy = item
		if NEEDS_DRIVER[item.type] then
			copy = { type = "list", id = "probe_" .. index, platforms = item.platforms }
		end
		probe[#probe + 1] = copy
		if type(copy.id) == "string" then
			local label = "Probe " .. copy.id
			providers[copy.id] = function() return { { label = label, action = function() end } } end
			commands[copy.command or copy.id] = function() end
		end
		for _, field in ipairs({ "checked_when", "disabled_when" }) do
			for _, state in ipairs(copy[field] or {}) do getters[state] = function() return true end end
		end
		if copy.type == "choice" then getters[copy.path] = function() return "" end end
	end
	for _, state in ipairs(enable.checked_when) do getters[state] = function() return on end end
	probe[#probe + 1] = { type = "list", id = "probe_fixes" }
	providers.probe_fixes = function()
		local rows = {}
		for _, fix in ipairs(fixes) do
			for _, row in ipairs(renderer.template_rows(fix.key, { [fix.row.id] = function() end }, {}, {}) or {}) do
				rows[#rows + 1] = row
			end
		end
		return rows
	end
	root[PROBE] = probe
	local ok, rows = pcall(renderer.build, PROBE, "Probe", nil, nil,
		{ commands = commands, state_getters = getters }, providers)
	root[PROBE] = nil
	if not ok then error(rows, 0) end
	return rows
end

--- The live labels a fix row draws.
--- @param fixes table The capability's fix rows.
--- @param i18n table The translation owner.
--- @return table labels Set of labels.
local function fix_labels(fixes, i18n)
	local labels = {}
	for _, fix in ipairs(fixes) do labels[i18n.get(fix.row.i18n)] = true end
	return labels
end

--- Asserts one menu built with the capability missing.
--- @param helpers table The driver's test helpers.
--- @param name string Case name.
--- @param rows table Built rows.
--- @param head string Head of the capability reason.
--- @param off_head string Head of the category-off reason.
--- @param live table Set of the fix labels.
local function assert_gated(helpers, name, rows, head, off_head, live)
	local greyed, fixes = 0, 0
	for _, row in ipairs(rows) do
		if row.title ~= "-" then
			local title = tostring(row.title)
			if live[title] then
				fixes = fixes + 1
				helpers.assert_true(row.disabled ~= true and type(row.fn) == "function",
					name .. ": the fix stays clickable: " .. title)
			else
				helpers.assert_eq(row.disabled, true, name .. ": greyed: " .. title)
				helpers.assert_nil(row.fn, name .. ": runs nothing: " .. title)
				helpers.assert_nil(row.menu, name .. ": opens nothing: " .. title)
				helpers.assert_nil(row.checked, name .. ": reads as off: " .. title)
				helpers.assert_nil(title:find(off_head, 1, true), name .. ": no category-off reason: " .. title)
				if title:find(" — " .. head, 1, true) then greyed = greyed + 1 end
			end
		end
	end
	helpers.assert_true(greyed > 1, name .. ": the greyed rows name the missing capability")
	return fixes
end

--- Asserts one menu built with the capability there, or not answered.
--- @param helpers table The driver's test helpers.
--- @param name string Case name.
--- @param rows table Built rows.
--- @param head string Head of the capability reason.
local function assert_live(helpers, name, rows, head)
	local clickable = 0
	for _, row in ipairs(rows) do
		if row.title ~= "-" then
			helpers.assert_nil(tostring(row.title):find(" — " .. head, 1, true),
				name .. ": no capability reason: " .. tostring(row.title))
			if row.disabled ~= true then clickable = clickable + 1 end
		end
	end
	helpers.assert_true(clickable > 1, name .. ": the rows stay live")
end

--- Renders every menu requiring a capability this platform probes, with its
--- probe answering false, true and nil, and unregistered, its switch on then
--- off, and asserts the rule.
--- @param helpers table The driver's test helpers.
--- @param renderer table The driver's bound shared renderer.
--- @param i18n table The translation owner.
--- @param platform string "hs" or "linux".
--- @return table gated Sorted keys of the menus checked.
function M.assert_every_capability_menu(helpers, renderer, i18n, platform)
	local Capabilities = require("menu.engine.capabilities")
	local root = renderer.get_root()
	helpers.assert_true(type(root.capabilities) == "table", "the manifest declares its capabilities")
	local off_head = head_of(i18n.get("menu.category_off_reason"))
	local gated = {}
	for key, rows in pairs(root) do
		if type(rows) == "table" and rows[1] ~= nil and key:sub(1, 1) ~= "_" then
			for _, enable in ipairs(rows) do
				if type(enable) == "table" and enable.requires ~= nil and for_platform(enable, platform) then
					for _, name in ipairs(enable.requires) do
						local declaration = root.capabilities[name]
						helpers.assert_true(type(declaration) == "table", key .. ": " .. name .. " is declared")
						if for_platform(declaration, platform) then
							gated[#gated + 1] = key
							local head = head_of(i18n.get(declaration.reason_key))
							helpers.assert_true(head ~= "" and head ~= declaration.reason_key, name .. ": the reason is translated")
							local fixes = fix_rows(root, name, platform)
							local live = fix_labels(fixes, i18n)
							for _, on in ipairs({ true, false }) do
								local case = key .. " (switch " .. tostring(on) .. ")"
								Capabilities._reset_for_test()
								Capabilities.register(name, "capability_gate_contract", function() return false end)
								local fixed = assert_gated(helpers, case, build_probe(renderer, key, enable, fixes, on),
									head, off_head, live)
								helpers.assert_eq(fixed, #fixes, case .. ": every fix row is drawn live")
								for _, answer in ipairs({ true, "unanswered", "unregistered" }) do
									Capabilities._reset_for_test()
									if answer == true then
										Capabilities.register(name, "capability_gate_contract", function() return true end)
									elseif answer == "unanswered" then
										Capabilities.register(name, "capability_gate_contract", function() return nil end)
									end
									if on then
										assert_live(helpers, case .. " " .. tostring(answer),
											build_probe(renderer, key, enable, fixes, on), head)
									end
								end
							end
							Capabilities._reset_for_test()
						end
					end
				end
			end
		end
	end
	table.sort(gated)
	return gated
end

--- Asserts that a capability the menu does not declare raises where its name is
--- read or written, so a typing mistake cannot silently leave a menu ungated.
--- @param helpers table The driver's test helpers.
function M.assert_undeclared_names_raise(helpers)
	local Names = require("menu.engine._generated.capability_names")
	helpers.assert_eq(Names.REMAP_RUNTIME, "remap_runtime")
	local read, detail = pcall(function() return Names.REMAP_RUNTIMES end)
	helpers.assert_eq(read, false)
	helpers.assert_contains(detail, "no capability REMAP_RUNTIMES")
	local written, refusal = pcall(function() Names.OTHER = "other" end)
	helpers.assert_eq(written, false)
	helpers.assert_contains(refusal, "read-only")
end

return M
