--------------------------------------------------------------------------------
-- MyContacts / Game.lua
-- Что приходит от игры: игроки рядом, группа/отряд, гильдия, личка, осмотр.
-- Без опроса по таймеру и без подписок на отдельных игроков: только общие события.
-- Новые записи — только с постоянным ID: группа, отряд, личка (входящая и исходящая),
-- любой канал чата (настройка collectChat).
-- Встречи и осмотр используют только подтверждённую связь объекта с UID.
-- Рейтинг арен 3х3, 6х6 и «Зарубы» читается там же и по тем же правилам, что рейтинг экипировки:
-- при встрече, у игрока рядом; сам по себе новых записей не создаёт.
--------------------------------------------------------------------------------
MC.Game = {}
local G = MC.Game
local DB = MC.DB
local S = MC.S

local myId, myShard = nil, ""
local links, selfUid = {}, nil
local roster = nil          -- [UID] = true; nil — состав ещё не снят (первый снимок без предупреждений)
local rosterDirty = false
local guildNames = nil      -- [ник_lower] = true
local lastWarn = setmetatable( {}, { __mode = "k" } )   -- [запись] = секунды последнего показанного предупреждения о личке
G.groupNegative = {}        -- ники отрицательных в нашей группе/отряде

--------------------------------------------------------------------------------
-- Сведения о себе
--------------------------------------------------------------------------------
function G.Init()
	myId = avatar.GetId()
	links, selfUid = {}, DB.UidOf( avatar.GetUniqueId() )
	myShard = S( mission.GetShardName() )
end

function G.MyShard() return myShard end

--------------------------------------------------------------------------------
-- Фракция и класс игрока рядом
--------------------------------------------------------------------------------
local FAC_WORDS = {
	{ 1, "лиг" }, { 1, "\208\187\208\184\208\179" }, { 1, "league" },
	{ 2, "импер" }, { 2, "\208\184\208\188\208\191\208\181\209\128" }, { 2, "empire" },
}

local facCache = {}
local function FactionOf( id )
	local fid = unit.GetFactionId( id )
	-- Ожидаем: у юнита может не оказаться фракции или её описания — тогда фракция неизвестна (0)
	if not fid then return 0 end
	local info = fid:GetInfo()
	if type( info ) ~= "table" then return 0 end
	local name = MC.Lower( S( info.name ) .. " " .. S( info.sysName ) )
	if facCache[ name ] then return facCache[ name ] end
	local f = 0
	for _, w in ipairs( FAC_WORDS ) do
		if string.find( name, w[ 2 ], 1, true ) then f = w[ 1 ] break end
	end
	facCache[ name ] = f
	if f == 0 then MC.Log( "фракция не распознана:", name ) end --@debug
	return f
end

local CLASS_RU = MC.CLASS_RU     -- общая с карточкой таблица классов (Util.lua)

local function ClassOf( id )
	local c = unit.GetClass( id )
	-- Ожидаем: GetClass возвращает nil, если данные недоступны
	if type( c ) ~= "table" then return nil end
	local sys = S( c.className or c.sysName or c.name )
	return CLASS_RU[ string.upper( sys ) ] or ( sys ~= "" and sys or nil )
end

local function GearScore( id )
	-- Ожидаем: в PvP-активностях с голосованием за изгнание рейтинг экипировки аддонам недоступен
	-- (так в документации unit.GetGearScore) — проверяем avatar.IsInspectAllowed
	if not avatar.IsInspectAllowed() then return nil end
	local gs = unit.GetGearScore( id )
	if type( gs ) == "number" and gs > 0 then return math.floor( gs + 0.5 ) end
	if type( gs ) == "table" and type( gs.currentValue ) == "number" and gs.currentValue > 0 then return math.floor( gs.currentValue + 0.5 ) end
	return nil
end

