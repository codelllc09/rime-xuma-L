-- 在倉庫根目錄以 Lua 5.3+ 執行，不讀寫真實的 Rime 使用者目錄。
local function check(separator, kernel, linux, hotkey, other)
  local env = setmetatable({ package = { config = separator .. '\n' } }, { __index = _G })
  local opened, closed = 0, false
  env.io = { open = function(path, mode)
    assert(separator == '/' and path == '/proc/sys/kernel/ostype' and mode == 'r')
    opened = opened + 1
    if not kernel then return nil end
    return { read = function() return kernel end, close = function() closed = true end }
  end }
  env.os = {}
  env.KeyEvent = function(name)
    return { name = name, eq = function(self, key) return self.name == key.name end }
  end
  local function load_module(name)
    return assert(loadfile('lua/' .. name .. '.lua', 't', env))()
  end
  local platform = load_module('codelllc09/platform')
  assert(platform.linux == linux and platform.hotkey == hotkey)
  assert(opened == (separator == '/' and 1 or 0) and closed == (kernel ~= nil))
  local ctx = { simplification = false }
  function ctx:get_option(name) return self[name] end
  function ctx:set_option(name, value) self[name] = value end
  local engine = { engine = { context = ctx } }
  local function press(name) return platform.processor(env.KeyEvent(name), engine) end
  assert(press(other) == 2 and press('Release+' .. hotkey) == 2 and not ctx.simplification)
  assert(press(hotkey) == 1 and ctx.simplification)
  assert(press(hotkey) == 1 and not ctx.simplification)

  env.require = function(name)
    assert(name == 'codelllc09/platform', name)
    return platform
  end
  local items = {}
  env.Candidate = function(_, _, _, text) return { text = text } end
  env.yield = function(item) items[#items + 1] = item.text end
  load_module('xuma_l_ace/helper')('help/', { start = 0, _end = 5 })
  assert(items[1]:find(hotkey, 1, true) and not items[1]:find(other, 1, true))
  assert((table.concat(items):find('/add', 1, true) ~= nil) == linux)
  if not linux then
    assert(load_module('codelllc09/add_word_proc')() == 2)
    assert(load_module('codelllc09/mode_hint')() == 2)
    env.yield = function() error('不應提供收詞候選') end
    load_module('codelllc09/add_word')('/add')
  end
end

local win, unix = 'Control+Shift+F', 'Super+f'
check('\\', nil, false, win, unix)
check('/', 'Linux', true, unix, win)
check('/', 'FreeBSD', false, unix, win)
check('/', nil, false, unix, win)

-- Linux 純方案與無語料安裝，入庫操作不得啓動外部命令。
local state = { tools_dir = function() return 'tools' end,
                menu = { { kind = 'commit' }, { kind = 'clear' } } }
local files, commands = {}, {}
local env = setmetatable({
  require = function(name)
    if name == 'codelllc09/platform' then return { linux = true } end
    assert(name == 'codelllc09/add_state')
    return state
  end,
  io = { open = function(path, mode)
    local text = files[path]
    if mode ~= 'r' or not text then return nil end
    return { read = function() return text:sub(1, 1) end,
             lines = function() return text:gmatch('[^\n]+') end,
             close = function() return true end }
  end },
  os = { execute = function(cmd) commands[#commands + 1] = cmd; return true end },
}, { __index = _G })
local process = assert(loadfile('lua/codelllc09/add_word_proc.lua', 't', env))()
local ctx = { input = '/add', clear = function() end, push_input = function() end }
for _, key in ipairs({ 'Super+x', 'Super+s', 'Super+2', 'Shift+1', 'Alt+x',
                       'Control+s', 'Release+x', 'Shift+Release+space' }) do
  assert(process({ repr = function() return key end }, { engine = { context = ctx } }) == 2)
  assert(state.banner == nil and #commands == 0)
end
local function action(key, hint)
  assert(process({ repr = function() return key end }, { engine = { context = ctx } }) == 1)
  assert(state.banner:find(hint, 1, true))
end
action('x', '無法清空')
action('s', '未安裝')
files['tools/handpick_commit.sh'] = '#!/bin/bash'
local corpus = 'tools/dict_pipeline/corpus/'
action('s', '語料不齊')
files[corpus .. 'SHA256SUMS'] = 'aa  sources/a\nbb  sources/b\n'
files[corpus .. 'sources/a'] = 'a'
action('s', '語料不齊')
assert(#commands == 0)
files[corpus .. 'sources/b'] = 'b'
action('s', '已提交')
assert(#commands == 1)
print('platform tests passed')
