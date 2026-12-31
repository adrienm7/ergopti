--- tests/unit/platform/focus/atspi/answers/test_walk_limits.lua

--- ==============================================================================
--- MODULE: Focus Walk Limits Tests
--- DESCRIPTION:
--- The walk is bounded in depth and in nodes, stops asking once it has failed,
--- never passes a password field off as its content, and gives back each node it
--- was lent. A tree reader that offers less than the native one is still usable.
--- ==============================================================================

local helpers = require("tests.helpers")
local Focus = require("platform.focus.atspi_focus")

-- The bounds a tree must fit in.
local DEEPEST, LARGEST = 64, 4096

--- The smallest reader the walk accepts, over plain tables.
local function reader(root, more)
	local result = { asked = 0, root = function() return root end, role = function(node) return node.role end,
		children = function(node) return node end }
	function result.focused(node) result.asked = result.asked + 1; return node.focused == true end
	for name, method in pairs(more or {}) do result[name] = method end
	return result
end

--- Asks for the focused field through a reader.
local function snapshot(backend)
	Focus._set_backend_for_test(backend)
	local called, answer, conclusive = pcall(Focus.get_snapshot)
	Focus._set_backend_for_test(nil)
	assert(called, answer)
	return answer, conclusive
end

--- A chain whose last node, at the given depth, is focused.
local function chain(depth)
	local node = { focused = true, role = 61 }
	for _ = 1, depth do node = { node } end
	return node
end