-- Рейтинг игрока на одной рейтинговой арене в текущем сезоне: { s = счёт, t = место, g = игр, w = побед }.
-- Игра отвечает сразу и для любого игрока рядом, своей и чужой фракции; осмотр не нужен (проверено в игре).
-- У игрока без игр в сезоне приходит сезон с нулями — так и отдаём: хранить или убрать, решает DB.lua.
local function Count( v )
	-- Ожидаем: числа в ответе описаны как целые; если поля нет или оно не число — считаем нулём
	if type( v ) ~= "number" or v < 0 then return 0 end
	return math.floor( v + 0.5 )
end

local function ArenaSeason( arena, id )
	-- Ожидаем: старый клиент без «Зарубы» — не запрашиваем неизвестный тип арены
	if arena == nil then return nil end
	local info = matchMaking.GetRatingPvPScoreByUnitId( arena, id )
	-- Ожидаем: nil, если игра не дала данных («table or nil» в документации) — прежнее значение в базе остаётся
	if type( info ) ~= "table" then return nil end
	local season = info.currentSeason
	if type( season ) ~= "table" then return nil end
	return { s = Count( season.score ), t = Count( season.top ), g = Count( season.over_game ), w = Count( season.wins ) }
end

-- Рейтинг игрока рядом на аренах 3х3, 6х6 и в «Зарубе» (прошлый сезон игра не отдаёт, «Двоеборье» не записываем)
local function ArenaRating( id )
	-- Ожидаем: в части активностей рейтинг аддонам недоступен (так в документации
	-- matchMaking.GetRatingPvPScoreByUnitId) — проверяем IsRatingPvPScoreAvailable и не запрашиваем
	if not matchMaking.IsRatingPvPScoreAvailable() then return nil, nil, nil end
	return ArenaSeason( ENUM_RatingArenaType_3x3, id ), ArenaSeason( ENUM_RatingArenaType_6x6, id ),
		ArenaSeason( ENUM_RatingArenaType_3x3_Shuffle, id )
end

-- Гильдия и ранг игрока рядом: строка гильдии ("" — без гильдии) и ранг; nil — игра данных не дала
local function GuildOf( id )
	local info = unit.GetGuildInfo( id )
	-- Ожидаем: при недоступности гильдии не стираем прежние данные.
	if type( info ) ~= "table" or info.name == nil then return nil end
	return S( info.name ), tonumber( info.rank )
end

local function Live( id )
	return id and id ~= myId and object.IsExist( id ) and object.IsPlayer( id ) and not unit.IsPet( id )
end

-- Объект разрешается только по паре из события чата или текущего состава.
local function Bind( id, u )
	local key = DB.UidOf( u )
	if not key or key == selfUid or not Live( id ) then return nil end
	if links[ id ] == false or ( links[ id ] and DB.UidOf( links[ id ] ) ~= key ) then
		links[ id ] = false
		return nil
	end
	links[ id ] = u
	return u
end

local function Confirm( id, expected, rosterApi )
	if not Live( id ) or links[ id ] == false then return nil end
	local api
	if raid.IsExist() then
		if raid.IsPlayerInAvatarsRaid( id ) then api = raid end
	elseif group.IsExist() and group.IsCreatureInGroup( id ) then api = group end
	if rosterApi and api ~= rosterApi then return nil end
	if api then
		local m = api.GetMemberInfo( id )
		if not m or m.id ~= id or ( api == group and m.state == GROUP_MEMBER_STATE_MERC ) then return nil end
		if expected and DB.UidOf( m.uniqueId ) ~= DB.UidOf( expected ) then
			links[ id ] = false
			return nil
		end
		return Bind( id, m.uniqueId )
	end
	if expected then return Bind( id, expected ) end
	return links[ id ]
end

function G.ClearLinks()
	links, roster, rosterDirty = {}, nil, false
	for _, r in pairs( DB.players ) do r.liveIcon = nil end
end

