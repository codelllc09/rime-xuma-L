-- 每個 Lua VM 只判斷一次。其他平臺不啓用 Linux 的外部命令。
local function detect()
  if package.config:sub(1, 1) == '\\' then return 'windows' end
  local file = io.open('/proc/sys/kernel/ostype', 'r')
  if not file then return 'other' end
  local kernel = file:read('*l')
  file:close()
  return kernel == 'Linux' and 'linux' or 'other'
end

local name = detect()
local hotkey = name == 'windows' and 'Control+Shift+F' or 'Super+f'
local toggle = KeyEvent(hotkey)

-- 只消費本平臺的按下事件，另一組快捷鍵留給應用程式。
local function processor(key, env)
  if not key:eq(toggle) then return 2 end
  local ctx = env.engine.context
  ctx:set_option('simplification', not ctx:get_option('simplification'))
  return 1
end

return { linux = name == 'linux', hotkey = hotkey, processor = processor }
