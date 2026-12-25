--- tests/unit/core/ui/editors/test_dashboard_bridge_actions.lua

--- ==============================================================================
--- MODULE: Every Action The Page Sends Has A Handler That Can Run
--- DESCRIPTION:
--- Two invariants over the dashboard bridges: they answer the actions the shared
--- pages actually send, and every keystats function they name exists.
---
--- THE THREE DEFECTS THIS PINS:
--- The typing bridge had no `clear_cache` branch. That message is what the
--- dashboard\'s reset control sends: it clears the filters in the page and asks
--- the backend to drop its caches so the next payload is a clean rebuild. With
--- no handler the page reset itself and the backend kept serving the manifest it
--- already had, so the single observable effect of pressing reset was that
--- nothing changed.
---
--- The apps bridge had no `edit` branch, and `edit` is the only control on that
--- page that WRITES anything: the user picks a category, the modal closes, and
--- the choice went nowhere. `category` is a real column on agg_app_day and the
--- dashboard groups by it.
---
--- And its `app_detail` branch called `keystats.get_app_detail`, a function
--- that has never existed on this driver, behind a `type(…) == "function"`
--- guard. The guard read as defensive while making the branch permanently
--- unreachable — the same shape as the forty-one bridge calls that passed the
--- module table as `self` and were each swallowed by a type check.
---
--- WHY THE ACTION LIST IS READ FROM THE PAGE:
--- Naming the expected actions here would let the page and the handlers drift
--- apart again in the direction that has already happened twice. The source of
--- truth is what the shared JavaScript posts, so that is what is read. The file
--- list is explicit rather than globbed because this suite runs under LuaJIT
--- with no lfs, and shelling out to `find` works on the CI runner and not on the
--- maintainer\'s machine — a scan that finds nothing agrees with every handler.
--- ==============================================================================

local helpers = require("tests.helpers")

local Paths = helpers.load_module("core.fs.engine.paths")

-- Which files of each shared page can carry a postMessage. Listed rather than
-- discovered, and asserted non-empty below so a rename cannot silently empty
-- the scan.
local PAGE_FILES = {
	metrics_typing = { "index.html", "data.js", "filters.js", "main.js", "script.js", "state.js" },
	metrics_apps = { "index.html", "main.js", "helpers.js", "modal.js", "state.js" },
}

