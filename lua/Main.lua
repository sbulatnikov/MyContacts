--------------------------------------------------------------------------------
-- MyContacts / Main.lua
-- Запуск, события, реакции, слеш-команды:
--   /mc           — окно
--   /mc add [ник] — карточка игрока в цели или запись ника вручную
--------------------------------------------------------------------------------
local UI, G, DB = MC.UI, MC.Game, MC.DB
local started = false

-- Кнопка может прислать реакцию дважды (нажатие и отпускание): обрабатываем один раз
local pressed = {}
local function Click( name, fn )
	return function( params )
		local w = params.widget
		local key = name .. ":" .. tostring( w and w:GetInstanceId() or params.sender )
		if params.active == true then
			pressed[ key ] = true
		elseif params.active == false and pressed[ key ] then
			pressed[ key ] = nil
			return
		end
		MC.Log( "клик", name, "виджет=", w and w:GetName(), "active=", params.active ) --@debug
		fn( params )
	end
end

-- клик по кнопке сразу после перетаскивания не открывает окно
local dragEnd = nil
local function ButtonDragMoved()
	local id = DnD.Dragging
	local w = id and DnD.Widgets and DnD.Widgets[ id ]
	if not w or w.wtMovable:GetName() ~= "MCHost" then return false end
	local p, r = DnD.Place, DnD.Reset
	return ( p and r and ( p.posX ~= r.posX or p.posY ~= r.posY ) ) and true or false
end

local function OnMain()
	if ButtonDragMoved() then return end
	if dragEnd and MC.tick - dragEnd <= 1 then
		dragEnd = nil
		return
	end
	dragEnd = nil
	UI.ToggleWindow()
end

local CLICKS = {
	mc_main = OnMain,
	mc_main_right = UI.OnButtonTarget,
	mc_close = function() UI.ShowWindow( false ) if DB.IsDirty() then DB.Flush() end end,
	mc_gear = UI.OnGear,
	mc_search_clear = UI.OnSearchClear,
	mc_sort = UI.OnSort,
	mc_target = UI.OnTarget,
	mc_filter = UI.OnFilter,
	mc_reset = UI.OnReset,
	mc_track = UI.OnTrack,
	mc_row = UI.OnRow,
	mc_rowmark = UI.OnRowMark,
	mc_menu = UI.OnMenu,
	mc_empty_add = UI.OnEmptyAdd,
	mc_card_close = UI.CloseCard,
	mc_card_mark = UI.OnCardMark,
	mc_tab = UI.OnTab,
	mc_note_expand = UI.ExpandNotes,
	mc_note_add = UI.OnNoteAdd,
	mc_note_edit = UI.OnNoteEdit,
	mc_note_del = UI.OnNoteDel,
	mc_card_delete = UI.OnCardDelete,
	mc_ed_save = UI.OnEdSave,
	mc_ed_cancel = UI.OnEdCancel,
	mc_cf_ok = UI.OnConfirmOk,
	mc_cf_cancel = UI.OnConfirmCancel,
	mc_set_switch = UI.OnSetSwitch,
	mc_step_minus = UI.OnStepMinus,
	mc_step_plus = UI.OnStepPlus,
	mc_clean_now = UI.OnCleanNow,
	mc_wipe = UI.OnWipe,
	mc_reset_cfg = UI.OnResetCfg,
}

local OTHER_REACTIONS = {
	mc_search_changed = UI.OnSearchChanged,
	mc_search_enter = UI.OnSearchEnter,
	mc_search_esc = UI.OnSearchEsc,
	mc_search_focus = UI.OnSearchFocus,
	mc_list_up = UI.OnListUp,
	mc_list_down = UI.OnListDown,
	mc_notes_up = UI.OnNotesUp,
	mc_names_up = UI.OnNamesUp,
	mc_names_down = UI.OnNamesDown,
	mc_guilds_up = UI.OnGuildsUp,
	mc_guilds_down = UI.OnGuildsDown,
	mc_notes_down = UI.OnNotesDown,
	mc_ed_changed = UI.OnEdChanged,
	mc_step_up = UI.OnStepPlus,
	mc_step_down = UI.OnStepMinus,
}

local function OnSecond()
	MC.tick = MC.tick + 1
	G.OnSecond()
	UI.OnSecond()
	MC.Probe.PerfSecond() --@debug
end

local function OnSlash( p )
	local raw = MC.Trim( MC.S( p.text ) )
	local text = MC.Lower( raw )
	if text == "/mc" then
		UI.ShowWindow( true )
	elseif text == "/mc add" then
		UI.ShowWindow( true )
		UI.OnTarget()
	elseif string.sub( text, 1, 8 ) == "/mc add " then
		local name = MC.Trim( string.sub( raw, 9 ) )
		local n = MC.CharLen( name )
		if n < MC.NICK_MIN or n > MC.NICK_MAX then
			MC.Chat( "Ник — от 3 до 14 символов", "warning" )
			return
		end
		local r = DB.AddManual( name, G.MyShard() )
		UI.ShowWindow( true )
		UI.OpenCard( r )
	end
	--@debug
	if text == "/mc debug" then
		MC.DEBUG = not MC.DEBUG
		MC.Cfg.Save()
		MC.Chat( "отладка " .. ( MC.DEBUG and "включена: пишу в Personal\\Logs\\mods.txt" or "выключена" ) )
		if MC.DEBUG then MC.Probe.Report() end
	end
	if text == "/mc rating" then MC.Probe.RatingCommand() end
	MC.Probe.PerfCommand( text )
	--@end
