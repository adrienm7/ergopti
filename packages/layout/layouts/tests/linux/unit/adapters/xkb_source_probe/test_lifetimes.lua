--- tests/unit/layouts/adapters/xkb_source_probe/test_lifetimes.lua

--- ==============================================================================
--- MODULE: Native Source Probe Lifetimes
--- DESCRIPTION:
--- What the probe keeps and what it lets go: capabilities nobody holds any more,
--- buffers a failed native call may still use, the state it shows around an
--- opening and a closing, and the reads a closing interrupts.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.xkb_source_probe_fixture")
local Receiving = require("tests.support.layouts.adapters.xkb_probe_receiving_fixture")

local MAP, OTHER = Fixture.keymap("us"), Fixture.keymap("fr")
local TREE = "/opt/sample/xkb"
local UNDECLARED = { status = "unavailable", reason = "native-xi-undeclared" }

--- Runs a body on a server whose groups are us then sample, the second active.
local function named(body)
	Fixture.with({}, function(probe, x)
		x.publish_names("evdev", "pc105", "us,sample", ",", "grp:alt_shift_toggle")
		x.state.group = 1
		body(probe, x)
	end)
end

--- Whether what make() returned can still be collected once the test drops it.
local function let_go(make)
	local seen = setmetatable({}, { __mode = "k" })
	seen[make()] = true
	for _ = 1, 3 do collectgarbage("collect") end
	return next(seen) == nil
end

local function capability_cases()
	helpers.it("lets a proof and a snapshot go with their holder", function()
		named(function(probe)
			helpers.assert_true(let_go(function() return assert(probe.installed_number_row_source("sample", TREE)) end))
			helpers.assert_true(let_go(function() return assert(probe.capture_number_row_namespace("sample", MAP, 2)) end))
		end)
	end)

	helpers.it("lets a receiving capability go with its holder", function()
		Receiving.with(function(probe, x)
			helpers.assert_true(let_go(function() return assert(probe.capture_receiving_source(x.kernel)) end))
		end)
	end)

	helpers.it("lets a retired source go while the display stays open", function()
		Receiving.with(function(probe, x)
			helpers.assert_true(let_go(function()
				local ports = probe.receiving_source_ports(probe.capture_receiving_source(x.kernel))
				helpers.assert_eq(ports.retire(), true)
				return ports.retire
			end))
			helpers.assert_eq(x:leaks(), "context,display")
		end)
	end)

	helpers.it("says why a proof or a snapshot cannot be written", function()
		named(function(probe)
			for _, held in ipairs({ probe.installed_number_row_source("sample", TREE),
				probe.capture_number_row_namespace("sample", MAP, 2) }) do
				local _, failure = pcall(function() held.group = 0 end)
				helpers.assert_contains(failure, "immutable")
			end
		end)
	end)
end

