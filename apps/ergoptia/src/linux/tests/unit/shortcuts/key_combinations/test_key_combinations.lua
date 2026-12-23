--- tests/unit/shortcuts/key_combinations/test_key_combinations.lua

--- Controlled production composition; no device, process or IO port is claimed native.
local helpers = require("tests.helpers")
local assert_false = function(value, message) helpers.assert_eq(value, false, message) end
local Owner = require("shortcuts.engine.key_combinations")
local Engine = require("tap_hold.engine.engine")
local Native = require("keyboard.engine.keys.combination_engine")
local catalog = {}; for _, id in ipairs({ "caps_lock", "tab", "left_shift", "left_alt", "space" }) do catalog[#catalog + 1] = { id = id, key = id } end
local path, binding = "/controlled/config.toml", "combination__caps_lock_then_tab"
local base_text = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "run_program"\n[shortcuts.key_combination_holds]\ncaps_lock_then_tab = "shift"\n[gesture_parameters]\ncombination__caps_lock_then_tab__run_program = "executableargvv1:controlled"\n'
local function make(text, keys, changed)
	local state = { bytes = text or base_text, paused = false, route = path }
	state.owner = Owner.new({ keys = catalog, hold_picker = { modifiers = { "ctrl", "shift", "alt" }, layers = { "nav" } },
		files = { read_with_status = function() if state.on_read then state.on_read() end; return state.bytes, "ok" end }, route = function() return state.route end,
		is_paused = function() return state.paused end, changed = changed or function() return true end,
		actions = { is_assignable = function(action) return action == "run_program" or action == "copy" or action == "llm_generate_prediction" end } })
	local base = Engine.new({ keys = keys or { caps_lock = { tap_action = "enter", hold_modifier = "ctrl", time_activation_seconds = .3 } },
		tap_min_ms = 0, lone_tap_max_ms = 0, one_shot_timeout_ms = 1000 })
	local thresholds = {}; for _, row in ipairs(catalog) do thresholds[row.id] = 300 end
	state.base, state.native = base, Native.new(base, state.owner.engine_options(thresholds))
	return state
end
local function origin(generation, source, physical)
	return { ready = true, generation = generation or 7, source = source or "owned-keyboard", physical = physical ~= false }
end
local function rows(events)
	local text = {}; for _, row in ipairs(events or {}) do text[#text + 1] = row.code .. ":" .. row.value end; return table.concat(text, " ")
end
local function process(state, code, value, at_ms, receipt)
	return state.native:process(code, value, at_ms, receipt or origin())
end
local function take(state)
	process(state, 58, 1, 0)
	local out, action, slot, frame = process(state, 15, 1, 10)
	helpers.assert_eq(rows(out), "42:1")
	helpers.assert_eq(action, nil)
	helpers.assert_true(frame.ack(true))
	return frame
end
helpers.describe("configured Linux ordered pair ownership", function()
	helpers.it("reads canonical shared pair slots and exact action source parameters", function()
		local state = make(); helpers.assert_true(state.owner.has_bindings())
		helpers.assert_eq(state.owner.get_action("caps_lock_then_tab"), "run_program")
		helpers.assert_eq(state.owner.configuration_domain(binding), "combination")
		local guard = state.owner.capture_action(binding,"run_program"); helpers.assert_true(guard())
		state.bytes = state.bytes:gsub("executableargvv1:controlled", "executableargvv1:changed")
		assert_false(guard(), "parameter bytes are part of canonical source authority")
	end)
	helpers.it("refuses rerouted source and foreign binding identities", function()
		local state = make(); local guard = state.owner.capture_action(binding,"run_program")
		state.route = "/other/config.toml"; assert_false(guard())
		helpers.assert_eq(state.owner.configuration_domain("combination__unknown_then_tab"),nil)
	end)
	helpers.it("retains a refused configuration lease and retries the exact token", function()
		local accepted = false; local state = make(nil,nil,function() return accepted end); local exact, foreign = {}, {}
		assert_false(state.owner.acquire_configuration(exact)); helpers.assert_true(state.owner.configuration_pending())
		helpers.assert_eq(state.owner.capture_action(binding,"run_program"),nil)
		assert_false(state.owner.acquire_configuration(foreign)); assert_false(state.owner.release_configuration(foreign))
		accepted = true; helpers.assert_true(state.owner.acquire_configuration(exact)); helpers.assert_true(state.owner.release_configuration(exact))
		assert_false(state.owner.configuration_pending())
	end)
	helpers.it("fences reentrant configuration acquisition before the native callback", function()
		local state, entered; state = make(nil,nil,function()
			entered = state.owner.capture_runtime() == nil and state.owner.acquire_configuration({}) == false
			return true
		end)
		local token = {}; helpers.assert_true(state.owner.acquire_configuration(token)); helpers.assert_true(entered)
		helpers.assert_true(state.owner.release_configuration(token))
	end)
	helpers.it("lifts only the first owned hold before action and restores afterward", function()
		local state = make(); take(state)
		local out, action, slot, frame = process(state,15,0,100)
		helpers.assert_eq(rows(out),"42:0 29:0"); helpers.assert_eq(action,"run_program"); helpers.assert_eq(slot,binding)
		helpers.assert_true(frame.ack(true)); local called = false
		helpers.assert_true(frame.run(function(a,b) called = a == action and b == binding; helpers.assert_eq(state.base.key_refs[29],nil) end,origin()))
		helpers.assert_true(called)
		local restored, ack = frame.restore(origin()); helpers.assert_eq(rows(restored),"29:1"); helpers.assert_true(ack.ack(true))
		helpers.assert_eq(rows(process(state,58,0,150)),"29:0", "first tap remains cancelled")
	end)
	helpers.it("propagates an explicit action refusal from the owned frame", function()
		local state = make(); take(state)
		local _, action, _, frame = process(state, 15, 0, 100)
		helpers.assert_eq(action, "run_program")
		helpers.assert_true(frame.ack(true))
		helpers.assert_eq(frame.run(function() return false end, origin()), false)
	end)
	helpers.it("does not lift another owner's reference to the same modifier", function()
		local state = make(nil,{ caps_lock = { tap_action="enter",hold_modifier="ctrl",time_activation_seconds=.3 },
			left_shift = { tap_action="copy",hold_modifier="ctrl",time_activation_seconds=.3 } })
		process(state,42,1,0); take(state)
		local out,_,_,frame = process(state,15,0,100); helpers.assert_eq(rows(out),"42:0")
		helpers.assert_eq(state.base.key_refs[29],1); helpers.assert_true(frame.ack(true))
		frame.run(function() helpers.assert_eq(state.base.key_refs[29],1) end,origin())
		local restored = frame.restore(origin()); helpers.assert_eq(rows(restored),"")
	end)
	helpers.it("does not restore a first press that was physically released", function()
		local state = make(); take(state); process(state,58,0,40)
		local out,_,_,frame = process(state,15,0,100); helpers.assert_eq(rows(out),"42:0")
		helpers.assert_true(frame.ack(true)); frame.run(function() end,origin())
		local restored = frame.restore(origin()); helpers.assert_eq(rows(restored),"")
	end)
	helpers.it("lifts and restores the first owned navigation layer", function()
		local text = base_text:gsub("caps_lock_then_tab", "left_alt_then_tab")
		local state = make(text,{ left_alt = {tap_action="backspace",hold_layer="nav",time_activation_seconds=.3} })
		process(state,56,1,0); helpers.assert_eq(state.base.layer_depth,1)
		local out,_,_,frame = process(state,15,1,10); helpers.assert_true(frame.ack(true))
		out,_,_,frame = process(state,15,0,100); helpers.assert_eq(state.base.layer_depth,0); helpers.assert_true(frame.ack(true))
		frame.run(function() helpers.assert_eq(state.base.layer_depth,0) end,origin()); frame.restore(origin())
		helpers.assert_eq(state.base.layer_depth,1)
	end)
	helpers.it("cancels a held pair tap on an unrelated physical key", function()
		local state = make(); take(state); process(state,30,1,20)
		local out,action,_,frame = process(state,15,0,100); helpers.assert_eq(rows(out),"42:0"); helpers.assert_eq(action,nil); helpers.assert_true(frame.ack(true))
	end)
	helpers.it("fires a tap-only pair at down and repeat with the canonical binding", function()
		local state = make(base_text:gsub('caps_lock_then_tab = "shift"','caps_lock_then_tab = "none"'))
		process(state,58,1,0)
		for _, sample in ipairs({ {1,10}, {2,50} }) do
			local out,action,slot,frame = process(state,15,sample[1],sample[2]); helpers.assert_eq(action,"run_program"); helpers.assert_eq(slot,binding)
			helpers.assert_true(frame.ack(true)); frame.run(function() end,origin()); local restored, ack = frame.restore(origin()); if ack then helpers.assert_true(ack.ack(true)) end
		end
		local _,action,_,frame = process(state,15,0,100); helpers.assert_eq(action,nil); helpers.assert_true(frame.ack(true))
	end)
	-- The Mac turned CapsWord on whatever its pair with Caps Lock said.
	helpers.it("runs nothing for a pair set to none (capsword-pair-none)", function()
		for _, tap in ipairs({ "copy", "none" }) do
			local state = make('[shortcuts.key_combination_taps]\nleft_alt_then_caps_lock = "' .. tap .. '"\n',
				{ caps_lock = { tap_action = "enter", hold_modifier = "ctrl", time_activation_seconds = .3 } })
			process(state, 56, 1, 0)
			local _, action = process(state, 58, 1, 10)
			helpers.assert_eq(action, tap == "copy" and "copy" or nil, "the pair set to " .. tap)
			local out, own = process(state, 58, 0, 50)
			helpers.assert_eq(own, nil, "the release of Caps Lock runs no action")
			helpers.assert_eq(rows(out), tap == "none" and "29:0 28:1 28:0" or "", "Caps Lock keeps its own tap only without the pair")
		end
	end)
	helpers.it("leaves a tap-only AI pair to the keys while the AI is off and takes it once on (ai-off-pair)", function()
		local previous = package.loaded["ai.engine.prediction.engine"]
		local switch = { enabled = false }
		package.loaded["ai.engine.prediction.engine"] = { is_enabled = function() return switch.enabled end }
		local ok, err = pcall(function()
			local text = base_text:gsub('caps_lock_then_tab = "shift"', 'caps_lock_then_tab = "none"')
				:gsub('caps_lock_then_tab = "run_program"', 'caps_lock_then_tab = "llm_generate_prediction"')
				:gsub('\n%[gesture_parameters%].*', "\n")
			local state = make(text)
			local out, action = process(state, 58, 1, 0)
			out, action = process(state, 15, 1, 10)
			helpers.assert_eq(action, nil, "the AI is off: the pair runs nothing")
			helpers.assert_eq(rows(out), "", "and takes neither key: the second key is left to the application")
			process(state, 15, 0, 20); process(state, 58, 0, 30)
			switch.enabled = true
			process(state, 58, 1, 100)
			local _, armed, slot, frame = process(state, 15, 1, 110)
			helpers.assert_eq(armed, "llm_generate_prediction", "the AI back on: the pair is taken again with no reload")
			helpers.assert_eq(slot, binding)
			helpers.assert_true(frame.ack(true))
		end)
		package.loaded["ai.engine.prediction.engine"] = previous
		if not ok then error(err, 0) end
	end)
	-- KCD-7 (maintainer decision of 2026-11-21): a pair across two keyboards
	-- runs, as on Windows and macOS.
	helpers.it("(kcd-7) admits a pair whose second key comes from another keyboard", function()
		local state = make(); process(state,58,1,0)
		local _,action,_,frame = process(state,15,1,10,origin(7,"other-keyboard"))
		helpers.assert_true(frame ~= nil, "the key struck on the other keyboard is taken by the pair")
		helpers.assert_eq(action,nil,"the pair has a hold: it decides at release, as on one keyboard")
		helpers.assert_true(frame.ack(true))
	end)
	helpers.it("refuses a duplicate-code source collision", function()
		local state = make(); process(state,58,1,0)
		helpers.assert_eq(rows(process(state,58,1,20,origin(7,"other-keyboard"))),"")
		helpers.assert_eq(rows(process(state,58,0,30,origin(7,"other-keyboard"))),"")
		helpers.assert_true(state.base.held[58] ~= nil)
	end)
	helpers.it("does not admit combinations from a virtual source", function()
		local state = make(); process(state,58,1,0,origin(7,nil,false))
		local _,action,_,frame = process(state,15,1,10,origin(7,nil,false)); helpers.assert_eq(action,nil); helpers.assert_eq(frame,nil)
	end)
	helpers.it("retires instead of acknowledging late focus after canonical mutation", function()
		local state = make(); take(state); state.bytes = state.bytes .. "\n# source changed\n"
		local out,action,_,frame = process(state,15,0,100); helpers.assert_eq(action,nil)
		helpers.assert_true(rows(out):find("29:0",1,true) ~= nil); helpers.assert_true(rows(out):find("42:0",1,true) ~= nil)
		helpers.assert_true(frame.ack(true))
	end)
	helpers.it("retires on physical generation revocation without action", function()
		local state = make(); take(state); local out,action,_,frame = process(state,15,0,100,origin(8))
		helpers.assert_eq(action,nil); helpers.assert_true(#out == 2); helpers.assert_true(frame.ack(true))
	end)
	helpers.it("retains a refused native lift and exact retirement rows", function()
		local state = make(); take(state); local _,_,_,frame = process(state,15,0,100)
		assert_false(frame.ack(false)); assert_false(state.native:activate())
		local exact = state.native:release_all(); helpers.assert_true(#exact == 2); helpers.assert_eq(state.native:release_all(),exact)
		assert_false(state.native:ack_retirement(nil)); assert_false(state.native:activate())
		helpers.assert_true(state.native:ack_retirement(true)); helpers.assert_true(state.native:activate())
	end)
	helpers.it("blocks a reentrant successor until the action frame has returned", function()
		local state = make(); take(state); local _,_,_,frame = process(state,15,0,100); helpers.assert_true(frame.ack(true))
		frame.run(function() state.native:release_all(); assert_false(state.native:ack_retirement(true)); assert_false(state.native:activate()) end,origin())
		local restored = frame.restore(origin()); helpers.assert_eq(rows(restored),""); helpers.assert_true(state.native:ack_retirement(true))
	end)
	helpers.it("rejects an undecided roll as first key without advancing its timeline", function()
		local state = make(base_text:gsub("caps_lock_then_tab","space_then_tab"),{ space={tap_action="",hold_modifier="ctrl",time_activation_seconds=.3} })
		-- Roll policy is set only by the native loader; this independent base
		-- makes that actual pending state rather than inventing a policy event.
		state.base.by_code[57].roll = true
		process(state,57,1,0); helpers.assert_true(state.base.held[57].undecided)
		local _,action,_,frame = process(state,15,1,10); helpers.assert_eq(action,nil); helpers.assert_eq(frame,nil)
	end)
	helpers.it("preserves the original three-value binding on native roll replay", function()
		local base = Engine.new({ keys={space={tap_action="",hold_modifier="ctrl",time_activation_seconds=.3},win={tap_action="run_program",time_activation_seconds=.3}},roll_keys={"space"},tap_min_ms=0,lone_tap_max_ms=0,one_shot_timeout_ms=1000 })
		base:process(57,1,0); base:process(125,1,10)
		local due = base:tick(301); local found = false
		for _, row in ipairs(due) do if row.tap == "run_program" then found = row.binding == "tap_hold__win" end end
		helpers.assert_true(found)
	end)
end)

local function protected_modules(replacements, callback)
	local previous = {}; for name, module in pairs(replacements) do previous[name] = { package.loaded[name] }; package.loaded[name] = module end
	local ok, err = pcall(callback)
	for name, old in pairs(previous) do package.loaded[name] = old[1] end
	if not ok then error(err,0) end
end
helpers.describe("ordered pairs through actual native consumers", function()
	helpers.it("dispatches the action between acknowledged lift and restore in the actual hook", function()
		local state = make(); local emitted, observed = {}, false
		protected_modules({ ["platform.input.keyboard_hook"] = false, ["hotstrings.engine.device_finder"] = { physical_sources = function(devices)
			local out = {}; for _, device in ipairs(devices) do out[#out + 1] = { path=device,sysfs="/controlled/physical",name="controlled",physical=true } end; return out
		end } }, function()
			local hook = helpers.load_module("platform.input.keyboard_hook")
			helpers.assert_true(hook.set_remapper(state.native,function(action,slot)
				observed = action == "run_program" and slot == binding and not hook.held_modifiers().ctrl
				emitted[#emitted + 1] = "action"
			end))
			hook._test_drive({ {type=1,code=58,value=1,at_ms=0},{type=1,code=15,value=1,at_ms=10},
				{type=1,code=15,value=0,at_ms=100},{type=1,code=58,value=0,at_ms=150} },
				{onEmitRaw=function(code,value) emitted[#emitted + 1] = code .. ":" .. value; return true end},true)
			helpers.assert_true(observed)
			helpers.assert_eq(table.concat(emitted," "),"29:1 42:1 42:0 29:0 action 29:1 29:0")
		end)
	end)
	helpers.it("builds pairs from actual loader state without disabling them with tap-holds", function()
		local Loader = require("tap_hold.engine.loader")
		local defaults = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")
		local loaded = Loader.load_document(defaults,{ tap_hold = { inherit_defaults = true } }, nil, "/controlled/tap_hold.toml", nil, { tap_holds = { enabled = false } })
		local hook = {}; hook.set_remapper = function(engine,callback) hook.engine,hook.on_tap = engine,callback; return true end
		for _, name in ipairs({"key_text","held_modifiers","held_text_modifier_codes","held_shortcut_modifier_codes"}) do hook[name] = function() return {} end end
		protected_modules({ ["shortcuts.engine.key_combinations"] = false, ["tap_hold.engine.manager"] = false, ["tap_hold.engine.loader"]={ GLOBAL_DEFAULT_SECONDS=Loader.GLOBAL_DEFAULT_SECONDS, load=function() return loaded end },
			["keyboard.engine.layers.nav_layer"]={load=function() return {} end},
			["core.fs.adapters.file_system"]={read_with_status=function() return base_text,"ok" end},
			["settings.engine.paths"]={config=function() return path end} },function()
			-- The owner must capture these actual declared ports before the manager
			-- requires it; previous cache identity is restored by the outer guard.
			local manager = require("tap_hold.engine.manager")
			manager.init({keyboard_hook=hook,execute_action=function() end,action_names=function() return {"run_program"} end,
				on_text_injected=function() end,defaults_path=defaults,user_path="/controlled/tap_hold.toml",config_path="/controlled/config.toml"})
			helpers.assert_true(manager.is_active()); helpers.assert_true(hook.engine.has_combinations ~= nil)
			helpers.assert_eq(next(hook.engine.by_code),nil,"tap-hold configuration switch stays independent")
			local out = hook.engine:process(58,1,0,origin()); helpers.assert_eq(out,nil)
			local _,action,_,frame = hook.engine:process(15,1,10,origin()); helpers.assert_eq(action,nil); helpers.assert_true(frame.ack(true))
			local _,tap,slot = hook.engine:process(15,0,100,origin()); helpers.assert_eq(tap,"run_program"); helpers.assert_eq(slot,binding)
		end)
	end)
end)
helpers.describe("combination binding canonical program dispatch",function()
	helpers.it("uses the actual manager parameter source guard and blocks source changes",function()
		local scalar = '{"version":1,"executable":"/controlled/program","arguments":["literal argument"]}'
		local text = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab="run_program"\n[shortcuts.key_combination_holds]\ncaps_lock_then_tab="shift"\n[gesture_parameters]\n' .. binding .. '__run_program=\'' .. scalar .. '\'\n'
		local state = make(text); local captured, admission
		local config_path = os.tmpname()
		local function publish()
			local file = assert(io.open(config_path, "wb"))
			assert(file:write(state.bytes)); assert(file:close())
		end
		publish()
		local ok,err = pcall(function()
			protected_modules({ ["gestures.engine.manager"]=false,
				["core.fs.adapters.file_system"]={read_with_status=function() return state.bytes,"ok" end},
				["shortcuts.engine.key_combinations"]={ get_action=state.owner.get_action,capture_action=state.owner.capture_action },
				["gestures.engine.program_owner"]={new=function(capture) return {
					stop=function() return true end,run=function(slot) captured,admission = capture(slot); return captured ~= nil and admission() == true end,
				} end},
				["shortcuts.adapters.window_switch"]={new=function() return {stop=function() return true end} end},
				["gestures.ui.conflicts"]={notify_boot=function() end},
			},function()
				local manager = require("gestures.engine.manager")
				manager.init({persist=true,enabled=false,config_path=config_path,is_paused=function() return state.paused end})
				helpers.assert_eq(manager.get_action_parameter(binding,"run_program"),scalar)
				helpers.assert_true(manager.run_program(binding)); helpers.assert_eq(captured,scalar)
				state.bytes = state.bytes .. "\n# edited after capture\n"
				publish()
				assert_false(admission(),"actual manager cannot keep a stale pair source alive")
			end)
		end)
		os.remove(config_path)
		if not ok then error(err,0) end
	end)
end)
-- KCD-2 (maintainer decision of 2026-11-22): a pair's chord runs a program
-- under the binding of the pair that owns it, its table [mod_combos.config.<pair>].
helpers.describe("(kcd-2-chord-runs) combination chord program dispatch",function()
	helpers.it("(kcd-2-chord-runs) runs a chord's program and blocks a source change",function()
		local scalar = '{"version":1,"executable":"/controlled/program","arguments":[]}'
		local text = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab="copy"\n[mod_combos.config.caps_lock_then_tab]\ncombo="run_program"\n[gesture_parameters]\n' .. binding .. '__run_program=\'' .. scalar .. '\'\n'
		local bytes, captured, admission, chord_current = text, nil, nil, true
		local config_path = os.tmpname()
		local file = assert(io.open(config_path, "wb")); assert(file:write(bytes)); assert(file:close())
		local ok,err = pcall(function()
			protected_modules({ ["gestures.engine.manager"]=false,
				["core.fs.adapters.file_system"]={read_with_status=function() return bytes,"ok" end},
				["shortcuts.engine.key_combinations"]={ get_action=function() return "copy" end,
					get_chord=function(pair) return pair=="caps_lock_then_tab" and "run_program" or "none" end,
					capture_action=function() return nil end,
					capture_chord=function(slot,action)
						if slot~=binding or action~="run_program" then return nil end
						return function() return chord_current end
					end },
				["gestures.engine.program_owner"]={new=function(capture) return {
					stop=function() return true end,run=function(slot) captured,admission = capture(slot); return captured ~= nil and admission() == true end,
				} end},
				["shortcuts.adapters.window_switch"]={new=function() return {stop=function() return true end} end},
				["gestures.ui.conflicts"]={notify_boot=function() end},
			},function()
				local manager = require("gestures.engine.manager")
				manager.init({persist=true,enabled=false,config_path=config_path,is_paused=function() return false end})
				helpers.assert_true(manager.run_program(binding),"the chord's program starts")
				helpers.assert_eq(captured,scalar)
				chord_current = false
				assert_false(admission(),"a chord the owner no longer runs cannot keep its launch")
				chord_current = true
				bytes = bytes .. "\n# edited after capture\n"
				assert_false(admission(),"a changed source cannot keep the launch")
			end)
		end)
		os.remove(config_path)
		if not ok then error(err,0) end
	end)
end)
helpers.describe("pair native receipt refusal boundaries",function()
	helpers.it("never invokes action or modal after a refused real hook output port",function()
		local state = make(); local actions, modal = 0,0
		protected_modules({ ["platform.input.keyboard_hook"]=false,["hotstrings.engine.device_finder"]={physical_sources=function(devices)
			local out={};for _, device in ipairs(devices) do out[#out+1]={path=device,sysfs="/controlled/physical",name="controlled",physical=true} end;return out
		end} },function()
			local hook = require("platform.input.keyboard_hook")
			helpers.assert_true(hook.set_remapper(state.native,function() actions=actions+1 end))
			hook._test_drive({{type=1,code=58,value=1,at_ms=0},{type=1,code=15,value=1,at_ms=10},{type=1,code=15,value=0,at_ms=100}},
				{onEmitRaw=function(code,value) return not (code==42 and value==1) end},true)
			helpers.assert_eq(actions,0)
			local exact = state.native:release_all(); helpers.assert_eq(state.native:release_all(),exact)
			helpers.assert_true(#exact > 0)
			assert_false(hook.set_remapper(nil),"refused retirement blocks replacement")
			hook.while_released(function() modal=modal+1 end)
			helpers.assert_eq(modal,0,"modal acquisition cannot discard native debt")
		end)
	end)
	helpers.it("suppresses reentrant physical release restoration after the action retires ownership",function()
		local state=make();take(state)
		local _,_,_,frame=process(state,15,0,100);helpers.assert_true(frame.ack(true))
		frame.run(function() process(state,58,0,110) end,origin())
		local restored=frame.restore(origin());helpers.assert_eq(rows(restored),"")
		helpers.assert_true(state.native:ack_retirement(true))
	end)
	helpers.it("retires held pair output on pause during the periodic native tick",function()
		local state=make();take(state);state.paused=true
		local due=state.native:tick(100);helpers.assert_eq(#due,1);helpers.assert_true(#due[1].owned_rows==2)
		helpers.assert_true(due[1].frame.ack(true));helpers.assert_eq(state.owner.capture_runtime(),nil,"pending desired pause still refuses action admission")
	end)
end)
helpers.describe("configured pair publication lifecycle",function()
	helpers.it("refreshes copied native slots only after exact retirement before owned publication release",function()
		local Loader=require("tap_hold.engine.loader")
		local defaults=require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")
		local loaded=Loader.load_document(defaults,{ tap_hold = { inherit_defaults = true } }, nil, "/controlled/tap_hold.toml", nil, { tap_holds = { enabled = true } })
		local bytes=base_text
		local hook={};hook.set_remapper=function(engine,callback)
			if hook.engine and hook.engine.has_combinations then
				hook.engine:release_all(); if hook.engine:ack_retirement(true)~=true then return false end
			elseif hook.engine then hook.engine:release_all() end
			if engine and engine.activate and engine:activate()~=true then return false end
			hook.engine,hook.on_tap=engine,callback;return true
		end
		for _,name in ipairs({"key_text","held_modifiers","held_text_modifier_codes","held_shortcut_modifier_codes"}) do hook[name]=function() return {} end end
		protected_modules({["shortcuts.engine.key_combinations"]=false,["tap_hold.engine.manager"]=false,
			["tap_hold.engine.loader"]={GLOBAL_DEFAULT_SECONDS=Loader.GLOBAL_DEFAULT_SECONDS,load=function() return loaded end},
			["keyboard.engine.layers.nav_layer"]={load=function() return {} end},["core.fs.adapters.file_system"]={read_with_status=function() return bytes,"ok" end},
			["settings.engine.paths"]={config=function() return path end}},function()
			local manager=require("tap_hold.engine.manager")
			helpers.assert_true(manager.init({keyboard_hook=hook,execute_action=function() end,action_names=function() return {"run_program","copy"} end,
				on_text_injected=function() end,defaults_path=defaults,user_path="/controlled/tap_hold.toml",config_path="/controlled/config.toml"}))
			local pairs=require("shortcuts.engine.key_combinations");local token={}
			helpers.assert_true(pairs.acquire_configuration(token));helpers.assert_eq(hook.engine,nil)
			local next_text=bytes:gsub('caps_lock_then_tab = "run_program"','caps_lock_then_tab = "copy"'):gsub('caps_lock_then_tab = "shift"','caps_lock_then_tab = "alt"')
			local selected=pairs.configuration_candidate(require("core.text.engine.toml_codec").decode(next_text),true)
			helpers.assert_true(pairs.apply_configuration(token,selected));helpers.assert_eq(hook.engine,nil,"unpublished candidate cannot receive physical input")
			bytes=next_text
			helpers.assert_true(pairs.release_configuration(token));helpers.assert_true(hook.engine~=nil)
			hook.engine:process(58,1,0,origin())
			local out,action,_,frame=hook.engine:process(15,1,10,origin())
			helpers.assert_eq(rows(out),"56:1","new Alt hold must replace the old Shift snapshot")
			helpers.assert_eq(action,nil);helpers.assert_true(frame.ack(true))
			local _,tap,slot,release=hook.engine:process(15,0,100,origin())
			helpers.assert_eq(tap,"copy");helpers.assert_eq(slot,binding);helpers.assert_true(release.ack(true))
			for _,unsupported in ipairs({"one_shot_shift"}) do
				local accepted=pcall(pairs.configuration_candidate,require("core.text.engine.toml_codec").decode(next_text:gsub('"copy"','"'..unsupported..'"')),true)
				assert_false(accepted,"native-only tap state must not be claimed as a dispatched pair action")
			end
		end)
	end)
end)
helpers.describe("pair source and restoration refusals",function()
	helpers.it("refuses malformed source after installation and forwards unrelated grabbed input",function()
		local state=make();state.bytes='[shortcuts.key_combination_taps\n'
		protected_modules({["platform.input.keyboard_hook"]=false,["hotstrings.engine.device_finder"]={physical_sources=function(devices)
			local out={};for _,device in ipairs(devices) do out[#out+1]={path=device,sysfs="/controlled/physical",name="controlled",physical=true} end;return out
		end}},function()
			local hook=require("platform.input.keyboard_hook");local emitted,actions={},0
			helpers.assert_true(hook.set_remapper(state.native,function() actions=actions+1 end))
			hook._test_drive({{type=1,code=30,value=1,at_ms=0},{type=1,code=30,value=0,at_ms=10}},
				{onEmitRaw=function(code,value) emitted[#emitted+1]=code..":"..value;return true end},true)
			helpers.assert_eq(table.concat(emitted," "),"30:1 30:0");helpers.assert_eq(actions,0)
		end)
	end)
	helpers.it("keeps canonical unreadable startup neutral and baseline construction valid",function()
		local owner=Owner.new({keys=catalog,hold_picker={modifiers={"ctrl"},layers={"nav"}},
			files={read_with_status=function() error("PRIVATE SOURCE ERROR") end},route=function() return path end,
			is_paused=function() return false end,changed=function() return true end,actions={is_assignable=function() return true end}})
		assert_false(owner.has_bindings());helpers.assert_eq(owner.capture_runtime(),nil)
	end)
	helpers.it("retains a refused restore without acknowledging a successor",function()
		local state=make();take(state);local _,_,_,frame=process(state,15,0,100);helpers.assert_true(frame.ack(true))
		frame.run(function() end,origin());local out,restore=frame.restore(origin());helpers.assert_eq(rows(out),"29:1")
		assert_false(restore.ack(false));assert_false(state.native:activate())
		local retirement=state.native:release_all();helpers.assert_eq(rows(retirement),"29:0")
		assert_false(state.native:ack_retirement(false));helpers.assert_eq(state.native:release_all(),retirement)
		helpers.assert_true(state.native:ack_retirement(true))
	end)
	helpers.it("contains a throwing action while restoring only the same live first press",function()
		local state=make();take(state);local _,_,_,frame=process(state,15,0,100);helpers.assert_true(frame.ack(true))
		assert_false(frame.run(function() error("CONTROLLED CALLBACK REFUSAL") end,origin()))
		local restored,ack=frame.restore(origin());helpers.assert_eq(rows(restored),"29:1");helpers.assert_true(ack.ack(true))
	end)
	helpers.it("refuses a post-read route change under the exact returned source guard",function()
		local route,change=path,false
		local owner=Owner.new({keys=catalog,hold_picker={modifiers={"ctrl","shift"},layers={"nav"}},
			files={read_with_status=function() if change then route="/foreign/config.toml" end;return base_text,"ok" end},route=function() return route end,
			is_paused=function() return false end,changed=function() return true end,actions={is_assignable=function() return true end}})
		local guard=owner.capture_runtime();helpers.assert_true(guard());change=true
		assert_false(guard(),"post-read route must still be the exact captured source")
	end)
end)
helpers.describe("independent pair enablement across empty configuration",function()
	helpers.it("installs the first pair and re-installs after last deletion with tap-holds disabled",function()
		local Loader=require("tap_hold.engine.loader")
		local defaults=require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")
		local loaded=Loader.load_document(defaults,{ tap_hold = { inherit_defaults = true } }, nil, "/controlled/tap_hold.toml", nil, { tap_holds = { enabled = false } })
		local bytes='[shortcuts.key_combination_taps]\n[shortcuts.key_combination_holds]\n'
		local hook={};hook.set_remapper=function(engine,callback)
			if hook.engine and hook.engine.has_combinations then hook.engine:release_all();if hook.engine:ack_retirement(true)~=true then return false end
			elseif hook.engine then hook.engine:release_all() end
			if engine and engine.activate and engine:activate()~=true then return false end
			hook.engine,hook.on_tap=engine,callback;return true
		end
		for _,name in ipairs({"key_text","held_modifiers","held_text_modifier_codes","held_shortcut_modifier_codes"}) do hook[name]=function() return {} end end
		protected_modules({["shortcuts.engine.key_combinations"]=false,["tap_hold.engine.manager"]=false,
			["tap_hold.engine.loader"]={GLOBAL_DEFAULT_SECONDS=Loader.GLOBAL_DEFAULT_SECONDS,load=function() return loaded end},
			["keyboard.engine.layers.nav_layer"]={load=function() return {} end},["core.fs.adapters.file_system"]={read_with_status=function() return bytes,"ok" end},
			["settings.engine.paths"]={config=function() return path end}},function()
			local manager=require("tap_hold.engine.manager")
			helpers.assert_true(manager.init({keyboard_hook=hook,execute_action=function() end,action_names=function() return {"run_program"} end,
				on_text_injected=function() end,defaults_path=defaults,user_path="/controlled/tap_hold.toml",config_path="/controlled/config.toml"}))
			helpers.assert_eq(hook.engine,nil)
			local pairs=require("shortcuts.engine.key_combinations")
			local function publish(text)
				local token={};helpers.assert_true(pairs.acquire_configuration(token))
				helpers.assert_true(pairs.apply_configuration(token,pairs.configuration_candidate(require("core.text.engine.toml_codec").decode(text),true)))
				bytes=text;helpers.assert_true(pairs.release_configuration(token))
			end
			for cycle=1,2 do
				publish(base_text);helpers.assert_true(manager.is_active());helpers.assert_true(hook.engine.has_combinations~=nil)
				helpers.assert_eq(next(hook.engine.by_code),nil)
				hook.engine:process(58,1,0,origin());local _,_,_,frame=hook.engine:process(15,1,10,origin());helpers.assert_true(frame.ack(true))
				local _,action,slot,release=hook.engine:process(15,0,100,origin());helpers.assert_eq(action,"run_program");helpers.assert_eq(slot,binding);helpers.assert_true(release.ack(true))
				publish('[shortcuts.key_combination_taps]\n[shortcuts.key_combination_holds]\n');helpers.assert_eq(hook.engine,nil);assert_false(manager.is_active())
			end
		end)
	end)
end)
helpers.describe("pair external-boundary ownership",function()
	helpers.it("rechecks the exact frame after a guard retires and replaces its owner",function()
		local state=make();take(state);local _,_,_,frame=process(state,15,0,100);helpers.assert_true(frame.ack(true))
		state.on_read=function()
			state.on_read=nil;state.native:release_all();helpers.assert_true(state.native:ack_retirement(true));helpers.assert_true(state.native:activate())
			process(state,58,1,120)
		end
		local actions=0;assert_false(frame.run(function() actions=actions+1 end,origin()));helpers.assert_eq(actions,0)
		local restored=frame.restore(origin());helpers.assert_eq(rows(restored),"");helpers.assert_eq(state.base.key_refs[29],1)
	end)
	helpers.it("rechecks exact restoration ownership after native read reentrancy",function()
		local state=make();take(state);local _,_,_,frame=process(state,15,0,100);helpers.assert_true(frame.ack(true))
		helpers.assert_true(frame.run(function() end,origin()))
		state.on_read=function() state.on_read=nil;state.native:release_all();helpers.assert_true(state.native:ack_retirement(true));helpers.assert_true(state.native:activate());process(state,58,1,120) end
		local restored=frame.restore(origin());helpers.assert_eq(rows(restored),"");helpers.assert_eq(state.base.key_refs[29],1)
	end)
	helpers.it("resumes baseline letters after exact source-revocation retirement through the actual hook",function()
		local state=make();local emitted,actions={},0
		protected_modules({["platform.input.keyboard_hook"]=false,["hotstrings.engine.device_finder"]={physical_sources=function(devices)
			local out={};for _,device in ipairs(devices) do out[#out+1]={path=device,sysfs="/controlled/physical",name="controlled",physical=true} end;return out
		end}},function()
			local hook=require("platform.input.keyboard_hook");helpers.assert_true(hook.set_remapper(state.native,function() actions=actions+1 end))
			hook._test_drive({{type=1,code=58,value=1,at_ms=0},{type=1,code=15,value=1,at_ms=10},
				{type=1,code=30,value=1,at_ms=20},{type=1,code=30,value=0,at_ms=30}},
				{onEmitRaw=function(code,value) emitted[#emitted+1]=code..":"..value;if code==42 and value==1 then state.bytes='[malformed\n' end;return true end},true)
			helpers.assert_eq(actions,0);helpers.assert_true(table.concat(emitted," "):find("30:1 30:0",1,true)~=nil)
			helpers.assert_eq(state.base.key_refs[29],nil);helpers.assert_eq(state.base.key_refs[42],nil)
		end)
	end)
	helpers.it("keeps baseline output acquisition owned during reentrant native retirement",function()
		local state=make();local accepted,entered
		protected_modules({["platform.input.keyboard_hook"]=false,["hotstrings.engine.device_finder"]={physical_sources=function(devices)
			local out={};for _,device in ipairs(devices) do out[#out+1]={path=device,sysfs="/controlled/physical",name="controlled",physical=true} end;return out
		end}},function()
			local hook=require("platform.input.keyboard_hook");helpers.assert_true(hook.set_remapper(state.native,function() error("stale action must not run") end))
			hook._test_drive({{type=1,code=58,value=1,at_ms=0}}, {onEmitRaw=function(code,value)
				if code==29 and value==1 and not entered then entered=true;accepted=hook.set_remapper(nil) end
				return true
			end},true)
			helpers.assert_true(entered);assert_false(accepted,"output syscall has not returned, so retirement cannot ACK")
			local exact=state.native:release_all();helpers.assert_eq(rows(exact),"29:0");helpers.assert_eq(state.native:release_all(),exact)
			assert_false(state.native:activate())
		end)
	end)
end)

-- Reentrant native getters must not acknowledge a newly fenced owner.
local function terminal_owner(port)
	local state = { armed = false, calls = 0, token = {}, acquired = false }
	local function boundary(name)
		if state.armed and name == port then
			state.calls = state.calls + 1
			if state.calls == 2 then
				state.acquired = state.owner.acquire_configuration(state.token)
			end
		end
	end
	state.owner = Owner.new({ keys = catalog, hold_picker = { modifiers = { "ctrl", "shift", "alt" }, layers = { "nav" } },
		files = { read_with_status = function() return base_text, "ok" end },
		route = function() boundary("route"); return path end,
		is_paused = function() boundary("pause"); return false end,
		changed = function() return true end,
		actions = { is_assignable = function(action) return action == "run_program" end } })
	state.base = Engine.new({ keys = { caps_lock = { tap_action = "enter", hold_modifier = "ctrl", time_activation_seconds = .3 } },
		tap_min_ms = 0, lone_tap_max_ms = 0, one_shot_timeout_ms = 1000 })
	local thresholds = {}; for _, row in ipairs(catalog) do thresholds[row.id] = 300 end
	state.native = Native.new(state.base, state.owner.engine_options(thresholds))
	return state
end
helpers.describe("pair terminal native getter currency", function()
	for _, port in ipairs({ "route", "pause" }) do
		for _, kind in ipairs({ "runtime", "action" }) do
			helpers.it("refuses " .. kind .. " admission when the final " .. port .. " callback acquires a lease", function()
				local state = terminal_owner(port)
				local guard = kind == "runtime" and state.owner.capture_runtime() or state.owner.capture_action(binding, "run_program")
				helpers.assert_true(type(guard) == "function"); state.armed = true
				local accepted = guard()
				helpers.assert_eq(state.calls, 2); helpers.assert_true(state.acquired)
				helpers.assert_true(state.owner.configuration_snapshot(state.token) ~= nil)
				assert_false(accepted, "native callback completed after the captured private currency")
				helpers.assert_true(state.owner.release_configuration(state.token))
			end)
		end
		helpers.it("vetoes actual native pair dispatch after final " .. port .. " reentry", function()
			local state = terminal_owner(port); take(state)
			local lifted, action, slot, frame = process(state, 15, 0, 100)
			helpers.assert_eq(rows(lifted), "42:0 29:0"); helpers.assert_eq(action, "run_program"); helpers.assert_eq(slot, binding)
			helpers.assert_true(frame.ack(true)); state.armed = true
			local calls = 0; local accepted = frame.run(function() calls = calls + 1 end, origin())
			helpers.assert_true(state.acquired); assert_false(accepted); helpers.assert_eq(calls, 0)
			helpers.assert_eq(state.base.key_refs[29], nil)
			helpers.assert_true(state.owner.configuration_snapshot(state.token) ~= nil)
		end)
		helpers.it("vetoes actual native hold restoration after final " .. port .. " reentry", function()
			local state = terminal_owner(port); take(state)
			local _, _, _, frame = process(state, 15, 0, 100); helpers.assert_true(frame.ack(true))
			helpers.assert_true(frame.run(function() end, origin())); state.armed = true
			local restored, receipt = frame.restore(origin())
			helpers.assert_true(state.acquired); helpers.assert_eq(rows(restored), ""); helpers.assert_eq(receipt, nil)
			helpers.assert_eq(state.base.key_refs[29], nil)
			helpers.assert_true(state.owner.configuration_snapshot(state.token) ~= nil)
		end)
	end
end)

helpers.describe("exact staged pair delivery fence",function()
	helpers.it("requires the exact configuration owner and rejects foreign editor and release tokens",function()
		local state=make();local exact,foreign={},{}
		assert_false(state.owner.acquire_delivery_fence(exact))
		helpers.assert_true(state.owner.acquire_configuration(exact))
		helpers.assert_true(state.owner.acquire_delivery_fence(exact))
		assert_false(state.owner.acquire_delivery_fence(foreign));assert_false(state.owner.release_delivery_fence(exact))
		helpers.assert_true(state.owner.release_configuration(exact))
		helpers.assert_eq(state.owner.capture_runtime(),nil);helpers.assert_eq(state.owner.capture_action(binding,"run_program"),nil)
		helpers.assert_eq(state.owner.capture_edit_source(),nil);helpers.assert_eq(state.owner.capture_edit_source(foreign),nil)
		local receipt=state.owner.capture_edit_source(exact);helpers.assert_true(receipt.guard())
		assert_false(state.owner.acquire_configuration(foreign));assert_false(state.owner.release_delivery_fence(foreign))
		helpers.assert_true(state.owner.release_delivery_fence(exact));assert_false(state.owner.owns_delivery_fence(exact))
		helpers.assert_true(state.owner.capture_runtime()() == true)
	end)
	helpers.it("opens delivery with a private-only ACK after staged installation",function()
		local calls=0;local state=make(nil,nil,function() calls=calls+1;return true end);local exact={}
		helpers.assert_true(state.owner.acquire_configuration(exact));helpers.assert_true(state.owner.acquire_delivery_fence(exact))
		helpers.assert_true(state.owner.release_configuration(exact));helpers.assert_eq(calls,2)
		helpers.assert_true(state.owner.release_delivery_fence(exact));helpers.assert_eq(calls,2,"opening delivery must not invoke native callbacks")
		take(state)
	end)
	helpers.it("retains both exact capabilities when staged installation refuses",function()
		local accepted=true;local state=make(nil,nil,function() return accepted end);local exact={}
		helpers.assert_true(state.owner.acquire_configuration(exact));helpers.assert_true(state.owner.acquire_delivery_fence(exact))
		accepted=false;assert_false(state.owner.release_configuration(exact))
		helpers.assert_true(state.owner.owns_configuration(exact));helpers.assert_true(state.owner.owns_delivery_fence(exact))
		assert_false(state.owner.release_delivery_fence(exact));helpers.assert_eq(state.owner.capture_runtime(),nil)
		accepted=true;helpers.assert_true(state.owner.release_configuration(exact));helpers.assert_true(state.owner.release_delivery_fence(exact))
		take(state)
	end)
end)

helpers.describe("pair source receipt after the final native source read",function()
	-- The pause getter is no longer a configuration callback (EDD-1); the
	-- source read is the last one, so a route handed off in it must refuse.
	for _,phase in ipairs({"editor","configuration","matches"}) do
		helpers.it("refuses a same-byte canonical route handoff in the final "..phase.." source read",function()
			local route, armed=path,false;local token={}
			local owner=Owner.new({keys=catalog,hold_picker={modifiers={"shift","alt"},layers={"nav"}},
				files={read_with_status=function()
					if armed then armed=false;route="/controlled/foreign.toml" end
					return base_text,"ok"
				end},route=function() return route end,
				is_paused=function() return false end,changed=function() return true end,actions={is_assignable=function(action) return action=="run_program" end}})
			helpers.assert_true(owner.acquire_configuration(token));helpers.assert_true(owner.acquire_delivery_fence(token))
			if phase=="editor" then helpers.assert_true(owner.release_configuration(token)) end
			armed=true
			local receipt
			if phase=="editor" then receipt=owner.capture_edit_source(token)
			elseif phase=="configuration" then receipt=owner.configuration_source(token)
			else receipt=owner.configuration_source_matches(token,{path=path,status="ok",content=base_text}) end
			helpers.assert_eq(route,"/controlled/foreign.toml","The final source read must cause the handoff")
			if phase=="matches" then assert_false(receipt) else helpers.assert_eq(receipt,nil) end
			helpers.assert_true(owner.owns_delivery_fence(token));helpers.assert_eq(owner.capture_runtime(),nil)
		end)
	end
end)

-- These controls use actual Hook/Reader/Writer/native pair consumers through the
-- explicitly controlled constructor. They provide no kernel or physical proof.
local InputOwnerFixture = require("tests.support.core.input_owner_fixture")
local function input_rows(session)
	local result = {}; for _, row in ipairs(session.rows) do result[#result + 1] = row[1] .. ":" .. row[2] end
	return table.concat(result, " ")
end
local prefix = "29:1 29:0 29:1 29:0"
local function arm_input(session)
	session.pair(); helpers.assert_true(session.armed)
	session.edge("a", 58, 0, 150)
end
helpers.describe("installed input-owner OneShot prerequisite (controlled ports)", function()
	helpers.it("arms only the acknowledged frame without reserving or writing output", function()
		InputOwnerFixture.with_session(nil, function(s)
			s.pair(); helpers.assert_eq(s.action, "one_shot_shift")
			helpers.assert_true(s.armed); helpers.assert_eq(s.before_arm_acquisitions, s.after_arm_acquisitions)
			helpers.assert_eq(input_rows(s), "29:1 29:0 29:1", "Only original frame lift/restore writes occur")
			helpers.assert_true(s.hook.input_owner_current(s.lease))
			helpers.assert_eq(s.hook.capture_input_owner(), nil, "No frame authority outside its callback")
			assert_false(s.hook.arm_one_shot(s.lease), "A used frame cannot arm twice")
		end)
	end)
	helpers.it("consumes exact Shift and key custody through DOWN repeat and final UP", function()
		InputOwnerFixture.with_session(nil, function(s)
			arm_input(s); s.edge("a", 30, 1, 200); s.edge("a", 30, 2, 210); s.edge("a", 30, 0, 250)
			helpers.assert_eq(input_rows(s), prefix .. " 42:1 30:1 30:2 30:0 42:0")
			helpers.assert_eq(#s.writer.output_view(s.output).down, 0); helpers.assert_eq(s.base:input_arm_state(), nil)
			assert_false(s.hook.input_owner_current(s.lease)); helpers.assert_true(s.hook.isRunning())
			s.edge("a", 30, 1, 300); s.edge("a", 30, 0, 350)
			helpers.assert_eq(input_rows(s), prefix .. " 42:1 30:1 30:2 30:0 42:0 30:1 30:0")
		end)
	end)
	helpers.it("rejects copied scalar Writer and ordinary Recorder authority", function()
		InputOwnerFixture.with_session(nil, function(s)
			for _, foreign in ipairs({ {}, { ready = true, source = s.paths.a, generation = 1 }, s.output, s.engine }) do
				assert_false(s.hook.arm_one_shot(foreign)); assert_false(s.hook.input_owner_current(foreign))
			end
			helpers.assert_eq(s.base.one_shot_until, nil)
			s.pair(); helpers.assert_true(s.armed)
			assert_false(s.hook.input_owner_current({})); s.lease.ready = true
			assert_false(s.hook.input_owner_current(s.lease))
		end)
		local broker = require("platform.input.modifier_broker").controlled(); assert_false(broker.output_current())
	end)
	helpers.it("leaves ordinary custom Reader callbacks usable without issuing an input lease", function()
		InputOwnerFixture.with_session({ custom_reader = true }, function(s)
			s.pair(); helpers.assert_eq(s.action, "one_shot_shift"); helpers.assert_eq(s.lease, nil)
			assert_false(s.armed); helpers.assert_eq(s.base.one_shot_until, nil)
			s.edge("a", 58, 0, 150); s.edge("a", 30, 1, 200); s.edge("a", 30, 0, 250)
			helpers.assert_eq(input_rows(s), prefix .. " 30:1 30:0")
		end)
	end)
	helpers.it("expires on the original input clock and does not shift the later key", function()
		InputOwnerFixture.with_session(nil, function(s)
			arm_input(s); s.edge("a", 30, 1, 1200); s.edge("a", 30, 0, 1250)
			helpers.assert_eq(input_rows(s), prefix .. " 30:1 30:0"); helpers.assert_eq(s.base:input_arm_state(), nil)
		end)
	end)
	helpers.it("cancels cross-device consumption without admitting a pair or shifting its key", function()
		InputOwnerFixture.with_session(nil, function(s)
			arm_input(s); s.edge("b", 30, 1, 200); s.edge("b", 30, 0, 250)
			helpers.assert_eq(input_rows(s), prefix .. " 30:1 30:0"); helpers.assert_eq(s.base.one_shot_until, nil)
		end)
	end)
	for _, phase in ipairs({ "configuration", "output", "text", "plan" }) do
		helpers.it("joins actual Reader retirement after the final " .. phase .. " callback", function()
			local options, triggered = {}, false
			local function revoke(s)
				if s.revoke and not triggered then triggered = true; assert(s.reader.ungrab("keyboard:" .. s.paths.a)) end
			end
			options[({ configuration = "on_guard", output = "on_output_view", text = "on_text", plan = "on_plan" })[phase]] = revoke
			InputOwnerFixture.with_session(options, function(s)
				if phase == "configuration" or phase == "output" then
					options.on_action = function() s.revoke = true end
					s.pair(); helpers.assert_true(triggered); assert_false(s.armed); helpers.assert_eq(s.base.one_shot_until, nil)
				else
					arm_input(s); s.revoke = true; s.edge("a", 30, 1, 200)
					helpers.assert_true(triggered); helpers.assert_eq(input_rows(s), prefix, "No new DOWN from the retired source")
				end
			end)
		end)
	end
	helpers.it("blocks reentrant publication of the same frame while its guard is running", function()
		local options = {}; local observed
		options.on_guard = function(s)
			if s.reenter and s.lease and not observed then observed = { s.hook.arm_one_shot(s.lease) } end
		end
		options.on_action = function(s) s.reenter = true end
		InputOwnerFixture.with_session(options, function(s)
			s.pair(); helpers.assert_true(s.armed); helpers.assert_true(observed ~= nil); assert_false(observed[1])
			helpers.assert_eq(s.before_arm_acquisitions, s.after_arm_acquisitions)
		end)
	end)
	helpers.it("withdraws after acknowledged Shift DOWN and releases only its original holder", function()
		local options = {}; options.after_sync = function(s, code, value)
			if code == 42 and value == 1 then options.after_sync = nil; assert(s.reader.ungrab("keyboard:" .. s.paths.a)) end
		end
		InputOwnerFixture.with_session(options, function(s)
			arm_input(s); s.edge("a", 30, 1, 200)
			helpers.assert_eq(input_rows(s), prefix .. " 42:1 42:0")
			assert_false(s.hook.isRunning()); helpers.assert_eq(#s.writer.output_view(s.output).down, 0)
		end)
	end)
	helpers.it("retains debt and retires the original channel when inverse SYN is refused", function()
		local options = {}
		options.after_sync = function(s, code, value)
			if code == 42 and value == 1 then options.after_sync = nil; s.revoke = true; assert(s.reader.ungrab("keyboard:" .. s.paths.a)) end
		end
		options.fail_sync = function(s, code, value) return s.revoke and code == 42 and value == 0 end
		InputOwnerFixture.with_session(options, function(s)
			arm_input(s); s.edge("a", 30, 1, 200)
			helpers.assert_eq(input_rows(s), prefix .. " 42:1 42:0"); assert_false(s.hook.isRunning())
			helpers.assert_eq(s.writer.output_view(s.output), nil); helpers.assert_true(s.broker.has_debt())
		end)
	end)
	helpers.it("refuses the old broker after the actual Writer closes and reopens", function()
		InputOwnerFixture.with_session(nil, function(s)
			helpers.assert_true(s.broker.output_current()); helpers.assert_true(s.writer.close_owned(s.output))
			helpers.assert_true(s.writer.open()); local successor = assert(s.writer.capture_output())
			assert_false(s.broker.output_current()); s.pair(); helpers.assert_eq(s.armed, nil, "Stale output cannot acknowledge the action frame")
			helpers.assert_eq(s.base.one_shot_until, nil); helpers.assert_true(s.writer.output_view(successor) ~= nil)
			helpers.assert_true(s.writer.close_owned(successor))
		end)
	end)
	for _, replacement in ipairs({ "reader", "writer", "engine", "issuer", "lease", "configuration", "tap_hold_epoch", "classification", "hook" }) do
		helpers.it("refuses observed " .. replacement .. " replacement before a new DOWN", function()
			InputOwnerFixture.with_session(nil, function(s)
				arm_input(s)
				if replacement == "reader" then s.reader.source_current = function() return true end
				elseif replacement == "writer" then s.writer.output_view = function() return { down = {}, write_epoch = 4 } end
				elseif replacement == "engine" then s.base.plan_text = function() return { { keycode = 30, mods = { "shift" } } } end
				elseif replacement == "issuer" then require("keyboard.engine.keys.combination_engine").input_owner_current = function() return true end
				elseif replacement == "lease" then setmetatable(s.lease, {})
				elseif replacement == "configuration" then s.paused = true
				elseif replacement == "classification" then require("hotstrings.engine.device_finder").physical_sources = function() return {} end
				elseif replacement == "hook" then s.hook.arm_one_shot = function() return true end
				else helpers.assert_true(s.engine:set_tap_holds_enabled(false)); helpers.assert_true(s.engine:set_tap_holds_enabled(true)) end
				assert_false(s.hook.input_owner_current(s.lease))
				s.edge("a", 30, 1, 200); s.edge("a", 30, 0, 250)
				for _, row in ipairs(s.rows) do helpers.assert_true(row[1] ~= 42, "Revoked input ownership cannot deliver a new synthetic Shift") end
			end)
		end)
	end
	helpers.it("keeps the consumed key's original output retirement after remapper withdrawal", function()
		local options = {}; options.after_sync = function(s, code, value)
			if code == 42 and value == 1 then options.after_sync = nil; s.hook.set_remapper(nil) end
		end
		InputOwnerFixture.with_session(options, function(s)
			arm_input(s); s.edge("a", 30, 1, 200)
			helpers.assert_eq(input_rows(s), prefix .. " 42:1 42:0")
			local view = s.writer.output_view(s.output)
			helpers.assert_true(view == nil or #view.down == 0, "Exact original output is settled or retired")
			assert_false(s.hook.input_owner_current(s.lease))
		end)
	end)
	helpers.it("an original observer refuses closed capability copies busy sessions and export rebinding", function()
		InputOwnerFixture.with_session(nil, function(s)
			local Custody = require("platform.input.modifier_custody")
			local exact = Custody.new(s.writer, s.output); helpers.assert_true(exact.output_current())
			local copied = {}; local view = s.writer.output_view(s.output)
			helpers.assert_eq(Custody.new(s.writer, copied), nil)
			local session = assert(exact.begin()); assert_false(exact.output_current()); helpers.assert_true(session.finish())
			helpers.assert_true(exact.output_current()); local old = s.writer.output_view
			s.writer.output_view = function() return view end; assert_false(exact.output_current()); s.writer.output_view = old
			helpers.assert_true(exact.output_current())
		end)
	end)
	helpers.it("the original observer refuses a getter that reenters then returns its old view", function()
		InputOwnerFixture.with_session(nil, function(s)
			local Custody = require("platform.input.modifier_custody"); local exact, reenter
			local original = s.writer.output_view
			local ports = { capture_output_observer = s.writer.capture_output_observer, output_view = function(cap)
				local view = original(cap)
				if reenter then reenter = false; local session = assert(exact.begin()); assert(session.finish()) end
				return view
			end }
			for _, name in ipairs({ "acquire_transaction", "transaction_view", "commit_transaction" }) do ports[name] = s.writer[name] end
			exact = assert(Custody.new(ports, s.output)); helpers.assert_true(exact.output_current())
			reenter = true; assert_false(exact.output_current(), "A prior successful observation cannot survive a new custody cycle")
			helpers.assert_true(exact.output_current())
		end)
	end)
end)

helpers.describe("original Reader source lifetime (controlled constructor)", function()
	helpers.it("spends an unchanged title without inventing a synthetic delivery debt", function()
		InputOwnerFixture.with_session(nil, function(s)
			package.loaded["layouts.adapters.xkb_capture"].peek_text = function(code) return code == 30 and "1" or nil end
			arm_input(s); s.edge("a", 30, 1, 200); s.edge("a", 30, 0, 250)
			helpers.assert_eq(s.base:input_arm_state(), nil); helpers.assert_eq(input_rows(s), prefix .. " 30:1 30:0")
			s.edge("a", 58, 1, 400); s.edge("a", 15, 1, 410); s.edge("a", 15, 0, 500)
			helpers.assert_true(s.armed, "A new acknowledged frame may arm after a logical-only spend")
		end)
	end)
	helpers.it("keeps scripted Reader source lifetime explicitly unavailable", function()
		local fake = require("tests.fakes").evdev_reader()
		helpers.assert_eq(fake.capture_source_owner(), nil); assert_false(fake.source_owner_current({})); assert_false(fake.retire_source({}))
	end)
	helpers.it("rejects copied input source leases and keeps mutation authority in the acknowledged Hook frame", function()
		InputOwnerFixture.with_session(nil, function(s)
			local source = assert(s.reader.capture_source_owner("keyboard:" .. s.paths.a))
			helpers.assert_true(s.reader.source_owner_current(source)); assert_false(s.reader.source_owner_current({}))
			assert_false(s.reader.retire_source({})); assert_false(s.hook.arm_one_shot(source)); helpers.assert_eq(s.base.one_shot_until, nil)
		end)
	end)
	helpers.it("can retire its original ungrabbed descriptor without reviving input currency", function()
		InputOwnerFixture.with_session(nil, function(s)
			local source = assert(s.reader.capture_source_owner("keyboard:" .. s.paths.a))
			helpers.assert_true(s.reader.ungrab("keyboard:" .. s.paths.a)); assert_false(s.reader.source_owner_current(source))
			helpers.assert_true(s.reader.retire_source(source)); assert_false(s.reader.is_open("keyboard:" .. s.paths.a))
			helpers.assert_true(s.reader.retire_source(source), "A prior exact close ACK stays settled")
		end)
	end)
	helpers.it("does not retry unresolved original close debt", function()
		InputOwnerFixture.with_session({ fail_reader_close = true }, function(s)
			local source = assert(s.reader.capture_source_owner("keyboard:" .. s.paths.a))
			assert_false(s.reader.retire_source(source)); assert_false(s.reader.retire_source(source))
			helpers.assert_true(s.reader.has_native_origin_debt()); assert_false(s.reader.source_owner_current(source))
		end)
	end)
	for _, id in ipairs({ "a", "b" }) do
		helpers.it("preserves the reopened " .. id .. " source even when the same numeric FD is reused", function()
			local options = { recycle_descriptor = true }
			options.after_sync = function(s, code, value)
				if code == 42 and value == 1 then
					options.after_sync = nil
					local slot, previous = "keyboard:" .. s.paths[id], s.descriptor(id)
					s.old_source = assert(s.reader.capture_source_owner(slot))
					helpers.assert_true(s.reader.close(slot)); helpers.assert_true(s.reader.open(s.paths[id], slot)); helpers.assert_true(s.reader.grab(slot))
					s.new_source = assert(s.reader.capture_source_owner(slot))
					helpers.assert_eq(s.descriptor(id), previous, "Controlled constructor must actually recycle the numeric FD")
				end
			end
			InputOwnerFixture.with_session(options, function(s)
				arm_input(s); s.edge("a", 30, 1, 200)
				helpers.assert_eq(input_rows(s), prefix .. " 42:1 42:0"); assert_false(s.hook.isRunning())
				helpers.assert_true(s.reader.is_open("keyboard:" .. s.paths[id])); helpers.assert_true(s.reader.source_owner_current(s.new_source))
				assert_false(s.reader.source_owner_current(s.old_source)); helpers.assert_true(s.reader.retire_source(s.old_source))
				helpers.assert_true(s.reader.source_owner_current(s.new_source), "Old original retirement never acquires successor rights")
				helpers.assert_eq(#s.writer.output_view(s.output).down, 0)
				helpers.assert_true(s.reader.retire_source(s.new_source))
			end)
		end)
	end
	helpers.it("source retirement never invokes a rebound public slot closer", function()
		InputOwnerFixture.with_session(nil, function(s)
			local source = assert(s.reader.capture_source_owner("keyboard:" .. s.paths.a))
			local called = false; s.reader.close = function() called = true; return true end
			helpers.assert_true(s.reader.retire_source(source)); assert_false(called); assert_false(s.reader.is_open("keyboard:" .. s.paths.a))
		end)
	end)
end)

helpers.describe("original input issuer export fences (controlled ports)", function()
	for _, name in ipairs({ "capture_input_owner", "input_owner_current", "arm_one_shot", "set_remapper", "stop", "emergency_stop" }) do
		for _, mode in ipairs({ "missing", "replaced" }) do
			helpers.it("refuses a " .. mode .. " original Hook " .. name .. " before frame capture", function()
				InputOwnerFixture.with_session(nil, function(s)
					local original = s.hook[name]
					s.hook[name] = mode == "replaced" and function() return true end or nil
					local ok, err = pcall(function()
						s.pair(); helpers.assert_true(not s.armed); helpers.assert_eq(s.base.one_shot_until, nil)
						helpers.assert_eq(input_rows(s), "29:1 29:0 29:1")
					end)
					s.hook[name] = original; helpers.assert_true(ok, err)
				end)
			end)
		end
	end
	for _, name in ipairs({ "process", "tick", "activity", "handles", "release_all", "take_custody", "output_holder",
		"combination_hold", "combination_release", "combination_lift", "combination_restore", "arm_one_shot", "input_arm_state", "clear_input_arm" }) do
		helpers.it("refuses rebound base export " .. name .. " after arm", function()
			InputOwnerFixture.with_session(nil, function(s)
				arm_input(s); local actual = require("tap_hold.engine.engine"); local original = actual[name]
				actual[name] = function() return { { code = 99, value = 1 } } end
				local current = s.hook.input_owner_current(s.lease)
				actual[name] = original; assert_false(current)
			end)
		end)
	end
	for _, target in ipairs({ "instance", "base_metatable", "owner_metatable" }) do
		helpers.it("refuses replaced " .. target .. " dispatch identity", function()
			InputOwnerFixture.with_session(nil, function(s)
				arm_input(s)
				local object = target == "instance" and s.base or getmetatable(target == "base_metatable" and s.base or s.engine)
				local name = target == "instance" and "process" or "__index"; local original = rawget(object, name)
				object[name] = function() return { { code = 99, value = 1 } } end
				local current = s.hook.input_owner_current(s.lease)
				object[name] = original; assert_false(current)
			end)
		end)
	end
	for _, target in ipairs({ "process", "release_all", "native_release_all", "hook_cleanup" }) do
		helpers.it("withdraws exact acknowledged Shift after " .. target .. " changes during SYN callback", function()
			local options, restore = {}, nil
			options.after_sync = function(s, code, value)
				if code ~= 42 or value ~= 1 then return end
				options.after_sync = nil
				local object = target == "hook_cleanup" and s.hook or target == "native_release_all" and s.engine
					or require("tap_hold.engine.engine")
				local name = target == "hook_cleanup" and "emergency_stop" or target == "native_release_all" and "release_all" or target
				local original = object[name]; local calls = 0
				object[name] = function() calls = calls + 1; return { { code = 99, value = 1 } } end
				restore = function() object[name] = original; helpers.assert_eq(calls, 0, "Cleanup must retain original dispatch and inverse") end
			end
			InputOwnerFixture.with_session(options, function(s)
				arm_input(s); s.edge("a", 30, 1, 200)
				if restore then restore() end
				helpers.assert_eq(input_rows(s), prefix .. " 42:1 42:0")
				assert_false(s.hook.isRunning()); helpers.assert_eq(#s.writer.output_view(s.output).down, 0)
				assert_false(s.reader.is_grabbed("keyboard:" .. s.paths.a)); assert_false(s.reader.is_grabbed("keyboard:" .. s.paths.b))
			end)
		end)
	end
end)

helpers.describe("original output lifetime terminal settlement (controlled ports)", function()
	helpers.it("settles only the old consumed retirement after exact destroy and close ACK", function()
		InputOwnerFixture.with_session(nil, function(s)
			arm_input(s); s.edge("a", 30, 1, 200)
			local current, terminal = s.writer.capture_output_observer(s.output)
			helpers.assert_eq(type(current), "function"); helpers.assert_eq(type(terminal), "function")
			assert_false(terminal(s.output)); assert_false(s.broker.output_retired())
			helpers.assert_true(s.writer.close_owned(s.output)); helpers.assert_true(terminal(s.output))
			helpers.assert_true(s.broker.output_retired()); helpers.assert_true(s.writer.open()); s.successor = assert(s.writer.capture_output())
			assert_false(terminal(s.successor)); assert_false(terminal({})); assert_false(current(s.output, 6, { 30, 42 }))
			s.edge("a", 30, 2, 210); assert_false(s.hook.isRunning())
			helpers.assert_true(s.hook.set_remapper(nil)); helpers.assert_true(s.writer.output_current(s.successor))
			helpers.assert_eq(#s.writer.output_view(s.successor).down, 0)
			helpers.assert_eq(input_rows(s), prefix .. " 42:1 30:1", "Destroyed old channel cannot emit repeat or inverse through successor")
			helpers.assert_true(s.writer.emit_owned(s.successor, 45, 1)); helpers.assert_true(s.writer.emit_owned(s.successor, 45, 0))
			helpers.assert_eq(input_rows(s), prefix .. " 42:1 30:1 45:1 45:0")
		end)
	end)
	for _, phase in ipairs({ "destroy", "close" }) do
		helpers.it("does not report terminal ACK inside the pending " .. phase .. " callback", function()
			local options = {}; local terminal, observed = nil, false
			options["output_" .. phase] = function(s)
				if terminal then observed = true; assert_false(terminal(s.output)); assert_false(s.broker.output_retired()) end
				return true
			end
			InputOwnerFixture.with_session(options, function(s)
				local ignored; ignored, terminal = s.writer.capture_output_observer(s.output)
				helpers.assert_true(s.writer.close_owned(s.output)); helpers.assert_true(observed); helpers.assert_true(terminal(s.output))
			end)
		end)
	end
	for _, verdict in ipairs({ "destroy_only", "close_only", "close_unknown", "close_EINTR", "destroy_throw" }) do
		helpers.it("retains exact retirement refusal for " .. verdict .. " without retry", function()
			local options = {}
			options.output_destroy = function()
				if verdict == "destroy_throw" then error("controlled ioctl uncertainty") end
				return verdict ~= "close_only"
			end
			options.output_close = function()
				if verdict == "close_unknown" then return nil end
				if verdict == "close_EINTR" then error("controlled EINTR") end
				return verdict ~= "destroy_only"
			end
			InputOwnerFixture.with_session(options, function(s)
				arm_input(s); s.edge("a", 30, 1, 200)
				local ignored, terminal = s.writer.capture_output_observer(s.output)
				assert_false(s.writer.close_owned(s.output)); assert_false(terminal(s.output)); assert_false(s.broker.output_retired())
				assert_false(s.writer.close_owned(s.output)); helpers.assert_eq(s.output_closes, 1); helpers.assert_eq(s.output_destroys, 1)
				s.edge("a", 30, 2, 210); assert_false(s.hook.isRunning())
				assert_false(s.hook.set_remapper(nil)); helpers.assert_true(s.writer.has_output_debt())
				helpers.assert_eq(s.output_closes, 1); helpers.assert_eq(s.output_destroys, 1)
			end)
		end)
	end
	helpers.it("old captured terminal proof survives export replacement without borrowing it", function()
		InputOwnerFixture.with_session(nil, function(s)
			arm_input(s); s.edge("a", 30, 1, 200)
			local factory = s.writer.capture_output_observer; local ignored, terminal = factory(s.output)
			local positive_current, positive_terminal = function() return true end, function() return true end
					s.writer.capture_output_observer = function() return positive_current, positive_terminal end
			assert_false(s.broker.output_current()); assert_false(s.broker.output_retired())
			helpers.assert_true(s.writer.close_owned(s.output)); helpers.assert_true(terminal(s.output)); helpers.assert_true(s.broker.output_retired())
			s.writer.capture_output_observer = factory
			helpers.assert_true(s.writer.open()); s.successor = assert(s.writer.capture_output())
			s.edge("a", 30, 2, 210); helpers.assert_true(s.hook.set_remapper(nil)); helpers.assert_true(s.writer.output_current(s.successor))
		end)
	end)
	helpers.it("a destroyed successor cannot settle the still-open original issuer", function()
		InputOwnerFixture.with_session(nil, function(s)
			local ignored, terminal = s.writer.capture_output_observer(s.output)
			assert_false(terminal({})); assert_false(s.broker.output_retired())
			-- A separately issued Writer has its own real private terminal record.
			local old = package.loaded["platform.input.uinput_writer"]; package.loaded["platform.input.uinput_writer"] = nil
			local other = require("platform.input.uinput_writer"); other._set_backend({ open = function() return 7 end,
				close = function() return true end, ioctl = function() return true end, write = function() return true end })
			helpers.assert_true(other.open()); local cap = assert(other.capture_output()); local current, foreign = other.capture_output_observer(cap)
			helpers.assert_true(other.close_owned(cap)); helpers.assert_true(foreign(cap)); assert_false(foreign(s.output)); assert_false(terminal(cap))
			package.loaded["platform.input.uinput_writer"] = old
			assert_false(s.broker.output_retired()); helpers.assert_true(s.writer.output_current(s.output))
		end)
	end)
	helpers.it("settlement uses original issuer ACK when the owner export is replaced", function()
		InputOwnerFixture.with_session(nil, function(s)
			arm_input(s); s.edge("a", 30, 1, 200)
			local original = s.engine.ack_retirement; local called = false
			s.engine.ack_retirement = function() called = true; return true end
			helpers.assert_true(s.writer.close_owned(s.output)); helpers.assert_true(s.writer.open()); s.successor = assert(s.writer.capture_output())
			s.edge("a", 30, 2, 210); assert_false(called)
			s.engine.ack_retirement = original; helpers.assert_true(s.hook.set_remapper(nil))
			helpers.assert_true(s.writer.output_current(s.successor))
		end)
	end)
end)

helpers.describe("original output observer constructor provenance (controlled ports)", function()
	for _, mode in ipairs({ "positive_factory", "missing_issuer", "borrowed_factory", "rebound_capture", "borrowed_fresh_capture" }) do
		helpers.it("ordinary controlled output cannot mint input proof through " .. mode, function()
			local options = {}
			options.before_hook = function(s)
				local capture, factory = s.writer.capture_output, s.writer.capture_output_observer
				if mode == "positive_factory" then
					s.writer.capture_output_observer = function() return function() return true end, function() return true end end
				elseif mode == "missing_issuer" then s.writer.capture_output = function() local cap = capture(); return cap end
				elseif mode == "rebound_capture" then s.writer.capture_output = function() return capture() end
				elseif mode == "borrowed_fresh_capture" then
					helpers.assert_true(s.writer.close_owned(s.output)); helpers.assert_true(s.writer.open())
					s.output = assert(capture()); s.writer.capture_output = function() return s.output, factory end
				else
					local other = helpers.fresh_module("platform.input.uinput_writer")
					s.writer.capture_output_observer = other.capture_output_observer
				end
				s.restore_factory = function() s.writer.capture_output, s.writer.capture_output_observer = capture, factory end
			end
			InputOwnerFixture.with_session(options, function(s)
				assert_false(s.broker.output_current()); assert_false(s.broker.output_retired())
				s.pair(); helpers.assert_true(not s.armed); helpers.assert_eq(s.base.one_shot_until, nil)
				helpers.assert_eq(input_rows(s), "29:1 29:0 29:1")
				s.restore_factory()
			end)
		end)
	end
	helpers.it("cannot redeem a captured terminal closure using a successor factory result", function()
		InputOwnerFixture.with_session(nil, function(s)
			local cap, factory = s.writer.capture_output(); helpers.assert_eq(cap, s.output); helpers.assert_eq(factory, s.writer.capture_output_observer)
			local ignored, original = factory(cap); assert_false(original({})); assert_false(s.broker.output_retired())
			helpers.assert_true(s.writer.close_owned(s.output)); helpers.assert_true(s.writer.open()); s.successor = assert(s.writer.capture_output())
			local current, fresh = factory(s.successor); assert_false(fresh(s.output)); assert_false(original(s.successor))
			helpers.assert_true(original(s.output)); helpers.assert_true(s.broker.output_retired()); assert_false(fresh(s.successor))
		end)
	end)
end)

helpers.describe("original installed broker observer binding (controlled ports)", function()
	for _, name in ipairs({ "view", "has_debt", "output_current", "output_retired", "retire" }) do
		helpers.it("refuses pre-frame replacement of original broker " .. name, function()
			InputOwnerFixture.with_session(nil, function(s)
				local original = s.broker[name]; s.broker[name] = function() return true end
				local ok, err = pcall(function() s.pair(); helpers.assert_true(not s.armed); helpers.assert_eq(s.base.one_shot_until, nil) end)
				s.broker[name] = original; helpers.assert_true(ok, err)
			end)
		end)
	end
	helpers.it("retains original terminal proof when its public method changes after consumption", function()
		InputOwnerFixture.with_session(nil, function(s)
			arm_input(s); s.edge("a", 30, 1, 200)
			local original = s.broker.output_retired; s.broker.output_retired = function() return true end
			helpers.assert_true(s.writer.close_owned(s.output)); helpers.assert_true(s.writer.open()); s.successor = assert(s.writer.capture_output())
			s.edge("a", 30, 2, 210); s.broker.output_retired = original
			helpers.assert_true(s.hook.set_remapper(nil)); helpers.assert_true(s.writer.output_current(s.successor))
		end)
	end)
end)

helpers.describe("terminal proof refusal after consumed broker export retirement", function()
 helpers.it("a public positive terminal lambda cannot settle a failed original destroy", function()
  local options={output_destroy=function()return false end}
  InputOwnerFixture.with_session(options,function(s)
   arm_input(s);s.edge("a",30,1,200)
   assert_false(s.writer.close_owned(s.output))
   local original=s.broker.output_retired;s.broker.output_retired=function()return true end
   s.edge("a",30,2,210);s.broker.output_retired=original
   assert_false(s.hook.isRunning());assert_false(s.hook.set_remapper(nil))
   helpers.assert_true(s.writer.has_output_debt());helpers.assert_eq(s.output_closes,1);helpers.assert_eq(s.output_destroys,1)
  end)
 end)
end)

helpers.describe("original Reader issuer lineage before Hook construction (controlled ports)", function()
 for _,name in ipairs({"capture_source_owner","source_owner_current","retire_source"}) do
  helpers.it("a replaced original "..name.." cannot become input or cleanup authority",function()
   local options={before_hook=function(s)
    local original=s.reader[name];s.restore_reader=function()s.reader[name]=original end
    s.reader[name]=name=="capture_source_owner" and function(...)return original(...)end or function()return true end
   end}
   InputOwnerFixture.with_session(options,function(s)
    s.pair();helpers.assert_true(not s.armed);helpers.assert_eq(s.base.one_shot_until,nil)
    helpers.assert_eq(input_rows(s),"29:1 29:0 29:1");s.restore_reader()
   end)
  end)
 end
 helpers.it("a source receipt without its original observer retains only ordinary event compatibility",function()
  local options={before_hook=function(s)
   local original=s.reader.capture_source_owner;s.restore_reader=function()s.reader.capture_source_owner=original end
   s.reader.capture_source_owner=function(...)local lease=original(...);return lease end
  end}
  InputOwnerFixture.with_session(options,function(s)
   s.pair();helpers.assert_true(not s.armed);s.edge("a",58,0,150);s.edge("a",30,1,200);s.edge("a",30,0,250)
   helpers.assert_eq(input_rows(s),prefix.." 30:1 30:0");s.restore_reader()
  end)
 end)
 helpers.it("the source issuer rejects copied receipts functions and a borrowed source observer",function()
  InputOwnerFixture.with_session(nil,function(s)
   local lease,observer=s.reader.capture_source_owner("keyboard:"..s.paths.a)
   local foreign,other=s.reader.capture_source_owner("keyboard:"..s.paths.b)
   local capture,current,retire=s.reader.capture_source_owner,s.reader.source_owner_current,s.reader.retire_source
   helpers.assert_true(observer(lease,capture,current,retire));assert_false(observer({},capture,current,retire))
   assert_false(observer(foreign,capture,current,retire));assert_false(other(lease,capture,current,retire))
   assert_false(observer(lease,function(...)return capture(...)end,current,retire))
   assert_false(observer(lease,capture,function()return true end,retire));assert_false(observer(lease,capture,current,function()return true end))
  end)
 end)
 helpers.it("source lineage is not revived by a successor with a recycled descriptor",function()
  InputOwnerFixture.with_session({recycle_descriptor=true},function(s)
   local slot="keyboard:"..s.paths.a;local fd=s.descriptor("a");local lease,observer=s.reader.capture_source_owner(slot)
   helpers.assert_true(s.reader.retire_source(lease));helpers.assert_true(s.reader.open(s.paths.a,slot));helpers.assert_true(s.reader.grab(slot))
   helpers.assert_eq(s.descriptor("a"),fd);local fresh,other=s.reader.capture_source_owner(slot)
   assert_false(observer(lease,s.reader.capture_source_owner,s.reader.source_owner_current,s.reader.retire_source))
   helpers.assert_true(other(fresh,s.reader.capture_source_owner,s.reader.source_owner_current,s.reader.retire_source))
   assert_false(other(lease,s.reader.capture_source_owner,s.reader.source_owner_current,s.reader.retire_source))
   helpers.assert_true(s.reader.retire_source(lease));helpers.assert_true(s.reader.source_owner_current(fresh))
  end)
 end)
 helpers.it("passive event receipt collection cannot mint authority and keeps genuine receipts compatible",function()
  local options={before_hook=function(s)
   local original=s.reader.capture_event;s.observed=0
   s.reader.capture_event=function(...)s.observed=s.observed+1;return original(...)end
  end}
  InputOwnerFixture.with_session(options,function(s)
   arm_input(s);s.edge("a",30,1,200);s.edge("a",30,0,250)
   helpers.assert_true(s.observed>0);helpers.assert_eq(input_rows(s),prefix.." 42:1 30:1 30:0 42:0")
  end)
 end)
 helpers.it("postframe public retirement replacement cannot steal captured original source cleanup",function()
  InputOwnerFixture.with_session(nil,function(s)
   arm_input(s);s.edge("a",30,1,200)
   local original=s.reader.retire_source;local called=false;s.reader.retire_source=function()called=true;return true end
   s.edge("a",30,2,210);s.reader.retire_source=original
   assert_false(called);assert_false(s.hook.isRunning());assert_false(s.reader.is_grabbed("keyboard:"..s.paths.a))
   assert_false(s.reader.is_grabbed("keyboard:"..s.paths.b));helpers.assert_eq(#s.writer.output_view(s.output).down,0)
  end)
 end)
end)

helpers.describe("actual event issuer joins original source observer (controlled ports)", function()
 for _,mode in ipairs({"positive_observer","positive_current_and_observer"}) do
  helpers.it("a rebound getter cannot issue "..mode.." as original input authority",function()
   local options={before_hook=function(s)
    local capture,current=s.reader.capture_source_owner,s.reader.source_owner_current
    s.restore_reader=function()s.reader.capture_source_owner,s.reader.source_owner_current=capture,current end
    s.reader.capture_source_owner=function(...)local lease=capture(...);return lease,function()return true end end
    if mode=="positive_current_and_observer" then s.reader.source_owner_current=function()return true end end
   end}
   InputOwnerFixture.with_session(options,function(s)
    s.pair();helpers.assert_true(not s.armed);helpers.assert_eq(s.base.one_shot_until,nil)
    helpers.assert_eq(input_rows(s),"29:1 29:0 29:1");s.restore_reader()
   end)
  end)
 end
 helpers.it("actual event origin authenticates only its exact registered source observer",function()
  local options={before_hook=function(s)
   local original=s.reader.capture_event
   s.reader.capture_event=function(...)local origin=original(...);s.last_origin=origin;return origin end
  end}
  InputOwnerFixture.with_session(options,function(s)
   s.pair();helpers.assert_true(s.armed)
   local lease,observer=s.reader.capture_source_owner("keyboard:"..s.paths.a)
   local foreign,other=s.reader.capture_source_owner("keyboard:"..s.paths.b)
   local capture,current,retire=s.reader.capture_source_owner,s.reader.source_owner_current,s.reader.retire_source
   helpers.assert_true(s.reader.source_current(s.last_origin))
   helpers.assert_true(s.reader.source_current(s.last_origin,lease,observer,capture,current,retire))
   assert_false(s.reader.source_current({},lease,observer,capture,current,retire))
   assert_false(s.reader.source_current(s.last_origin,{},observer,capture,current,retire))
   assert_false(s.reader.source_current(s.last_origin,foreign,other,capture,current,retire))
   assert_false(s.reader.source_current(s.last_origin,lease,other,capture,current,retire))
   assert_false(s.reader.source_current(s.last_origin,lease,function()return true end,capture,current,retire))
   assert_false(s.reader.source_current(s.last_origin,lease,observer,function(...)return capture(...)end,current,retire))
   assert_false(s.reader.source_current(s.last_origin,lease,observer,capture,function()return true end,retire))
   assert_false(s.reader.source_current(s.last_origin,lease,observer,capture,current,function()return true end))
  end)
 end)
end)

helpers.describe("cold installed input authority bootstrap (controlled ports)", function()
 helpers.it("the genuine Hook and Reader load before programmable backend callbacks",function()
  InputOwnerFixture.with_session({before_hook=function(s)
   helpers.assert_eq(package.loaded["platform.input.keyboard_hook"],s.hook)
   helpers.assert_eq(s.bootstrap,"cold-hook-before-backend")
  end},function(s)
   arm_input(s);helpers.assert_eq(s.before_arm_acquisitions,s.after_arm_acquisitions)
   s.edge("a",30,1,200);s.edge("a",30,0,250)
   helpers.assert_eq(input_rows(s),prefix.." 42:1 30:1 30:0 42:0")
  end)
 end)
 for _,mode in ipairs({"genuine_preloaded","all_positive_preloaded","all_positive_after_cold_load"}) do
  helpers.it("cannot certify "..mode.." through mutable public authority ports",function()
   local options={late_reader=mode~="all_positive_after_cold_load"}
   if mode~="genuine_preloaded" then options.before_hook=function(s)
    local capture,source,view=s.reader.capture_source_owner,s.reader.source_current,s.reader.event_view
    s.restore_reader=function()s.reader.capture_source_owner,s.reader.source_current,s.reader.event_view=capture,source,view end
    s.reader.capture_source_owner=function(...)local cap=capture(...);return cap,function()return true end end
    s.reader.source_current=function()return true end
    s.reader.event_view=function(...)return view(...),function()return true end end
   end end
   InputOwnerFixture.with_session(options,function(s)
    s.pair();helpers.assert_true(not s.armed);helpers.assert_eq(s.base.one_shot_until,nil)
    s.edge("a",58,0,150);s.edge("a",30,1,200);s.edge("a",30,0,250)
    helpers.assert_eq(input_rows(s),prefix.." 30:1 30:0")
    helpers.assert_true(s.hook.isRunning());if s.restore_reader then s.restore_reader()end
   end)
  end)
 end
end)

helpers.describe("consumed source withdrawal exact native inverse settlement (controlled transport)", function()
	local Fixture = require("tests.support.core.input_owner_fixture")
	local function arm(s)
		s.pair(); helpers.assert_true(s.armed); s.edge("a", 58, 0, 110)
	end
	local function wire(s)
		local out = {}; for _, row in ipairs(s.rows) do out[#out + 1] = row[1] .. ":" .. row[2] end
		return table.concat(out, " ")
	end
	local function replace(options, id)
		options.after_sync = function(s, code, value)
			if code == 42 and value == 1 then
				local slot, descriptor = "keyboard:" .. s.paths[id], s.descriptor(id)
				s.old_source = assert(s.reader.capture_source_owner(slot))
				helpers.assert_true(s.reader.close(slot)); helpers.assert_true(s.reader.open(s.paths[id], slot))
				helpers.assert_true(s.reader.grab(slot)); s.new_source = assert(s.reader.capture_source_owner(slot))
				helpers.assert_eq(s.descriptor(id), descriptor)
			end
			if options.inverse_callback and code == 42 and value == 0 then options.inverse_callback(s) end
		end
	end
	for _, id in ipairs({ "a", "b" }) do
		helpers.it("settles acknowledged Shift inverse and cancelled character after actual " .. id .. " FD reuse", function()
			local options = { recycle_descriptor = true }; replace(options, id)
			Fixture.with_session(options, function(s)
				arm(s); s.edge("a", 30, 1, 200)
				helpers.assert_eq(wire(s), "29:1 29:0 29:1 29:0 42:1 42:0")
				helpers.assert_eq(s.hook.isRunning(), false); helpers.assert_true(s.broker.output_current())
				helpers.assert_eq(#s.writer.output_view(s.output).down, 0)
				helpers.assert_eq(s.reader.source_owner_current(s.old_source), false)
				helpers.assert_true(s.reader.retire_source(s.old_source)); helpers.assert_true(s.reader.source_owner_current(s.new_source))
				s.hook.stop(); helpers.assert_true(s.hook.set_remapper(nil))
				helpers.assert_true(s.reader.source_owner_current(s.new_source), "Original remapper cleanup cannot close successor")
				helpers.assert_true(s.writer.output_current(s.output), "Healthy original output remains admitted")
				helpers.assert_eq(wire(s), "29:1 29:0 29:1 29:0 42:1 42:0", "Settlement emits no duplicate inverse or cancelled character")
				helpers.assert_true(s.reader.retire_source(s.new_source))
			end)
		end)
	end
	helpers.it("does not acknowledge a queued inverse before original native commit", function()
		local options = { recycle_descriptor = true }; replace(options, "a")
		options.inverse_callback = function(s)
			helpers.assert_eq(s.hook.set_remapper(nil), false, "Native inverse callback remains inside busy commit")
		end
		Fixture.with_session(options, function(s)
			arm(s); s.edge("a", 30, 1, 200)
			helpers.assert_true(s.hook.set_remapper(nil)); helpers.assert_true(s.reader.source_owner_current(s.new_source))
			helpers.assert_true(s.reader.retire_source(s.new_source))
		end)
	end)
	helpers.it("retains retirement debt after failed inverse SYN and refused original destroy", function()
		local options = { recycle_descriptor = true, output_destroy = function() return false end }
		replace(options, "a"); options.fail_sync = function(_, code, value) return code == 42 and value == 0 end
		Fixture.with_session(options, function(s)
			arm(s); s.edge("a", 30, 1, 200)
			helpers.assert_eq(s.hook.set_remapper(nil), false); local destroys = s.output_destroys
			helpers.assert_eq(s.hook.set_remapper(nil), false); helpers.assert_eq(s.output_destroys, destroys, "Unknown retirement is not retried")
			helpers.assert_true(s.broker.has_debt()); helpers.assert_true(s.reader.source_owner_current(s.new_source))
			helpers.assert_eq(wire(s), "29:1 29:0 29:1 29:0 42:1 42:0")
			helpers.assert_true(s.reader.retire_source(s.new_source))
		end)
	end)
	helpers.it("refuses a rebound producer ACK while preserving original healthy output", function()
		local options = { recycle_descriptor = true }; replace(options, "a")
		options.inverse_callback = function(s)
			s.original_ack = s.engine.ack_retirement; s.fake_ack_called = false
			s.engine.ack_retirement = function() s.fake_ack_called = true; return true end
		end
		Fixture.with_session(options, function(s)
			arm(s); s.edge("a", 30, 1, 200)
			helpers.assert_eq(s.hook.set_remapper(nil), false); helpers.assert_eq(s.fake_ack_called, false)
			helpers.assert_true(s.writer.output_current(s.output)); s.engine.ack_retirement = s.original_ack
			helpers.assert_true(s.hook.set_remapper(nil)); helpers.assert_true(s.reader.source_owner_current(s.new_source))
			helpers.assert_true(s.reader.retire_source(s.new_source))
		end)
	end)
	helpers.it("settles its old opaque holders while preserving an unrelated native Shift owner", function()
		local options = { recycle_descriptor = true }
		options.after_sync = function(s, code, value)
			if code == 30 and value == 1 then
				local slot = "keyboard:" .. s.paths.a
				s.old_source = assert(s.reader.capture_source_owner(slot)); helpers.assert_true(s.reader.close(slot))
				helpers.assert_true(s.reader.open(s.paths.a, slot)); helpers.assert_true(s.reader.grab(slot))
				s.new_source = assert(s.reader.capture_source_owner(slot))
			end
		end
		Fixture.with_session(options, function(s)
			arm(s); local other = {}
			helpers.assert_true(s.broker.edge(other, 42, 1, s.writer.emit).ok)
			s.edge("a", 30, 1, 200)
			helpers.assert_eq(wire(s), "29:1 29:0 29:1 29:0 42:1 30:1 30:0")
			helpers.assert_true(s.hook.set_remapper(nil)); helpers.assert_true(s.broker.output_current())
			helpers.assert_eq(s.broker.view().owners[other].code, 42)
			helpers.assert_eq(s.writer.output_view(s.output).down[1], 42, "Unrelated native Shift must remain held")
			helpers.assert_true(s.reader.source_owner_current(s.new_source)); helpers.assert_true(s.reader.retire_source(s.new_source))
			helpers.assert_true(s.broker.edge(other, 42, 0, s.writer.emit).ok)
			helpers.assert_eq(wire(s), "29:1 29:0 29:1 29:0 42:1 30:1 30:0 42:0")
		end)
	end)

end)


helpers.describe("same-device third slot through original production consumers (controlled transport)",function()
	local Fixture = require("tests.support.core.input_owner_fixture")
	local function source(extra)
		return '[mod_combos]\nsimultaneous_threshold_ms = 100\nsymmetric = true\n[mod_combos.config.tab_then_caps_lock]\ncombo = "copy"\n' .. (extra or "")
	end
	local function with_chord(options,body)
		options=options or {}
		local before=options.before_manager
		options.before_manager=function(s) s.bytes=source(); if before then before(s) end end
		Fixture.with_manager_session(options,function(s) s.rows={}; body(s) end)
	end
	local function native_rows(s)
		local out={}; for _, row in ipairs(s.rows) do out[#out+1]=row[1]..":"..row[2] end
		return table.concat(out," ")
	end
	local function with_adversarial_clock(body)
		local previous = package.loaded["core.logger.engine.monotonic"]
		local reads, now = 0, 0
		local external = {
			now_ms = function() reads = reads + 1; now = now + 150; return now end,
			now_sec = function() return now / 1000 end,
			resolution_ms = function() return 0 end,
			has_hires = function() return true end,
			backend = function() return "adversarial-fixture-clock" end,
		}
		package.loaded["core.logger.engine.monotonic"] = external
		local ok, failure = pcall(body)
		local restored = package.loaded["core.logger.engine.monotonic"] == external
		package.loaded["core.logger.engine.monotonic"] = previous
		if not ok then error(failure, 0) end
		helpers.assert_true(restored, "fixture restores the exact inherited clock owner")
		helpers.assert_eq(reads, 0, "controlled input never borrows host elapsed time")
	end
	helpers.it("(input-owner-clock) keeps original third-slot capture under expensive host reads", function()
		with_adversarial_clock(function()
			with_chord({}, function(s)
				s.edge("a", 58, 1, 1000)
				helpers.assert_eq(native_rows(s), "", "first press cannot expire on host wall time")
				s.edge("a", 15, 1, 1010)
				helpers.assert_eq(s.actions, {{ "copy", "combination__tab_then_caps_lock" }})
				s.edge("a", 15, 0, 1011); s.edge("a", 58, 0, 1012)
				helpers.assert_eq(native_rows(s), "")
			end)
		end)
	end)
	helpers.it("(input-owner-clock) retains exact guard revocation before any standalone output", function()
		with_adversarial_clock(function()
			with_chord({}, function(s)
				s.edge("a", 58, 1, 1000)
				s.bytes = s.bytes:gsub("simultaneous_threshold_ms = 100", "simultaneous_threshold_ms = 101")
				s.edge("a", 15, 1, 1010)
				helpers.assert_eq(s.actions, {})
				helpers.assert_eq(native_rows(s):find("29:1", 1, true), nil)
				s.edge("a", 15, 0, 1011); s.edge("a", 58, 0, 1012)
			end)
		end)
	end)
	helpers.it("(input-owner-clock) expires only when owned idle time passes the third-slot deadline", function()
		with_chord({}, function(s)
			s.edge("a", 58, 1, 1000)
			s.pump_at(1100)
			helpers.assert_eq(native_rows(s), "", "equality remains inside the positive delay")
			s.pump_at(1101)
			helpers.assert_eq(native_rows(s), "29:1", "the genuine idle pump expires after the deadline")
			-- Released past the lone modifier tap window (500 ms by default in the
			-- manager's tap_hold.toml), so CapsLock stays the hold and types no Enter.
			s.edge("a", 58, 0, 2101)
			helpers.assert_eq(native_rows(s), "29:1 29:0")
			helpers.assert_eq(s.actions, {})
		end)
	end)
	for _,order in ipairs({{58,15},{15,58}}) do
		helpers.it("consumes both original presses symmetrically "..order[1],function()
			with_chord({},function(s)
				s.edge("a",order[1],1,1000)
				helpers.assert_eq(native_rows(s),"","first owns no premature standalone output")
				s.edge("a",order[2],1,1010)
				helpers.assert_eq(s.actions,{{"copy","combination__tab_then_caps_lock"}})
				s.edge("a",order[1],2,1011); s.edge("a",order[2],2,1012)
				s.edge("a",order[1],0,1020); s.edge("a",order[2],0,1021)
				helpers.assert_eq(native_rows(s),""); helpers.assert_eq(#s.actions,1)
			end)
		end)
	end
	helpers.it("admits equality at the positive delay without an early tick",function()
		with_chord({},function(s)
			s.edge("a",58,1,1000); s.edge("a",15,1,1100)
			helpers.assert_eq(s.actions,{{"copy","combination__tab_then_caps_lock"}})
			s.edge("a",58,0,1101);s.edge("a",15,0,1102)
			helpers.assert_eq(native_rows(s),"")
		end)
	end)
	helpers.it("replays the original first hold before an expired native second",function()
		with_chord({},function(s)
			s.edge("a",58,1,1000);s.edge("a",15,1,1101)
			helpers.assert_eq(s.actions,{})
			helpers.assert_eq(native_rows(s),"29:1 15:1")
			s.edge("a",15,0,1102);s.edge("a",58,0,1103)
			helpers.assert_eq(native_rows(s),"29:1 15:1 15:0 29:0")
		end)
	end)
	helpers.it("resolves a foreign keyboard in original native output order",function()
		with_chord({},function(s)
			s.edge("a",58,1,1000);s.edge("b",30,1,1010)
			helpers.assert_eq(s.actions,{});helpers.assert_eq(native_rows(s),"29:1 30:1")
			s.edge("b",30,0,1011);s.edge("a",58,0,1012)
			helpers.assert_eq(native_rows(s),"29:1 30:1 30:0 29:0")
		end)
	end)
	helpers.it("withdraws a pending original press on canonical third-slot change",function()
		with_chord({},function(s)
			s.edge("a",58,1,1000);helpers.assert_eq(native_rows(s),"")
			s.bytes=source():gsub('combo = "copy"','combo = "paste"')
			s.edge("a",15,1,1010)
			helpers.assert_eq(s.actions,{})
			helpers.assert_eq(native_rows(s):find("29:1",1,true),nil,"revoked first never reacquires standalone Ctrl")
			s.edge("a",58,0,1011);s.edge("a",15,0,1012)
		end)
	end)
	helpers.it("cannot mint pending rights outside original dispatch or from a caller table",function()
		with_chord({},function(s)
			helpers.assert_eq(s.hook.capture_buffered_input(s.engine,58,1000),nil)
			helpers.assert_eq(s.hook.buffered_input_current({},true),false)
			s.edge("a",58,1,1000);helpers.assert_eq(native_rows(s),"")
			s.edge("a",15,1,1010);helpers.assert_eq(#s.actions,1)
			s.edge("a",15,0,1011);s.edge("a",58,0,1012)
		end)
	end)
	for _,change in ipairs({
		{ name="missing delay", apply=function(text) return text:gsub("simultaneous_threshold_ms = 100\n","") end },
		{ name="missing symmetry", apply=function(text) return text:gsub("symmetric = true\n","") end },
		{ name="zero delay", apply=function(text) return text:gsub("simultaneous_threshold_ms = 100","simultaneous_threshold_ms = 0") end },
		{ name="mistyped symmetry", apply=function(text) return text:gsub("symmetric = true",'symmetric = "true"') end },
		{ name="unissued leaf", apply=function(text) return text:gsub('combo = "copy"','unknown = "copy"') end },
		{ name="disabled third slots", apply=function(text) return text:gsub("%[mod_combos%]","[mod_combos]\nenabled = false") end },
	}) do
		helpers.it("preserves immediate ordered behavior for "..change.name,function()
			with_chord({before_manager=function(s) s.bytes=change.apply(s.bytes) end},function(s)
				s.edge("a",58,1,1000)
				helpers.assert_eq(native_rows(s),"29:1","unissued third slot never delays original hold")
				s.edge("a",58,0,1200); helpers.assert_eq(s.actions,{})
			end)
		end)
	end
	for _,order in ipairs({{15,58},{58,15}}) do
		helpers.it("retains explicit asymmetric order "..order[1],function()
			with_chord({before_manager=function(s) s.bytes=s.bytes:gsub("symmetric = true","symmetric = false") end},function(s)
				s.edge("a",order[1],1,1000);s.edge("a",order[2],1,1010)
				helpers.assert_eq(#s.actions,order[1]==15 and 1 or 0)
				s.edge("a",order[2],0,1011);s.edge("a",order[1],0,1012)
			end)
		end)
	end
	helpers.it("replays a quick original release after its standalone first hold",function()
		with_chord({},function(s)
			s.edge("a",58,1,1000);s.edge("a",58,0,1050)
			helpers.assert_eq(s.actions,{})
			helpers.assert_eq(native_rows(s),"29:1 29:0 28:1 28:0")
		end)
	end)
	-- KCD-7 (maintainer decision of 2026-11-21): a chord across two keyboards
	-- runs, as on Windows and macOS.
	helpers.it("(kcd-7) a chord takes its second key from a different original device",function()
		with_chord({},function(s)
			s.edge("a",58,1,1000);s.edge("b",15,1,1010)
			helpers.assert_eq(s.actions,{{"copy","combination__tab_then_caps_lock"}})
			helpers.assert_true(not native_rows(s):find("15:1",1,true),"the second key never reaches the application")
			s.edge("b",15,0,1011);s.edge("a",58,0,1200)
		end)
	end)
	for _,field in ipairs({"symmetric", "simultaneous_threshold_ms"}) do
		helpers.it("revokes the retained third-slot source when "..field.." changes",function()
			with_chord({},function(s)
				s.edge("a",58,1,1000)
				s.bytes=field=="symmetric" and s.bytes:gsub("symmetric = true","symmetric = false")
					or s.bytes:gsub("simultaneous_threshold_ms = 100","simultaneous_threshold_ms = 101")
				s.edge("a",15,1,1010);helpers.assert_eq(s.actions,{})
				helpers.assert_eq(native_rows(s):find("29:1",1,true),nil)
				s.edge("a",15,0,1011);s.edge("a",58,0,1012)
			end)
		end)
	end
	helpers.it("retains pending physical lifetimes across acknowledged pause",function()
		with_chord({},function(s)
			s.edge("a",58,1,1000);helpers.assert_true(s.manager.set_paused(true))
			s.edge("a",58,0,1010);helpers.assert_eq(native_rows(s),"")
			helpers.assert_eq(s.actions,{})
		end)
	end)
	helpers.it("never matches after original evdev backlog loss",function()
		with_chord({},function(s)
			s.edge("a",58,1,1000);s.event("a",0,3,0,1001)
			s.edge("a",15,1,1010);helpers.assert_eq(s.actions,{})
			helpers.assert_eq(native_rows(s):find("29:1",1,true),nil)
			s.hook.stop();helpers.assert_true(s.hook.set_remapper(nil))
		end)
	end)
	helpers.it("prevents a source callback from borrowing the live capture role",function()
		local options={}
		options.on_guard=function(s)
			if s.engine then
				s.borrowed=s.hook.capture_buffered_input(s.engine,58,1000) or s.borrowed
			end
		end
		with_chord(options,function(s)
			s.edge("a",58,1,1000);helpers.assert_eq(s.borrowed,nil)
			s.edge("a",15,1,1010);helpers.assert_eq(#s.actions,1)
			s.edge("a",15,0,1011);s.edge("a",58,0,1012)
		end)
	end)

	helpers.it("refuses a caller-normalized table even on an original installed Pair issuer",function()
		with_chord({},function(s)
			local Engine=require("tap_hold.engine.engine")
			local Pair=require("keyboard.engine.keys.combination_engine")
			local config={keys={"tab","caps_lock"},taps={},holds={},thresholds={tab=100,caps_lock=100},tap_min_ms=0,enabled=true,revision=0,
				chords={tab_then_caps_lock="copy"},chord_settings={simultaneous_threshold_ms=100,combo_symmetric=true},
				capture=function()return function()return true end end,capture_action=function()return function()return true end end,
				capture_chord=function()return function()return true end end}
			helpers.assert_eq(require("shortcuts.engine.key_combinations").buffered_settings_current(config),false)
			local base=Engine.new({keys={caps_lock={tap_action="enter",hold_modifier="ctrl",time_activation_seconds=.3}},tap_min_ms=0,lone_tap_max_ms=0,one_shot_timeout_ms=1000})
			local extra=Pair.new(base,config,{capture_buffered_input=s.hook.capture_buffered_input,
				buffered_input_current=s.hook.buffered_input_current,buffered_input_view=s.hook.buffered_input_view})
			helpers.assert_true(s.hook.set_remapper(extra,function(action)s.actions[#s.actions+1]={action}end))
			s.edge("a",58,1,1000)
			helpers.assert_eq(native_rows(s),"29:1","caller timing/source booleans confer no delayed physical intake")
			s.edge("a",58,0,1200);helpers.assert_eq(s.actions,{})
		end)
	end)
	helpers.it("retires a source-callback reentrant process without a stale pending owner",function()
		local options={}
		options.on_guard=function(s)
			if s.engine and s.revoking then
				s.revoking=false
				s.reentrant=s.engine:process(30,1,1001,{source="foreign",physical=true,ready=true,generation=1})
			end
		end
		with_chord(options,function(s)
			s.revoking=true;s.edge("a",58,1,1000)
			helpers.assert_eq(s.actions,{});helpers.assert_eq(native_rows(s),"")
			s.edge("a",15,1,1010);helpers.assert_eq(s.actions,{})
			s.edge("a",15,0,1011);s.edge("a",58,0,1012)
		end)
	end)
	helpers.it("does not replay a foreign key after an acknowledged first-row callback revokes source",function()
		local options={}
		options.after_sync=function(s,code,value)
			if code==29 and value==1 then options.after_sync=nil;s.bytes=source():gsub('combo = "copy"','combo = "paste"') end
		end
		with_chord(options,function(s)
			s.edge("a",58,1,1000);s.edge("b",30,1,1010)
			helpers.assert_eq(s.actions,{})
			helpers.assert_eq(native_rows(s):find("30:1",1,true),nil,"unacknowledged buffered frame cannot release incoming replay")
			s.hook.stop();helpers.assert_true(s.hook.set_remapper(nil))
			helpers.assert_eq(native_rows(s),"29:1 29:0","same original holder retires its acknowledged DOWN")
		end)
	end)
	helpers.it("retains original retirement when first-row native SYN refuses",function()
		local options={fail_sync=function(_,code,value)return code==29 and value==1 end}
		with_chord(options,function(s)
			s.edge("a",58,1,1000);s.edge("b",30,1,1010)
			helpers.assert_eq(s.actions,{})
			helpers.assert_eq(native_rows(s):find("30:1",1,true),nil)
			options.fail_sync=nil
			s.hook.stop();helpers.assert_true(s.hook.set_remapper(nil))
			helpers.assert_true(s.broker.output_retired(),"Only original native output retirement can settle the refused SYN")
			helpers.assert_true(s.broker.has_debt(),"Retirement does not erase the recorded failed commit")
		end)
	end)
	helpers.it("does not retire a replacement original Reader lease after pending source reuse",function()
		with_chord({recycle_descriptor=true},function(s)
			s.edge("a",58,1,1000)
			local slot="keyboard:"..s.paths.a
			local old=assert(s.reader.capture_source_owner(slot));helpers.assert_true(s.reader.close(slot))
			helpers.assert_true(s.reader.open(s.paths.a,slot));helpers.assert_true(s.reader.grab(slot))
			local fresh=assert(s.reader.capture_source_owner(slot))
			s.edge("a",15,1,1010);helpers.assert_eq(s.actions,{})
			helpers.assert_eq(native_rows(s):find("29:1",1,true),nil)
			s.hook.stop();helpers.assert_true(s.hook.set_remapper(nil))
			helpers.assert_true(s.reader.source_owner_current(fresh))
			helpers.assert_true(s.reader.retire_source(old));helpers.assert_true(s.reader.source_owner_current(fresh))
			helpers.assert_true(s.reader.retire_source(fresh))
		end)
	end)

end)

helpers.describe("acknowledged buffered Reader cohort replacement (controlled transport)",function()
	helpers.it("closes newly Hook-owned readers after remove and successful re-add",function()
		local Fixture=require("tests.support.core.input_owner_fixture")
		Fixture.with_manager_session({before_manager=function(s)
			s.bytes='[mod_combos]\nsimultaneous_threshold_ms = 100\nsymmetric = true\n[mod_combos.config.tab_then_caps_lock]\ncombo = "copy"\n'
		end},function(s)
			s.edge("a",58,1,1000);s.edge("a",15,1,1010)
			s.edge("a",58,0,1020);s.edge("a",15,0,1021)
			local finder=require("hotstrings.engine.device_finder")
			local slot="keyboard:"..s.paths.a
			local first=assert(s.reader.capture_source_owner(slot))
			local function reconcile()
				local result
				for _=1,s.hook.DEVICE_CHECK_TICKS do result=s.hook.check_device() end
				return result
			end
			finder.find_devices=function()return {s.paths.b},{} end
			helpers.assert_true(reconcile(),"legitimate removal publishes")
			helpers.assert_eq(s.reader.source_owner_current(first),false)
			finder.find_devices=function()return {s.paths.a,s.paths.b},{} end
			helpers.assert_true(reconcile(),"legitimate re-add publishes")
			local fresh=assert(s.reader.capture_source_owner(slot))
			helpers.assert_true(s.reader.source_owner_current(fresh))
			helpers.assert_true(s.hook.isRunning())
			s.hook.stop()
			local current,opened=s.reader.source_owner_current(fresh),s.reader.is_open(slot)
			-- Cleanup only this controlled probe's captured original lease after
			-- observing the product Stop; it cannot make those observations pass.
			s.reader.retire_source(fresh)
			helpers.assert_eq(current,false,"Stop retires newly Hook-owned published reader")
			helpers.assert_eq(opened,false,"No reconciled reader remains open")
		end)
	end)
end)

helpers.describe("generated Linux defaults received by original native combination constructors (controlled transport)",function()
 local Fixture=require("tests.support.core.input_owner_fixture")
 local function with_public(options,body)
  options=options or {};options.public_chords=true
  local before=options.before_manager
  options.before_manager=function(s)
   s.bytes='[mod_combos.config.tab_then_caps_lock]\ncombo="copy"\n'
   if before then before(s) end
  end
  Fixture.with_manager_session(options,function(s) s.rows={};body(s) end)
 end
 helpers.it("receives the declared sparse100ms/asymmetric source at the inclusive boundary",function()
  with_public({},function(s)
   helpers.assert_eq(s.owner.chord_settings(),{simultaneous_threshold_ms=100,combo_symmetric=false})
   s.edge("a",15,1,1000);helpers.assert_eq(s.rows,{})
   s.edge("a",58,1,1100)
   helpers.assert_eq(s.actions,{{"copy","combination__tab_then_caps_lock"}})
   s.edge("a",15,0,1101);s.edge("a",58,0,1102)
   helpers.assert_eq(s.rows,{});helpers.assert_eq(#s.actions,1)
  end)
 end)
 helpers.it("(linux-chord-caps-word) runs a simultaneous CapsWord through the catalogue executor",function()
  with_public({action_names={"copy","caps_word"},before_manager=function(s)
   s.bytes='[mod_combos.config.tab_then_caps_lock]\ncombo="caps_word"\n'
  end},function(s)
   helpers.assert_eq(s.owner.get_chord("tab_then_caps_lock"),"caps_word")
   s.edge("a",15,1,1000);s.edge("a",58,1,1050)
   helpers.assert_eq(s.actions,{{"caps_word","combination__tab_then_caps_lock"}})
   helpers.assert_nil(s.engine:input_arm_state(),"no per-letter engine mode is armed beside the session")
   s.edge("a",15,0,1101);s.edge("a",58,0,1102)
   helpers.assert_eq(s.rows,{});helpers.assert_eq(#s.actions,1)
  end)
 end)
 helpers.it("does not borrow symmetric behavior from the Mac timing defaults",function()
  with_public({},function(s)
   s.edge("a",58,1,1000);s.edge("a",15,1,1010)
   helpers.assert_eq(s.actions,{})
   s.edge("a",15,0,1100);s.edge("a",58,0,1101)
  end)
 end)
 helpers.it("declaration alone and allNone slots create no pending first-press custody",function()
  with_public({before_manager=function(s) s.bytes="" end},function(s)
   helpers.assert_eq(s.owner.get_chord("tab_then_caps_lock"),"none")
   s.edge("a",58,1,1000)
   helpers.assert_eq(s.rows[1],{29,1},"ordinary first hold remains immediate without an assigned chord")
   helpers.assert_eq(s.actions,{})
   s.edge("a",58,0,1100)
  end)
 end)
 for _,field in ipairs({"default_for","find_entry_by_path"}) do
  helpers.it("retires pending input after replaced declared getter "..field,function()
   with_public({},function(s)
    local features=require("menu.engine.manifest_reader");local original=features[field]
    s.edge("a",15,1,1000);helpers.assert_eq(s.rows,{})
    features[field]=function(...) return original(...) end
    local called,detail=pcall(function()
     s.edge("a",58,1,1010);helpers.assert_eq(s.actions,{})
     helpers.assert_eq(s.owner.capture_runtime(),nil,"a replacement public getter is not declaration currency")
     s.edge("a",58,0,1100);s.edge("a",15,0,1101)
    end)
    features[field]=original
    if not called then error(detail,0) end
   end)
  end)
 end
 helpers.it("retires pending input after mutation of the original declared default map",function()
  with_public({},function(s)
   local features=require("menu.engine.manifest_reader")
   local entry=features.find_entry_by_path("mod_combos.simultaneous_threshold_ms");local previous=entry.default
   s.edge("a",15,1,1000);helpers.assert_eq(s.rows,{})
   entry.default=101
   local called,detail=pcall(function()
    s.edge("a",58,1,1010);helpers.assert_eq(s.actions,{})
    helpers.assert_eq(s.owner.capture_runtime(),nil)
    s.edge("a",58,0,1100);s.edge("a",15,0,1101)
   end)
   entry.default=previous
   if not called then error(detail,0) end
  end)
 end)
 -- KCD-3 (maintainer decision of 2026-11-21): a refused delay or a switch that
 -- is not a boolean is reported and the declared value applies, as on Windows
 -- and macOS; the chords never all turn off for it.
 for _,stored in ipairs({'0','3.5','1001','"100"'}) do
  helpers.it("(kcd-3) reports a refused stored chord delay "..stored.." and applies the declared delay",function()
   local Outdated=require("settings.engine.migration.outdated")
   local original,reported=Outdated.report,{}
   Outdated.report=function(path,detail,...) reported[#reported+1]={path,detail};return original(path,detail,...) end
   local ok,err=pcall(with_public,{before_manager=function(s)
     s.bytes='[mod_combos]\nsimultaneous_threshold_ms='..stored..'\n[mod_combos.config.tab_then_caps_lock]\ncombo="copy"\n'
    end},function(s)
    helpers.assert_eq(s.owner.chord_settings(),{simultaneous_threshold_ms=100,combo_symmetric=false})
    s.edge("a",15,1,1000);helpers.assert_eq(s.rows,{})
    s.edge("a",58,1,1100)
    helpers.assert_eq(s.actions,{{"copy","combination__tab_then_caps_lock"}},"the declared delay runs the chord")
    s.edge("a",15,0,1101);s.edge("a",58,0,1102)
   end)
   Outdated.report=original
   if not ok then error(err,0) end
   local found=false
   for _,row in ipairs(reported) do
    if row[1]=="mod_combos.simultaneous_threshold_ms" and tostring(row[2]):find("refused",1,true) then found=true end
   end
   helpers.assert_true(found,"the refused delay is reported, never dropped silently")
  end)
 end
 for _,stored in ipairs({'"false"','0','1'}) do
  helpers.it("(kcd-3) warns on a non-boolean chord switch "..stored.." and keeps the chords on",function()
   local Logger=require("core.logger.engine.shim")
   local original,warned=Logger.warn,{}
   Logger.warn=function(scope,message,...) warned[#warned+1]=string.format(message,...);return original(scope,message,...) end
   local ok,err=pcall(with_public,{before_manager=function(s)
     s.bytes='[mod_combos]\nenabled='..stored..'\n[mod_combos.config.tab_then_caps_lock]\ncombo="copy"\n'
    end},function(s)
    s.edge("a",15,1,1000);helpers.assert_eq(s.rows,{})
    s.edge("a",58,1,1050)
    helpers.assert_eq(s.actions,{{"copy","combination__tab_then_caps_lock"}},"the chords stay on")
    s.edge("a",15,0,1101);s.edge("a",58,0,1102)
   end)
   Logger.warn=original
   if not ok then error(err,0) end
   local found=false
   for _,line in ipairs(warned) do if line:find("not a boolean",1,true) then found=true end end
   helpers.assert_true(found,"the non-boolean switch is reported, never dropped silently")
  end)
 end
 for _,text in ipairs({'[mod_combos]\nsymmetric="false"\n[mod_combos.config.tab_then_caps_lock]\ncombo="copy"\n',
  '[mod_combos]\nconfig=[]\n','mod_combos="occupied"\n'}) do
  helpers.it("never normalizes a malformed namespace or setting into delayed authority",function()
   with_public({before_manager=function(s) s.bytes=text end},function(s)
    s.edge("a",58,1,1000);helpers.assert_eq(s.rows[1],{29,1})
    helpers.assert_eq(s.actions,{})
    s.edge("a",58,0,1100)
   end)
  end)
 end
end)


helpers.describe("original managed saved configuration enrollment (controlled transport)",function()
 local Fixture=require("tests.support.core.input_owner_fixture")
 local function public(body,options)
  options=options or {};options.public_chords=true
  options.before_manager=function(s)
   s.bytes='[mod_combos.config.tab_then_caps_lock]\ncombo="copy"\n'
  end
  Fixture.with_manager_session(options,function(s) s.rows={};body(s) end)
 end
 local function detach(s,configured)
  local Base=require("tap_hold.engine.engine")
  local Pair=require("keyboard.engine.keys.combination_engine")
  local base=Base.new({keys={tab={tap_action="enter",hold_modifier="ctrl",time_activation_seconds=.3}},
   tap_min_ms=0,lone_tap_max_ms=0,one_shot_timeout_ms=1000})
  local received={}
  local pair=Pair.new(base,configured,{capture_buffered_input=s.hook.capture_buffered_input,
   buffered_input_current=s.hook.buffered_input_current,buffered_input_view=s.hook.buffered_input_view,
   retire_buffered_input=s.hook.retire_buffered_input})
  helpers.assert_true(s.hook.set_remapper(pair,function(action) received[#received+1]=action;return true end))
  s.rows={};s.edge("a",15,1,1000)
  local pending=#s.rows==0
  s.edge("a",58,1,1010)
  s.edge("a",58,0,1011);s.edge("a",15,0,1012)
  helpers.assert_true(s.hook.set_remapper(nil))
  helpers.assert_true(s.broker.output_current())
  helpers.assert_eq(next(s.broker.view().owners),nil,"exact original output holders retired")
  helpers.assert_eq(pending,false,"detached options have no first-press custody")
  helpers.assert_eq(received,{},"caller selected action policy cannot dispatch a saved chord")
 end
 helpers.it("rejects an invented catalogue through the real saved route and original Hook",function()
  public(function(s)
   s.bytes='[mod_combos.config.tab_then_caps_lock]\ncombo="private_unlisted"\n'
   local Source=require("shortcuts.engine.key_combinations")
   local Catalogue=require("_generated.action_catalogue")
   helpers.assert_eq(Catalogue.actions.private_unlisted,nil)
   local caller=Source.new({keys={{id="tab",key="tab"},{id="caps_lock",key="caps_lock"}},
    hold_picker={modifiers={"ctrl"},layers={}},is_paused=function()return false end,
    changed=function()return true end,actions={is_assignable=function()return true end}})
   helpers.assert_eq(caller.get_chord("tab_then_caps_lock"),"private_unlisted")
   local configured=caller.engine_options({tab=300,caps_lock=300})
   helpers.assert_eq(Source.buffered_settings_current(configured),false)
   detach(s,configured)
  end)
 end)
 helpers.it("rejects invented physical key identifiers with an otherwise real catalogue action",function()
  public(function(s)
   s.bytes='[mod_combos.config.foreign_a_then_foreign_b]\ncombo="copy"\n'
   local Source=require("shortcuts.engine.key_combinations")
   local caller=Source.new({keys={{id="foreign_a",key="foreign_a"},{id="foreign_b",key="foreign_b"}},
    hold_picker={modifiers={"ctrl"},layers={}},is_paused=function()return false end,
    changed=function()return true end,actions={is_assignable=function(action)return action=="copy" end}})
   helpers.assert_eq(caller.get_chord("foreign_a_then_foreign_b"),"copy")
   helpers.assert_eq(Source.buffered_settings_current(caller.engine_options({foreign_a=300,foreign_b=300})),false)
  end)
 end)
 helpers.it("does not enroll a fresh options object requested directly from the actual installed owner",function()
  public(function(s)
   local Source=require("shortcuts.engine.key_combinations")
   local thresholds={}
   for _,row in ipairs(s.manager.configuration_snapshot().loaded.catalog) do thresholds[row.id]=300 end
   local configured=s.owner.engine_options(thresholds)
   helpers.assert_eq(s.manager.managed_pair_options_current(s.owner,configured),false)
   helpers.assert_eq(Source.buffered_settings_current(configured),false)
   detach(s,configured)
  end)
 end)
 local function mutate_during_pending(s,change,restore)
  s.edge("a",15,1,1000);helpers.assert_eq(s.rows,{})
  change()
  local ok,err=pcall(function()
   s.edge("a",58,1,1010)
   helpers.assert_eq(s.actions,{},"changed constructor/catalogue has no late action authority")
   s.edge("a",58,0,1011);s.edge("a",15,0,1012)
   helpers.assert_true(s.hook.set_remapper(nil))
   helpers.assert_true(s.broker.output_current())
   helpers.assert_eq(next(s.broker.view().owners),nil)
  end)
  restore()
  if not ok then error(err,0) end
 end
 for _,spec in ipairs({{"shortcuts.engine.key_combinations","new"},
  {"tap_hold.engine.engine","new"},{"keyboard.engine.keys.combination_engine","new"},
  {"tap_hold.engine.loader","load"},{"tap_hold.engine.loader","load_document"}}) do
  helpers.it("retires pending custody after original constructor replacement "..spec[1].."."..spec[2],function()
   public(function(s)
    local module=require(spec[1]);local original=module[spec[2]]
    mutate_during_pending(s,function()module[spec[2]]=function(...)return original(...)end end,
     function()module[spec[2]]=original end)
   end)
  end)
 end
 helpers.it("retires pending custody after the live generated catalogue is changed",function()
  public(function(s)
   local catalogue=require("_generated.action_catalogue");local previous=catalogue.actions.copy
   mutate_during_pending(s,function()catalogue.actions.copy=nil end,function()catalogue.actions.copy=previous end)
  end)
 end)
 helpers.it("retires pending custody after the original source getter is replaced",function()
  public(function(s)
   local original=s.owner.engine_options
   mutate_during_pending(s,function()s.owner.engine_options=function(...)return original(...)end end,
    function()s.owner.engine_options=original end)
  end)
 end)
 helpers.it("refuses a replaced Manager observer even when it returns a positive Boolean",function()
  public(function(s)
   local original=s.manager.managed_pair_options_current
   mutate_during_pending(s,function()s.manager.managed_pair_options_current=function()return true end end,
    function()s.manager.managed_pair_options_current=original end)
  end)
 end)
 helpers.it("rechecks the exact installed generation after the canonical source callback pauses the owner",function()
  local options={}
  options.on_guard=function(s)
   if s.revoke then s.revoke=false;helpers.assert_true(s.manager.set_paused(true)) end
  end
  public(function(s)
   s.edge("a",15,1,1000);helpers.assert_eq(s.rows,{})
   s.revoke=true;s.edge("a",58,1,1010)
   helpers.assert_eq(s.actions,{})
   helpers.assert_true(s.broker.output_current())
   helpers.assert_eq(next(s.broker.view().owners),nil)
   helpers.assert_eq(s.manager.is_active(),false,"callback-revoked installation remains paused")
   s.edge("a",58,0,1011);s.edge("a",15,0,1012)
   helpers.assert_true(s.hook.set_remapper(nil))
  end,options)
 end)
 helpers.it("checks the original loaded physical catalogue after external source callbacks",function()
  local options={}
  options.on_guard=function(s)
   if s.revoke then s.revoke=false;s.snapshot.loaded.catalog[1].id="foreign_key" end
  end
  public(function(s)
   s.snapshot=s.manager.configuration_snapshot()
   local original=s.snapshot.loaded.catalog[1].id
   s.edge("a",15,1,1000);helpers.assert_eq(s.rows,{})
   s.revoke=true
   local ok,err=pcall(function()
    s.edge("a",58,1,1010);helpers.assert_eq(s.actions,{})
    s.edge("a",58,0,1011);s.edge("a",15,0,1012)
    helpers.assert_true(s.hook.set_remapper(nil))
    helpers.assert_true(s.broker.output_current())
    helpers.assert_eq(next(s.broker.view().owners),nil)
   end)
   s.snapshot.loaded.catalog[1].id=original
   if not ok then error(err,0) end
  end,options)
 end)

 helpers.it("refuses a future first-read Manager pretender returning positive currency",function()
  public(function(s)
   local Source=require("shortcuts.engine.key_combinations")
   local actual=package.loaded["tap_hold.engine.manager"]
   package.loaded["tap_hold.engine.manager"]={managed_pair_options_current=function()return true end}
   local ok,err=pcall(function()
    local caller=Source.new({keys={{id="tab",key="tab"},{id="caps_lock",key="caps_lock"}},
     hold_picker={modifiers={"ctrl"},layers={}},is_paused=function()return false end,
     changed=function()return true end,actions={is_assignable=function(action)return action=="copy" end}})
    helpers.assert_eq(Source.buffered_settings_current(caller.engine_options({tab=300,caps_lock=300})),false)
   end)
   package.loaded["tap_hold.engine.manager"]=actual
   if not ok then error(err,0) end
  end)
 end)
 helpers.it("does not reissue original loaded physical keys mutated through a public snapshot",function()
  public(function(s)
   local snapshot=s.manager.configuration_snapshot()
   local previous=snapshot.loaded.keys.tab.time_activation_seconds
   snapshot.loaded.keys.tab.time_activation_seconds=.9
   local ok,err=pcall(function()
    helpers.assert_eq(s.manager.restore_configuration(snapshot),false,"a source snapshot cannot mint changed original constructor metadata")
    helpers.assert_true(s.hook.set_remapper(nil))
    helpers.assert_true(s.broker.output_current())
    helpers.assert_eq(next(s.broker.view().owners),nil)
   end)
   snapshot.loaded.keys.tab.time_activation_seconds=previous
   if not ok then error(err,0) end
  end)
 end)

 helpers.it("receives saved defaults only through the original installed Manager owner",function()
  public(function(s)
   local snapshot=s.manager.configuration_snapshot()
   helpers.assert_eq(snapshot.combinations,s.owner)
   helpers.assert_eq(snapshot.engine,s.engine)
   helpers.assert_eq(package.loaded["tap_hold.engine.manager"],s.manager)
   helpers.assert_true(require("_generated.action_catalogue").actions.copy~=nil)
   s.edge("a",15,1,1000);helpers.assert_eq(s.rows,{})
   s.edge("a",58,1,1100)
   helpers.assert_eq(s.actions,{{"copy","combination__tab_then_caps_lock"}})
   s.edge("a",58,0,1101);s.edge("a",15,0,1102)
   helpers.assert_true(s.hook.set_remapper(nil))
   helpers.assert_true(s.broker.output_current())
   helpers.assert_eq(next(s.broker.view().owners),nil)
  end)
 end)

 helpers.it("rejects a borrowed genuine observer placed in a future Manager alias",function()
  public(function(s)
   local actual=s.manager
   local alias={managed_pair_options_current=actual.managed_pair_options_current}
   package.loaded["tap_hold.engine.manager"]=alias
   local ok,err=pcall(function()
    helpers.assert_true(actual.set_enabled(false),"independent pair master remains installed")
    s.rows={};s.edge("a",15,1,1000)
    local pending=#s.rows==0
    s.edge("a",58,1,1010)
    s.edge("a",58,0,1011);s.edge("a",15,0,1012)
    helpers.assert_true(s.hook.set_remapper(nil))
    helpers.assert_true(s.broker.output_current())
    helpers.assert_eq(next(s.broker.view().owners),nil)
    helpers.assert_eq(pending,false,"only the exact original loaded Manager observes managed custody")
    helpers.assert_eq(s.actions,{})
   end)
   package.loaded["tap_hold.engine.manager"]=actual
   if not ok then error(err,0) end
  end)
 end)
end)

helpers.describe("relative-loader simultaneous source admission (controlled transport)", function()
	local Fixture = require("tests.support.core.input_owner_fixture")
	local function bytes(path)
		local file = assert(io.open(path, "rb"))
		local source = assert(file:read("*a")); assert(file:close())
		return source
	end
	local function session(kind, body)
		local names = { "shortcuts.engine.key_combinations", "tap_hold.engine.manager" }
		local saved, preloads = {}, {}
		for _, name in ipairs(names) do saved[name], preloads[name] = package.loaded[name], package.preload[name] end
		local native_hs = rawget(_G, "hs")
		-- This models loader coordinates only. Real ModuleSource compares the
		-- exact original Manager callback; no positive authentication predicate
		-- or native source/output authority is replaced by this directory port.
		local loader_hs = { fs = { currentDir = function()
			return kind ~= "unanchored" and "/controlled-normal-loader" or nil
		end } }
		for _, name in ipairs(names) do
			local relative = name:gsub("%.", "/") .. ".lua"
			local source = bytes(helpers.driver_root() .. "/" .. relative)
			local coordinate = "@./" .. relative
			if kind == "foreign" and name == "tap_hold.engine.manager" then coordinate = "@./foreign/" .. relative end
			if kind == "wrong-anchor" and name == "tap_hold.engine.manager" then coordinate = "@/different-loader-root/" .. relative end
			package.preload[name] = function()
				local constructor = assert((loadstring or load)(source, coordinate))
				local previous_hs = rawget(_G, "hs")
				-- Only these two source coordinates are simulated. Hook's actual
				-- native siblings must load under its genuine process directory.
				rawset(_G, "hs", loader_hs)
				local constructed, owner = pcall(constructor)
				rawset(_G, "hs", previous_hs)
				if not constructed then error(owner, 0) end
				return owner
			end
		end
		local ok, failure = pcall(function()
			Fixture.with_manager_session({ before_manager = function(s)
				s.bytes = '[mod_combos]\nsimultaneous_threshold_ms = 87\nsymmetric = true\n[mod_combos.config.tab_then_caps_lock]\ncombo = "copy"\n'
			end }, function(s)
				assert(s.manager.set_enabled(false), "only standalone tap-holds are disabled")
				s.rows = {}
				body(s)
			end)
		end)
		for _, name in ipairs(names) do package.loaded[name], package.preload[name] = saved[name], preloads[name] end
		rawset(_G, "hs", native_hs)
		if not ok then error(failure, 0) end
	end
	for _, order in ipairs({ {58,15}, {15,58} }) do
		helpers.it("(relative-loader) retains both original presses before Copy " .. order[1], function()
			session("original", function(s)
				helpers.assert_eq(debug.getinfo(s.manager.managed_pair_options_current, "S").source, "@./tap_hold/engine/manager.lua")
				s.edge("a", order[1], 1, 1000)
				helpers.assert_eq(s.rows, {}, "first physical edge remains buffered")
				s.edge("a", order[2], 1, 1010)
				helpers.assert_eq(s.actions, {{"copy", "combination__tab_then_caps_lock"}})
				s.edge("a", order[2], 0, 1011); s.edge("a", order[1], 0, 1012)
				helpers.assert_eq(s.rows, {}, "both physical lifetimes are consumed exactly once")
			end)
		end)
	end
	for _, kind in ipairs({ "foreign", "unanchored", "wrong-anchor" }) do
		helpers.it("(relative-loader) refuses " .. kind .. " Manager source without pending custody", function()
			session(kind, function(s)
				s.edge("a", 58, 1, 1000)
				helpers.assert_eq(s.rows, {{58,1}}, "untrusted loader source cannot suppress the original edge")
				s.edge("a", 15, 1, 1010); s.edge("a", 15, 0, 1011); s.edge("a", 58, 0, 1012)
				helpers.assert_eq(s.actions, {}, "refused first source cannot dispatch a simultaneous action")
				helpers.assert_eq(s.rows, {{58,1},{15,1},{15,0},{58,0}})
			end)
		end)
	end
end)


helpers.describe("original Manager pair action after genuine Logger callback (controlled transport)", function()
	local Fixture = require("tests.support.core.input_owner_fixture")
	local function logger_session(mode)
		local previous_logger, previous_shim = package.loaded["core.logger.engine"], package.loaded["core.logger.engine.shim"]
		-- Fresh genuine core: no replacement debug method or invented effect ACK.
		package.loaded["core.logger.engine"], package.loaded["core.logger.engine.shim"] = nil, nil
		local logger = require("core.logger.engine")
		logger.set_level("debug")
		package.loaded["core.logger.engine.shim"] = logger
		local called, reason = pcall(function()
			Fixture.with_manager_session({ before_manager = function(s)
				s.bytes = '[mod_combos]\nsimultaneous_threshold_ms = 100\nsymmetric = true\n[mod_combos.config.tab_then_caps_lock]\ncombo = "copy"\n'
			end }, function(s)
				local sink_calls = 0
				logger.set_sink(function(line)
					if line:find("[tap_hold.engine.manager] Tap action 'copy'.", 1, true) then
						sink_calls = sink_calls + 1
						if mode == "source" then
							s.bytes = s.bytes:gsub('combo = "copy"', 'combo = "paste"')
						elseif mode == "pause" then
							s.pause_result = s.manager.set_paused(true)
						end
					end
				end)
				s.edge("a", 58, 1, 1000)
				s.edge("a", 15, 1, 1010)
				helpers.assert_eq(sink_calls, 1, "original Manager log must reach the genuine sink")
				if mode == "positive" then
					helpers.assert_eq(s.actions, { { "copy", "combination__tab_then_caps_lock" } })
				else
					helpers.assert_eq(s.actions, {}, "a revoked pair cannot execute after its original Logger callback")
					if mode == "pause" then
						helpers.assert_eq(s.pause_result, false, "busy retirement refusal is preserved; it is not an ACK")
					else
						helpers.assert_contains(s.bytes, 'combo = "paste"')
					end
				end
				s.edge("a", 15, 0, 1011)
				s.edge("a", 58, 0, 1012)
				helpers.assert_eq(s.rows, {}, "consumed pair edges do not fabricate standalone replay")
			end)
		end)
		logger.set_sink(nil)
		package.loaded["core.logger.engine"], package.loaded["core.logger.engine.shim"] = previous_logger, previous_shim
		if not called then error(reason, 0) end
	end
	for _, mode in ipairs({ "source", "pause", "positive" }) do
		helpers.it("(pair-manager-log-rejoin) preserves original action admission for " .. mode, function()
			logger_session(mode)
		end)
	end
end)


helpers.describe("original Manager terminal pair identity (controlled transport)", function()
	helpers.it("(pair-manager-identity-rejoin) rejects real restored aliases without invoking __eq", function()
		local Fixture = require("tests.support.core.input_owner_fixture")
		for _, role in ipairs({ "combinations", "engine" }) do
			local previous_logger, previous_shim = package.loaded["core.logger.engine"], package.loaded["core.logger.engine.shim"]
			package.loaded["core.logger.engine"], package.loaded["core.logger.engine.shim"] = nil, nil
			local logger = require("core.logger.engine")
			logger.set_level("debug")
			package.loaded["core.logger.engine.shim"] = logger
			local original, original_metatable, altered_metatable, previous_eq
			local called, reason = pcall(function()
				Fixture.with_manager_session({ before_manager = function(s)
					s.bytes = '[mod_combos]\nsimultaneous_threshold_ms = 100\nsymmetric = true\n[mod_combos.config.tab_then_caps_lock]\ncombo = "copy"\n'
				end }, function(s)
					local sink_calls, eq_calls, restore_result = 0, 0, nil
					logger.set_sink(function(line)
						if line:find("[tap_hold.engine.manager] Tap action 'copy'.", 1, true) then
							sink_calls = sink_calls + 1
							local snapshot = s.manager.configuration_snapshot()
							original = snapshot[role]
							original_metatable = getmetatable(original)
							altered_metatable = original_metatable or {}
							previous_eq = rawget(altered_metatable, "__eq")
							altered_metatable.__eq = function()
								eq_calls = eq_calls + 1
								return true
							end
							setmetatable(original, altered_metatable)
							snapshot[role] = setmetatable({}, altered_metatable)
							restore_result = s.manager.restore_configuration(snapshot)
						end
					end)
					s.edge("a", 58, 1, 1000)
					s.edge("a", 15, 1, 1010)
					helpers.assert_eq(sink_calls, 1, "the real original Manager sink must restore its observed snapshot")
					helpers.assert_eq(restore_result, false, "unknown owner or busy original engine retirement must remain refused")
					helpers.assert_eq(eq_calls, 0, role .. " identity admission cannot invoke a caller metamethod")
					helpers.assert_eq(s.actions, {}, "a refused replacement does not authorize stale execution")
					s.edge("a", 15, 0, 1011)
					s.edge("a", 58, 0, 1012)
					helpers.assert_eq(s.rows, {}, "original consumed edges retain suppression and cleanup")
				end)
			end)
			logger.set_sink(nil)
			if original then
				altered_metatable.__eq = previous_eq
				setmetatable(original, original_metatable)
			end
			package.loaded["core.logger.engine"], package.loaded["core.logger.engine.shim"] = previous_logger, previous_shim
			if not called then error(reason, 0) end
		end
	end)
end)

local function with_collision_pair_owner(body)
	local previous, saved = Owner, package.loaded["shortcuts.engine.key_combinations"]
	Owner = helpers.load_module("shortcuts.engine.key_combinations")
	local ok, why = pcall(body)
	Owner = previous; package.loaded["shortcuts.engine.key_combinations"] = saved
	if not ok then error(why, 0) end
end

helpers.describe("complete combination collision claim source", function()
	helpers.it("retains ordered claim identity and revokes on source or facade replacement", function()
		with_collision_pair_owner(function()
			local f = make(); helpers.assert_true(Owner.set_instance(f.owner))
			local frame = assert(Owner.capture_collision_inventory())
			helpers.assert_true(frame.current()); helpers.assert_eq(frame.claims, {
				{ binding = "combination__caps_lock_then_tab", first = "caps_lock", second = "tab" },
			})
			f.bytes = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "copy"\n'
			helpers.assert_eq(frame.current(), false)
			f.bytes = base_text
			local replacement = make(); helpers.assert_true(Owner.set_instance(replacement.owner))
			helpers.assert_eq(frame.current(), false); helpers.assert_eq(frame.sealed(), false)
		end)
	end)
	helpers.it("a configuration lease and compensation never revive a prior pair claim", function()
		with_collision_pair_owner(function()
			local f = make(); helpers.assert_true(Owner.set_instance(f.owner))
			local frame = assert(Owner.capture_collision_inventory()); local token = {}
			helpers.assert_true(f.owner.acquire_configuration(token))
			helpers.assert_nil(Owner.capture_collision_inventory()); helpers.assert_eq(frame.current(), false)
			helpers.assert_true(f.owner.release_configuration(token)); helpers.assert_eq(frame.current(), false)
			helpers.assert_true(Owner.capture_collision_inventory().current())
		end)
	end)
end)

helpers.describe("owned roll journal action acknowledgement", function()
	helpers.it("does not advance a roll after an action explicitly refuses", function()
		local Engine = require("tap_hold.engine.engine")
		local Pair = require("keyboard.engine.keys.combination_engine")
		local base = Engine.new({ keys = { space = { hold_modifier = "shift" }, escape = { tap_action = "copy" },
			delete = { tap_action = "paste" } }, roll_keys = { "space" }, tap_min_ms = 0,
			lone_tap_max_ms = 0, one_shot_timeout_ms = 1000 })
		local proof = function() return { current = function() return true end, sealed = function() return true end } end
		local ports = { capture_buffered_input = function() return {} end,
			buffered_input_current = function() return true end,
			buffered_input_view = function() return { source = "a", physical_generation = 1 } end }
		local options = { keys = {}, capture = function() return nil end, capture_action = function() return nil end }
		local pair = Pair.new(base, options, ports, nil, { capture_runtime = proof, capture_tap = proof, current = function() return true end })
		local receipt = { source = "a", generation = 1, ready = true, physical = true, physical_down = {} }
		pair:process(57, 1, 0, receipt); pair:process(1, 1, 10, receipt)
		local _, _, _, journal = pair:process(111, 1, 20, receipt)
		local first = assert(journal.next()); helpers.assert_true(first.ack(true)); helpers.assert_true(first.finish(receipt))
		local action = assert(journal.next()); helpers.assert_eq(action.tap, "copy"); helpers.assert_true(action.ack(true))
		helpers.assert_eq(action.run(function() return false end, receipt), false)
		helpers.assert_eq(action.finish(receipt), false)
		local next_step, reason = journal.next(); helpers.assert_eq(next_step, nil); helpers.assert_eq(reason, "refused")
	end)
end)

-- One chord action this driver lacks (another OS's, written by a shared
-- configuration) used to drop every chord without a word (TCL-003).
helpers.describe("chord slots read from config.toml", function()
	local function chord_snapshot(chords, assignable)
		local text = base_text .. '[mod_combos]\nenabled = true\n'
			.. '[mod_combos.config.caps_lock_then_tab]\ncombo = "' .. chords[1] .. '"\n'
			.. '[mod_combos.config.tab_then_caps_lock]\ncombo = "' .. chords[2] .. '"\n'
		local owner = Owner.new({ keys = catalog, hold_picker = { modifiers = { "ctrl", "shift", "alt" }, layers = { "nav" } },
			files = { read_with_status = function(file)
				if file == path then return text, "ok" end
				return nil, "absent"
			end },
			route = function() return path end,
			is_paused = function() return false end,
			changed = function() return true end,
			actions = { is_assignable = function(action) return assignable[action] == true end } })
		local token = {}
		helpers.assert_true(owner.acquire_configuration(token))
		local snapshot = owner.configuration_snapshot(token)
		helpers.assert_true(owner.release_configuration(token))
		return snapshot
	end
	helpers.it("(tcl-003-foreign-chord-action) a foreign chord action costs only its own pair", function()
		local snapshot = chord_snapshot({ "copy", "mission_control" }, { copy = true })
		helpers.assert_true(snapshot ~= nil and snapshot.chords ~= nil, "the other chords survive")
		helpers.assert_eq(snapshot.chords.caps_lock_then_tab, "copy")
		helpers.assert_eq(snapshot.chords.tab_then_caps_lock, "none", "the foreign action does nothing here")
	end)
	-- Linux turned an unavailable tap or hold, and a pair on a key this keyboard
	-- lacks, into nothing without a word; Windows warns for each.
	helpers.it("(kcl-invalid-pair-slot-logged) an unread pair slot is logged", function()
		local Logger = require("core.logger.engine.shim")
		local warn, warned = Logger.warn, {}
		Logger.warn = function(module, message, ...) warned[#warned + 1] = string.format(message, ...); return warn(module, message, ...) end
		local text = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "foreign_action"\nfuture_then_tab = "copy"\n'
			.. '[shortcuts.key_combination_holds]\ntab_then_caps_lock = "foreign_hold"\n'
		local ok, err = pcall(function()
			local owner = Owner.new({ keys = catalog, hold_picker = { modifiers = { "ctrl", "shift", "alt" }, layers = { "nav" } },
				files = { read_with_status = function(file)
					if file == path then return text, "ok" end
					return nil, "absent"
				end },
				route = function() return path end,
				is_paused = function() return false end,
				changed = function() return true end,
				actions = { is_assignable = function(action) return action == "copy" end } })
			helpers.assert_eq(owner.get_action("caps_lock_then_tab"), "none")
			helpers.assert_eq(owner.get_hold("tab_then_caps_lock"), "none")
		end)
		Logger.warn = warn
		helpers.assert_true(ok, tostring(err))
		local function said(...)
			for _, line in ipairs(warned) do
				local all = true
				for _, part in ipairs({ ... }) do all = all and line:find(part, 1, true) ~= nil end
				if all then return true end
			end
			return false
		end
		helpers.assert_true(said("caps_lock_then_tab", "foreign_action"), "the unavailable tap is logged")
		helpers.assert_true(said("tab_then_caps_lock", "foreign_hold"), "the unavailable hold is logged")
		helpers.assert_true(said("future_then_tab"), "the pair on a missing key is logged")
	end)
	-- The read refuses and logs what no chord runs, as Windows does at its read.
	helpers.it("(kcl-chord-read-refuses-chordless-action) the read refuses what the chord picker refuses", function()
		for _, action in ipairs({ "one_shot_shift" }) do
			local Logger = require("core.logger.engine.shim")
			local warn, warned = Logger.warn, nil
			Logger.warn = function(module, message, ...) warned = string.format(message, ...); return warn(module, message, ...) end
			local ok, snapshot = pcall(chord_snapshot, { "copy", action }, { copy = true, [action] = true })
			Logger.warn = warn
			helpers.assert_true(ok, tostring(snapshot))
			helpers.assert_eq(snapshot.chords.caps_lock_then_tab, "copy", "the other chord survives")
			helpers.assert_eq(snapshot.chords.tab_then_caps_lock, "none", action .. " runs in no chord")
			helpers.assert_true(type(warned) == "string" and warned:find(action, 1, true) ~= nil, action .. " is logged")
		end
	end)
	-- KCD-2 (maintainer decision of 2026-11-22): a chord runs a program launch
	-- and the monitor Alt-Tab, as on Windows and macOS.
	helpers.it("(kcd-2-chord-runs) the read keeps a chord's program launch and monitor Alt-Tab", function()
		for _, action in ipairs({ "run_program", "alt_tab_monitor" }) do
			local snapshot = chord_snapshot({ "copy", action }, { copy = true, [action] = true })
			helpers.assert_eq(snapshot.chords.caps_lock_then_tab, "copy")
			helpers.assert_eq(snapshot.chords.tab_then_caps_lock, action, action .. " runs in a chord")
		end
	end)
end)