end

local function On( ev, fn )
	fn = MC.Probe.Wrap( "event." .. ev, fn ) --@debug
	common.RegisterEventHandler( fn, ev )
end

-- AOPanel: подписки ставятся до появления аватара, а кнопка - после готовности UI.
local panelReady, panelSeen, panelRegistered = false, false, false
local panelNames = { "UserAddon/AOPanelMod", "UserAddon/AOPanel", "UserAddon/AOPanelModFetish" }

local function PanelLoaded()
	for _, name in ipairs( panelNames ) do
		local info = common.GetAddonInfo( name )
		-- Ожидаем: панель не установлена или выключена - оставляем отдельную кнопку.
		if info and info.state == ADDON_STATE_LOADED then return true end
	end
	return false
end

-- Панель копирует дескриптор и пересоздаёт контейнер при изменении настроек.
-- При снятой галочке Show контейнер скрыт или с самого входа отсутствует.
local panelSlot
local function WatchSlot( slot )
	if panelSlot and panelSlot:IsValid() then
		if slot and panelSlot:GetInstanceId() == slot:GetInstanceId() then return end
		panelSlot:SetOnShowNotification( false )
	end
	panelSlot = slot
	if slot then slot:SetOnShowNotification( true ) end
end

local function SyncPanel()
	if not panelRegistered then return end
	for _, name in ipairs( panelNames ) do
		local form = common.GetAddonMainForm( name )
		-- Ожидаем: другая версия панели или форма ещё не создана — проверим снова на секундном событии.
		local main = form and form:GetChildUnchecked( "MainPanel", false )
		if main then
			local slot = main:GetChildUnchecked( "MyContacts", false )
			WatchSlot( slot )
			MC.Show( MC.W( "MCHost" ), not slot or not slot:IsVisible() )
			return
		end
	end
	WatchSlot( nil )
	local info = common.GetAddonInfo( "UserAddon/AOPanelModFetish" )
	MC.Show( MC.W( "MCHost" ), info and info.state == ADDON_STATE_LOADED or false )
end
-- Пересоздание кнопки не всегда сопровождается событием видимости старого виджета.
local function CheckPanel()
	if panelRegistered and ( not panelSlot or not panelSlot:IsValid() ) then SyncPanel() end
end

common.RegisterEventHandler( function( p )
	if panelSlot and panelSlot:IsValid() and p.widget and p.widget:IsValid()
		and p.widget:GetInstanceId() == panelSlot:GetInstanceId() then SyncPanel() end
end, "EVENT_WIDGET_SHOW_CHANGED" )

local function PanelRegister()
	if not panelReady then return end
	common.SendUserModsEvent( "AOPANEL_SEND_ADDON", {
		name = "MyContacts", sysName = "MyContacts",
		param = { ptype = "button", size = 26, icon = MC.W( "AOPanelIcon" ),
			header = { val = userMods.ToWString( "" ) } }
	} )
	panelRegistered = true
	SyncPanel()
end

local function PanelStart()
	panelSeen = true
	PanelRegister() -- повторный START означает, что панель пересоздала свои кнопки
end

local function PanelState( p )
	if p.name == "UserAddon/MyContacts" and ( p.state == ADDON_STATE_UNLOADING or p.state == ADDON_STATE_RELOADING ) then
		panelRegistered = false
		WatchSlot( nil )
		return
	end
	if p.name ~= panelNames[ 1 ] and p.name ~= panelNames[ 2 ] and p.name ~= panelNames[ 3 ] then return end
	if p.state == ADDON_STATE_LOADED then
		panelSeen = true
		if not panelRegistered then PanelRegister() end
	elseif p.state == ADDON_STATE_UNLOADING or p.state == ADDON_STATE_NOT_LOADED
		or p.state == ADDON_STATE_NOT_INITED or p.state == ADDON_STATE_RELOADING then
		panelSeen, panelRegistered = false, false
		WatchSlot( nil )
		if panelReady then MC.Show( MC.W( "MCHost" ), true ) end
	end
end

local function InitPanel()
	panelReady = true
	if panelSeen or PanelLoaded() then PanelRegister() end
end

common.RegisterEventHandler( PanelStart, "AOPANEL_START" )
common.RegisterEventHandler( PanelState, "EVENT_ADDON_LOAD_STATE_CHANGED" )
common.RegisterEventHandler( function( p )
	if panelReady and p.sender == "MyContacts" then UI.ToggleWindow() end
end, "AOPANEL_BUTTON_LEFT_CLICK" )
common.RegisterEventHandler( function( p )
	if panelReady and p.sender == "MyContacts" then UI.OnButtonTarget() end
end, "AOPANEL_BUTTON_RIGHT_CLICK" )

