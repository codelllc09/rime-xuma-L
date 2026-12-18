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
print('platform tests passed')