--- Every action string a shared page posts to its bridge.
--- @param app string Directory name under _shared/ui/.
--- @return table Sorted array of action names.
local function actions_sent_by(app)
	local root = Paths.shared_root()
	helpers.assert_not_nil(root, "the shared tree must be findable")
	local seen = {}
	for _, name in ipairs(PAGE_FILES[app]) do
		local handle = io.open(root .. "/ui/" .. app .. "/" .. name, "r")
		if handle then
			local content = handle:read("*a") or ""
			handle:close()
			for action in content:gmatch("action:%s*'([%a_]+)'") do seen[action] = true end
			for action in content:gmatch('action:%s*"([%a_]+)"') do seen[action] = true end
		end
	end
	local out = {}
	for name in pairs(seen) do out[#out + 1] = name end
	table.sort(out)
	return out
end

-- Each bridge is selected by a declaration unique to it, never by its path:
-- ui/metrics_typing/bridge and ui/metrics_apps/bridge.
local TYPING_BRIDGE = "local function payload_complete("
local APPS_BRIDGE = 'local LOG = "bridge.metrics_apps"'

--- The source of the one production file holding `selector`.
--- @param selector string
--- @return string
local function bridge_source(selector)
	return assert(helpers.read_driver_unit(selector))
end




-- =================================================================
-- =================================================================
-- ======= 1/ Nothing the page sends falls through =================
-- =================================================================
-- =================================================================

helpers.describe("dashboard bridges: coverage of what the pages send", function()

	helpers.it("handles every action the typing dashboard posts", function()
		local sent = actions_sent_by("metrics_typing")
		local source = bridge_source(TYPING_BRIDGE)
		helpers.assert_true(#sent > 0,
			"no actions were found in the shared page — the file list above went "
				.. "stale, and a scan that finds nothing agrees with every handler")
		for _, name in ipairs(sent) do
			helpers.assert_true(source:find('"' .. name .. '"', 1, true) ~= nil,
				"the typing page sends '" .. name .. "' and the bridge never names it. "
					.. "For clear_cache that meant the reset control re-rendered the page "
					.. "against the cache it had just asked to drop, so pressing reset "
					.. "changed nothing at all.")
		end
	end)

	helpers.it("handles every action the apps dashboard posts", function()
		local sent = actions_sent_by("metrics_apps")
		local source = bridge_source(APPS_BRIDGE)
		helpers.assert_true(#sent > 0, "the scan must find the page's actions")
		for _, name in ipairs(sent) do
			helpers.assert_true(source:find('"' .. name .. '"', 1, true) ~= nil,
				"the apps page sends '" .. name .. "' and the bridge never names it. "
					.. "'edit' is the only control on that page that writes anything: the "
					.. "user picks a category, the modal closes, and the choice went "
					.. "nowhere.")
		end
	end)

end)




-- =================================================================
-- =================================================================
-- ======= 2/ Every function they call exists ======================
-- =================================================================
-- =================================================================

helpers.describe("dashboard bridges: no call to a function that is not there", function()

	local Keystats = helpers.load_module("metrics.engine.keystats")

	for _, bridge in ipairs({ { "the apps bridge", APPS_BRIDGE }, { "the typing bridge", TYPING_BRIDGE } }) do
		helpers.it(bridge[1] .. " names only keystats functions that exist", function()
			local source = bridge_source(bridge[2])
			local checked = 0
			for name in source:gmatch("state%.keystats%.([%a_]+)") do
				checked = checked + 1
				helpers.assert_eq(type(Keystats[name]), "function",
					"'" .. name .. "' is called on the keystats and does not exist. Behind "
						.. "a `type(…) == \"function\"` guard that reads as defensive, a "
						.. "missing function becomes a silent nil and the branch is "
						.. "permanently unreachable — which is exactly how get_app_detail "
						.. "survived, and how forty-one bridge calls before it did.")
			end
			helpers.assert_true(checked > 0,
				"no keystats calls were found in " .. bridge[1] .. " — the pattern broke, "
					.. "and a scan that matches nothing passes for any source at all")
		end)
	end

end)




-- =================================================================
-- =================================================================
-- ======= 3/ The typing window paints before the history ==========
-- =================================================================
-- =================================================================

helpers.describe("dashboard bridges: the typing window answers from its cache", function()

	--- A keystats double counting the full-history reads.
	--- @return table keystats, table counts
	local function counting_keystats()
		local counts = { full = 0, manifest_only = 0 }
		local keystats = {
			get_dashboard_payload = function(opts)
				if opts.include_prefetch then
					counts.full = counts.full + 1
					return { metrics_manifest = {}, _prefetch_data = { read = counts.full } }
				end
				counts.manifest_only = counts.manifest_only + 1
				return { metrics_manifest = {} }
			end,
			clear_cache = function() return true end,
		}
		return require("tests.fakes.metrics_keystats").synchronous(keystats), counts
	end

	--- The bridge with recording deferral and push channels.
	--- @return table bridge, table deferred, table pushed
	local function bridge_with_seams()
		local Bridge = helpers.load_module("metrics.ui.metrics_typing.bridge")
		Bridge._reset()
		local deferred, pushed = {}, {}
		Bridge._defer = function(fn, delay_ms)
			deferred[#deferred + 1] = { fn = fn, delay_ms = delay_ms }
			return true
		end
		Bridge._push = function(payload) pushed[#pushed + 1] = payload return true end
		return Bridge, deferred, pushed
	end

	helpers.it("reopening answers the cached payload without reading the history", function()
		local Bridge, deferred, pushed = bridge_with_seams()
		local keystats, counts = counting_keystats()
		local state = { keystats = keystats }
		local first = Bridge.on_message("ready", state)
		helpers.assert_eq(counts.full, 1, "the first opening of a session must read once")
		helpers.assert_eq(#deferred, 0, "nothing to refresh after a fresh read")

		local second = Bridge.on_message({ action = "ready" }, state)
		helpers.assert_eq(counts.full, 1,
			"reopening read the whole history synchronously before the first paint")
		helpers.assert_true(second == first, "the reopened window gets the cached payload at once")
		helpers.assert_eq(#deferred, 1, "and a refresh is scheduled for after the paint")
		helpers.assert_true(deferred[1].delay_ms > 0, "the refresh waits for the page to draw")

		deferred[1].fn()
		helpers.assert_eq(counts.full, 2, "the deferred refresh reads the history")
		helpers.assert_eq(#pushed, 1, "and pushes the fresh payload to the page")
		helpers.assert_eq(pushed[1]._prefetch_data.read, 2)
		helpers.assert_true(Bridge.on_message("ready", state) == pushed[1],
			"the next opening answers with the refreshed payload")
		Bridge._reset()
	end)

	helpers.it("a superseded refresh does not read or push", function()
		local Bridge, deferred, pushed = bridge_with_seams()
		local keystats, counts = counting_keystats()
		local state = { keystats = keystats }
		Bridge.on_message("ready", state)
		Bridge.on_message("ready", state)
		Bridge.on_message("ready", state)
		deferred[1].fn()
		helpers.assert_eq(counts.full, 1, "only the latest refresh may read")
		deferred[2].fn()
		helpers.assert_eq(counts.full, 2)
		helpers.assert_eq(#pushed, 1)
		Bridge._reset()
	end)

	helpers.it("a reset drops the cached payload so the next opening rebuilds", function()
		local Bridge, deferred = bridge_with_seams()
		local keystats, counts = counting_keystats()
		local state = { keystats = keystats }
		local first = Bridge.on_message("ready", state)
		local reset = Bridge.on_message({ action = "clear_cache", reset_id = 3 }, state)
		helpers.assert_eq(counts.full, 2, "the reset answers with a rebuilt payload")
		helpers.assert_true(reset ~= first and reset.metrics_manifest ~= nil,
			"the page applies every reply as data: the reset reply must carry the rebuilt dashboard")
		helpers.assert_true(reset.cleared)
		helpers.assert_eq(reset.reset_id, 3, "the reply names the page's Reset (met-19)")
		helpers.assert_eq(Bridge.on_message("ready", state), reset, "the next opening never sees the old cache")
		Bridge._reset()
	end)

	helpers.it("(incomplete-history-partial) an incomplete read is shown but never kept", function()
		local Bridge, deferred = bridge_with_seams()
		local reads, incomplete = 0, true
		local keystats = require("tests.fakes.metrics_keystats").synchronous({
			get_dashboard_payload = function()
				reads = reads + 1
				return { metrics_manifest = {}, metrics_manifest_incomplete = incomplete or nil,
					_prefetch_data = { read = reads, incomplete = incomplete or nil } }
			end,
			clear_cache = function() return true end,
		})
		local state = { keystats = keystats }
		local partial = Bridge.on_message("ready", state)
		helpers.assert_true(partial._prefetch_data.incomplete == true and partial.metrics_manifest_incomplete == true,
			"the partial counts reach the page with their incomplete flags")
		local retried = Bridge.on_message("ready", state)
		helpers.assert_eq(reads, 2, "reopening after an incomplete read retries the whole read")
		helpers.assert_true(retried ~= partial, "an incomplete payload was kept as the cached answer")
		helpers.assert_eq(#deferred, 0, "nothing cached means no cached answer to refresh")
		incomplete = false
		local complete = Bridge.on_message("ready", state)
		helpers.assert_eq(complete._prefetch_data.incomplete, nil)
		helpers.assert_true(Bridge.on_message("ready", state) == complete, "a complete read is cached again")
		helpers.assert_eq(reads, 3)
		Bridge._reset()
	end)

	helpers.it("the event loop runs a deferred callback only once it is due", function()
		local EventLoop = helpers.load_module("core.events.loop")
		local ran = 0
		helpers.assert_true(EventLoop.defer(function() ran = ran + 1 end, 0))
		helpers.assert_true(EventLoop.defer(function() ran = ran + 10 end, 60000))
		EventLoop._run_idle_tick()
		helpers.assert_eq(ran, 1, "a due callback runs on the next tick, a future one waits")
		EventLoop._run_idle_tick()
		helpers.assert_eq(ran, 1, "and a callback runs once")
		helpers.assert_true(not EventLoop.defer("nope"), "a non-function is refused")
	end)

end)

helpers.describe("metrics apps bridge: every reply is dashboard data", function()
	helpers.it("reports a refused metrics export without claiming success", function()
		local Bridge = helpers.load_module("metrics.ui.metrics_apps.bridge")
		local state = { keystats = require("tests.fakes.metrics_keystats").synchronous({
			get_dashboard_payload = function() return { metrics_manifest = {} } end,
			export_json = function() return nil, "invalid UTF-8" end,
		}) }
		local reply = Bridge.on_message({ action = "export" }, state)
		helpers.assert_eq(reply.exported, false)
		helpers.assert_eq(reply.json, nil)
		helpers.assert_true(reply.metrics_manifest ~= nil)
	end)

	helpers.it("answers a category edit and the picker with the manifest", function()
		local Bridge = helpers.load_module("metrics.ui.metrics_apps.bridge")
		Bridge._category_prompt = function(_, _, initial) return initial end
		-- An edit answers the page once its dialogs are answered, by a delivery.
		local delivered = nil
		Bridge._push = function(reply) delivered = reply; return true end
		local state = { keystats = require("tests.fakes.metrics_keystats").synchronous({
			get_dashboard_payload = function() return { metrics_manifest = { ["2026-09-24"] = {} } } end,
			capture_app_category_edit = function() return {} end,
			set_app_category = function() return true end,
		}) }
		-- The page applies each reply as the dashboard; one without the manifest
		-- emptied it until the next poll.
		for _, message in ipairs({
			{ action = "edit", app = "firefox", cat = "web" },
			{ action = "pick" },
		}) do
			local reply = Bridge.on_message(message, state) or delivered
			helpers.assert_true(type(reply) == "table" and reply.metrics_manifest ~= nil,
				message.action .. " must answer with the manifest")
		end
		helpers.assert_true(delivered.saved)
		helpers.assert_eq(Bridge.on_message({ action = "pick" }, state).supported, false)
		Bridge._reset()
	end)

end)
