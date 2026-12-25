--- tests/support/menu/badge_owner_world_mut.lua

--- ==============================================================================
--- MODULE: Badge Owner World
--- DESCRIPTION:
--- The owner, its ports and its expected lines, for both badge centring suites.
--- ==============================================================================

local helpers = require("tests.helpers")

local json = require("core.text.engine.json")

local Recorder = require("tests.support.menu.builder_recorder_mut")

local MODULE = "menu.ui.builder.badge_measure"

local KEY = "menu_badge_centring_v1"

local LOG = "menu.badge_measure: "

local STOPPED = "info " .. LOG .. "Badge centring stopped."

--- Serialises one stored entry of a content.
local function stored(menu_w, confirmed)
	return json.encode({ v = 1, entries = { { sig = "sig", menu_w = menu_w, confirmed = confirmed, seq = 1 } } })
end

--- Runs a body over a fresh owner and hand-driven native ports.
--- @param body function Receives (owner, fixture).
--- @param text string|nil Stored widths.
local function with_owner(body, text)
	local recorder = Recorder.new("menu.badge_measure")
	Recorder.with_modules({ MODULE }, { ["core.logger.engine.logger"] = recorder.logger }, function()
		local owner = require(MODULE)
		local f = { take = recorder.take, stored = text, menubar = { "menubar" }, frame = nil, why = "not_open",
			os = "26.1", readable = true, armed = {}, commits = true, stores = true }
		--- A timer port that records what it is asked for.
		local function arm(kind)
			return function(seconds, fn)
				local handle = { kind = kind, seconds = seconds, fn = fn }
				f.armed[#f.armed + 1] = handle
				return handle, f.commits
			end
		end
		f.deps = {
			storage = {
				read_exact = function(key)
					recorder.note("read " .. key)
					return f.readable, f.stored
				end,
				set = function(key, value)
					recorder.note("set " .. key)
					f.stored = value
					return f.stores
				end,
			},
			window = {
				os_version = function() return f.os end,
				root_menu_frame = function(menubar)
					helpers.assert_true(rawequal(menubar, f.menubar), "the tray's own menubar is read")
					if f.frame == nil then return nil, f.why end
					return { x = 1, y = 2, w = f.frame, h = 3 }
				end,
			},
			menubar = f.menubar,
			schedule = {
				after = arm("after"), every = arm("every"),
				cancel = function(handle)
					recorder.note("cancel " .. handle.kind)
					return f.cancel_answer
				end,
			},
			on_settled = function() recorder.note("settled") end,
		}
		--- Starts the owner and shows one build of the content "sig".
		function f.show(placed_from)
			if not owner.is_started() then helpers.assert_eq(owner.start(f.deps), true) end
			-- A 60-point pill whose middle is 22 + 48 + 30 = 100 points from the menu's left.
			owner.note_build({ signature = "sig", canvas_w = 200, pill_x = 48, pill_w = 60, left = 22,
				placed_from = placed_from })
			f.take()
		end
		--- Opens the menu and runs its armed read with this width.
		function f.open(width)
			f.armed = {}
			owner.opened()
			helpers.assert_eq(#f.armed, 1, "one read is armed")
			f.frame = width
			f.armed[1].fn()
		end
		body(owner, f)
	end)
end

return {
	MODULE = MODULE,
	KEY = KEY,
	LOG = LOG,
	STOPPED = STOPPED,
	stored = stored,
	with_owner = with_owner,
}
