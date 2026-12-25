--- tests/support/diagnostics/tray_check_panel.lua

--- ==============================================================================
--- MODULE: Scripted Tray Panel (Linux diagnostics)
--- DESCRIPTION:
--- A scripted menu tree answering the bus requests of the « tray » check, and
--- one run of that check over it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Check = require("diagnostics.engine.field_check.tray_check")
local Report = require("diagnostics.engine.field_check.report")

local M = {}

M.NAME, M.PATH = ":1.5", "/org/x/item"
local MENU = "/org/x/menu"

--- A scripted panel: rows are { id, label, kind..., children }; the world's
--- hooks may override any bus answer.
function M.make_world(change)
	local world = { calls = {}, clicks = {}, timers = {}, emulated = "None", paused = false, restores = 0,
		items = { M.NAME .. M.PATH }, id_reply = "ind", menu_reply = MENU }
	for key, value in pairs(change or {}) do world[key] = value end
	return world
end

function M.row(label, extra)
	local result = { label = label }
	for key, value in pairs(extra or {}) do result[key] = value end
	return result
end

local function expect_table(extra)
	local function script(id, base, hint)
		return { id = id, base = base, label = hint and (base .. " (" .. hint .. ")") or base }
	end
	local expect = { indicator_id = "ind", suspend = script("suspend", "Suspend", "s"),
		reload = script("reload", "Reload"), quit = script("quit", "Quit", "q"), checkable_groups = { "Hot", "Short" },
		layout_group = "Layout", emulated = "Emulated", emulation_commands = { "Others" }, configuration = "Conf",
		configuration_titles = { "T1", "T2" }, reading_font = "Font", debug = "Debug", console = "Console",
		logs_title = "Logs", logs_switches = { "A", "B" }, detailed_log = false, problem_dot = "!", problem_count = 0 }
	for key, value in pairs(extra or {}) do expect[key] = value end
	return expect
end

--- The default menu; `world.tweak(tree)` may change it.
local function tree(world)
	local function radio(label)
		return M.row(label, { toggle = "radio", state = world.emulated == label and 1 or 0, click = function()
			if not world.inert then world.emulated = label end
		end })
	end
	local rows = {
		M.row("Header " .. (world.paused and "paused" or "on"), { enabled = false }),
		M.row("Hot", { toggle = "checkmark", state = 1, children = { M.row("h") } }),
		M.row("Short", { toggle = "checkmark", state = 1, children = { M.row("s") } }),
		M.row("Layout", { children = { M.row("Emulated: x", { children = { radio("None"), radio("Ergopti"),
			M.row("Others") } }) } }),
		M.row("Conf", { children = { M.row("T1", { enabled = false }), M.row("r"), M.row("", { sep = true }),
			M.row("T2", { enabled = false }), M.row("Font") } }),
		M.row("Debug", { children = { M.row("Logs", { enabled = false }), M.row("A", { toggle = "checkmark" }),
			M.row("B", { toggle = "checkmark" }), M.row("", { sep = true }), M.row("open") } }),
		M.row("Suspend (s)", { toggle = "checkmark", state = world.paused and 1 or 0, click = function()
			if not world.stuck then world.paused = not world.paused end
		end }),
		M.row("Reload"),
		M.row("Quit (q)"),
	}
	if world.tweak then world.tweak(rows) end
	return rows
end

--- Numbers every row stably from its position, so ids survive a rebuild.
local function number(rows, base)
	for index, item in ipairs(rows) do
		item.id = base * 100 + index
		if item.children then number(item.children, item.id) end
	end
end

local function find(rows, id)
	for _, item in ipairs(rows) do
		if item.id == id then return item end
		local found = item.children and find(item.children, id)
		if found then return found end
	end
end

function M.variant(data) return { type = "v", data = data } end

local function encode(item)
	local props = {}
	if item.sep then props.type = M.variant("separator") else props.label = M.variant(item.label) end
	if item.enabled == false then props.enabled = M.variant(false) end
	if item.hidden then props.visible = M.variant(false) end
	if item.toggle then props["toggle-type"] = M.variant(item.toggle) end
	if item.state then props["toggle-state"] = M.variant(item.state) end
	local children = {}
	if item.children then
		props["children-display"] = M.variant("submenu")
		for _, child in ipairs(item.children) do children[#children + 1] = M.variant(encode(child)) end
	end
	return { item.id, props, children }
end

local function read_property(world, args)
	if args[5] == "RegisteredStatusNotifierItems" then
		if world.watcher_failure then return nil, world.watcher_failure end
		return M.variant(world.items)
	end
	if args[5] == "Id" then
		return M.variant(type(world.id_reply) == "table" and world.id_reply[args[3]] or world.id_reply)
	end
	return M.variant(world.menu_reply)
end

local function get_layout(rows, args)
	local parent = tonumber(args[7])
	local node = parent == 0 and { id = 0, label = "", children = rows } or find(rows, parent)
	if not node then return nil, "exit" end
	return { data = { 1, encode(node) } }
end

local function send_event(world, rows, args)
	local item = find(rows, tonumber(args[7]))
	world.events = world.events or {}
	world.events[#world.events + 1] = args[8]
	if args[8] == "clicked" and item and item.click then
		world.clicks[#world.clicks + 1] = item.label
		item.click()
	end
	return { data = {} }
end

--- The scripted panel's reply to one bus request.
function M.answer(world, args)
	if args[1] == "get-property" then return read_property(world, args) end
	local method, rows = args[5], tree(world)
	number(rows, 0)
	if method == "GetLayout" then return get_layout(rows, args) end
	if method == "Event" then return send_event(world, rows, args) end
	if method == "AboutToShow" then return { data = { false } } end
	local id = tonumber(args[8])
	local item = find(rows, id)
	return { data = { { { id, { ["toggle-state"] = M.variant(item and item.state or 0) } } } } }
end

function M.run(world)
	world = world or M.make_world()
	local report = Report.new_report("tray")
	local finished = 0
	Check.run({
		bus_name = function()
			if world.name == false then return nil, "no_bus" end
			return M.NAME
		end,
		bus = function(args, done)
			world.calls[#world.calls + 1] = table.concat(args, " ")
			if world.intercept then
				local handled, handle, why = world.intercept(args, done, M.answer)
				if handled then return handle, why end
			end
			local reply, why = M.answer(world, args)
			done(reply, why)
			return true
		end,
		after = function(ms, fn) world.timers[#world.timers + 1] = ms; fn(); return true end,
		expect = function() return expect_table(world.expect) end,
		emulation_state = function() return world.emulation or world.emulated end,
		config_snapshot = function() return "snap" end,
		config_restore = function(snapshot)
			world.restores = world.restores + 1
			world.restored_from = snapshot
			return world.restore_answer == nil or world.restore_answer
		end,
	}, report, function() finished = finished + 1 end)
	helpers.assert_eq(finished, 1, "the check finishes once")
	local result, by_id, order = report.result(), {}, {}
	for _, step in ipairs(result.steps) do
		by_id[step.id] = { step.state, step.value }
		order[#order + 1] = step.id
	end
	return by_id, order, world, result
end

function M.steps_of(change) return (M.run(M.make_world(change))) end

function M.count(list, wanted)
	local total = 0
	for _, value in ipairs(list) do if value:find(wanted, 1, true) then total = total + 1 end end
	return total
end

return M