-- Сервер игрока, по подтверждённому UID
local function ResolveShard( u )
	local r = DB.FindByUid( DB.UidOf( u ) )
	return r and DB.DictName( "shard", r.sh ) or myShard
end

--------------------------------------------------------------------------------
-- Сообщения в чат
--------------------------------------------------------------------------------
local function Warn( r )
	MC.Chat( "Игрок \"" .. r.name .. "\" помечен негативным", "warning", true )
end

local function RenameNotice( old, r )
	if MC.cfg.renameNotify then
		MC.Chat( "Игрок \"" .. old .. "\" сменил ник на \"" .. r.name .. "\"", "notice", true )
	end
	MC.Log( "смена ника:", old, "->", r.name, r.k ) --@debug
end

local function Touched( r, isNew, old )
	if old and old ~= "Лоб Буйных" and old ~= "Матрёна Коновалова" then RenameNotice( old, r ) end
	if r then MC.UI.DataChanged( r ) end
	return r
end

--------------------------------------------------------------------------------
-- Игроки рядом
--------------------------------------------------------------------------------
local function SeenUnit( id, how, now, gear )
	if id == nil or id == myId then return end
	-- Ожидаем: юнит из события или списка мог уже уйти из видимости — тогда пропускаем
	if not object.IsExist( id ) then return end
	if not object.IsPlayer( id ) or unit.IsPet( id ) then return end
	local name = S( object.GetName( id ) )
	-- Ожидаем: ник бывает ещё не определён (пустая строка) — запишем при следующем появлении
	if name == "" then return end
	local shard = S( unit.GetPlayerShardName( id ) )
	if shard == "" then shard = myShard end
	now = now or MC.NowMin() or 0
	local u = Confirm( id )
	local known = DB.FindByUid( DB.UidOf( u ) )
	if not u then
		if how == "t" then return DB.AddManual( name, shard ) end
		return
	end
	if not known and how ~= "t" and not gear then return end
	-- недавно виденного не перечитываем (без лишних вызовов API),
	-- если класс и гильдия уже известны: запись из группы или лички заполняется при первой встрече рядом
	if not gear and how == "n" and now - ( known.seen or 0 ) < 10 and ( known.cls or 0 ) ~= 0 and known.g ~= nil then return known end
	local gname, grank = GuildOf( id )
	local a3, a6, z3 = ArenaRating( id )
	local r, isNew, old = DB.Touch( {
		name = name, shard = shard, uid = u, create = true, tabard = gear and gear.kind, tier = gear and gear.tier,
		fac = FactionOf( id ), cls = ClassOf( id ), gs = GearScore( id ), how = how or "n",
		guild = gname, rank = grank, a3 = a3, a6 = a6, z3 = z3,
	}, now )
	return Touched( r, isNew, old )
end

function G.OnUnitsChanged( p )
	for _, id in pairs( p and p.despawned or {} ) do links[ id ] = nil end
	if not MC.cfg.collectNear then return end
	local list = p and p.spawned
	if type( list ) ~= "table" then return end
	local now = MC.NowMin() or 0
	for _, id in pairs( list ) do SeenUnit( id, "n", now ) end
end

-- Один раз при старте: кто уже виден
function G.InitialScan()
	if not MC.cfg.collectNear then return end
	local list = avatar.GetUnitList()
	-- Ожидаем: GetUnitList может вернуть nil — никого рядом
	if type( list ) ~= "table" then return end
	for _, id in pairs( list ) do SeenUnit( id, "n" ) end
end

-- Карточка игрока в цели
function G.TargetRecord()
	local id = avatar.GetTarget()
	if not id or not object.IsExist( id ) then return nil, "Нет цели" end
	if id == myId then return nil, "В цели — вы сами" end
	if not object.IsPlayer( id ) then return nil, "Цель — не игрок" end
	local r = SeenUnit( id, "t" )
	MC.Log( "цель: id=", id, "запись", r and r.k ) --@debug
	if not r then return nil, "Не удалось прочитать данные цели" end
	return r
