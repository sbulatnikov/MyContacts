"""Exercise the actual AOPanel integration blocks with an event-bus stub."""
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
LUA = sys.argv[1]
for name, ns, host, right in [('MyContacts', 'MC', 'MCHost', True)]:
    source = (ROOT / 'lua/Main.lua').read_text(encoding='utf-8')
    block = source.split('-- AOPanel:', 1)[1].split('local function Start()', 1)[0]
    block = '-- AOPanel:' + block
    for scenario, panel in ((s, p) for s in ('absent', 'early', 'loaded', 'late')
                            for p in ('AOPanel', 'AOPanelMod', 'AOPanelModFetish')):
        pre = '''
local events, sent, loaded = {}, {}, false
local widget = { visible = true, IsVisible = function(self) return self.visible end }
local window = { visible = false, IsVisible = function(self) return self.visible end }
local left, right, lastParams = 0, 0, nil
local function toggle() left = left + 1 end
local function rclick(p) right = right + 1 lastParams = p end
UI = { ToggleWindow = toggle, OnPause = rclick, OnButtonTarget = rclick,
       ShowWindow = toggle }
V = { ui = { window = window } }
Stock = { ReadCurrencies = function() end }
local function RefreshBag() end
local function CloseMenu() end
local function ShowWindow() toggle() end
local function OnRmb(p) rclick(p) end
ADDON_STATE_LOADED, ADDON_STATE_UNLOADING = 1, 2
ADDON_STATE_NOT_LOADED, ADDON_STATE_NOT_INITED, ADDON_STATE_RELOADING = 3, 4, 5
common = {
 GetAddonMainForm = function() return nil end,
 SendUserModsEvent = function(ev, p) assert(ev == "AOPANEL_SEND_ADDON") sent[#sent+1] = p end,
 RegisterEventHandler = function(fn, ev) assert(not events[ev]) events[ev] = fn end,
 GetAddonInfo = function(name)
  assert(name == "UserAddon/AOPanelMod" or name == "UserAddon/AOPanel" or name == "UserAddon/AOPanelModFetish")
  return loaded and name == "UserAddon/PANEL" and { state = ADDON_STATE_LOADED } or false
 end
}
userMods = {
 ToWString = function(s) return {w = s} end,
}
NS = { W = function(name) if name == "MAWindow" then return window end return widget end,
 Show = function(w, on) w.visible = on end }
'''.replace('NS =', ns + ' =').replace('UserAddon/PANEL', 'UserAddon/' + panel)
        setup = {
            'absent': 'InitPanel() assert(#sent == 0 and widget.visible)',
            'early': 'events.AOPANEL_START({}) assert(#sent == 0) InitPanel()',
            'loaded': 'loaded = true InitPanel()',
            'late': 'InitPanel() assert(#sent == 0) events.AOPANEL_START({})',
        }[scenario]
        checks = '''
local slot
local main = {GetChildUnchecked=function(_, key) assert(key==NAME) return slot end}
local form = {GetChildUnchecked=function(_, key) assert(key=="MainPanel") return main end}
common.GetAddonMainForm=function(name) if name=="UserAddon/AOPanelModFetish" then return form end end
local function create(id)
 slot={visible=true, refs=0, IsValid=function(w) return not w.dead end,
 GetInstanceId=function() return id end, IsVisible=widget.IsVisible,
 SetOnShowNotification=function(w,on) w.refs=w.refs+(on and 1 or -1) end}
end
events.AOPANEL_START({})
assert(widget.visible, "excluded at login")
create(1)
CheckPanel()
assert(not widget.visible)
slot.visible=false
events.EVENT_WIDGET_SHOW_CHANGED({widget=slot})
assert(widget.visible and slot.refs==1)
slot.dead=true
create(2)
CheckPanel()
assert(not widget.visible and slot.refs==1)
events.AOPANEL_BUTTON_LEFT_CLICK({sender="SomeoneElse"}) assert(left == 0)
events.AOPANEL_BUTTON_LEFT_CLICK({sender=NAME}) assert(left == 1)
events.AOPANEL_START({})
local n = #sent
assert(n > 0)
local p = sent[n]
assert(p.name == NAME and p.sysName == NAME and p.param.ptype == "button")
assert(p.param.size == EXPECTED_SIZE and p.param.header.val.w == "" and p.param.icon == widget)
events.EVENT_ADDON_LOAD_STATE_CHANGED({name="UserAddon/AOPanelModFetish",state=ADDON_STATE_LOADED})
assert(#sent == n, "duplicate registration after START + LOADED")
events.AOPANEL_START({}) assert(#sent == n + 1, "restart must re-register")
events.EVENT_ADDON_LOAD_STATE_CHANGED({name="UserAddon/Other",state=ADDON_STATE_UNLOADING})
HOST_HIDDEN
events.EVENT_ADDON_LOAD_STATE_CHANGED({name="UserAddon/AOPanelModFetish",state=ADDON_STATE_UNLOADING})
assert(widget.visible and slot.refs==0, "standalone button not restored")
events.EVENT_ADDON_LOAD_STATE_CHANGED({name="UserAddon/AOPanel",state=ADDON_STATE_LOADED})
assert(#sent == n + 2)
HOST_HIDDEN
RIGHT_TEST
'''.replace('NAME', '"' + name + '"').replace('HOST_HIDDEN',
            'assert(not widget.visible)' if host else 'assert(widget.visible)')
        checks = checks.replace('EXPECTED_SIZE', str(26 if name in ('MyLabs', 'MyContacts') else 22))
        checks = checks.replace('RIGHT_TEST', '''
events.AOPANEL_BUTTON_RIGHT_CLICK({sender="Other"}) assert(right == 0)
local p = {sender="%s", kbFlags=1}
events.AOPANEL_BUTTON_RIGHT_CLICK(p) assert(right == 1)
%s
''' % (name, 'assert(lastParams == p)' if name == 'RaidPartyLeader' else '') if right else '')
        target = ROOT / 'out' / 'test-aopanel' / ('aopanel-' + scenario + '.lua')
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(pre + block + '\n' + setup + '\n' + checks, encoding='utf-8')
        subprocess.run([LUA, str(target)], check=True)
    print(name + ': 12 AOPanel scenarios passed')