local function Start()
	if started then
		if MC.UI.ui.main then G.ClearLinks() G.Start() end
		return
	end
	started = true
	local t0 = MC.NowMs() --@debug
	MC.Cfg.Load()
	MC.Probe.PerfInstall() --@debug
	if not DB.Load() then
		MC.Chat( "Не удалось прочитать формат базы. Работа остановлена, данные сохранены без изменений.", "warning" )
		return
	end
	if MC.cfg.cleanup and not DB.upgrading then
		local n = DB.Cleanup( MC.cfg.cleanupDays, MC.cfg.maxPlain )
		if n > 0 then MC.Log( "очистка при входе: удалено", n ) end --@debug
	end
	UI.Init()

	-- полоса прокрутки списка тоже работает через DnD: перехватываем начало, движение и конец перетаскивания
	local pick, dragTo = DnD.OnPickAttempt, DnD.OnDragTo
	DnD.OnPickAttempt = function( params )
		pick( params )
		if UI.IsScrollDrag() then UI.OnTrackPick( params.posY ) end
	end
	DnD.OnDragTo = function( params )
		dragTo( params )
		if UI.IsScrollDrag() then UI.OnThumbMoved() end
	end
	MC.MoveWindowPlaces()
	DnD.Init( MC.W( "MCHost" ), MC.W( "MCButton" ), true, true )
	DnD.Init( MC.W( "MainWindow" ), MC.W( "MainHeader" ), true, true )
	DnD.Init( MC.W( "CardWindow" ), MC.W( "CardHeader" ), true, true )
	UI.InitScroll()
	local stop = DnD.StopDragging
	DnD.StopDragging = function( ... )
		if ButtonDragMoved() then dragEnd = MC.tick end
		local scroll = UI.IsScrollDrag()
		local r = stop( ... )
		if scroll then UI.OnThumbReleased() end
		return r
	end

	for name, fn in pairs( CLICKS ) do common.RegisterReactionHandler( Click( name, fn ), name ) end
	for name, fn in pairs( OTHER_REACTIONS ) do common.RegisterReactionHandler( fn, name ) end

	--@debug
	for _, ev in ipairs( MC.Probe.EVENTS ) do On( ev, MC.Probe.Event( ev ) ) end
	On( "EVENT_CHAT_MESSAGE", MC.Probe.Chat )
	--@end
	On( "EVENT_SECOND_TIMER", function() CheckPanel() OnSecond() end )
	On( "EVENT_UNKNOWN_SLASH_COMMAND", OnSlash )
	On( "EVENT_UNITS_CHANGED", G.OnUnitsChanged )
	On( "EVENT_UNIT_GUILD_CHANGED", G.OnDataChanged )
	On( "EVENT_PLAYER_GEAR_SCORE_CHANGED", G.OnDataChanged )
	On( "EVENT_CHAT_MESSAGE", G.OnChatMessage )
	On( "EVENT_GROUP_MEMBER_CHANGED", G.MemberChanged )
	On( "EVENT_RAID_MEMBER_CHANGED", G.MemberChanged )
	for _, ev in ipairs( { "EVENT_GROUP_MEMBER_ADDED", "EVENT_GROUP_MEMBER_REMOVED", "EVENT_GROUP_APPEARED", "EVENT_GROUP_DISAPPEARED",
		"EVENT_GROUP_CONVERTED", "EVENT_GROUP_CHANGED", "EVENT_RAID_MEMBER_ADDED", "EVENT_RAID_MEMBER_REMOVED", "EVENT_RAID_APPEARED",
		"EVENT_RAID_DISAPPEARED", "EVENT_RAID_CHANGED" } ) do
		On( ev, G.MarkRoster )
	end
	On( "EVENT_GUILD_APPEARED", G.InitGuild )
	On( "EVENT_GUILD_MEMBER_ADDED", G.OnGuildMemberAdded )
	On( "EVENT_GUILD_MEMBER_REMOVED", G.OnGuildMemberRemoved )
	On( "EVENT_INSPECT_STARTED", G.OnInspectStarted )
	On( "EVENT_AVATAR_TARGET_CHANGED", UI.OnTargetChanged )
	G.Start()
	UI.Render()
	MC.Log( "MyContacts " .. MC.VERSION .. " загружен за " .. ( MC.NowMs() - t0 ) .. " мс, записей " .. DB.Count() ) --@debug
	if MC.DEBUG then MC.Probe.Report() end --@debug
	-- Перед выходом из игры — дописать базу.
	-- Ожидаем: события EVENT_AVATAR_DESTROYED нет в документации, но подписка на него проходит без ошибок.
	-- Если клиент перестанет его знать, ошибка подписки попадёт в mods.txt; подписка стоит последней,
	-- чтобы не сорвать остальной запуск. База всё равно пишется раз в минуту и при закрытии окна.
	On( "EVENT_AVATAR_DESTROYED", function() G.ClearLinks() if DB.IsDirty() then DB.Flush() end end )
	InitPanel()
end

common.RegisterEventHandler( Start, "EVENT_AVATAR_CREATED" )
if avatar.IsExist() then Start() end
