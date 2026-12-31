--- keyboard/ui/menu_key_combinations.lua

--- Renders shared ordered slots through the actual native picker and publisher.
--- Chord choices retain the original source and publication owner.
local SaveFailure = require("settings.engine.publication.save_failure")
local Shared = require("tap_hold.engine.key_combinations")
local HoldOptions = require("tap_hold.engine.hold_options")
local KeyCatalog = require("tap_hold.engine.key_catalog")
local Features = require("menu.engine.manifest_reader")
local Codec = require("core.text.engine.toml_codec")
local CombinationLabels = require("tap_hold.engine.combination_labels")
local LabelValue = require("core.i18n.engine.label_value")
local SettingEditors = require("keyboard.engine.setting_editors")
local M = {}

--- Whether the chord slot of the ordered pairs is declared on this build.
--- @param pairs table The shortcuts.engine.key_combinations owner.
--- @return boolean
local function chords_declared(pairs)
	local delay_entry=Features.find_entry_by_path(require("settings._generated.keys").KEY.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS)
	local symmetry_entry=Features.find_entry_by_path(require("settings._generated.keys").KEY.MOD_COMBOS_SYMMETRIC)
	return type(delay_entry)=="table" and delay_entry.type=="number"
		and type(symmetry_entry)=="table" and symmetry_entry.type=="boolean"
		and type(pairs.get_chord)=="function" and type(pairs.chord_settings)=="function"
		and type(pairs.chord_pair)=="function"
end

--- Whether one ordered pair has a tap, a hold or a chord set: its row is ticked.
--- @param pairs table The shortcuts.engine.key_combinations owner.
--- @param pair string The ordered pair id.
--- @param chord_declared boolean Whether the chord slot exists.
--- @return boolean assigned
--- @return string tap, string hold, string chord, string|nil chord_pair
local function pair_slots(pairs,pair,chord_declared)
	local tap,hold=pairs.get_action(pair),pairs.get_hold(pair)
	local chord_pair=chord_declared and pairs.chord_pair(pair) or nil
	local chord=chord_pair and pairs.get_chord(pair) or Shared.NONE
	return tap~=Shared.NONE or hold~=Shared.NONE or chord~=Shared.NONE,tap,hold,chord,chord_pair
end

--- How many ordered pairs have a tap, a hold or a chord set: the ticked pair
--- rows, counted in the « Combinaisons de touches (n) » title (maintainer,
--- 2026-12-21).
--- @param ctx table Daemon context with the tap-hold owner.
--- @return integer
function M.assigned_count(ctx)
	local th=ctx.tap_holds
	if type(th)~="table" then return 0 end
	local pairs=require("shortcuts.engine.key_combinations")
	local declared=chords_declared(pairs)
	local keys,count=th.key_catalog(),0
	for _,hand in ipairs({"left","right"}) do
		for _,first in ipairs(KeyCatalog.of_hand(keys,hand)) do
			for _,second in ipairs(keys) do
				if first.id~=second.id and pair_slots(pairs,Shared.pair(first.id,second.id),declared) then count=count+1 end
			end
		end
	end
	return count
end

