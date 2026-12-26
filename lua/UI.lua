--------------------------------------------------------------------------------
-- MyContacts / UI.lua
-- Кнопка на экране, главное окно (поиск, фильтры, список), карточка игрока,
-- редактор заметки, подтверждения, настройки, подсказки.
-- Список — пул из 16 строк: виджеты не создаются и не удаляются, у строк нет наведения.
--------------------------------------------------------------------------------
MC.UI = {}
local UI = MC.UI
local DB = MC.DB
local W, Child, Show, Enable, Fade, SetText, SetVariant, SetTex = MC.W, MC.Child, MC.Show, MC.Enable, MC.Fade, MC.SetText,
	MC.SetVariant, MC.SetTex
local S, WS = MC.S, MC.WS

local ui = {}
UI.ui = ui
UI.view = "main"

local ROWS, ROW_H, WHEEL_ROWS = 16, 31, 3
local NAME_ROWS = 15         -- строк в «Ники»: первая — текущий, остальные — история
local GUILD_ROWS = 15        -- строк в «Гильдии» (название слева, ранг справа): первая — текущая
-- рейтинг арен в карточке: поле записи (DB.lua), имя строки виджетов (gen/build.py), подпись
local ARENAS = {
	{ key = "a3", row = "FA3", label = "3х3" },
	{ key = "a6", row = "FA6", label = "6х6" },
	{ key = "z3", row = "FZ3", label = "Заруба 3х3" },
}
local TRACK_H = 496
-- эмблемы классов в карточке (размеры — как в gen/build.py): первая — текущий класс,
-- остальные — классы, на которых игрок был замечен раньше
local CLS_SLOTS = 6
local NICK_X, CLS_STEP, CLS_GAP = 30, 26, 8
local CARD_W = 600
-- заметки в карточке (числа — как в gen/build.py): блок заметки подстраивается под текст
local NOTE_CARDS = 7                    -- блоков в пуле
local NOTES_Y, NOTES_H = 382, 214       -- область заметок в окне карточки
local NOTE_GAP = 8                      -- промежуток между блоками
local NOTE_TEXT_W = 548                 -- ширина текста заметки
local NOTE_FIT = 0.92                   -- запас: ширины символов в MC.LineCount приблизительные
local NOTE_LINE_H = 19                  -- строка шрифта 16 (в игре шаг 18 px) с запасом
local NOTE_TOP, NOTE_FOOT = 29, 7       -- отступ над текстом; место под дату и кнопки
local NOTE_TEXT_PAD = 4                 -- запас высоты текста (выносные элементы последней строки)

local filt = { neu = false, neg = false, pos = false, notes = false, recent = false }
local search, searchL = "", ""
local items = {}
local offset = 0
local selected = nil
local listDirty = true
local builtVersion = -1
local menuRec = nil
local cardRec = nil
local cardDirty = false
local notesOff = 0
local page, expanded = "TabHome", false
local namesOff, guildsOff = 0, 0
local editor = nil          -- { mode = "add" | "edit", index, orig }
local confirm = nil         -- { ok = function }
local lowerCache = setmetatable( {}, { __mode = "k" } )

local MARK_KEY = { [ 0 ] = "NEU", [ 1 ] = "POS", [ -1 ] = "NEG" }
local FAC_NAME = { [ 1 ] = "Лига", [ 2 ] = "Империя" }
local FAC_DOT = { [ 0 ] = "DOT_NONE", [ 1 ] = "DOT_LEAGUE", [ 2 ] = "DOT_EMPIRE" }

local SWITCHES = {
	{ k = "warnGroup", label = "Вступление в группу или отряд" },
	{ k = "warnGuild", label = "Вступление в гильдию" },
	{ k = "warnWhisperIn", label = "Входящее личное сообщение" },
	{ k = "warnWhisperOut", label = "Исходящее личное сообщение" },
	{ k = "collectNear", label = "Обновлять игроков рядом" },
	{ k = "collectChat", label = "Записывать писавших в чат" },
	{ k = "renameNotify", label = "Сообщать о смене ника" },
	{ k = "cleanup", label = "Удалять старых нейтральных" },
}
local STEPS = {
	{ k = "pause", label = "Пауза для лички", min = MC.PAUSE_MIN, max = MC.PAUSE_MAX, step = MC.PAUSE_STEP, unit = " с" },
	{ k = "cleanupDays", label = "Не встречались, дней", min = MC.DAYS_MIN, max = MC.DAYS_MAX, step = MC.DAYS_STEP, unit = "" },
}