--- A focused field after enough siblings to make a tree of the given size.
local function crowd(size)
	local root = {}
	for index = 1, size - 2 do root[index] = {} end
	root[#root + 1] = { focused = true, role = 61 }
	return root
end

helpers.describe("focus walk bounds", function()
	helpers.it("reads a tree up to its deepest level and its last node, and no further", function()
		helpers.assert_eq(select(2, snapshot(reader(chain(DEEPEST)))), true)
		helpers.assert_eq({ snapshot(reader(chain(DEEPEST + 1))) }, { nil, false })
		helpers.assert_eq(select(2, snapshot(reader(crowd(LARGEST)))), true)
		local large = reader(crowd(LARGEST + 1))
		helpers.assert_eq({ snapshot(large) }, { nil, false })
		helpers.assert_eq(large.asked, LARGEST)
	end)

	helpers.it("counts the levels above the active window", function()
		local function active(depth)
			local window = chain(depth)
			return snapshot(reader({ { window } }, { active = function(node) return node == window end }))
		end
		helpers.assert_eq(active(DEEPEST - 2).active_scope, true)
		helpers.assert_eq({ active(DEEPEST - 1) }, { nil, false })
	end)

	helpers.it("asks no other node once one failed", function()
		for _, failing in ipairs({ { focused = false }, { role = "61", focused = true }, { deep = true } }) do
			local tree = { { failing }, {}, { { focused = true, role = 61 } } }
			local backend = reader(tree, { children = function(node) return not node.deep and node or nil end })
			local focused = backend.focused
			backend.focused = function(node)
				local answer = focused(node)
				if node == failing and failing.focused == false then return nil end
				return answer
			end
			helpers.assert_eq({ snapshot(backend) }, { nil, false })
			helpers.assert_eq(backend.asked, 3, "the desktop, its first child and the failing node")
		end
	end)

	helpers.it("has no verdict for a field whose identity cannot be read or that raises", function()
		local tree = { { focused = true, role = 61 } }
		helpers.assert_eq({ snapshot(reader(tree, { identity = function() return nil end })) }, { nil, false })
		helpers.assert_eq({ snapshot(reader(tree, { identity = function() error("gone") end })) }, { nil, false })
		helpers.assert_eq({ snapshot(reader(tree, { root = function() return nil end })) }, { nil, false })
	end)
end)

helpers.describe("focus walk beside a branch it could not read", function()
	local FIELD = { focused = true, role = 61 }

	helpers.it("has no verdict, however clear the rest of the tree is", function()
		local crowded = crowd(LARGEST + 1)
		table.insert(crowded, 1, FIELD)
		crowded[#crowded] = {}
		local cases = { ["too deep"] = { FIELD, chain(DEEPEST) }, ["too many"] = crowded }
		for name, tree in pairs(cases) do helpers.assert_eq({ snapshot(reader(tree)) }, { nil, false }, name) end
		local unnamed = { focused = true, role = 61 }
		local backend = reader({ unnamed, FIELD }, { identity = function(node)
			if node ~= unnamed then return { name = "", attributes = {} } end
		end })
		helpers.assert_eq({ snapshot(backend) }, { nil, false }, "one of two fields without a name")
	end)

	helpers.it("gives up on an unreadable list without raising", function()
		local Logger = require("core.logger.engine.shim")
		local debug, lines = Logger.debug, 0
		Logger.debug = function() lines = lines + 1 end
		local called, answer, conclusive = pcall(snapshot, reader({ FIELD }, { children = function() return nil end }))
		Logger.debug = debug
		helpers.assert_eq({ called, answer, conclusive, lines }, { true, nil, false, 0 })
	end)
end)

helpers.describe("focus walk over a smaller reader", function()
	helpers.it("needs no names, no windows and no releases", function()
		helpers.assert_eq({ snapshot(reader({ {}, { focused = true, role = 61 } })) },
			{ { role = 61, name = "", attributes = {}, active_scope = false }, true })
	end)

	helpers.it("searches the desktop when the windows cannot be listed", function()
		local field = { focused = true, role = 61 }
		local app = { field }
		local asked = 0
		local backend = reader({ app }, { active = function() return true end })
		-- The first list of the desktop or of its application is refused, later ones are not.
		for _, refused in ipairs({ 1, 2 }) do
			asked = 0
			backend.children = function(node)
				asked = asked + 1
				if asked ~= refused then return node end
				return nil
			end
			local answer, conclusive = snapshot(backend)
			helpers.assert_eq({ answer.role, answer.active_scope, conclusive }, { 61, false, true })
		end
	end)

	helpers.it("keeps no field for a reader that cannot retain one", function()
		local field = { focused = true, role = 61 }
		local window = { field }
		Focus._set_backend_for_test(reader({ { window } }, { active = function(node) return node == window end,
			clear_tree = function() end, release = function() end }))
		local called, detail = pcall(function()
			local answer, conclusive, handles = Focus._get_native_watch_snapshot()
			helpers.assert_eq({ answer.role, conclusive, handles.focus, handles.window }, { 61, true })
			helpers.assert_eq({ Focus._get_native_context_snapshot() }, { nil, false })
			helpers.assert_eq({ Focus._get_native_selection_snapshot({ role = 61 }) }, { nil, false })
			helpers.assert_eq({ Focus._get_native_selection_snapshot(nil) }, { nil, false }, "no field was asked about")
			Focus._set_backend_for_test(reader({ {} }, { clear_tree = function() end, release = function() end }))
			helpers.assert_eq({ Focus._get_native_watch_snapshot() }, { nil, false, nil, false },
				"a reader that knows no window cannot say none is listed")
		end)
		Focus._set_backend_for_test(nil)
		assert(called, detail)
	end)

	helpers.it("reads the name a reader does not give as an empty one", function()
		local answer = snapshot(reader({ { focused = true, role = 61 } }, { identity = function() return {} end }))
		helpers.assert_eq({ answer.name, answer.attributes }, { "", {} })
	end)

	helpers.it("asks for no owner when no single window is active", function()
		local field, windowless = { focused = true, role = 61 }, 0
		local function known(node) if node == nil then windowless = windowless + 1 end end
		local first, second = { field }, { {} }
		Focus._set_backend_for_test(reader({ { first, second } }, {
			active = function(node) return node == first or node == second end,
			retain = function(node) return node end, release = function() end,
			identity = function(node) known(node); return { name = "", attributes = {} } end,
			process_id = function(node) known(node); return 1 end }))
		local called, answer, conclusive = pcall(Focus._get_native_context_snapshot)
		Focus._set_backend_for_test(nil)
		helpers.assert_eq({ called, answer, conclusive, windowless }, { true, nil, false, 0 })
	end)

	helpers.it("takes nothing but a reader or a command runner as a replacement", function()
		local commands = 0
		Focus._set_command_runner_for_test(function() commands = commands + 1; return false end)
		local called, detail = pcall(function()
			helpers.assert_eq({ snapshot("reader") }, { nil, false })
			helpers.assert_eq(commands, 1, "anything else leaves the isolated helper in charge")
		end)
		Focus._set_command_runner_for_test(nil)
		assert(called, detail)
	end)
end)