--- Builds the manifest's ordered-pair group, using a native context's UI ports.
--- @param ctx table Daemon context with tap-hold and action owners.
--- @param ui table Shared renderer, translator, picker, prompt and feedback ports.
--- @return table rows Native submenu rows.
function M.build(ctx,ui)
	local declaration = Features.find_entry_by_path(require("settings._generated.keys").KEY.CATEGORY_ENABLED_KEY_COMBINATIONS)
	if type(declaration) ~= "table" or declaration.type ~= "boolean" or declaration.default ~= true then return {} end
	local th,actions = ctx.tap_holds,ctx.gestures
	local pairs = require("shortcuts.engine.key_combinations")
	local Scope = require("keyboard.engine.keys.combinations_scope")
	local t,renderer = ui.get,ui.manifest
	if type(th)~="table" or type(actions)~="table" then return {} end
	local keys,holds = KeyCatalog.combination_keys(th.key_catalog()),th.hold_options()
	local delay_entry=Features.find_entry_by_path(require("settings._generated.keys").KEY.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS)
	local chord_declared=chords_declared(pairs)
	local function feedback(accepted)
		if accepted~=true then SaveFailure.present(t, function(message) ui.error(message, t("common.error_title")) end) end
		if accepted==true and type(ctx.on_menu_changed)=="function" then ctx.on_menu_changed() end
		return accepted==true
	end
	local function snapshot()
		local retried,settled=pcall(Scope.retry_restore)
		if not retried or settled~=true then return nil end
		local captured,receipt=pcall(pairs.capture_edit_source)
		if not captured or type(receipt)~="table" then return nil end
		local decoded,document=pcall(function() return receipt.status=="ok" and Codec.decode(receipt.content) or {} end)
		if not decoded or type(document)~="table" then return nil end
		local checked,parameter_guard=pcall(actions.capture_parameter_source_guard,document,function() return true end)
		if not checked or type(parameter_guard)~="function" then return nil end
		local source_guard=receipt.guard
		receipt.guard=function()
			local current,exact=pcall(source_guard)
			return current and exact==true and parameter_guard()==true
		end
		if receipt.guard()~=true then return nil end
		return receipt
	end
	local function edit(rows,source)
		if not source then return feedback(false) end
		return feedback(Scope.edit(rows,source))
	end
	local editable = snapshot() ~= nil
	local function action_label(action)
		if action==Shared.NONE then return t("dialog.action_picker.disabled") end
		return ui.action_label(action,actions)
	end
	local function hold_option(value)
		for _,choice in ipairs(holds) do if (choice.kind=="none" and value==Shared.NONE) or choice.id==value then return choice end end
	end
	local function pick(pair,label,current,kind)
		kind=kind or "tap"
		local source=snapshot();if not source then return feedback(false) end
		local binding=Shared.BINDING_SCOPE.."__"..pair
		local items={}
		for _,row in ipairs(actions.get_picker_items()) do
			if row.type~="action" or pairs.validate_slot(kind,pair,row.id)==true then items[#items+1]=row end
		end
		return ui.open_picker(label,current,binding,function(action,picked)
			local checked,current=pcall(source.guard)
			if not checked or current~=true or pairs.validate_slot(kind,pair,action)~=true then return feedback(false) end
			local rows=kind=="combo" and {Features.sparse_operation("mod_combos.config."..pair..".combo",action)}
				or {{section=Shared.TAP_SECTION,key=pair,value=action}}
			local spec=actions.get_action_parameter_spec(action)
			if not spec then return edit(rows,source) end
			-- Commits the pair with its parameter. A typed parameter arrives later,
			-- from an asynchronous prompt the emulation types in (ui.parameter).
			local function complete(value)
				if value==nil then return false end
				if actions.validate_action_parameter(action,value)~=true then return feedback(false) end
				local update=actions.action_parameter_update(binding,action,value)
				if type(update)~="table" then return feedback(false) end
				rows[#rows+1]=update
				return edit(rows,source)
			end
			if type(picked)=="string" then return complete(picked) end
			return ui.parameter(ctx,actions,binding,action,spec,complete)
		end,items)
	end
	-- The hold slot opens the shared action picker on the shared hold options;
	-- a pick it does not offer, a stale source or a refused write keeps it open.
	local function pick_hold(pair,label,current)
		local source=snapshot();if not source then return feedback(false) end
		if type(ui.open_hold_picker)~="function" then return feedback(false) end
		local items,by_id=HoldOptions.picker_items(holds,t,"linux")
		local chosen=hold_option(current)
		return ui.open_hold_picker(label,chosen and HoldOptions.picker_id(chosen) or Shared.NONE,items,function(picked)
			local choice=type(picked)=="string" and by_id[picked] or nil
			local value=choice and (choice.kind=="none" and Shared.NONE or choice.id) or nil
			local checked,exact=pcall(source.guard)
			if value==nil or not checked or exact~=true
				or pairs.validate_slot("hold",pair,value)~=true then return feedback(false) end
			return edit({{section=Shared.HOLD_SECTION,key=pair,value=value}},source)
		end)
	end
	-- What opens a pair's chord; none for a pair with a key no chord takes.
	local function chord_editor(pair,label,chord)
		return pair and function() return pick(pair,label,chord,"combo") end or nil
	end
	-- Offers a pair's pickers to the window that shows it, as its rows open them.
	local function offer_editors(first,second,editors)
		if not editable then return end
		for slot,open in next,editors do
			SettingEditors.offer({family="pair",first=first,second=second,slot=slot},open)
		end
	end
	-- The Windows layout (maintainer decision KCD-8 of 2026-11-21, shared in
	-- tap_hold.engine.combination_labels): one submenu per first key, ticked
	-- when any of its pairs is set, then one row per pair and its summary,
	-- naming its tap, hold and chord in that order.
	local function hand_rows(hand)
		local groups={}
		for _,first in ipairs(KeyCatalog.of_hand(keys,hand)) do
			local rows,any={},false
			for _,second in ipairs(keys) do
				if first.id~=second.id then
					local pair=Shared.pair(first.id,second.id)
					local assigned,tap,hold,chord,chord_pair=pair_slots(pairs,pair,chord_declared)
					-- « Échap + Tab », the key held first then the one struck, as the
					-- Windows and macOS menus and the first-run wizard name a pair.
					local label=ui.key_label(first).." + "..ui.key_label(second)
					local tap_label=action_label(tap)
					local chosen=hold_option(hold)
					local hold_label=chosen and HoldOptions.label(chosen,t,"linux") or t("tap_hold.hold.none")
					local editors={tap=function() return pick(pair,label,tap) end,
						hold=function() return pick_hold(pair,label,hold) end,
						chord=chord_editor(chord_pair,label,chord)}
					offer_editors(first.id,second.id,editors)
					local sub=renderer.build("key_combination_pair_menu","KeyCombinations",nil,nil,{
						commands={[require("settings._generated.keys").COMMAND.KEY_COMBINATION_CLEAR]=function()
							local rows={{section=Shared.TAP_SECTION,key=pair,delete=true},{section=Shared.HOLD_SECTION,key=pair,delete=true}}
							if chord_pair then rows[#rows+1]={section="mod_combos.config."..chord_pair,key="combo",delete=true} end
							return edit(rows,snapshot())
						end},state_getters={key_combination_pair_assigned=function() return assigned end}},
						{["key_combination_slots"]=function() local slots={
							{label=string.format(t("menu.shortcuts.key_combinations_hold_tap"),tap_label),disabled=not editable,
								action=editors.tap},
							{label=string.format(t("menu.shortcuts.key_combinations_hold_hold"),hold_label),disabled=not editable,action=editors.hold},
						}
						if chord_pair then slots[#slots+1]={
							label=string.format(t("menu.shortcuts.key_combinations_chord"),action_label(chord)),disabled=not editable,
							action=editors.chord}
						end
						return slots
					end})
					any=any or assigned
					local summary=CombinationLabels.summary({tap=tap~=Shared.NONE and tap_label or nil,
						hold=hold~=Shared.NONE and hold_label or nil,chord=chord~=Shared.NONE and action_label(chord) or nil},
						t("dialog.action_picker.disabled"))
					rows[#rows+1]={label=LabelValue.compose(t,label,summary),checked=assigned or nil,submenu=sub}
				end
			end
			groups[#groups+1]={label=ui.key_label(first),checked=any or nil,items=rows}
		end
		return groups
	end
	local render={commands={},state_getters={key_combinations_enabled=function() return pairs.is_enabled()==true end}}
	render.commands[require("settings._generated.keys").COMMAND.KEY_COMBINATIONS_TOGGLE]=function()
		local source=snapshot();if not source then return feedback(false) end
		local desired=not pairs.is_enabled()
		local committed=feedback(Scope.set_enabled(desired,source))
		if committed==true then require("menu.ui.builder.feature_notice").feature(t("menu.shortcuts.key_combinations"),desired) end
		return committed
	end
	render.commands[require("settings._generated.keys").COMMAND.SCOPE_RESTORE]=function()
		local source=snapshot();if not source then return feedback(false) end
		return feedback(Scope.apply("recommended",source))
	end
	render.commands[require("settings._generated.keys").COMMAND.SCOPE_CLEAR]=function()
		local source=snapshot();if not source then return feedback(false) end
		return feedback(Scope.apply("clear",source))
	end
	render.state_getters[require("settings._generated.keys").COMMAND.COMBO_SYMMETRIC]=function()
		local settings=chord_declared and pairs.chord_settings() or nil
		return settings~=nil and settings.combo_symmetric==true
	end
	if chord_declared then
	render.commands[require("settings._generated.keys").COMMAND.COMBO_SYMMETRIC]=function()
		local source=snapshot();local settings=chord_declared and pairs.chord_settings() or nil
		if not source or not settings then return feedback(false) end
		settings.combo_symmetric=not settings.combo_symmetric
		return feedback(Scope.set_chord_settings(settings,source))
	end
	render.commands[require("settings._generated.keys").COMMAND.COPY_TAP_TO_COMBO]=function()
		local source=snapshot();if not source or not chord_declared then return feedback(false) end
		return feedback(Scope.copy_taps_to_chords(source))
	end
	end
	local function timing_rows()
		local settings=chord_declared and pairs.chord_settings() or nil
		if not settings then return {} end
		return {{label=string.format(t("menu.tapholds.simultaneous_title"),tostring(settings.simultaneous_threshold_ms).." ms"),
			disabled=not editable,action=function()
				local source=snapshot();if not source or type(ui.prompt_delay)~="function" then return feedback(false) end
				-- Asynchronous: the emulation types in the dialog; the answer commits.
				return ui.prompt_delay(settings.simultaneous_threshold_ms,delay_entry.default,function(selected)
					if selected==nil then return false end
					-- The shared value check names the accepted range; a refusal writes nothing.
					local ValueCheck=require("settings.engine.value_check")
					local key=require("settings._generated.keys").KEY.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS
					-- A blank answer resets it to its default (maintainer decision PCK-13).
					local typed=ValueCheck.parse_entry(ValueCheck.declaration(key),selected,delay_entry.default)
					if not typed.ok then
						ui.error(ValueCheck.refusal_text(key,typed,t),t("dialog.value_check.title"))
						return false
					end
					local delay=typed.value
					if source.guard()~=true then return feedback(false) end
					return feedback(Scope.set_chord_settings({simultaneous_threshold_ms=delay,combo_symmetric=settings.combo_symmetric},source))
				end)==true
			end}}
	end
	return renderer.build("key_combinations_group","KeyCombinations",nil,nil,render,{
		["combo_timings"]=timing_rows,
		["key_combination_rows_left"]=function() return hand_rows("left") end,
		["key_combination_rows_right"]=function() return hand_rows("right") end,
	})
end
return M