--------------------------------------------------------------------------------
-- Инициализация
--------------------------------------------------------------------------------
function UI.Init()
	ui.host = W( "MCHost" )
	ui.button = W( "MCButton" )
	ui.ring = W( "MCRing" )
	ui.badge = W( "MCBadge" )
	ui.main = W( "MainWindow" )
	ui.mainPage = W( "MainPage" )
	ui.settingsPage = W( "SettingsPage" )
	ui.countText = W( "CountText" )
	ui.gear = W( "HdrGear" ); ui.gearIcon = W( "HdrGearIcon" )
	ui.searchEdit = W( "SearchEdit" )
	ui.searchHint = W( "SearchHint" )
	ui.searchClear = W( "SearchClear" )
	ui.searchFocus = W( "SearchFocus" )
	ui.sortIcon = W( "SortBtnIcon" )
	ui.target = W( "TargetBtn" ); ui.targetIcon = W( "TargetBtnIcon" )
	ui.filters = {}
	for _, k in ipairs( { "FAll", "FNeu", "FNeg", "FPos", "FNotes", "FRecent" } ) do
		local b = W( k )
		ui.filters[ k ] = { w = b, icon = Child( b, k .. "Icon" ) }
	end
	ui.reset = W( "FReset" )
	ui.rows = {}
	for i = 1, ROWS do
		local row = W( "Row" .. i )
		ui.rows[ i ] = { w = row, btn = Child( row, "RowBtn" ), mark = Child( Child( row, "RowMark" ), "RowMarkIcon" ),
			dot = Child( row, "RowDot" ), gs = Child( row, "RowGS" ), total = Child( row, "RowNotes" ), nick = Child( row, "RowNick" ), small = Child( row, "RowSmall" ), note = Child( row, "RowNote" ), ren = Child( row, "RowRen" ) }
	end
	ui.track = W( "ScrollTrack" )
	ui.thumb = W( "ScrollThumb" )
	ui.emptyIcon = W( "EmptyIcon" )
	ui.emptyText = W( "EmptyText" )
	ui.emptyReset = W( "EmptyReset" )
	ui.emptyAdd = W( "EmptyAdd" )
	ui.menu = W( "MarkMenu" )
	-- настройки
	SetText( W( "SetSectReact" ), "Реакции на отрицательных" )
	SetText( W( "SetSectBase" ), "База игроков" )
	SetText( W( "SetSectCommon" ), "Общее" )
	ui.sw = {}
	for i, s in ipairs( SWITCHES ) do
		local row = W( "SetSw" .. i )
		ui.sw[ i ] = { row = row, name = Child( row, "SetName" ), switch = Child( row, "SetSwitch" ) }
		SetText( ui.sw[ i ].name, s.label )
	end
	ui.steps = {}
	for i, s in ipairs( STEPS ) do
		local row = W( "SetStep" .. i )
		local box = Child( row, "StepBox" )
		ui.steps[ i ] = { row = row, name = Child( row, "SetName" ), box = box, value = Child( box, "StepValue" ),
			minus = Child( box, "StepMinus" ), plus = Child( box, "StepPlus" ) }
		SetText( ui.steps[ i ].name, s.label )
	end
	ui.stats = W( "SetStats" )
	ui.cleanNow = W( "SetCleanNow" )
	ui.wipe = W( "SetWipe" )
	-- карточка
	ui.card = W( "CardWindow" )
	ui.cardDot = W( "CardDot" )
	ui.cardNick = W( "CardNick" )
	ui.cardInfo = W( "CardInfo" )
	ui.clsSlots = {}
	for i = 1, CLS_SLOTS do ui.clsSlots[ i ] = W( "ClsSlot" .. i ) end
	ui.cardChips = { [ 0 ] = W( "CardMarkNeu" ), [ 1 ] = W( "CardMarkPos" ), [ -1 ] = W( "CardMarkNeg" ) }
	ui.cardChipIcons = { [ 0 ] = W( "CardMarkNeuIcon" ), [ 1 ] = W( "CardMarkPosIcon" ), [ -1 ] = W( "CardMarkNegIcon" ) }
	SetText( W( "HomeTitle" ), "Главная" )
	SetText( W( "RatingTitle" ), "Рейтинг" )
	SetText( W( "RatingLegend" ), "Победы / бои" )
	SetText( W( "NoteLimit" ), "Лимит 99" )
	ui.fields = { uid = W( "FUidValue" ),
		guild = W( "FGuildValue" ), rank = W( "FRankValue" ) }
	SetText( W( "FGuildLabel" ), "Гильдия" )
	SetText( W( "FRankLabel" ), "Ранг" )
	SetText( W( "FUidLabel" ), "UID" )
	ui.arenas = {}
	for i, a in ipairs( ARENAS ) do
		ui.arenas[ i ] = { score = W( a.row .. "Score" ), info = W( a.row .. "Info" ), games = W( a.row .. "Games" ) }
		local icon, label = W( a.row .. "Icon" ), W( a.row .. "Label" )
		local available = MC.Tex( "MODE_" .. a.row ) ~= nil
		SetText( label, a.label )
		Show( icon, available )
		Show( label, not available )
		-- Ожидаем: нет текстуры режима — оставляем место для полного названия.
		if not available and a.key == "z3" then
			MC.Place( ui.arenas[ i ].score, { posX = 100 } )
			MC.Place( ui.arenas[ i ].info, { posX = 156, sizeX = 144 } )
		end
	end
	ui.namesTitle = W( "NamesTitle" )
	ui.guildsTitle = W( "GuildsTitle" )
	ui.nameRows, ui.guildRows = {}, {}
	for i = 1, NAME_ROWS do
		local row = W( "NamesRow" .. i )
		ui.nameRows[ i ] = { w = row, num = Child( row, "NamesNum" ), nick = Child( row, "NamesText" ) }
	end
	for i = 1, GUILD_ROWS do
		local grow = W( "GuildsRow" .. i )
		ui.guildRows[ i ] = { w = grow, num = Child( grow, "GuildsNum" ), nick = Child( grow, "GuildsText" ), rank = Child( grow, "GuildsRank" ) }
	end
	ui.notesTitle = W( "NotesTitle" )
	ui.noteCards = {}
	for i = 1, NOTE_CARDS do
		local c = W( "NoteCard" .. i )
		ui.noteCards[ i ] = { w = c, text = Child( c, "NoteText" ), date = Child( c, "NoteDate" ) }
	end
	ui.notesEmpty = W( "NotesEmpty" )
	ui.notesEmptyAdd = W( "NotesEmptyAdd" )
	ui.notesMore = W( "NotesMore" )
	SetText( ui.notesEmpty, "Заметок нет" )
	-- редактор и подтверждение
	ui.editorLayer = W( "EditorLayer" )
	ui.edTitle = W( "EdTitle" )
	ui.edEdit = W( "EdEdit" )
	ui.edCount = W( "EdCount" )
	ui.edSave = W( "EdSave" )
	ui.confirm = W( "Confirm" )
	ui.cfTitle = W( "CfTitle" )
	ui.cfText = W( "CfText" )
	ui.cfOk = W( "CfOk" )

	SetText( ui.searchHint, "Ник, прежний ник или UID" )
	Show( ui.main, false )
	Show( ui.card, false )
	Show( ui.menu, false )
	Show( ui.confirm, false )
	Show( ui.editorLayer, false )
end

--------------------------------------------------------------------------------
-- Список: фильтр и сортировка (пересчёт только при смене условий или данных)
--------------------------------------------------------------------------------
local function LowerOf( n )
	local l = lowerCache[ n ]
	if not l then l = MC.Lower( n.n or "" ) lowerCache[ n ] = l end
	return l
end

local function AnyFilter()
	return filt.neu or filt.neg or filt.pos or filt.notes or filt.recent or search ~= ""
end

