--- tests/unit/hotstrings/engine/catalogue/loader/test_loader_same_file.lua

--- ==============================================================================
--- MODULE: Loader Same-File Proof — Unit Tests (Linux)
--- DESCRIPTION:
--- When two routes are accepted as one native file: which arguments and stat
--- facts are refused, when the exact descriptor observation takes over, and
--- that it stays closed once a descriptor could not be settled or while another
--- observation is running.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")

local IDENTITY = "core.network.engine.curl_identity"
-- One past the largest integer a Lua number holds without rounding.
local UNSAFE_INODE = 9007199254740992

--- An exact-observation port that succeeds, recording each observer it made.
--- @param observe function|nil observe_regular(owner, path); false leaves it out.
--- @return table port
--- @return table made
local function exact_port(observe)
	local made = {}
	local port = {
		new = function()
			local owner = { is_settled = function() return true end, cancel = function() end }
			if observe ~= false then owner.observe_regular = observe or function() return {} end end
			made[#made + 1] = owner
			return owner
		end,
		copy = function() return { inode_decimal = "7" } end,
		equal = function() return true end,
	}
	return port, made
end

local function facts(device, inode, mode)
	return { mode = mode or "file", dev = device, ino = inode }
end

--- Runs `body` with a fresh loader over a scripted stat and exact port.
--- @param world table { stat = function(path), port, luv, lfs }.
--- @param body function body(loader)
local function with_loader(world, body)
	local previous = package.loaded["hotstrings.engine.loader"]
	local luv = world.luv
	if luv == nil then luv = {} end
	local ok, problem = pcall(Seams.with_modules, {
		lfs = world.lfs or { attributes = world.stat or function() return facts(4, 5) end },
		luv = luv,
		[IDENTITY] = world.port or exact_port(),
	}, function()
		package.loaded["hotstrings.engine.loader"] = nil
		body(require("hotstrings.engine.loader"))
	end)
	package.loaded["hotstrings.engine.loader"] = previous
	if not ok then error(problem, 0) end
end

--- A stat whose inode cannot be trusted, so the exact observation decides.
local function unsafe()
	return facts(4, -1)
end

helpers.describe("loader same file: the arguments and the legacy facts", function()
	helpers.it("loader same file, refuses a path that names nothing", function()
		with_loader({}, function(Loader)
			helpers.assert_true(Loader.same_file("mutated", "mutated"), "any non-empty path is a path")
			for _, bad in ipairs({ 5, "", "\0x", "a\0b" }) do
				helpers.assert_eq(Loader.same_file(bad, "right"), false, tostring(bad))
				helpers.assert_eq(Loader.same_file("left", bad), false, tostring(bad))
			end
		end)
	end)

	local REFUSED = { { "text", 5 }, { 4, "text" }, { -1, 5 }, { 1.5, 5 }, { 4, 1.5 }, { 4, 0 }, { 0 / 0, 5 },
		{ 4, 0 / 0 }, { math.huge, 5 }, { 4, math.huge } }
	for index, pair in ipairs(REFUSED) do
		helpers.it("loader same file, refuses the unusable stat facts of case " .. index, function()
			with_loader({ stat = function() return facts(pair[1], pair[2]) end, luv = false }, function(Loader)
				helpers.assert_eq(Loader.same_file("left", "right"), false)
			end)
		end)
	end

	helpers.it("loader same file, accepts device zero and inode one", function()
		with_loader({ stat = function() return facts(0, 1) end }, function(Loader)
			helpers.assert_true(Loader.same_file("left", "right"))
		end)
	end)

	helpers.it("loader same file, refuses a stat backend that is no function", function()
		local callable = setmetatable({}, { __call = function() return facts(4, 5) end })
		with_loader({ lfs = { attributes = callable }, luv = { fs_stat = callable } }, function(Loader)
			helpers.assert_eq(Loader.same_file("left", "right"), false)
		end)
	end)
end)

helpers.describe("loader same file: the exact observation", function()
	helpers.it("loader same file, takes over when either inode is past exact numbers", function()
		for _, side in ipairs({ "left", "right" }) do
			with_loader({ stat = function(path) return path == side and facts(4, UNSAFE_INODE) or facts(4, 5) end },
				function(Loader)
					helpers.assert_true(Loader.same_file("left", "right"), side)
				end)
		end
		with_loader({ stat = function() return facts(4, UNSAFE_INODE) end, luv = false }, function(Loader)
			helpers.assert_eq(Loader.same_file("left", "right"), false, "a rounded inode proves nothing")
		end)
	end)

	helpers.it("loader same file, never observes a pair with a side that is no file", function()
		with_loader({ stat = function(path) return path == "left" and facts(4, 5, "directory") or unsafe() end },
			function(Loader)
				helpers.assert_eq(Loader.same_file("left", "right"), false)
			end)
	end)

	helpers.it("loader same file, refuses a route that changes on the last observation", function()
		local port = exact_port()
		local observed = 0
		port.copy = function() observed = observed + 1; return { inode_decimal = "7", last = observed == 4 } end
		port.equal = function(left, right) return left.last == right.last end
		with_loader({ stat = unsafe, port = port }, function(Loader)
			helpers.assert_eq(Loader.same_file("left", "right"), false)
		end)
	end)

	-- Every part of the port, each made unfit on its own.
	local UNFIT = {
		["a native library that is no table"] = function(world) world.luv = "text" end,
		["no native library"] = function(world) world.luv = false end,
		["a port that is no table"] = function(world)
			local proxy, port = newproxy(true), world.port
			getmetatable(proxy).__index = port
			world.port = proxy
		end,
	}
	for _, name in ipairs({ "new", "copy", "equal" }) do
		UNFIT["a callable « " .. name .. " » that is no function"] = function(world)
			local real = world.port[name]
			world.port[name] = setmetatable({}, { __call = function(_, ...) return real(...) end })
		end
	end
	for name, spoil in pairs(UNFIT) do
		helpers.it("loader same file, starts no observation with " .. name, function()
			local port, made = exact_port()
			local world = { stat = unsafe, port = port }
			spoil(world)
			with_loader(world, function(Loader)
				helpers.assert_eq(Loader.same_file("left", "right"), false)
				helpers.assert_eq(#made, 0)
			end)
		end)
	end

	for name, observe in pairs({ ["cannot observe"] = false, ["raises"] = function() error("refused", 0) end }) do
		helpers.it("loader same file, takes no identity from an observer that " .. name, function()
			with_loader({ stat = unsafe, port = exact_port(observe) }, function(Loader)
				helpers.assert_eq(Loader.same_file("left", "right"), false)
			end)
		end)
	end
end)

--- A port whose observers never settle: their descriptor stays owned.
local function stuck_port()
	local port, made = exact_port()
	local new = port.new
	port.new = function()
		local owner = new()
		owner.is_settled = function() return false end
		return owner
	end
	return port, made
end

helpers.describe("loader same file: unsettled descriptors and reentry", function()
	helpers.it("loader same file, stops at the first unsettled observer and touches no backend after it", function()
		local port, made = stuck_port()
		with_loader({ stat = unsafe, port = port }, function(Loader)
			helpers.assert_eq(Loader.same_file("left", "right"), false)
			helpers.assert_eq(#made, 1)
			local touched = 0
			package.loaded.lfs = setmetatable({}, { __index = function() touched = touched + 1 end })
			helpers.assert_eq(Loader.same_file("left", "right"), false)
			helpers.assert_eq(touched, 0)
		end)
	end)

	helpers.it("loader same file, refuses a call made while an observation is starting", function()
		local port = exact_port()
		local new, nested, Loader = port.new, {}, nil
		port.new = function()
			nested[#nested + 1] = Loader.same_file("plain-left", "plain-right")
			return new()
		end
		with_loader({ port = port, stat = function(path)
			return path:find("^plain") and facts(4, 5) or unsafe()
		end }, function(loaded)
			Loader = loaded
			helpers.assert_true(Loader.same_file("left", "right"))
			helpers.assert_eq(nested, { false, false, false, false })
		end)
	end)

	-- The stat of « left » leaves a descriptor unsettled from a nested call,
	-- at the named moment; nothing of its answer may be read afterwards.
	for _, moment in ipairs({ "during the stat", "while its type is read" }) do
		helpers.it("loader same file, reads no further fact once a debt appears " .. moment, function()
			local Loader, read = nil, {}
			local function indebt() helpers.assert_eq(Loader.same_file("unsafe-a", "unsafe-b"), false) end
			with_loader({ port = stuck_port(), stat = function(path)
				if path:find("^unsafe") then return unsafe() end
				if moment == "during the stat" then indebt() end
				return setmetatable({}, { __index = function(_, key)
					read[#read + 1] = key
					if key == "mode" and moment == "while its type is read" then indebt() end
					return ({ mode = "file", dev = 4, ino = 5 })[key]
				end })
			end }, function(loaded)
				Loader = loaded
				helpers.assert_eq(Loader.same_file("left", "right"), false)
				helpers.assert_eq(read, moment == "during the stat" and {} or { "mode" })
			end)
		end)
	end
end)

return helpers
