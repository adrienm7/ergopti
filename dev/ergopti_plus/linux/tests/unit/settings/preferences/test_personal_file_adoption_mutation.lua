--- tests/unit/settings/preferences/test_personal_file_adoption_mutation.lua

--- ==============================================================================
--- MODULE: Personal File Adoption Ports
--- DESCRIPTION:
--- The physical observations Linux hands to the shared adoption policy. The
--- filesystem double answers as LuaFileSystem does (a table, or nil with a
--- message and an errno); the policy double only keeps the ports it is handed,
--- so each observation is read back exactly.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.settings.module_doubles")

local CORE = "hotstrings.engine.catalogue.personal_adoption"

--- One regular file's attributes.
--- @param device number
--- @param inode number
--- @param mode string|nil
--- @return table attributes
local function entry(device, inode, mode)
	return { mode = mode or "file", dev = device, ino = inode }
end

--- Loads the module over scripted attributes.
--- @param links table|nil Path -> list of successive no-follow answers; nil when lfs is missing.
--- @param targets table|nil Path -> list of successive followed answers.
--- @param body function Receives (module, policy calls, ports).
local function with_adoption(links, targets, body)
	local calls = {}
	local function answer(script)
		local reads = {}
		return function(path)
			local answers = assert(script[path], "unexpected path " .. tostring(path))
			reads[path] = math.min((reads[path] or 0) + 1, #answers)
			local value = answers[reads[path]]
			if type(value) == "table" and value.error then return nil, value.error, value.code end
			return value
		end
	end
	local core = { plan_gates = function() end, plan_selection = function() end, preferences = function() end }
	for _, name in ipairs({ "stage", "current", "advance" }) do
		core[name] = function(...)
			calls[#calls + 1] = { name = name, count = select("#", ...), ... }
			return name .. " answer", name .. " reason"
		end
	end
	core.capture = function(...)
		calls[#calls + 1] = { name = "capture", count = select("#", ...), ... }
		return "evidence"
	end
	Doubles.with({
		[CORE] = core,
		lfs = links and { symlinkattributes = answer(links), attributes = answer(targets or {}) } or Doubles.unavailable(),
		["settings.engine.preferences.personal_file_adoption"] = false,
	}, function()
		local Adoption = require("settings.engine.preferences.personal_file_adoption")
		Adoption.stage({}, {}, "/primary")
		local ports = calls[1][4]
		calls[1] = nil
		body(Adoption, calls, ports, core)
	end)
end

--- Every way the primary route may move, or stay unidentified, between two reads.
local function register_primary_route_refusals()
	local steady_link, steady_target = entry(8, 7, "link"), entry(9, 52)
	local gone = { error = "gone", code = 2 }
	for name, script in pairs({
		["a target that is not a regular file"] = { { steady_link }, { entry(9, 52, "directory") } },
		["a missing target"] = { { steady_link }, { gone } },
		["a target without a device"] = { { steady_link }, { { mode = "file", ino = 52 } } },
		["a target without an inode"] = { { steady_link }, { { mode = "file", dev = 9 } } },
		["a target replaced between two reads"] = { { steady_link }, { steady_target, entry(9, 53) } },
		["a target gone at the second read"] = { { steady_link }, { steady_target, gone } },
		["a link gone after the reads"] = { { steady_link, gone }, { steady_target } },
		["a link that became a file"] = { { steady_link, entry(8, 7) }, { steady_target } },
		["a link moved to another device"] = { { steady_link, entry(6, 7, "link") }, { steady_target } },
		["a link replaced by another"] = { { steady_link, entry(8, 6, "link") }, { steady_target } },
		["a link without a device"] = { { { mode = "link", ino = 7 } }, { steady_target } },
		["a link without an inode"] = { { { mode = "link", dev = 8 } }, { steady_target } },
	}) do
		helpers.it("refuses the primary identity of " .. name, function()
			with_adoption({ ["/primary"] = script[1] }, { ["/primary"] = script[2] }, function(_, _, ports)
				local identity, status = ports.primary_physical("/primary")
				helpers.assert_eq({ identity or "none", status }, { "none", "unavailable" })
			end)
		end)
	end
end

helpers.describe("personal file adoption ports", function()
	helpers.it("forwards every request with the native ports and returns the policy's answer", function()
		with_adoption({}, nil, function(Adoption, calls, ports, core)
			helpers.assert_eq(Adoption.plan_gates == core.plan_gates and Adoption.plan_selection == core.plan_selection
				and Adoption.preferences == core.preferences, true)
			local records, choices, inventory, selected = {}, {}, {}, {}
			helpers.assert_eq({ Adoption.stage(records, choices, "/primary") }, { "stage answer", "stage reason" })
			helpers.assert_eq({ Adoption.current(inventory, selected) }, { "current answer", "current reason" })
			helpers.assert_eq({ Adoption.advance(inventory, selected, "bytes") }, { "advance answer", "advance reason" })
			helpers.assert_eq({ calls[1].count, calls[2].count, calls[3].count }, { 4, 3, 4 })
			helpers.assert_true(rawequal(calls[1][1], records) and rawequal(calls[1][2], choices) and rawequal(calls[1][4], ports))
			helpers.assert_eq(calls[1][3], "/primary")
			helpers.assert_true(rawequal(calls[2][1], inventory) and rawequal(calls[2][2], selected) and rawequal(calls[2][3], ports))
			helpers.assert_true(rawequal(calls[3][1], inventory) and rawequal(calls[3][2], selected) and rawequal(calls[3][4], ports))
			helpers.assert_eq(calls[3][3], "bytes")
		end)
	end)

	helpers.it("captures a file through its physical identity and the classified reader", function()
		with_adoption({}, nil, function(_, calls, ports)
			helpers.assert_eq({ ports.capture("/a") }, { "evidence" })
			helpers.assert_eq({ calls[1].name, calls[1].count, calls[1][1] }, { "capture", 3, "/a" })
			helpers.assert_true(rawequal(calls[1][2], ports.physical))
			helpers.assert_true(rawequal(calls[1][3], require("core.fs.adapters.file_system").read_with_status))
		end)
	end)

	helpers.it("identifies only a regular file whose device and inode are known", function()
		with_adoption({ ["/file"] = { entry(8, 41) }, ["/link"] = { entry(8, 41, "link") }, ["/gone"] = { { error = "gone", code = 2 } },
			["/no-device"] = { { mode = "file", ino = 41 } }, ["/no-inode"] = { { mode = "file", dev = 8 } } }, nil,
			function(_, _, ports)
				helpers.assert_eq(ports.physical("/file"), "8:41")
				for _, path in ipairs({ "/link", "/gone", "/no-device", "/no-inode" }) do
					helpers.assert_eq(ports.physical(path), nil, path)
				end
			end)
	end)

	helpers.it("claims no identity without the native attribute library", function()
		with_adoption(nil, nil, function(_, _, ports)
			helpers.assert_eq(ports.physical("/file"), nil)
			local identity, status = ports.primary_physical("/file")
			helpers.assert_eq({ identity or "none", status }, { "none", "unavailable" })
		end)
	end)

	helpers.it("follows the primary file to its target's identity", function()
		with_adoption({ ["/primary"] = { entry(8, 7, "link") }, ["/plain"] = { entry(8, 41) } },
			{ ["/primary"] = { entry(9, 52) }, ["/plain"] = { entry(8, 41) } }, function(_, _, ports)
				helpers.assert_eq({ ports.primary_physical("/primary") }, { "9:52" })
				helpers.assert_eq({ ports.primary_physical("/plain") }, { "8:41" })
			end)
	end)

	helpers.it("tells an absent primary file from an unreadable one", function()
		with_adoption({ ["/gone"] = { { error = "gone", code = 2 } }, ["/denied"] = { { error = "denied", code = 13 } } }, {},
			function(_, _, ports)
				local identity, status = ports.primary_physical("/gone")
				helpers.assert_eq({ identity or "none", status }, { "none", "absent" })
				identity, status = ports.primary_physical("/denied")
				helpers.assert_eq({ identity or "none", status }, { "none", "unavailable" })
			end)
	end)

	register_primary_route_refusals()
end)