local function Rebuild()
	local res = {}
	local anyMark = filt.neu or filt.neg or filt.pos
	local now = MC.NowMin() or 0
	local q = searchL
	for _, r in pairs( DB.players ) do
		local m = r.mark or 0
		local ok = true
		if anyMark then ok = ( m == 0 and filt.neu ) or ( m == 1 and filt.pos ) or ( m == -1 and filt.neg ) end
		if ok and filt.notes then ok = r.notes ~= nil and #r.notes > 0 end
		if ok and filt.recent then ok = ( r.seen or 0 ) >= now - 1440 end
		r._match = false
		if ok and q ~= "" then
			if not string.find( r.nameL, q, 1, true ) and not ( r.uid and string.find( MC.Lower( r.uid ), q, 1, true ) ) then
				ok = false
				if r.names then
					for _, n in ipairs( r.names ) do
						if string.find( LowerOf( n ), q, 1, true ) then ok = true r._match = true break end
					end
				end
			end
		end
		if ok then res[ #res + 1 ] = r end
	end
	if MC.cfg.sortByName then
		table.sort( res, function( a, b ) return a.nameL < b.nameL end )
	else
		table.sort( res, function( a, b )
			local sa, sb = a.seen or 0, b.seen or 0
			if sa ~= sb then return sa > sb end
			return a.nameL < b.nameL
		end )
	end
	items = res
	builtVersion = DB.version
	listDirty = false
	local maxOff = math.max( 0, #items - ROWS )
	if offset > maxOff then offset = maxOff end
end

local thumbDrag = false     -- ползунок тянут мышью: его положение задаёт DnD, мы только листаем список

local function RenderScroll()
	local n = #items
	local show = n > ROWS
	Show( ui.thumb, show )
	if not show or thumbDrag then return end
	local th = math.max( 24, math.floor( TRACK_H * ROWS / n ) )
	local maxOff = n - ROWS
	local y = math.floor( ( TRACK_H - th ) * offset / maxOff + 0.5 )
	local pl = ui.thumb:GetPlacementPlain()
	if pl.posY ~= y or pl.sizeY ~= th then
		pl.posY, pl.sizeY = y, th
		ui.thumb:SetPlacementPlain( pl )
	end
end

local function RenderList()
	for i = 1, ROWS do
		local row, r = ui.rows[ i ], items[ offset + i ]
		if r then
			SetTex( row.mark, "MARK_" .. MARK_KEY[ r.mark or 0 ] )
			local sys = MC.CLASS_SYS[ DB.DictName( "cls", r.cls ) ]
			SetTex( row.dot, sys and ( "CLS_" .. sys ) or "DOT_NONE" )
			SetText( row.gs, ( r.gs or 0 ) > 0 and MC.Num( r.gs ) or "—" )
			local n = r.notes and #r.notes or 0
			SetText( row.total, n > 0 and tostring( math.min( 99, n ) ) or "" )
			MC.Place( row.nick, { sizeX = n > 0 and 130 or ( r.names and 158 or 170 ) } )
			SetText( row.nick, r.name )
			local compact = MC.CharLen( r.name ) > 10 and MC.LineCount( r.name, n > 0 and 146 or 179 ) > 1
			Show( row.nick, not compact )
			Show( row.small, compact )
			if compact then SetText( row.small, r.name ) end
			Show( row.note, r.notes ~= nil and #r.notes > 0 )
			Show( row.ren, r.names ~= nil and #r.names > 0 )
			SetVariant( row.btn, ( r == selected and 1 ) or 0 )
			Show( row.w, true )
		else
			Show( row.w, false )
		end
	end
	RenderScroll()
	-- пустые состояния
	local empty = #items == 0
	local first = DB.Count() == 0
	Show( ui.emptyIcon, empty and first )
	Show( ui.emptyText, empty )
	SetText( ui.emptyText, first and "Пока никого не встретили" or "Не найдено" )
	Show( ui.emptyReset, empty and not first and AnyFilter() )
	local n = MC.CharLen( search )
	local canAdd = empty and search ~= "" and n >= MC.NICK_MIN and n <= MC.NICK_MAX and not string.find( search, "[%s%d%p]" )
	Show( ui.emptyAdd, canAdd and true or false )
end

local function FilterSummary()
	local labels = {}
	for _, pair in ipairs( { { "neu", "Нейтральные" }, { "pos", "Свои" }, { "neg", "Избегать" },
		{ "notes", "Заметки" }, { "recent", "24 ч" } } ) do
		if filt[ pair[1] ] then labels[ #labels+1 ] = pair[2] end
	end
	SetText( W( "TargetError" ), table.concat( labels, " · " ) )
end

local function RenderFilters()
	for key, f in pairs( ui.filters ) do
		local on = ( key == "FAll" and not ( filt.neu or filt.pos or filt.neg or filt.recent or filt.notes ) ) or ( key == "FNeu" and filt.neu ) or ( key == "FNeg" and filt.neg ) or ( key == "FPos" and filt.pos ) or
			( key == "FNotes" and filt.notes ) or ( key == "FRecent" and filt.recent )
		SetVariant( f.w, on and 1 or 0 )
		if key == "FNeu" then SetTex( f.icon, on and "MARK_NEU" or "MARK_NEU_OFF" )
		elseif key == "FNeg" then SetTex( f.icon, on and "MARK_NEG" or "MARK_NEG_OFF" )
		elseif key == "FPos" then SetTex( f.icon, on and "MARK_POS" or "MARK_POS_OFF" )
		elseif key == "FNotes" then SetTex( f.icon, on and "NOTE_CHIP_ON" or "NOTE_CHIP" )
		elseif key == "FRecent" then SetTex( f.icon, on and "CLOCK_ON" or "CLOCK" ) end
	end
	Enable( ui.reset, AnyFilter() )
	SetTex( ui.sortIcon, MC.cfg.sortByName and "SORT_NAME" or "SORT_TIME" )
	Show( ui.searchHint, search == "" )
	Show( ui.searchClear, search ~= "" )
end

--------------------------------------------------------------------------------
-- Настройки
--------------------------------------------------------------------------------
local oldCount = nil
local function RenderSettings()
	local cfg = MC.cfg
	for i, s in ipairs( SWITCHES ) do SetVariant( ui.sw[ i ].switch, cfg[ s.k ] and 1 or 0 ) end
	for i, s in ipairs( STEPS ) do
		local row = ui.steps[ i ]
		SetText( row.value, tostring( cfg[ s.k ] ) .. s.unit )
		local active = true
		if s.k == "pause" then active = cfg.warnWhisperIn or cfg.warnWhisperOut end
		if s.k == "cleanupDays" then active = cfg.cleanup end
		Fade( row.row, active and 1 or 0.45 )
		Enable( row.minus, active and cfg[ s.k ] > s.min )
		Enable( row.plus, active and cfg[ s.k ] < s.max )
	end
	local marked, withNotes = DB.Stats()
	if oldCount == nil then oldCount = DB.Cleanup( cfg.cleanupDays, cfg.maxPlain, nil, true ) end
	SetText( ui.stats, "Отметок " .. marked .. " · с записями " .. withNotes .. " · старых " .. oldCount )
	Enable( ui.cleanNow, oldCount > 0 )
	Enable( ui.wipe, DB.Count() > 0 )
end

--------------------------------------------------------------------------------
-- Кнопка на экране
--------------------------------------------------------------------------------
function UI.RenderButton()
	if not ui.host then return end
	Show( ui.ring, ui.main and ui.main:IsVisible() )
	Show( ui.badge, #MC.Game.groupNegative > 0 )
end

--------------------------------------------------------------------------------
-- Главное окно
--------------------------------------------------------------------------------
function UI.Render()
	if not ui.main then return end
	UI.RenderButton()
	if not ui.main:IsVisible() then return end
	SetText( ui.countText, MC.Num( DB.Count() ) )
	local settings = UI.view == "settings"
	Show( ui.mainPage, not settings )
	Show( ui.settingsPage, settings )
	SetVariant( ui.gear, settings and 1 or 0 )
	SetTex( ui.gearIcon, settings and "GEAR_ON" or "GEAR" )
	if settings then
		RenderSettings()
		return
	end
	if listDirty or builtVersion ~= DB.version then Rebuild() end
	SetTex( ui.targetIcon, MC.Game.HasPlayerTarget() and "TARGET" or "TARGET_OFF" )
	RenderFilters()
	RenderList()
end

function UI.ShowWindow( on )
	Show( ui.main, on )
	if not on then
		Show( ui.menu, false )
		UI.CloseCard()
	else
		listDirty = true
	end
	UI.Render()
end

function UI.ToggleWindow()
	UI.ShowWindow( not ui.main:IsVisible() )
end

-- Данные игрока изменились (сбор, группа, личка)
function UI.DataChanged( r )
	if r and r == cardRec then cardDirty = true end
end

--------------------------------------------------------------------------------
-- Карточка
--------------------------------------------------------------------------------
local function ShortUid( r )
	if not r.uid then return "—" end
	return ( string.gsub( r.uid, "^0x", "" ) )
end

-- Ранги гильдии по номеру, который отдаёт игра (0 — лидер)
UI.RANKS = { [ 0 ] = "Лидер", "Казначей", "Офицер", "Ветеран", "Старшина", "Рядовой", "Дублёр", "Новобранец", "Штрафник", "Изгой" }

local function RankName( rank )
	if rank == nil or rank < 0 then return nil end
	return UI.RANKS[ rank ] or ( "ранг " .. rank )
end

-- Поле «Гильдия» — только название; «Ранг» — отдельно
local function GuildName( name, unknown )
	if unknown then return "Неизвестна" end
	if not name or name == "" then return "Без гильдии" end
	return name
end

-- «Адреналин · Старшина», «Без гильдии», «Неизвестна»
function UI.GuildText( name, rank, unknown )
	if unknown then return "Неизвестна" end
	if not name or name == "" then return "Без гильдии" end
	local rn = rank and UI.RANKS[ rank ]
	if rn then return name .. " · " .. rn end
	if rank then return name .. " · ранг " .. rank end
	return name
end

-- Строка рейтинга арены в карточке: «<арена> <счёт> #<место> <побед>/<игр>(<доля побед>%)».
-- Счёт — главное (отдельное поле, цветом акцента); остальное — пояснение. Даты в строке нет.
-- a — r.a3, r.a6 или r.z3; nil — игр в сезоне нет или рейтинг ещё не читался (в базе это не различается).
function UI.ArenaTexts( a )
	if not a then return "—", "нет данных" end
	local info = "#" .. ( a.t > 0 and tostring( a.t ) or "—" ) .. " " .. a.w .. "/" .. a.g
	-- Ожидаем: счёт есть, а игр ноль (игра прислала неполные данные) — долю побед не считаем
	if a.g > 0 then info = info .. "(" .. math.floor( a.w * 100 / a.g + 0.5 ) .. "%)" end
	return MC.Num( a.s ), info
end

local function RenderArenas( r )
	for i, a in ipairs( ARENAS ) do
		local row = ui.arenas[ i ]
		local score, info = UI.ArenaTexts( r[ a.key ] )
		SetText( row.score, score )
		local result = r[ a.key ]
		SetText( row.info, result and ( "#" .. ( result.t > 0 and tostring( result.t ) or "—" ) ) or info )
		local stats = ""
		if result and result.g > 0 then
			stats = MC.Num( result.w ) .. "/" .. MC.Num( result.g ) .. " · " .. math.floor( result.w * 100 / result.g + 0.5 ) .. "%"
		end
		SetText( row.games, stats )
	end
end

-- Ширина ника известна только после первого кадра.
local classNick, classCount, measureNick
local function PlaceClasses( width )
	local x = math.min( NICK_X + width + CLS_GAP, CARD_W - 12 - classCount * CLS_STEP )
	for i = 1, classCount do
		MC.Place( ui.clsSlots[ i ], { posX = x + ( i - 1 ) * CLS_STEP } )
	end
end

-- names — названия классов (текущий первым). Класс, эмблемы которого в аддоне нет (новый в игре
-- или имя не распознано), пропускаем: он остаётся текстом в строке сведений.
local function RenderClasses( names, nick )
	local n = 0
	for i, name in ipairs( names ) do
		local sys = MC.CLASS_SYS[ name ]
		if sys and n < CLS_SLOTS then
			n = n + 1
			SetTex( ui.clsSlots[ n ], "CLS_" .. sys )
			Fade( ui.clsSlots[ n ], i == 1 and 1 or 0.45 )
		end
	end
	for i = 1, CLS_SLOTS do Show( ui.clsSlots[ i ], i <= n ) end
	if classNick ~= nick or classCount ~= n then
		classNick, classCount, measureNick = nick, n, n > 0
		local reserved = n > 0 and n * CLS_STEP + CLS_GAP or 0
		MC.Place( ui.cardNick, { sizeX = CARD_W - 12 - NICK_X - reserved } )
		PlaceClasses( MC.CharLen( nick ) * 14 )
	end
end

-- Высота блока заметки по её тексту (кэш на заметку: пересчёт только когда текст изменился).
-- Самый высокий блок — вся область заметок: в неё помещается заметка из 300 самых широких букв.
local noteSize = setmetatable( {}, { __mode = "k" } )
local function NoteHeight( n )
	local c = noteSize[ n ]
	if c and c.t == n.t then return c.h end
	local lines = MC.LineCount( n.t or "", math.floor( NOTE_TEXT_W * NOTE_FIT ) )
	local h = math.min( 402, NOTE_TOP + lines * NOTE_LINE_H + NOTE_TEXT_PAD + NOTE_FOOT )
	noteSize[ n ] = { t = n.t, h = h }
	return h
end

-- Высоты блоков, которые помещаются в область, если первой показать заметку off + 1.
-- Первая показывается всегда; следующие — пока целиком входят и хватает блоков в пуле.
local function NotesFit( notes, off )
	local hs, y = {}, 0
	for i = 1, NOTE_CARDS do
		local n = notes[ off + i ]
		if not n then break end
		local h = NoteHeight( n )
		if i > 1 and y + h > NOTES_H then break end
		hs[ i ] = math.min( h, NOTES_H )
		y = y + h + NOTE_GAP
	end
	return hs
end

local function RenderNotes( notes )
	NOTES_Y, NOTES_H = expanded and 194 or 382, expanded and 402 or 214
	local top = expanded and 157 or 345
	for _, w in ipairs( { "NotesTitle", "NoteAdd", "NoteLimit" } ) do MC.Place( W( w ), { posY = top } ) end
	MC.Place( W( "NotesArea" ), { posY = NOTES_Y, sizeY = NOTES_H } )
	Show( W( "NoteAdd" ), #notes < 99 )
	Show( W( "NoteLimit" ), #notes >= 99 )
	Show( W( "NoteExpand" ), not expanded and #notes > 0 )
	Show( W( "NoteFold" ), expanded )
	Show( W( "NotesArea" ), true )
	Show( ui.notesTitle, true )
	SetText( ui.notesTitle, "Заметки  " .. #notes )
	if notesOff > #notes - 1 then notesOff = math.max( 0, #notes - 1 ) end
	-- после удаления или правки: если с предыдущей заметки всё до конца списка помещается — показываем с неё
	while notesOff > 0 and ( notesOff - 1 ) + #NotesFit( notes, notesOff - 1 ) >= #notes do notesOff = notesOff - 1 end
	local hs = NotesFit( notes, notesOff )
	local y = NOTES_Y
	for i = 1, NOTE_CARDS do
		local c, n, h = ui.noteCards[ i ], notes[ notesOff + i ], hs[ i ]
		if h then
			MC.Place( c.w, { posY = y, sizeY = h } )
			MC.Place( c.text, { sizeY = h - NOTE_TOP - NOTE_FOOT } )
			SetText( c.text, n.t or "" )
			local stamp = MC.NoteTime( n.c, n.utc )
			if n.e then stamp = stamp .. "  ·  изм. " .. MC.NoteTime( n.e, n.editedUtc ) end
			SetText( c.date, stamp )
			y = y + h + NOTE_GAP
		end
		Show( c.w, h ~= nil )
	end
	Show( ui.notesEmpty, #notes == 0 )
	Show( ui.notesEmptyAdd, #notes == 0 )
	local more = #notes - notesOff - #hs
	local track = W( "NoteTrack" )
	Show( track, #notes > #hs )
	if #notes > #hs then
		local height = math.max( 18, math.floor( NOTES_H * #hs / #notes ) )
		MC.Place( track, { posY = NOTES_Y, sizeY = NOTES_H } )
		MC.Place( W( "NoteThumb" ), { posY = math.floor( ( NOTES_H - height ) * notesOff / ( #notes - #hs ) ), sizeY = height } )
	end
	local clipped = hs[ 1 ] and NoteHeight( notes[ notesOff + 1 ] ) > hs[ 1 ]
	Show( ui.notesMore, more > 0 or clipped or false )
	if clipped then SetText( ui.notesMore, "Разверните заметки для полного текста" )
	elseif more > 0 then SetText( ui.notesMore, "ещё " .. more .. " — прокрутите колесом" ) end
end

local function RenderCard()
	local r = cardRec
	if not r or not ui.card:IsVisible() then return end
	cardDirty = false
	SetTex( ui.cardDot, FAC_DOT[ r.fac or 0 ] or "DOT_NONE" )
	SetText( ui.cardNick, r.name )
	local parts = {}
	local cls = DB.DictName( "cls", r.cls )
	RenderClasses( DB.Classes( r ), r.name )
	if cls ~= "" then parts[ #parts + 1 ] = cls end
	local shard = DB.DictName( "shard", r.sh )
	if shard ~= "" then parts[ #parts + 1 ] = shard end
	if FAC_NAME[ r.fac or 0 ] then parts[ #parts + 1 ] = FAC_NAME[ r.fac ] end
	parts[ #parts + 1 ] = ( r.gs and r.gs > 0 ) and ( "ГС " .. MC.Num( r.gs ) ) or "ГС —"
	SetText( ui.cardInfo, table.concat( parts, " · " ) )
	for m, chip in pairs( ui.cardChips ) do
		local on = ( r.mark or 0 ) == m
		SetVariant( chip, on and 1 or 0 )
		SetTex( ui.cardChipIcons[ m ], "MARK_" .. MARK_KEY[ m ] .. ( on and "" or "_OFF" ) )
	end
	SetText( ui.fields.uid, ShortUid( r ) )
	local gname = r.g and DB.DictName( "guild", r.g )
	SetText( ui.fields.guild, GuildName( gname, r.g == nil ) )
	SetText( ui.fields.rank, ( gname and gname ~= "" and RankName( r.gr ) ) or "—" )
	RenderArenas( r )
	local icon = W( "GuildItem" )
	local texture = r.liveIcon or ( r.tabard and MC.Tex( "GUILD_" .. r.tabard ) )
	if texture then icon:SetBackgroundTexture( texture ) end
	Show( icon, texture ~= nil )
	local tier = ( { "I", "II", "III" } )[ r.tier or 0 ]
	Show( W( "GuildTier" ), texture ~= nil and tier ~= nil )
	SetText( W( "GuildTier" ), tier or "" )
	for _, name in ipairs( { "FGuildLabel", "FGuildValue" } ) do
		MC.Place( W( name ), { posX = texture and 50 or 0, sizeX = texture and 280 or 330 } )
	end
	local names, gh = r.names or {}, r.gh or {}
	local total = #gh + ( r.g ~= nil and 1 or 0 )
	SetText( ui.namesTitle, "Ники · " .. ( #names + 1 ) )
	SetText( ui.guildsTitle, "Гильдии · " .. total )
	for _, key in ipairs( { "TabHome", "TabNames", "TabGuilds" } ) do
		SetVariant( W( key ), page == key and 1 or 0 )
	end
	Show( W( "Profile" ), page == "TabHome" and not expanded )
	Show( W( "NamesArea" ), page == "TabNames" )
	Show( W( "GuildsArea" ), page == "TabGuilds" )
	namesOff = math.max( 0, math.min( namesOff, #names + 1 - NAME_ROWS ) )
	guildsOff = math.max( 0, math.min( guildsOff, total - GUILD_ROWS ) )
	for i, row in ipairs( ui.nameRows ) do
		local index = i == 1 and 0 or namesOff + i - 1
		local name = index == 0 and r.name or ( names[ index ] and names[ index ].n )
		Show( row.w, name ~= nil )
		if name then
			SetText( row.nick, name )
			SetText( row.num, tostring( #names + 1 - index ) )
		end
	end
	for i, row in ipairs( ui.guildRows ) do
		local index = i == 1 and 0 or guildsOff + i - 1
		local entry = index == 0 and { g = gname, rk = r.gr } or gh[ index ]
		Show( row.w, entry ~= nil )
		if entry then
			SetText( row.nick, GuildName( entry.g, entry.g == nil ) )
			SetText( row.num, total > 0 and tostring( total - index ) or "" )
			SetText( row.rank, entry.g and entry.g ~= "" and RankName( entry.rk ) or "" )
		end
	end
	if page == "TabHome" then
		RenderNotes( r.notes or {} )
	else
		for _, name in ipairs( { "NotesTitle", "NoteAdd", "NoteLimit", "NoteFold", "NoteExpand",
			"NoteTrack", "NotesEmpty", "NotesEmptyAdd", "NotesMore", "NotesArea" } ) do Show( W( name ), false ) end
		for _, card in ipairs( ui.noteCards ) do Show( card.w, false ) end
	end
end

function UI.OnTab( p )
	if not cardRec or not p.widget then return end
	page = p.widget:GetName()
	RenderCard()
end

function UI.ExpandNotes()
	expanded = not expanded
	RenderCard()
end

function UI.OpenCard( r )
	if not r then return end
	if cardRec ~= r then notesOff, namesOff, guildsOff, page, expanded = 0, 0, 0, "TabHome", false end
	cardRec = r
	selected = r
	Show( ui.card, true )
	RenderCard()
	if ui.main:IsVisible() then RenderList() end
end

function UI.CloseCard()
	cardRec = nil
	selected = nil
	Show( ui.card, false )
	Show( ui.editorLayer, false )
	editor = nil
	if ui.main and ui.main:IsVisible() then RenderList() end
end

local function Changed( r )
	listDirty = true
	MC.Game.FlushSoon()
	if r == cardRec then RenderCard() end
	UI.Render()
end

--------------------------------------------------------------------------------
-- Обработчики интерфейса
--------------------------------------------------------------------------------
local function RowIndex( w, prefix )
	local p = w
	for _ = 1, 3 do
		if not p then return nil end
		local n = tonumber( string.match( p:GetName() or "", "^" .. prefix .. "(%d+)$" ) or "" )
		if n then return n end
		p = p:GetParent()
	end
	return nil
end

--------------------------------------------------------------------------------
-- Подтверждение
--------------------------------------------------------------------------------
local function Confirm( title, text, okLabel, fn )
	confirm = { ok = fn }
	SetText( ui.cfTitle, title )
	SetText( ui.cfText, text )
	ui.cfOk:SetVal( "button_label", WS( okLabel ) )
	Show( ui.confirm, true )
end

function UI.OnConfirmOk()
	local c = confirm
	confirm = nil
	Show( ui.confirm, false )
	if c and c.ok then c.ok() end
end

function UI.OnConfirmCancel()
	confirm = nil
	Show( ui.confirm, false )
end

--------------------------------------------------------------------------------
-- Реакции: главное окно
--------------------------------------------------------------------------------
function UI.OnGear()
	UI.view = UI.view == "settings" and "main" or "settings"
	oldCount = nil
	Show( ui.menu, false )
	listDirty = true
	UI.Render()
end

local function SearchText()
	return MC.Trim( S( ui.searchEdit:GetText() ) )
end

function UI.OnSearchChanged()
	search = SearchText()
	searchL = MC.Lower( search )
	offset = 0
	listDirty = true
	UI.Render()
end

function UI.OnSearchClear()
	ui.searchEdit:SetText( WS( "" ) )
	UI.OnSearchChanged()
end

function UI.OnSearchEsc()
	UI.OnSearchClear()
	ui.searchEdit:SetFocus( false )
end

function UI.OnSearchEnter()
	ui.searchEdit:SetFocus( false )
	if #items == 1 then UI.OpenCard( items[ 1 ] ) end
end

function UI.OnSearchFocus( params )
	Show( ui.searchFocus, params.active and true or false )
end

function UI.OnSort()
	MC.cfg.sortByName = not MC.cfg.sortByName
	MC.Cfg.Save()
	listDirty = true
	offset = 0
	UI.Render()
end

-- Карточка игрока в цели; незнакомый игрок при этом записывается по нику.
-- anchor — виджет, под которым показать причину, если карточку открыть нельзя.
local function OpenTarget()
	local r, err = MC.Game.TargetRecord()
	if r then
		FilterSummary()
		listDirty = true
		UI.OpenCard( r )
		UI.Render()
	else
		SetText( W( "TargetError" ), err or "Нет цели" )
		UI.ShowWindow( true )
	end
end

function UI.OnTarget()
	OpenTarget()
end

-- Правый клик по кнопке аддона: карточка игрока в цели сразу, главное окно не открывается
function UI.OnButtonTarget()
	OpenTarget()
end

local FILTER_KEYS = { FNeu = "neu", FNeg = "neg", FPos = "pos", FNotes = "notes", FRecent = "recent" }
function UI.OnFilter( params )
	local name = params.widget and params.widget:GetName()
	if name == "FAll" then
		for k in pairs( filt ) do filt[ k ] = false end
		FilterSummary()
		offset, listDirty = 0, true
		UI.Render()
		return
	end
	local k = FILTER_KEYS[ name or "" ]
	if not k then return end
	filt[ k ] = not filt[ k ]
	FilterSummary()
	offset = 0
	listDirty = true
	UI.Render()
end

function UI.OnReset()
	for k in pairs( filt ) do filt[ k ] = false end
	FilterSummary()
	ui.searchEdit:SetText( WS( "" ) )
	search, searchL = "", ""
	offset = 0
	listDirty = true
	UI.Render()
end

local function Scroll( delta )
	local maxOff = math.max( 0, #items - ROWS )
	local o = math.max( 0, math.min( maxOff, offset + delta ) )
	if o ~= offset then
		offset = o
		Show( ui.menu, false )
		RenderList()
	end
end

function UI.OnListUp() Scroll( -WHEEL_ROWS ) end
function UI.OnListDown() Scroll( WHEEL_ROWS ) end

--------------------------------------------------------------------------------
-- Полоса прокрутки: нажатие на дорожку ставит ползунок под курсор, дальше он тянется
--------------------------------------------------------------------------------
local trackId = nil

local function ThumbHeight()
	local pl = ui.thumb:GetPlacementPlain()
	return pl.sizeY or 24
end

-- положение ползунка (виртуальные пиксели внутри дорожки) -> строка списка
local function OffsetFromThumb( y )
	local maxOff = math.max( 0, #items - ROWS )
	local span = TRACK_H - ThumbHeight()
	if maxOff == 0 or span <= 0 then return 0 end
	return math.max( 0, math.min( maxOff, math.floor( y / span * maxOff + 0.5 ) ) )
end

local function SetOffset( o )
	if o ~= offset then
		offset = o
		Show( ui.menu, false )
		RenderList()
	end
end

function UI.InitScroll()
	if not DnD or not DnD.Init then return end
	DnD.Init( ui.thumb, ui.track, false, true, nil, nil, "default" )
	if DnD.Widgets then trackId = DnD.GetWidgetID( ui.track ) end
end

function UI.IsScrollDrag()
	return trackId ~= nil and DnD.Dragging == trackId
end

-- нажали на дорожку: ползунок центром под курсор
function UI.OnTrackPick( cursorY )
	if #items <= ROWS then return end
	local rect = ui.track:GetRealRect()
	if type( rect ) ~= "table" then return end
	local scr = DnD.Screen or {}
	local k = ( scr.fullVirtualSizeY or 1 ) / ( scr.realSizeY or 1 )
	local th = ThumbHeight()
	local y = ( cursorY - rect.y1 ) * k - th / 2
	y = math.max( 0, math.min( TRACK_H - th, math.floor( y + 0.5 ) ) )
	local pl = ui.thumb:GetPlacementPlain()
	pl.posY = y
	ui.thumb:SetPlacementPlain( pl )
	if DnD.Reset then DnD.Reset.posY, DnD.Reset.highPosY = y, ( DnD.Reset.highPosY or 0 ) end
	if DnD.Place then DnD.Place.posY = y end
	thumbDrag = true
	SetOffset( OffsetFromThumb( y ) )
end

-- ползунок тянут
function UI.OnThumbMoved()
	local pl = ui.thumb:GetPlacementPlain()
	SetOffset( OffsetFromThumb( pl.posY or 0 ) )
end

-- отпустили: ползунок встаёт ровно по строке
function UI.OnThumbReleased()
	thumbDrag = false
	RenderScroll()
end

function UI.OnTrack() end

local function RowRec( params )
	local i = params.widget and RowIndex( params.widget, "Row" )
	return i and items[ offset + i ], i
end

function UI.OnRow( params )
	Show( ui.menu, false )
	local r = RowRec( params )
	if not r then return end
	if r == cardRec and ui.card:IsVisible() then UI.CloseCard() return end
	UI.OpenCard( r )
end

function UI.OnRowMark( params )
	local r, i = RowRec( params )
	if not r then return end
	if ui.menu:IsVisible() and menuRec == r then Show( ui.menu, false ) return end
	menuRec = r
	local pl = ui.menu:GetPlacementPlain()
	pl.posX = 20
	local y = 44 + 90 + 4 + ( i - 1 ) * ROW_H + ROW_H
	if y + 98 > 660 - 8 then y = y - ROW_H - 98 end
	pl.posY = y
	ui.menu:SetPlacementPlain( pl )
	Show( ui.menu, true )
end

local MENU_MARK = { MenuNeu = 0, MenuPos = 1, MenuNeg = -1 }
function UI.OnMenu( params )
	local m = MENU_MARK[ params.widget and params.widget:GetName() or "" ]
	Show( ui.menu, false )
	if m == nil or not menuRec then return end
	DB.SetMark( menuRec, m )
	Changed( menuRec )
	menuRec = nil
end

function UI.OnEmptyAdd()
	local r = DB.AddManual( search, MC.Game.MyShard() )
	listDirty = true
	UI.OpenCard( r )
	Changed( r )
end

--------------------------------------------------------------------------------
-- Реакции: карточка
--------------------------------------------------------------------------------
local CHIP_MARK = { CardMarkNeu = 0, CardMarkPos = 1, CardMarkNeg = -1 }
function UI.OnCardMark( params )
	local m = CHIP_MARK[ params.widget and params.widget:GetName() or "" ]
	if m == nil or not cardRec then return end
	DB.SetMark( cardRec, m )
	Changed( cardRec )
end

function UI.OnNotesUp()
	if notesOff > 0 then notesOff = notesOff - 1 RenderCard() end
end

-- вниз листаем, пока последняя заметка не показана целиком
function UI.OnNotesDown()
	local notes = cardRec and cardRec.notes or {}
	if notesOff + #NotesFit( notes, notesOff ) < #notes then notesOff = notesOff + 1 RenderCard() end
end

function UI.OnNamesUp() if namesOff > 0 then namesOff = namesOff - 1 RenderCard() end end
function UI.OnNamesDown() namesOff = namesOff + 1 RenderCard() end
function UI.OnGuildsUp() if guildsOff > 0 then guildsOff = guildsOff - 1 RenderCard() end end
function UI.OnGuildsDown() guildsOff = guildsOff + 1 RenderCard() end

-- Цель сменилась: иконка кнопки «Карточка игрока в цели»
function UI.OnTargetChanged()
	if not ( ui.main and ui.main:IsVisible() ) then return end
	SetTex( ui.targetIcon, MC.Game.HasPlayerTarget() and "TARGET" or "TARGET_OFF" )
end

local function NoteIndex( params )
	local i = params.widget and RowIndex( params.widget, "NoteCard" )
	return i and ( notesOff + i )
end

-- Текст из поля ввода. Поле многострочное только на вид (перенос по словам); если перевод строки
-- всё же попал в текст (вставка из буфера), заменяем его пробелом: заметка хранится одной строкой.
local function EdText()
	return MC.Trim( ( string.gsub( S( ui.edEdit:GetText() ), "[\r\n]+", " " ) ) )
end

local function RenderEditor()
	if not editor then return end
	local t = EdText()
	local n = MC.CharLen( t )
	SetText( ui.edCount, n .. " / " .. MC.NOTE_MAX )
	Enable( ui.edSave, t ~= "" and t ~= editor.orig )
end

local function OpenEditor( mode, index )
	if not cardRec then return end
	local text = ""
	if mode == "edit" then text = cardRec.notes and cardRec.notes[ index ] and cardRec.notes[ index ].t or "" end
	editor = { mode = mode, index = index, orig = text }
	SetText( ui.edTitle, mode == "add" and "Новая заметка" or "Заметка" )
	ui.edEdit:SetText( WS( text ) )
	Show( ui.editorLayer, true )
	ui.edEdit:SetFocus( true )
	RenderEditor()
end

function UI.OnNoteAdd()
	if cardRec and ( not cardRec.notes or #cardRec.notes < 99 ) then OpenEditor( "add" ) end
end

function UI.OnNoteEdit( params )
	local i = NoteIndex( params )
	if i then OpenEditor( "edit", i ) end
end

function UI.OnNoteDel( params )
	local i = NoteIndex( params )
	local r = cardRec
	local n = r and r.notes and r.notes[ i ]
	if not n then return end
	local preview = n.t or ""
	if MC.CharLen( preview ) > 60 then preview = string.sub( preview, 1, 60 ) .. "…" end
	Confirm( "Удалить заметку?", preview, "Удалить", function()
		DB.DelNote( r, i )
		Changed( r )
	end )
end

function UI.OnEdChanged() RenderEditor() end

local function CloseEditor()
	editor = nil
	ui.edEdit:SetFocus( false )
	Show( ui.editorLayer, false )
end

function UI.OnEdSave()
	if not editor or not cardRec then return end
	local t = EdText()
	if t == "" or t == editor.orig then return end
	if MC.CharLen( t ) > MC.NOTE_MAX then t = string.sub( t, 1, MC.NOTE_MAX ) end
	if editor.mode == "add" then DB.AddNote( cardRec, t ) notesOff = 0
	else DB.EditNote( cardRec, editor.index, t ) end
	CloseEditor()
	Changed( cardRec )
end

function UI.OnEdCancel()
	if not editor then return end
	if EdText() ~= editor.orig then
		Confirm( "Не сохранять изменения?", "Текст заметки будет потерян", "Не сохранять", CloseEditor )
		return
	end
	CloseEditor()
end

function UI.OnCardDelete()
	local r = cardRec
	if not r then return end
	Confirm( "Удалить из базы?", r.name .. " · заметок: " .. ( r.notes and #r.notes or 0 ), "Удалить", function()
		DB.Delete( r )
		UI.CloseCard()
		Changed( nil )
	end )
end

--------------------------------------------------------------------------------
-- Реакции: настройки
--------------------------------------------------------------------------------
function UI.OnSetSwitch( params )
	local i = params.widget and RowIndex( params.widget, "SetSw" )
	local s = i and SWITCHES[ i ]
	if not s then return end
	MC.cfg[ s.k ] = not MC.cfg[ s.k ]
	MC.Cfg.Save()
	UI.Render()
end

local function Step( params, dir )
	local i = params.widget and RowIndex( params.widget, "SetStep" )
	local s = i and STEPS[ i ]
	if not s then return end
	local v = MC.cfg[ s.k ] + dir * s.step
	v = math.max( s.min, math.min( s.max, v ) )
	if v ~= MC.cfg[ s.k ] then
		MC.cfg[ s.k ] = v
		MC.Cfg.Save()
		if s.k == "cleanupDays" then oldCount = nil end
		UI.Render()
	end
end

function UI.OnStepMinus( params ) Step( params, -1 ) end
function UI.OnStepPlus( params ) Step( params, 1 ) end

function UI.OnCleanNow()
	local n = DB.Cleanup( MC.cfg.cleanupDays, MC.cfg.maxPlain, nil, true )
	if n == 0 then return end
	Confirm( "Удалить старых?", "Удалить " .. n .. " записей: нейтральные без заметок, не встреченные дольше " .. MC.cfg.cleanupDays .. " дней",
		"Удалить", function()
			DB.Cleanup( MC.cfg.cleanupDays, MC.cfg.maxPlain )
			oldCount = nil
			Changed( nil )
		end )
end

function UI.OnWipe()
	local n = DB.Count()
	if n == 0 then return end
	Confirm( "Очистить базу?", "Удалить всех игроков: " .. MC.Num( n ) .. ", вместе с отметками и заметками. Отменить нельзя",
		"Удалить всё", function()
			if UI.CloseCard then UI.CloseCard() end
			DB.Wipe()
			oldCount = nil
			Changed( nil )
		end )
end

function UI.OnResetCfg()
	Confirm( "Сбросить настройки?", "Настройки вернутся к начальным. База игроков не изменится", "Сбросить", function()
		MC.Cfg.Reset()
		UI.Render()
	end )
end

--------------------------------------------------------------------------------
-- Таймер
--------------------------------------------------------------------------------
function UI.OnSecond()
	-- сбор игроков меняет базу постоянно: сам список пересчитываем не чаще раза в 10 секунд
	if ui.main and ui.main:IsVisible() and UI.view == "main" and builtVersion ~= DB.version and MC.tick % 10 == 0 then
		UI.Render()
	elseif ui.main and ui.main:IsVisible() and MC.tick % 3 == 0 then
		SetText( ui.countText, MC.Num( DB.Count() ) )
	end
	if measureNick and cardRec and ui.card:IsVisible() and not cardDirty then
		local rect = ui.cardNick:GetTextRect()
		-- Ожидаем: ник ещё не отрисован — до следующего тика используем оценку.
		if rect and rect.sizeX and rect.sizeX > 0 then
			PlaceClasses( rect.sizeX )
			measureNick = false
		end
	end
	if cardDirty then RenderCard() end
end

--@debug
Rebuild = MC.Probe.Wrap( "ui.rebuildList", Rebuild )
RenderList = MC.Probe.Wrap( "ui.renderList", RenderList )
RenderCard = MC.Probe.Wrap( "ui.renderCard", RenderCard )
--@end
