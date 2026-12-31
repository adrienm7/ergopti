--- tests/support/gestures/actions_fixture.lua

--- ==============================================================================
--- MODULE: Gesture Actions Fixture
--- DESCRIPTION:
--- Owns native doubles, direct injections and real transitive consumers across
--- construction, feature lifecycles and assertion failures.
--- ==============================================================================

local helpers = require("tests.helpers")
local M = {}
local OWNERS = {
	"core.lifecycle.engine.compat.utf8",
	-- The real logger and timer scheduler describe failures through this pure owner.
	"diagnostics.engine.reports.error_description",
	-- The real logger's shared core and the phase counters it records into.
	"core.logger.engine",
	"metrics.engine.perf.phase_stats",
	-- The phase counters' bookkeeping, shared with the Linux driver.
	"metrics.engine.perf.phase_stats_core",
	-- The real paths, logger and configuration owners split paths through this pure owner,
	-- and the timer scheduler admits delays through the number policy.
	"core.fs.engine.native_path",
	"core.text.engine.number_policy",
	-- The real notifications owner focuses the clicked application through this adapter.
	"platform.focus.running_application",
	"settings.engine.program_parameter", "shortcuts.engine.actions.user_action_parameter",
	"shortcuts.engine.actions.assignable",
	-- The chord and sticky labels name their keys through the key name table,
	-- which loads with its data.
	"shortcuts.engine.actions.sticky_label", "platform.input.keycodes.key_names", "platform._generated.key_names_data",
	"_generated.action_catalogue",
	-- The generated catalogue filters the shared data through this owner.
	"shortcuts.engine.actions.catalogue",
	"shortcuts.engine.actions.catalogue_data",
	-- The shared script chords' paused actions, read by the control-plane
	-- admission of a script chord's action.
	"keyboard.engine.layers.script_chord_catalogue",
	"keyboard.engine.layers.script_chords",
	"apps.engine.parameter",
	"shortcuts.engine.brightness_actions",
	"shortcuts.engine.brightness_actions_data",
	"settings.engine.publication.binding_identity",
	-- Shared binding admission captures this real ordered-pair dependency.
	"tap_hold.engine.key_combinations",
	"settings.engine.publication.binding_publication",
	"settings.engine.publication.keyboard_publication",
	-- infra.notifications names the launcher bundle id through this shared table.
	"core.text._generated.identifiers",
	"_generated.gesture_emit_actions",
	"core.fs.adapters.file_system",
	"clipboard.adapters.clipboard",
	"platform.input.hotkey_registrar",
	"core.fs.adapters.json_codec",
	"platform.input.key_state",
	"platform.input.synthetic_input",
	"core.events.timer_scheduler",
	"keyboard.engine.desktop_navigation",
	"settings.engine.paths",
	"core.i18n.engine.i18n",
	"core.logger.engine.logger",
	"menu.engine.manifest_reader",
	"core.ui.engine.notifications",
	"core.fs.engine.paths",
	"core.lifecycle.engine.startup_transaction",
	"core.lifecycle.engine.shutdown.termination_coordinator",
	"core.text.engine.utils",
	"core.timing.engine.timings",
	-- The driver bindings of the manifest reader and the timings registry build on these.
	"menu.engine.manifest_reader_core",
	"core.timing.engine.timings_core",
	"core.text.engine.toml.reader",
	"core.text.engine.json",
	"ai.engine.settings.profile_selector",
	"ai.engine.tables_data",
	"ai.engine.prediction.prompt_action",
	"ai.engine.prediction.tone",
	"ai.engine.prediction.translate",
	"ai.engine.prediction.vision",
	-- The shared vision request reads the API dialects from this pure owner.
	"ai.engine.api.remote_formats",
	"gestures.engine",
	"gestures.engine.actions",
	"gestures.adapters.native_app_switcher_action",
	"gestures.adapters.native_app_switcher",
	"keyboard.adapters.system_switcher_input",
	"keyboard.adapters.system_switcher_sampler",
	"keyboard.adapters.system_switcher_runtime",

	"gestures.engine.actions_aux_owner",
	"core.logger.engine.shim",
	"shortcuts.engine.actions.pointer_actions",
	"shortcuts.engine.actions.window_zones",
	"shortcuts.engine.workflows.step_value",
	"gestures.engine.actions_click",
	"gestures.adapters.focused_window",
	"gestures.engine.pointer_actions",
	"gestures.adapters.search_timers",
	"gestures.engine.session_actions",
	"gestures.engine.system_actions",
	"gestures.engine.window_actions",
	"gestures.engine.conflicts",
	"gestures.engine.engine",
	"gestures.engine.frame_evidence",
	"gestures.engine.sticky_modifiers",
	-- The engine bounds incremental tab steps through the sensitivity owner.
	"gestures.engine.sensitivity",
	-- The sensitivity owner checks a step against the shared value schema.
	"settings.engine.value_check",
	"settings._generated.value_schema_data",
	"shortcuts.engine",
	"shortcuts.engine.actions.apps",
	"shortcuts.engine.actions.screenshot_save",
	"shortcuts.engine.actions.system_mouse",
	"shortcuts.engine.actions.system_pixel",
	"shortcuts.engine.actions.text",
	"shortcuts.engine.bindings",
	"shortcuts.engine.keyboard_shortcuts",
	-- The Shortcuts entry loads the layer wheel's own lifecycle owner at require time.
	"shortcuts.engine.layer_wheel",
	"shortcuts.engine.script_control",
	"shortcuts.engine.timed_pause",
	"shortcuts.engine.timed_pause_owner",
	"platform.input.send_input",
	"core.text.engine.utils_core",
	-- text_utils builds its case tables from this generated data at require time.
	"core.text._generated.unicode_case_data",
	"core.text.engine.toml_codec.basic_string",
	"core.text.engine.toml_codec.bom",
	"core.text.engine.toml_codec.damaged_line",
	"core.text.engine.toml_codec.key_path",
	"core.text.engine.toml_codec.reader",
	"core.text.engine.toml_codec.record_scanner",
	-- The record scanner memoizes one text's scans through this owner.
	"core.text.engine.toml_codec.source_memo",
	-- The real TOML reader opens its source through this shared owner.
	"core.text.engine.toml_codec.source_open",
	-- The shared ordered-pair policy copies tables through this owner.
	"core.text.engine.table_util",
	"keyboard.engine.wrap_pair",
}