local function custody_cases()
	helpers.it("keeps the buffers of a request that may have been sent", function()
		Receiving.with(function(probe, x)
			local buffers = setmetatable({}, { __mode = "k" })
			x.on.new = function(default, kind, ...)
				local made = default(kind, ...)
				if kind == "ErgoptiIovec107[4]" then buffers[made] = kind end
				return made
			end
			x.on.xcb_send_request64 = function() error("native failure") end
			helpers.assert_nil(probe.capture_receiving_source(x.kernel))
			for _ = 1, 3 do collectgarbage("collect") end
			helpers.assert_true(next(buffers) ~= nil, "libxcb may still read them")
		end)
	end)

	helpers.it("discards a request once, however often it is retired", function()
		Receiving.captured(function(ports, x)
			x.on.xcb_discard_reply64 = function() error("native failure") end
			for _ = 1, 3 do helpers.assert_eq(ports.retire(), false) end
			helpers.assert_eq(x.count.xcb_discard_reply64, 1)
		end)
		Receiving.captured(function(ports, x)
			for _ = 1, 5 do ports.drive() end
			helpers.assert_true(x.requests[#x.requests].void, "a subscription is awaited")
			x.on.xcb_discard_reply64 = function() error("native failure") end
			for _ = 1, 3 do helpers.assert_eq(ports.retire(), false) end
			helpers.assert_eq(x.count.xcb_discard_reply64, 1)
		end)
	end)
end

--- Reads the property view once a probe was opened under a hook, or refused.
local function view_after(name, hook)
	local view, logs
	Fixture.with({}, function(probe, x)
		x.on[name] = hook and function(default, ...) return hook(probe, default, ...) end or nil
		probe.read(MAP, 2)
		view, logs = probe.property_invalidation_view(), x.logs
	end)
	return view, logs
end

local function view_cases()
	helpers.it("shows an undeclared library until a server is opened", function()
		Fixture.with({}, function(probe, x)
			helpers.assert_eq(probe.property_invalidation_view(), UNDECLARED)
			x.display_name = ""
			helpers.assert_eq(select(2, probe.read(MAP, 2)), "native-display-unavailable")
			helpers.assert_eq(probe.property_invalidation_view(), UNDECLARED, "nothing was open, so nothing was closed")
		end)
	end)

	helpers.it("shows nothing pending after a clean refusal or a clean close", function()
		helpers.assert_eq((view_after("XkbQueryExtension", function() return 0 end)), UNDECLARED)
		Fixture.with({}, function(probe)
			probe.read(MAP, 2)
			probe.close()
			helpers.assert_eq(probe.property_invalidation_view(),
				{ status = "unavailable", reason = "native-property-connection-retired" })
		end)
	end)

	helpers.it("announces no opening that was closed on the way", function()
		for _, name in ipairs({ "XOpenDisplay", "xkb_context_new", "XkbSelectEventDetails" }) do
			local _, logs = view_after(name, function(probe, default, ...)
				local answer = default(...)
				probe.close()
				return answer
			end)
			helpers.assert_eq(logs, 1, name .. ": the closing alone is logged")
		end
	end)

	helpers.it("signs its lines with its own name", function()
		Fixture.with({}, function(probe)
			local tags = {}
			require("core.logger.engine.shim").info = function(tag) tags[#tags + 1] = tag end
			probe.read(MAP, 2)
			probe.close()
			helpers.assert_eq(tags, { "layouts.adapters.xkb_source_probe", "layouts.adapters.xkb_source_probe" })
		end)
	end)

	helpers.it("needs the identity and the group count it compares with", function()
		Fixture.with({}, function(probe)
			for _, case in ipairs({ { nil, 2, "identity" }, { "", 2, "identity" }, { MAP, 0, "group count" }, { MAP, 1.5, "group count" } }) do
				local ok, failure = pcall(probe.read, case[1], case[2])
				helpers.assert_eq(ok, false)
				helpers.assert_contains(failure, case[3])
			end
		end)
	end)
end

local function interrupted_cases()
	helpers.it("reads no queue once closed by the reply before it", function()
		Fixture.with({}, function(probe, x)
			probe.read(MAP, 2)
			x.on.XkbGetState = function(default, ...)
				local status = default(...)
				probe.close()
				return status
			end
			helpers.assert_eq(select(2, probe.read(MAP, 2)), "native-queue-unavailable")
		end)
	end)

	helpers.it("acknowledges nothing for a server closed during the comparison", function()
		Fixture.with({}, function(probe, x)
			probe.read(MAP, 2)
			x.on.xkb_keymap_new_from_string = function(default, ...)
				local map = default(...)
				x.on.xkb_keymap_unref = function(unref, ...) unref(...) probe.close() end
				return map
			end
			local receipt, reason = probe.read(Fixture.keymap("us", Fixture.UNREFERENCED), 2)
			helpers.assert_nil(receipt)
			helpers.assert_eq(reason, "native-keymap-unacknowledged")
		end)
	end)

	helpers.it("compiles nothing without a context", function()
		named(function(probe, x)
			probe.read(MAP, 2)
			local taken = probe.capture_number_row_namespace("sample", MAP, 2)
			x.on.xkb_context_new = function() return nil end
			helpers.assert_nil(probe.installed_number_row_source("sample", TREE))
			helpers.assert_nil(probe.acknowledge_number_row_projection(taken, MAP, 2))
			helpers.assert_eq(x.count.xkb_context_set_log_level, nil)
		end)
	end)

	helpers.it("refuses names longer than the property it asked for", function()
		named(function(probe, x)
			local long = ("n"):rep(1000)
			x.publish_names(long, long, "us,sample", long, long .. ("o"):rep(24))
			local size = #x.properties[40].data
			helpers.assert_true(probe.installed_number_row_source("sample", TREE) ~= nil, size)
			x.properties[40].count = nil
			x.publish_names(long .. ("r"):rep(24), long .. ("m"):rep(24), "us,sample", long .. ("v"):rep(24), long .. ("o"):rep(24))
			helpers.assert_true(#x.properties[40].data > 4096)
			helpers.assert_nil(probe.installed_number_row_source("sample", TREE))
		end)
	end)
end

--- Runs an act at the given names read, then expects no answer and no leak.
local function during_names(rank, act, ask, label)
	named(function(probe, x)
		probe.read(MAP, 2)
		local first
		local subject = ask.before and ask.before(probe)
		first = x.count.XGetWindowProperty or 0
		x.on.XGetWindowProperty = function(default, ...)
			local status = default(...)
			if x.count.XGetWindowProperty == first + rank then act(probe, x) end
			return status
		end
		helpers.assert_true(not ask.call(probe, subject), label)
		x.on = {}
		probe.close()
		helpers.assert_eq(x:leaks(), "")
	end)
end

local function switched_cases()
	local installed = { call = function(probe) return probe.installed_number_row_source("sample", TREE) end }
	local namespace = { call = function(probe) return probe.capture_number_row_namespace("sample", MAP, 2) end }
	local view = { before = function(probe) return probe.capture_number_row_namespace("sample", MAP, 2) end,
		call = function(probe, taken) return probe.number_row_namespace_view(taken) end }

	helpers.it("answers for no server it left while it read the names", function()
		local acts = {
			closed = function(probe) probe.close() end,
			switched = function(_, x) x.display_name = ":8" end,
			moved = function(probe, x) x.send({ kind = 1 }) probe.read(MAP, 2) end,
			other = function(_, x) x.replace_keymap(OTHER) end,
		}
		for name, act in pairs(acts) do
			-- The proof reads the keyboard after these names, so it sees a change of it.
			if name == "closed" or name == "switched" then during_names(1, act, installed, name .. " installed") end
			during_names(1, act, namespace, name .. " namespace")
			during_names(1, act, view, name .. " view")
			if name == "closed" or name == "moved" then
				during_names(2, act, installed, name .. " installed late")
				during_names(2, act, namespace, name .. " namespace late")
			end
		end
	end)
end

helpers.describe("xkb source probe lifetimes: capabilities", capability_cases)
helpers.describe("xkb source probe lifetimes: custody", custody_cases)
helpers.describe("xkb source probe lifetimes: shown state", view_cases)
helpers.describe("xkb source probe lifetimes: interrupted reads", interrupted_cases)
helpers.describe("xkb source probe lifetimes: names of a server left", switched_cases)
