--- tests/support/changelog_fixture.lua

--- ==============================================================================
--- MODULE: Changelog Controller Test Fixture
--- DESCRIPTION:
--- Isolates real controller callbacks with observable native and HTTP boundaries.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The real shared updater defaults: release sources are part of the contract.
local FIXTURE_DIR = (debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)[/\\]") or ".")
local SHARED_DEFAULTS = FIXTURE_DIR .. "/../../../_shared/updater/data/defaults.json"
-- The real update-channel registry: the channel ids the window accepts.
local SHARED_CHANNELS = FIXTURE_DIR .. "/../../../_shared/updater/data/channels.json"
local SHARED_NETWORK_POLICY = FIXTURE_DIR .. "/../../../_shared/core/network/data/managed_network.json"
local SHARED_HEADER_POLICY = FIXTURE_DIR .. "/../../../_shared/core/network/data/http/header_policy.json"

--- The repository identity of the shared defaults, the updater's own source.
local function read_shared_github()
	local handle = assert(io.open(SHARED_DEFAULTS, "r"))
	local raw = handle:read("*a")
	handle:close()
	return assert(require("core.text.engine.json").decode(raw)).github
end

local function with_changelog(callback)
	local shared_github = read_shared_github()
	local previous_hs = rawget(_G, "hs")
	local ok, err = xpcall(function()
		helpers.with_fresh_modules({
			"updater.ui.changelog",
			"core.ui.ui.builder",
			"core.fs.adapters.file_system",
			"core.fs.adapters.json_codec",
			"core.network.adapters.http_client",
			"core.network.adapters.managed_http_worker",
			"core.events.timer_scheduler",
			"core.timing.engine.deferred_work",
			"core.i18n.engine.i18n",
			"core.logger.engine.logger",
			"core.fs.engine.paths",
			"shortcuts.engine.script_control",
			"hs",
			"tests.stubs.hs",
		}, function()
			local state = {
				main_body = '[{"tag_name":"main-release","prerelease":false}]',
				dev_body = '[{"tag_name":"dev-release","prerelease":true}]',
				callbacks = {},
				urls_requested = {},
				worker_options = {},
				deadlines = {},
				bridges = {},
				urls = {},
				timers = {},
				creates = 0,
				delete_throws = false,
				deletes = 0,
				controllers = {},
				evaluations = {},
				javascript_callbacks = {},
				focuses = 0,
				close_during_show = false,
			}
			-- Literal native pause receipts at the actual production module port.
			-- Each read observes live controlled state; no blanket current-owner hook.
			state.paused, state.pause_transition = false, false
			state.script_control = {
				is_pause_transition_pending = function()
					if state.on_pause_transition_read then state.on_pause_transition_read() end
					return state.pause_transition
				end,
				is_paused = function()
					if state.on_pause_read then state.on_pause_read() end
					return state.paused
				end,
			}
			package.loaded["shortcuts.engine.script_control"] = state.script_control
			helpers.provide_timings()
			local hs_stub = require("tests.stubs.hs")
			hs_stub.__reset()
			-- The real HttpClient owns redirects, so the window never reaches the
			-- opaque auto-follow entry: asyncGet fails the case that uses it.
			hs_stub.http.asyncGet = function()
				error("the changelog must request through core.network.adapters.http_client, not hs.http.asyncGet")
			end
			hs_stub.http.doAsyncRequest = function(url, method, _, headers, on_response, _, explicit_redirect)
				state.callbacks[#state.callbacks + 1] = on_response
				state.urls_requested[#state.urls_requested + 1] = {
					url = url, headers = headers, method = method, auto_follow = explicit_redirect,
				}
			end
			hs_stub.json.decode = function(body)
				if body == state.dev_body then
					return {{tag_name = "dev-release", prerelease = true}}
				end
				if body == state.main_body then
					return {{tag_name = "main-release", prerelease = false}}
				end
				return nil
			end
			hs_stub.json.encode = function(releases)
				local first = releases[1]
				return first and ('[{"tag_name":"' .. first.tag_name .. '"}]') or "[]"
			end
			_G.hs = hs_stub
			package.loaded["hs"] = hs_stub
			-- The release fetch goes through the launcher's worker, as the manual
			-- check does (maintainer report 2026-12-18): its failed transfer carries
			-- a native receipt. A case answers callbacks[n](status, body, headers,
			-- receipt); a status of 0 or below is a failed transfer.
			package.loaded["core.network.adapters.managed_http_worker"] = {
				new = function(options)
					state.worker_options[#state.worker_options + 1] = options
					return {
						get = function(url, headers, on_result)
							state.urls_requested[#state.urls_requested + 1] = {
								url = url, headers = headers, method = "GET", transport = "managed_http_worker",
							}
							state.callbacks[#state.callbacks + 1] = function(status, body, response_headers, receipt)
								if status <= 0 then
									on_result({ ok = false, status = 0, headers = {}, error = tostring(body),
										failure_receipt = receipt })
								else
									on_result({ ok = status >= 200 and status <= 299, status = status, body = body,
										headers = response_headers or {} })
								end
							end
							return true
						end,
					}
				end,
			}

			local bridge_callback
			hs_stub.webview.usercontent.new = function()
				local bridge = {}
				state.controllers[#state.controllers + 1] = bridge
				function bridge:setCallback(fn)
					bridge_callback = fn
					self.callback = fn
					if fn then state.bridges[#state.bridges + 1] = fn end
					return self
				end
				return bridge
			end
			package.loaded["core.timing.engine.deferred_work"] = {
				after = function(seconds, callback, label)
					-- Request deadlines are observed separately so lifecycle timers
					-- keep their historical indexes.
					local target = label == "changelog.fetch_deadline" and state.deadlines or state.timers
					target[#target + 1] = { callback = callback, label = label, seconds = seconds }
					return true
				end,
			}
			package.loaded["core.i18n.engine.i18n"] = {
				get = function(key) return key end,
			}
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			-- The real adapter's symlink-safe inspection needs hs.fs; the fixture
			-- only has to hand the controller the shared defaults bytes.
			local function read_file(path)
				local handle = io.open(path, "rb")
				if not handle then return nil end
				local text = handle:read("*a")
				handle:close()
				return text
			end
			package.loaded["core.fs.adapters.file_system"] = {
				read = read_file,
				-- The native header policy reads its shared law through this bound.
				read_bounded = function(path, max_bytes)
					local text = read_file(path)
					if text == nil then return nil, "absent" end
					if #text > max_bytes then return nil, "too_large" end
					return text, "ok"
				end,
			}
			package.loaded["core.fs.engine.paths"] = {
				shared = function(relative)
					if relative == "updater/data/defaults.json" then return SHARED_DEFAULTS end
					if relative == "updater/data/channels.json" then return SHARED_CHANNELS end
					if relative == "core/network/data/managed_network.json" then return SHARED_NETWORK_POLICY end
					if relative == "core/network/data/http/header_policy.json" then return SHARED_HEADER_POLICY end
					return "/shared/" .. tostring(relative)
				end,
			}
			package.loaded["core.ui.ui.builder"] = {
				build_injected_html = function() return "<html><head></head></html>" end,
				force_focus = function()
					state.focuses = state.focuses + 1
					return true
				end,
				get_app_geometry = function() return {width = 800, height = 600} end,
				get_centered_frame = function(width, height)
					return {x = 0, y = 0, w = width, h = height}
				end,
				show_webview = function(options)
					state.creates = state.creates + 1
					local view = {options = options}
					function view:evaluateJavaScript(script, callback)
						state.evaluations[#state.evaluations + 1] = script
						state.view_evaluations = state.view_evaluations or {}
						state.view_evaluations[#state.view_evaluations + 1] = { view = self, code = script }
						state.javascript_callbacks[#state.javascript_callbacks + 1] = callback
						if state.on_evaluate then state.on_evaluate() end
						return self
					end
					function view:delete()
						state.deletes = state.deletes + 1
						if state.delete_throws then error("synthetic changelog delete refusal") end
						return self
					end
					state.view = view
					if type(options.on_webview_created) == "function"
						and options.on_webview_created(view) ~= true then return nil end
					if state.close_during_show then
						state.close_during_show = false
						options.on_close()
					end
					return view
				end,
				open_http_url = function(url)
					state.urls[#state.urls + 1] = url
					return true
				end,
			}

			local changelog = require("updater.ui.changelog")
			-- The install owners are not what these cases exercise: a packaged
			-- build with no backup, which installs nothing unless a case says so.
			changelog._deps = {
				updater = {
					GH_OWNER = shared_github.owner,
					GH_REPO = shared_github.repo,
					is_local_source = function() return false end,
					current_version = function() return "0.0.0-dev.140" end,
					system_version = function() return "11.7.10" end,
					system_refusal = function() return nil end,
				},
				backup = { owner = function() return { latest = function() return nil end } end },
				installer = { app_folder_updatable = function() return true end },
				coordinator = {},
			}
			callback(changelog, state, function(message)
				helpers.assert_type(bridge_callback, "function",
					"the real changelog bridge must be registered")
				bridge_callback({body = message})
			end)
		end)
	end, debug.traceback)
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

return { with_changelog = with_changelog }