local function fresh_actions(options)
	local controls = options or {}
	for _, name in ipairs({
		"gestures.engine.actions",
	"gestures.adapters.native_app_switcher_action",
	"gestures.adapters.native_app_switcher",
	"keyboard.adapters.system_switcher_input",
	"keyboard.adapters.system_switcher_sampler",
	"keyboard.adapters.system_switcher_runtime",

		"core.ui.engine.notifications",
		"core.events.timer_scheduler",
		"gestures.engine.actions_aux_owner",
		"gestures.engine.actions_click",
		"gestures.adapters.focused_window",
		"gestures.engine.pointer_actions",
		"gestures.adapters.search_timers",
		"gestures.engine.session_actions",
		"gestures.engine.system_actions",
		"gestures.engine.window_actions",
		"gestures.engine.sticky_modifiers",
		"shortcuts.engine.actions.screenshot_save",
		"shortcuts.engine.actions.text",
		"shortcuts.engine.actions.system_mouse",
		"shortcuts.engine.actions.apps",
		"shortcuts.engine.actions.system_pixel",
		"core.fs.adapters.file_system",
		"clipboard.adapters.clipboard",
		"platform.input.key_state",
		"platform.input.synthetic_input",
		"core.lifecycle.engine.shutdown.termination_coordinator",
		"core.logger.engine.logger",
		"core.fs.engine.paths",
		"settings.engine.paths",
		"core.timing.engine.timings",
		"core.i18n.engine.i18n",
	}) do package.loaded[name] = nil end

	local calls = {
		after = {},
		open = {},
		applescript = {},
		capture = {},
		save = {},
		pause = 0,
		resume = 0,
		commit = 0,
		rollback = 0,
		reload = 0,
		keys = {},
		mouse_posts = {},
		mouse_post_attempts = {},
		system_key_posts = {},
		window_actions = {},
		opened_urls = {},
		screenshot_pause = {},
		screenshot_resume = {},
		action_parents = {},
		text_actions = {},
		mouse_actions = {},
		apps_actions = {},
		pixel_actions = {},
		apps_lifecycle = {},
		pixel_lifecycle = {},
		text_lifecycle = {},
		mouse_lifecycle = {},
		text_queries = {},
		mouse_queries = {},
		aux_queries = {},
		screenshot_queries = {},
		click_force_parents = {},
		click_release_parents = {},
		sticky_clear_parents = {},
		reentrant_results = {},
		search_cleanup_results = {},
		clipboard_restore_calls = 0,
		lookup_cleanup_results = {},
		errors = {},
		typed = {},
	}
	calls.controls = controls
	local clipboard_data = { ["public.utf8-plain-text"] = "original" }
	local clipboard_count = 0
	local function clone_clipboard(data)
		local copy = {}
		for key, value in pairs(data or {}) do copy[key] = value end
		return copy
	end
	local screenshot_claims = {}
	local text_paused = {}
	local mouse_paused = {}
	local aux_paused = { gestures = controls.aux_paused == true }
	local next_token = 0
	local function controlled_result(mode, message)
		if mode == "false" then return false end
		if mode == "nil" then return nil end
		if mode == "throw" then error(message) end
		return true
	end
	controls.resume_entered = {}
	local function controlled_query(owner, edge, actual)
		local mode = controls[owner .. "_" .. edge .. "_query_mode"]
		if controls.query_fault_phase == "resume"
			and controls.resume_entered[owner] ~= true then
			mode = nil
		end
		if mode == "nil" then return nil end
		if mode == "throw" then
			error(owner .. " " .. edge .. " query exploded")
		end
		if mode == "false" then return false end
		if mode == "true" then return true end
		return actual
	end
	local actions
	local function reenter_during_resume(kind, parent)
		if controls.reenter_during_resume ~= kind then return end
		local binding = parent == "shortcut_bindings"
			and "keyboard__primary_1" or "tap_3"
		calls.reentrant_results[#calls.reentrant_results + 1] =
			actions.execute_single("open_config", binding)
	end
	local function prepare_after(delay, label, callback, parent)
		parent = parent or "gestures"
		local accepted = controlled_result(
			controls.prepare_mode, "auxiliary timer acquisition exploded")
		if accepted ~= true then return accepted, nil end
		if aux_paused[parent] == true then return false, nil end
		next_token = next_token + 1
		local token = { id = next_token, callback = callback, active = true }
		token.parent = parent
		calls.after[#calls.after + 1] = {
			delay = delay,
			label = label,
			callback = callback,
			token = token,
			parent = parent,
		}
		return true, token
	end
	package.loaded["gestures.engine.actions_aux_owner"] = {
		after = function(delay, label, callback, parent)
			local prepared, token = prepare_after(delay, label, callback, parent)
			if prepared ~= true then return prepared end
			calls.commit = calls.commit + 1
			token.committed = true
			return true, token
		end,
		prepare_after = prepare_after,
		commit_after = function(token)
			calls.commit = calls.commit + 1
			local accepted = controlled_result(
				controls.commit_mode, "auxiliary timer commit exploded")
			if accepted ~= true then return accepted end
			if type(token) ~= "table" or token.active ~= true
				or aux_paused[token.parent or "gestures"] == true then return false end
			token.committed = true
			return true
		end,
		rollback_after = function(token)
			calls.rollback = calls.rollback + 1
			local accepted = controlled_result(
				controls.rollback_mode, "auxiliary timer rollback exploded")
			if accepted == true and type(token) == "table" then token.active = false end
			return accepted
		end,
		open = function(target, label, _, parent)
			calls.open[#calls.open + 1] = {
				target = target, label = label, parent = parent,
			}
			return true
		end,
		applescript = function(script, label, _, parent)
			calls.applescript[#calls.applescript + 1] = {
				script = script, label = label, parent = parent,
			}
			return true
		end,
		pause = function(parent)
			calls.pause = calls.pause + 1
			calls.action_parents[#calls.action_parents + 1] = parent
			local pause_mode = controls.aux_pause_mode
			if controls.rollback_pause_armed == true
				and controls.rollback_pause_kind == "auxiliary" then
				pause_mode = controls.rollback_pause_mode
			end
			local accepted = controlled_result(pause_mode, "auxiliary pause exploded")
			if accepted == true then
				local scope_id = parent or "gestures"
				aux_paused[scope_id] = true
				for _, entry in ipairs(calls.after) do
					if entry.token.parent == scope_id then entry.token.active = false end
				end
			end
			return accepted
		end,
		resume = function(parent)
			calls.resume = calls.resume + 1
			calls.action_parents[#calls.action_parents + 1] = parent
			controls.resume_entered.aux = true
			if controls.rollback_pause_kind == "auxiliary" then
				controls.rollback_pause_armed = true
			end
			local accepted = controlled_result(controls.aux_resume_mode, "auxiliary resume exploded")
			if accepted == true then aux_paused[parent or "gestures"] = false end
			return accepted
		end,
		is_paused = function(parent)
			calls.aux_queries[#calls.aux_queries + 1] = {
				edge = "paused", parent = parent,
			}
			if controls.aux_pause_on_query == #calls.aux_queries then
				aux_paused[parent or "gestures"] = true
			end
			return controlled_query("aux", "paused",
				aux_paused[parent or "gestures"] == true)
		end,
		has_pending = function(parent)
			calls.aux_queries[#calls.aux_queries + 1] = {
				edge = "pending", parent = parent,
			}
			return controlled_query("aux", "pending", false)
		end,
	}
	package.loaded["shortcuts.engine.actions.screenshot_save"] = {
		capture = function(flags, parent)
			parent = parent or "shortcut_bindings"
			if screenshot_claims[parent] == true then return false end
			calls.capture[#calls.capture + 1] = flags
			calls.action_parents[#calls.action_parents + 1] = parent
			return true
		end,
		save = function(flags, prefix, parent)
			parent = parent or "shortcut_bindings"
			if screenshot_claims[parent] == true then return false end
			calls.save[#calls.save + 1] = { flags = flags, prefix = prefix, parent = parent }
			return true
		end,
		pause_screenshot_actions = function(parent)
			parent = parent or "shortcut_bindings"
			calls.screenshot_pause[#calls.screenshot_pause + 1] = parent
			local accepted = true
			if controls.rollback_pause_armed == true
				and controls.rollback_pause_kind == "screenshot" then
				accepted = controlled_result(controls.rollback_pause_mode,
					"screenshot rollback pause exploded")
			end
			if accepted == true then screenshot_claims[parent] = true end
			return accepted
		end,
		resume_screenshot_actions = function(parent)
			parent = parent or "shortcut_bindings"
			calls.screenshot_resume[#calls.screenshot_resume + 1] = parent
			controls.resume_entered.screenshot = true
			reenter_during_resume("screenshot", parent)
			if controls.rollback_pause_kind == "screenshot" then
				controls.rollback_pause_armed = true
			end
			local accepted = controlled_result(
				controls.screenshot_resume_mode, "screenshot resume exploded")
			if controls.screenshot_resume_mutates == true or accepted == true then
				screenshot_claims[parent] = nil
			end
			if controls.pause_during_screenshot_resume == true then
				aux_paused[parent or "gestures"] = true
			end
			return accepted
		end,
		has_screenshot_pause_claim = function(parent)
			calls.screenshot_queries[#calls.screenshot_queries + 1] = {
				edge = "paused", parent = parent,
			}
			return controlled_query("screenshot", "paused",
				screenshot_claims[parent] == true)
		end,
		has_pending_screenshot_action = function(parent)
			calls.screenshot_queries[#calls.screenshot_queries + 1] = {
				edge = "pending", parent = parent,
			}
			return controlled_query("screenshot", "pending", false)
		end,
	}
	local function scoped_child(paused, kind)
		local lifecycle_calls = calls[kind .. "_lifecycle"]
		local query_calls = calls[kind .. "_queries"]
		local function lifecycle(edge, parent)
			lifecycle_calls[#lifecycle_calls + 1] = { edge = edge, parent = parent }
		end
		local function query(edge, parent)
			query_calls[#query_calls + 1] = { edge = edge, parent = parent }
		end
		local child = {
			pause_text_actions = function(parent)
				lifecycle("pause", parent)
				local accepted = true
				if controls.rollback_pause_armed == true
					and controls.rollback_pause_kind == kind then
					accepted = controlled_result(controls.rollback_pause_mode,
						kind .. " rollback pause exploded")
				end
				if accepted == true then paused[parent] = true end
				return accepted
			end,
			resume_text_actions = function(parent)
				lifecycle("resume", parent)
				controls.resume_entered[kind] = true
				reenter_during_resume(kind, parent)
				if controls.rollback_pause_kind == kind then
					controls.rollback_pause_armed = true
				end
				local accepted = controlled_result(
					controls[kind .. "_resume_mode"], kind .. " resume exploded")
				if controls[kind .. "_resume_mutates"] == true or accepted == true then
					paused[parent] = false
				end
				return accepted
			end,
			is_text_actions_paused = function(parent)
				query("paused", parent)
				return controlled_query(kind, "paused", paused[parent] == true)
			end,
			has_pending_text_action = function(parent)
				query("pending", parent)
				return controlled_query(kind, "pending", false)
			end,
			pause_mouse_actions = function(parent)
				lifecycle("pause", parent)
				local accepted = true
				if controls.rollback_pause_armed == true
					and controls.rollback_pause_kind == kind then
					accepted = controlled_result(controls.rollback_pause_mode,
						kind .. " rollback pause exploded")
				end
				if accepted == true then paused[parent] = true end
				return accepted
			end,
			resume_mouse_actions = function(parent)
				lifecycle("resume", parent)
				controls.resume_entered[kind] = true
				reenter_during_resume(kind, parent)
				if controls.rollback_pause_kind == kind then
					controls.rollback_pause_armed = true
				end
				local accepted = controlled_result(
					controls[kind .. "_resume_mode"], kind .. " resume exploded")
				if controls[kind .. "_resume_mutates"] == true or accepted == true then
					paused[parent] = false
				end
				return accepted
			end,
			is_mouse_actions_paused = function(parent)
				query("paused", parent)
				return controlled_query(kind, "paused", paused[parent] == true)
			end,
			has_pending_mouse_action = function(parent)
				query("pending", parent)
				return controlled_query(kind, "pending", false)
			end,
		}
		if kind == "text" then
			-- Every text-layer function a gesture action delegates to records its
			-- name and the parent it ran under.
			for _, name in ipairs({ "select_line", "select_word", "paste_as_plain_text",
				"toggle_uppercase", "toggle_titlecase", "selection_uppercase",
				"selection_lowercase", "selection_titlecase", "surround_with_parens" }) do
				child[name] = function(parent)
					parent = parent or "shortcut_bindings"
					if paused[parent] == true then return false end
					calls.text_actions[#calls.text_actions + 1] = {
						name = name, parent = parent,
					}
					return true
				end
			end
			child.wrap_pair_list = function()
				return { { left = "(", right = ")" }, { left = "« ", right = " »" } }
			end
			child.wrap_copied_selection = function(left, right, parent)
				parent = parent or "shortcut_bindings"
				if paused[parent] == true then return false end
				calls.text_actions[#calls.text_actions + 1] = {
					name = "wrap_copied_selection", left = left, right = right, parent = parent,
				}
				return true
			end
		else
			child.teleport_mouse = function(parent)
				parent = parent or "shortcut_bindings"
				if paused[parent] == true then return false end
				calls.mouse_actions[#calls.mouse_actions + 1] = {
					name = "teleport_mouse", parent = parent,
				}
				return true
			end
			for _, name in ipairs({ "open_emoji_picker", "toggle_display_mirror" }) do
				child[name] = function(parent)
					parent = parent or "shortcut_bindings"
					if paused[parent] == true then return false end
					calls.mouse_actions[#calls.mouse_actions + 1] = {
						name = name, parent = parent,
					}
					return true
				end
			end
			child.lock_screen = function(parent)
				parent = parent or "shortcut_bindings"
				if paused[parent] == true then return false end
				calls.mouse_actions[#calls.mouse_actions + 1] = {
					name = "lock_screen", parent = parent,
				}
				return true
			end
			child.spotlight_mouse = function(_, parent)
				parent = parent or "shortcut_bindings"
				if paused[parent] == true then return false end
				calls.mouse_actions[#calls.mouse_actions + 1] = {
					name = "spotlight_mouse", parent = parent,
				}
				return true
			end
		end
		return child
	end
	package.loaded["shortcuts.engine.actions.text"] = scoped_child(text_paused, "text")
	package.loaded["shortcuts.engine.actions.system_mouse"] = scoped_child(mouse_paused, "mouse")
	--- A parent-scoped owner of the shortcut layer: its lifecycle edges and the
	--- functions a gesture action delegates to, each recording its parent.
	local function scoped_owner(kind, actions_list)
		local paused = {}
		local lifecycle_calls = calls[kind .. "_lifecycle"]
		local owner = {}
		owner["pause_" .. kind .. "_actions"] = function(parent)
			lifecycle_calls[#lifecycle_calls + 1] = { edge = "pause", parent = parent }
			paused[parent] = true
			return true
		end
		owner["resume_" .. kind .. "_actions"] = function(parent)
			lifecycle_calls[#lifecycle_calls + 1] = { edge = "resume", parent = parent }
			paused[parent] = false
			return true
		end
		owner["is_" .. kind .. "_actions_paused"] = function(parent) return paused[parent] == true end
		owner["has_pending_" .. kind .. "_action"] = function() return false end
		for _, name in ipairs(actions_list) do
			owner[name] = function(parent)
				parent = parent or "shortcut_bindings"
				if paused[parent] == true then return false end
				local recorded = calls[kind .. "_actions"]
				recorded[#recorded + 1] = { name = name, parent = parent }
				return true
			end
		end
		return owner
	end
	package.loaded["shortcuts.engine.actions.apps"] = scoped_owner("apps",
		{ "open_downloads", "open_finder", "open_settings", "copy_or_open_path" })
	package.loaded["shortcuts.engine.actions.system_pixel"] = scoped_owner("pixel",
		{ "copy_pixel_color" })
	package.loaded["gestures.engine.actions_click"] = setmetatable({
		force_cleanup = function(parent)
			calls.click_force_parents[#calls.click_force_parents + 1] = parent
			return true
		end,
		release_held_for_tap = function(_, parent)
			calls.click_release_parents[#calls.click_release_parents + 1] = parent
			if controls.axis_during_release == true then
				controls.axis_during_release = false
				calls.nested_axis_result = actions.execute_axis("lines", true)
			end
			local accepted = controlled_result(
				controls.release_mode, "held-click release exploded")
			if controls.pause_on_release == true then aux_paused.gestures = true end
			return accepted
		end,
	}, { __index = function() return function() return true end end })
	package.loaded["gestures.engine.sticky_modifiers"] = setmetatable({
		clear = function(parent)
			calls.sticky_clear_parents[#calls.sticky_clear_parents + 1] = parent
			return true
		end,
	}, { __index = function() return function() return true end end })
	package.loaded["core.fs.adapters.file_system"] = {
		-- Only the send-input vocabulary is real: the send_* actions cannot parse
		-- a value without it, and every other shared file stays missing.
		read = function(path)
			if type(path) ~= "string" or not path:find("shortcuts/data/actions/send_keys.json", 1, true) then
				return nil
			end
			local handle = assert(io.open(helpers.shared("shortcuts/data/actions/send_keys.json"), "r"))
			local body = handle:read("*a")
			handle:close()
			return body
		end,
		read_file = function() return nil end,
	}
	package.loaded["platform.input.key_state"] = setmetatable({}, {
		__index = function() return function() return false end end,
	})
	local function finish_transaction(tx, status)
		if tx.completed or tx.completing then return end
		tx.completing = true
		if tx.batch then
			for _, callback in ipairs(tx.dispatched) do callback(tx, tx.batch, "dispatched") end
		end
		tx.completed, tx.status = true, tx.cancelled and "cancelled" or status
		for _, callback in ipairs(tx.complete) do callback(tx, tx.status) end
	end
	package.loaded["platform.input.synthetic_input"] = setmetatable({
		begin = function(owner, effect, publication)
			return { owner = owner, effect = effect, publication = publication, complete = {}, dispatched = {} }
		end,
		on_complete = function(tx, callback)
			if tx.completed then callback(tx, tx.status)
			else tx.complete[#tx.complete + 1] = callback end
		end,
		on_dispatched = function(tx, callback) tx.dispatched[#tx.dispatched + 1] = callback end,
		seal = function(tx)
			if tx.sealed then return false end
			tx.sealed = true
			finish_transaction(tx, "complete")
			return true
		end,
		cancel = function(tx)
			if tx.cancelled or tx.completed then return false end
			tx.cancelled, tx.sealed = true, true
			if not tx.emitting then finish_transaction(tx, "cancelled") end
			return true
		end,
		prepare_mouse_event = function(_, event_type, position)
			local event = _G.hs.eventtap.event.newMouseEvent(event_type, position)
			if event == nil or event == false then return nil, "constructor refused" end
			return { event = event, active = true, attempted = false }
		end,
		prepare_mouse_cleanup_event = function(_, event_type, position)
			local event = _G.hs.eventtap.event.newMouseEvent(event_type, position)
			if event == nil or event == false then return nil, "constructor refused" end
			return { event = event, active = true, attempted = false }
		end,
		post_mouse_event = function(owner)
			if type(owner) ~= "table" or owner.active ~= true then return false end
			owner.attempted = true
			local result = owner.event:post()
			if result == nil or result == false then return false end
			owner.active = false
			return true
		end,
		discard_mouse_event = function(owner)
			if type(owner) ~= "table" or owner.active ~= true or owner.attempted == true then
				return false
			end
			owner.active = false
			return true
		end,
		prepare_mouse_handoff = function(owners)
			local events = {}
			for index, owner in ipairs(owners) do
				if type(owner) ~= "table" or owner.active ~= true
					or owner.attempted == true then return nil, "unavailable" end
				events[index] = owner.event
			end
			return { owners = owners, events = events }
		end,
		commit_mouse_handoff = function(handoff)
			for _, owner in ipairs(handoff.owners) do owner.active = false end
			return handoff.events
		end,
		emit_key_strokes = function(value)
			calls.typed[#calls.typed + 1] = value
			return true
		end,
		emit_key_stroke = function(mods, key, _, tx)
			if tx then tx.emitting = true end
			local ok, result = pcall(function()
				if controls.search_reenter == "emit" and key == "c" then
					controls.search_reenter = nil
					calls.search_cleanup_results[#calls.search_cleanup_results + 1] =
						actions.force_cleanup(controls.search_parent or "gestures")
				end
				local accepted = controlled_result(
					controls.key_post_mode, "synthetic key post exploded")
				if accepted == true then
					if key == "c" then
						-- Model the native copy mutation after the re-entrant lifecycle
						-- callback returns, which is the hostile ordering production must own.
						clipboard_data = {
							["public.utf8-plain-text"] = "selected words",
						}
						clipboard_count = clipboard_count + 1
					end
					calls.keys[#calls.keys + 1] = { mods = mods, key = key }
					if tx then tx.batch = { mods = mods, key = key } end
				end
				if controls.pause_on_key == true then aux_paused.gestures = true end
				return accepted
			end)
			if tx then
				tx.emitting = false
				if tx.cancelled then finish_transaction(tx, "cancelled") end
			end
			if not ok then error(result, 0) end
			return result
		end,
	}, { __index = function() return function() return true end end })
	package.loaded["core.lifecycle.engine.shutdown.termination_coordinator"] = { request_exit = function() return true end }
	package.loaded["core.fs.engine.paths"] = { shared = function(rel) return "Z:/missing/" .. tostring(rel) end }
	-- The user's files the open_* actions name live in the configuration folder,
	-- never in hs.configdir (the script folder, the bundle once installed).
	local config_files = {
		ConfigTomlPath = "config.toml",
		PersonalInfoTomlPath = "personal_info.toml",
		PersonalShortcutsLuaPath = "personal_shortcuts.lua",
		PersonalTomlPath = "hotstrings/personal_hotstrings.toml",
	}
	package.loaded["settings.engine.paths"] = {
		get = function(key) return config_files[key] and ("/fixture/config/" .. config_files[key]) or nil end,
	}
	package.loaded["core.timing.engine.timings"] = { sec = function() return 0.2 end }
	local logger = helpers.make_logger_stub()
	logger.error = function(module_name, message, ...)
		local ok, rendered = pcall(string.format, message, ...)
		calls.errors[#calls.errors + 1] = {
			module_name = module_name,
			message = ok and rendered or tostring(message),
		}
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }

	local event_types = { rightMouseDown = 1, rightMouseUp = 2 }
	local focused_window = {
		moveToUnit = function(_, unit)
			calls.window_actions[#calls.window_actions + 1] = { name = "move", unit = unit }
			return controlled_result(controls.window_action_mode, "window move exploded")
		end,
		maximize = function()
			calls.window_actions[#calls.window_actions + 1] = { name = "maximize" }
			return controlled_result(controls.window_action_mode, "window maximize exploded")
		end,
	}
	actions = helpers.load_with_stubs("gestures.engine.actions", {
		configdir = "/tmp/ergopti",
		reload = function() calls.reload = calls.reload + 1; return true end,
		mouse = {
			absolutePosition = function()
				local accepted = controlled_result(
					controls.mouse_read_mode, "mouse position read exploded")
				if accepted ~= true then return accepted end
				if controls.pause_on_mouse_read == true then aux_paused.gestures = true end
				return { x = 1, y = 2 }
			end,
		},
		eventtap = {
			event = {
				types = event_types,
				newSystemKeyEvent = function(key, is_down)
					return {
						post = function()
							calls.system_key_posts[#calls.system_key_posts + 1] = {
								key = key, is_down = is_down,
							}
							return controlled_result(
								controls.system_key_post_mode, "system key post exploded")
						end,
					}
				end,
				newMouseEvent = function(event_type)
					local construct_mode = event_type == event_types.rightMouseDown
						and controls.down_construct_mode or controls.up_construct_mode
					local accepted = controlled_result(
						construct_mode, "mouse event construction exploded")
					if accepted ~= true then return accepted end
					local event = { event_type = event_type }
					function event:post()
						calls.mouse_post_attempts[#calls.mouse_post_attempts + 1] = self
						local post_mode
						if self.event_type == event_types.rightMouseDown then
							post_mode = controls.down_post_mode
						else
							post_mode = controls.up_post_mode
						end
						local posted = controlled_result(post_mode, "mouse event post exploded")
						if posted == true then
							calls.mouse_posts[#calls.mouse_posts + 1] = self.event_type
						end
						if controls.pause_on_post == self.event_type then
							controls.pause_on_post = nil
							calls.lookup_cleanup_results[#calls.lookup_cleanup_results + 1] =
								actions.force_cleanup(controls.pause_parent or "gestures")
						end
						return posted == true and self or posted
					end
					return event
				end,
			},
		},
		layout = {
			left50 = "left50",
			right50 = "right50",
		},
		window = {
			focusedWindow = function() return focused_window end,
		},
		pasteboard = {
			changeCount = function() return clipboard_count end,
			allContentTypes = function() return { {} } end,
			readAllData = function()
				return clone_clipboard(clipboard_data)
			end,
			clearContents = function()
				if controls.search_reenter == "clear" then
					controls.search_reenter = nil
					calls.search_cleanup_results[#calls.search_cleanup_results + 1] =
						actions.force_cleanup(controls.search_parent or "gestures")
				end
				-- The native mutation occurs after the re-entrant cleanup returns.
				clipboard_data = {}
				clipboard_count = clipboard_count + 1
				return true
			end,
			getContents = function()
				return clipboard_data["public.utf8-plain-text"]
			end,
			writeAllData = function(data)
				calls.clipboard_restore_calls = calls.clipboard_restore_calls + 1
				if controls.search_reenter == "restore" then
					controls.search_reenter = nil
					calls.search_cleanup_results[#calls.search_cleanup_results + 1] =
						actions.force_cleanup(controls.search_parent or "gestures")
				end
				local accepted = controlled_result(
					controls.search_restore_mode, "clipboard restore exploded")
				if accepted == true then
					clipboard_data = clone_clipboard(data)
					clipboard_count = clipboard_count + 1
				end
				return accepted
			end,
		},
		urlevent = {
			openURL = function(url)
				calls.opened_urls[#calls.opened_urls + 1] = url
				return true
			end,
		},
	})
	calls.hs = _G.hs
	local clock_ns = 0
	local native_after = calls.hs.timer.doAfter
	calls.hs.timer.absoluteTime = function() return clock_ns end
	calls.hs.timer.doAfter = function(delay, callback)
		local timer = native_after(delay, callback)
		local deadline, fire = clock_ns + math.ceil(delay * 1e9), timer.fire
		function timer:fire()
			clock_ns = math.max(clock_ns, deadline)
			return fire(self)
		end
		return timer
	end
	if controls.search_reenter == "timer" then
		local original_do_after = calls.hs.timer.doAfter
		calls.hs.timer.doAfter = function(delay, callback)
			controls.search_reenter = nil
			calls.search_cleanup_results[#calls.search_cleanup_results + 1] =
				actions.force_cleanup(controls.search_parent or "gestures")
			return original_do_after(delay, callback)
		end
	end
	calls.aux_is_paused = function(parent)
		return aux_paused[parent or "gestures"] == true
	end
	calls.text_is_paused = function(parent) return text_paused[parent] == true end
	calls.mouse_is_paused = function(parent) return mouse_paused[parent] == true end
	calls.screenshot_is_paused = function(parent)
		return screenshot_claims[parent] == true
	end
	calls.clipboard_text = function()
		return clipboard_data["public.utf8-plain-text"]
	end
	calls.fire = function(token)
		if type(token) ~= "table" or token.active ~= true or token.committed ~= true then
			return false
		end
		token.active = false
		token.callback()
		return true
	end
	calls.static_screenshot = function()
		return package.loaded["shortcuts.engine.actions.screenshot_save"]
			.capture({ "-cw" }, "shortcut_bindings")
	end
	return actions, calls
end

--- Loads the real Shortcuts/Gestures feature lifecycle shells around one real
--- Actions registry. Only their native-heavy children are replaced; the parent
--- claim and scope orchestration under test remains production code.
--- @param actions table Real modules.gestures.actions instance.
--- @param calls table Owner recorder returned by fresh_actions().
--- @param body function Receives Shortcuts, Gestures, and feature recorder.
local function with_feature_lifecycles(actions, calls, body)
	local module_names = {
		"shortcuts.engine",
		"shortcuts.engine.bindings",
		"shortcuts.engine.script_control",
		"shortcuts.engine.keyboard_shortcuts",
		"platform.input.hotkey_registrar",
		"core.lifecycle.engine.startup_transaction",
		"gestures.engine",
		"gestures.engine.engine",
		"gestures.engine.conflicts",
		"menu.engine.manifest_reader",
	}
	local saved = {}
	for _, name in ipairs(module_names) do saved[name] = package.loaded[name] end

	local feature = {
		bindings_started = false,
		keyboard_started = false,
		cancel_calls = 0,
	}
	package.loaded["shortcuts.engine.bindings"] = {
		DEFAULT_CHATGPT_URL = "",
		start = function() feature.bindings_started = true; return true end,
		stop = function() feature.bindings_started = false; return true end,
		pause = function() feature.bindings_started = false; return true end,
		resume_after_pause = function()
			feature.bindings_started = true
			return true
		end,
		is_started = function() return feature.bindings_started end,
		has_pause_debt = function() return false end,
	}
	package.loaded["shortcuts.engine.script_control"] = {
		ACTIONS = {}, ACTION_LABELS = {}, PAUSE_OWNER_IDS = {},
		start = function() return true end,
		stop = function() return true end,
		is_paused = function() return false end,
	}
	package.loaded["shortcuts.engine.keyboard_shortcuts"] = {
		SLOT_GROUPS = {},
		start = function() feature.keyboard_started = true; return true end,
		stop = function() feature.keyboard_started = false; return true end,
	}
	package.loaded["platform.input.hotkey_registrar"] = {
		set_delivery_guard = function() return true end,
	}
	package.loaded["core.lifecycle.engine.startup_transaction"] = {
		run = function(steps)
			local applied = {}
			for _, step in ipairs(steps) do
				local ok, result = xpcall(step.start, debug.traceback)
				if not ok or result ~= true then
					for index = #applied, 1, -1 do
						xpcall(applied[index].stop, debug.traceback)
					end
					return false
				end
				applied[#applied + 1] = step
			end
			return true
		end,
	}
	package.loaded["gestures.engine.engine"] = setmetatable({
		init = function() return true end,
		cancel_current_gesture = function()
			feature.cancel_calls = feature.cancel_calls + 1
			return true
		end,
	}, { __index = function() return function() return true end end })
	package.loaded["gestures.engine.conflicts"] = setmetatable({}, {
		__index = function() return function() return true end end,
	})
	package.loaded["menu.engine.manifest_reader"] = {
		default_for = function() return true end,
		recommended_for = function() return "none" end,
	}
	package.loaded["gestures.engine.actions"] = actions
	package.loaded["shortcuts.engine"] = nil
	package.loaded["gestures.engine"] = nil

	feature.keyboard_execute = function(action)
		if feature.keyboard_started ~= true then return false end
		return actions.execute_single(action, "keyboard__primary_1")
	end
	feature.static_screenshot = function()
		if feature.bindings_started ~= true then return false end
		return calls.static_screenshot()
	end

	local ok, err = xpcall(function()
		body(require("shortcuts.engine"), require("gestures.engine"), feature)
	end, debug.traceback)
	for _, name in ipairs(module_names) do package.loaded[name] = saved[name] end
	package.loaded["gestures.engine.actions"] = actions
	if not ok then error(err, 0) end
end


--- Runs a complete scenario while its constructors and native state are owned.
--- @param callback function Receives fresh_actions and with_feature_lifecycles.
--- @return ... Callback results, preserving nil slots.
function M.with_fixture(callback)
	assert(type(callback) == "function", "gesture fixture callback must be a function")
	return helpers.with_stub_scope(OWNERS, function()
		local active = true
		local function owned(fn)
			return function(...)
				assert(active, "gesture fixture is no longer active")
				return fn(...)
			end
		end
		local result = table.pack(xpcall(callback, debug.traceback,
			owned(fresh_actions), owned(with_feature_lifecycles)))
		active = false
		if not result[1] then error(result[2], 0) end
		return table.unpack(result, 2, result.n)
	end)
end

--- Registers a scenario whose entire execution is owned by this fixture.
--- @param name string Test case name.
--- @param callback function Receives the scoped fixture constructors.
function M.it(name, callback)
	helpers.it(name, function()
		M.with_fixture(callback)
	end)
end

return M