end

-- Есть ли сейчас в цели другой игрок (для вида кнопки)
function G.HasPlayerTarget()
	local id = avatar.GetTarget()
	return Live( id ) and true or false
end

--------------------------------------------------------------------------------
-- Группа и отряд: разница составов
--------------------------------------------------------------------------------
local function IsVisibleNPC( id )
	return id ~= nil and object.IsExist( id ) and not object.IsPlayer( id )
end

local function Members( only )
	local res = {}
	local function add( m, isGroup )
		if type( m ) ~= "table" then return end
		-- У наёмника может быть UID игрока даже без видимого объекта.
		if isGroup and m.state == GROUP_MEMBER_STATE_MERC then return end
		local key = DB.UidOf( m.uniqueId )
		if not key or key == selfUid or ( only and ( not only[ key ] or only[ key ] ~= m.id ) ) or IsVisibleNPC( m.id ) then return end
		if m.id and object.IsExist( m.id ) and not Confirm( m.id, m.uniqueId, isGroup and group or raid ) then return end
		local name = S( m.name )
		if name == "" then return end
		res[ #res + 1 ] = { name = name, uid = m.uniqueId, id = m.id, cls = m.className }
	end
	if raid.IsExist() then
		local groups = raid.GetMembers()
		-- Ожидаем: GetMembers может вернуть nil — тогда состав пустой
		if type( groups ) == "table" then
			for _, g in pairs( groups ) do
				if type( g ) == "table" then for _, m in pairs( g ) do add( m ) end end
			end
		end
	else
		local list = group.GetMembers()
		-- Ожидаем: вне группы GetMembers возвращает nil — состав пустой
		if type( list ) == "table" then for _, m in pairs( list ) do add( m, true ) end end
	end
	return res
end

function G.MarkRoster()
	rosterDirty = true
end

-- Частые CHANGED объединяем за один тик. Полную сверку запускают структурные события.
local changedMembers = {}
function G.MemberChanged( p )
	local key = p and DB.UidOf( p.uniqueId )
	if not key or not p.id then G.MarkRoster() return end
	if key ~= selfUid then changedMembers[ key ] = p.id end
end

local function ProcessRoster( only )
	rosterDirty = false
	local silent = roster == nil
	local now = MC.NowMin()
	local new = only and roster or {}
	local negative = {}
	for _, m in ipairs( Members( only ) ) do
		local l = DB.UidOf( m.uid )
		-- Ожидаем: объект участника недоступен или не является игроком — пропускаем чтение данных юнита
		local near = m.id ~= nil and object.IsExist( m.id ) and object.IsPlayer( m.id )
		local shard = near and S( unit.GetPlayerShardName( m.id ) ) or ""
		if shard == "" then shard = ResolveShard( m.uid ) end
		local isJoin = not silent and not roster[ l ]
		new[ l ] = true
		local info = { name = m.name, shard = shard, uid = m.uid, how = "g", create = true }
		if not isJoin then info.noSeen = true end
		if near then
			info.fac = FactionOf( m.id )
			info.cls = ClassOf( m.id ) or ( m.cls and CLASS_RU[ string.upper( S( m.cls ) ) ] )
			info.gs = GearScore( m.id )
			info.guild, info.rank = GuildOf( m.id )
			info.a3, info.a6, info.z3 = ArenaRating( m.id )
		end
		local r, isNew, old = DB.Touch( info, now )
		Touched( r, isNew, old )
		if r and r.mark == -1 then
			if not only then negative[ #negative + 1 ] = r.name end
			if isJoin and MC.cfg.warnGroup then Warn( r ) end
		end
	end
	roster = new
	if only then
		for key in pairs( new ) do
			local r = DB.FindByUid( key )
			if r and r.mark == -1 then negative[ #negative + 1 ] = r.name end
		end
	end
	G.groupNegative = negative
	MC.UI.RenderButton()
end

--------------------------------------------------------------------------------
-- Гильдия
--------------------------------------------------------------------------------
function G.InitGuild()
	guildNames = {}
	-- Ожидаем: игрок не в гильдии — согильдейцев нет
	if not guild.IsExist() then return end
	local ids = guild.GetMembers()
	if type( ids ) ~= "table" then return end
	for _, id in pairs( ids ) do
		local info = guild.GetMemberInfo( id )
		if type( info ) == "table" then
			local n = S( info.name )
			if n ~= "" then guildNames[ MC.Lower( n ) ] = true end
		end
	end
	MC.Log( "гильдия: снимок состава" ) --@debug
end

function G.OnGuildMemberAdded( p )
	local name = S( p.name )
	if name == "" then
		-- Ожидаем: в событии может не быть имени — берём его из сведений о члене гильдии
		local info = p.id and guild.GetMemberInfo( p.id )
		name = type( info ) == "table" and S( info.name ) or ""
	end
	if name == "" then return end
	local l = MC.Lower( name )
	if guildNames == nil then G.InitGuild() return end
	if guildNames[ l ] then return end
	guildNames[ l ] = true
	if not MC.cfg.warnGuild then return end
	local member = p.id and guild.IsExist() and guild.GetMemberInfo( p.id )
	local r = member and DB.FindByUid( DB.UidOf( Confirm( member.playerId ) ) )
	if r and r.mark == -1 then Warn( r ) end
end

function G.OnGuildMemberRemoved( p )
	local name = S( p.name )
	if name ~= "" and guildNames then guildNames[ MC.Lower( name ) ] = nil end
end

--------------------------------------------------------------------------------
-- Чат: личка (предупреждения) и UID из любых сообщений
--------------------------------------------------------------------------------
local function IsWhisper( t )
	-- Ожидаем: если клиент не знает CHAT_TYPE_WHISPER, личку не распознаём
	return CHAT_TYPE_WHISPER ~= nil and t == CHAT_TYPE_WHISPER
end

local function WarnWhisper( r )
	local now = MC.NowMs() / 1000
	local last = lastWarn[ r ]
	if last and now - last < MC.cfg.pause then return end
	lastWarn[ r ] = now
	Warn( r )
end

-- Если автор сообщения сейчас виден (senderId — объект рядом), дочитываем его данные:
-- класс, фракцию, ГС, гильдию и ранг, рейтинг арен. Для дальнего (мировой чат) senderId пуст или объекта нет.
local function AddUnitInfo( info, id )
	if id == nil or id == myId then return info end
	-- Ожидаем: автор далеко или уже ушёл из видимости — данные юнита не читаем
	if not Confirm( id, info.uid ) then return info end
	info.fac, info.cls, info.gs = FactionOf( id ), ClassOf( id ), GearScore( id )
	info.guild, info.rank = GuildOf( id )
	info.a3, info.a6, info.z3 = ArenaRating( id )
	return info
end

function G.OnChatMessage( p )
	local u, id = p.senderUniqueId, p.senderId
	if p.isEcho then u, id = p.recipientUniqueId, p.recipientId end
	local key = DB.UidOf( u )
	if not key or key == selfUid or IsVisibleNPC( id ) then return end
	if id and object.IsExist( id ) and not Confirm( id, u ) then return end
	local sender = S( p.sender )
	local whisper = IsWhisper( p.chatType )
	if p.isEcho then
		if not whisper then return end
		local to = S( p.recipient )
		if to == "" then return end
		local r, isNew, old = DB.Touch( AddUnitInfo( { name = to, shard = ResolveShard( p.recipientUniqueId ), uid = p.recipientUniqueId, how = "w",
			create = true }, p.recipientId ) )
		Touched( r, isNew, old )
		if r and r.mark == -1 and MC.cfg.warnWhisperOut then WarnWhisper( r ) end
		return
	end
	if sender == "" then return end
	local shard = S( p.shard )
	if shard == "" then shard = ResolveShard( p.senderUniqueId ) end
	if whisper then
		local r, isNew, old = DB.Touch( AddUnitInfo( { name = sender, shard = shard, uid = p.senderUniqueId, how = "w", create = true }, p.senderId ) )
		Touched( r, isNew, old )
		if r and r.mark == -1 and MC.cfg.warnWhisperIn and ( tonumber( p.spamWeight ) or 0 ) < 100 then WarnWhisper( r ) end
	elseif p.senderUniqueId then
		-- любой канал (мир, торговля, зона, группа, гильдия...): у игрока есть ID.
		-- С настройкой collectChat — запись и встреча; без неё — только ID и смена ника у известных
		local info = { name = sender, shard = shard, uid = p.senderUniqueId }
		if MC.cfg.collectChat then
			info.create, info.how = true, "c"
		else
			info.noSeen = true
		end
		local r, isNew, old = DB.Touch( AddUnitInfo( info, p.senderId ) )
		if r then Touched( r, isNew, old ) end
	end
end

--------------------------------------------------------------------------------
-- Осмотр (пользователь сам осматривает игрока): берём гирскор
--------------------------------------------------------------------------------
function G.OnInspectStarted()
	-- Ожидаем: в PvP-активностях с голосованием за изгнание осмотр аддонам недоступен
	if not avatar.IsInspectAllowed() then return end
	local info = avatar.GetInspectInfo()
	local id = type( info ) == "table" and info.playerId or nil
	if not Confirm( id ) then return end
	local gear = {}
	local slots = unit.GetEquipmentItemIds( id, ITEM_CONT_EQUIPMENT )
	local item = slots and slots[ DRESS_SLOT_TABARD ]
	local detail = item and itemLib.GetItemInfo( item )
	if detail then
		local name = MC.Lower( S( detail.name ) )
		for part, kind in pairs( { ["воевод"] = "WarlordBanner", ["хранител"] = "GuardianBanner",
			["тактик"] = "BannerTactics", ["накидк"] = "Common" } ) do
			if string.find( name, part, 1, true ) then gear.kind = kind break end
		end
		if gear.kind == "Common" then
			if string.find( name, "чемпион", 1, true ) then gear.kind = "Champion" end
			gear.tier = 0
		elseif gear.kind then
			local level = itemLib.GetLevel( item ) or detail.level
			if level == 1 or level == 2 or level == 3 then gear.tier = level end
		end
		gear.icon = detail.icon
	end
	local r = SeenUnit( id, "n", nil, gear )
	if r and gear.kind then r.liveIcon = gear.icon end
end

function G.OnDataChanged( p )
	local id = p.playerId or p.unitId
	if Live( id ) and links[ id ] then SeenUnit( id, "u" ) end
end

--------------------------------------------------------------------------------
-- Раз в секунду
--------------------------------------------------------------------------------
local flushIn = 60
function G.OnSecond()
	if rosterDirty then ProcessRoster()
	elseif roster and next( changedMembers ) then ProcessRoster( changedMembers ) end
	if next( changedMembers ) then changedMembers = {} end
	flushIn = flushIn - 1
	if flushIn <= 0 then
		flushIn = 60
		if DB.IsDirty() then DB.Flush() end
	end
end

function G.FlushSoon()
	if flushIn > 3 then flushIn = 3 end
end

-- первый снимок состава — без предупреждений
function G.Start()
	changedMembers = {}
	G.Init()
	G.InitGuild()
	ProcessRoster()
	G.InitialScan()
end

--@debug
ArenaRating = MC.Probe.Wrap( "read.ratings", ArenaRating )
AddUnitInfo = MC.Probe.Wrap( "read.unitInfo", AddUnitInfo )
ProcessRoster = MC.Probe.Wrap( "read.roster", ProcessRoster )
SeenUnit = MC.Probe.Wrap( "read.seenUnit", SeenUnit )
--@end
