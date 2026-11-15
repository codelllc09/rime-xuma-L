-- add_state.lua —— /add 採集菜單（translator）與按鍵處理器（processor）共享狀態
-- librime-lua 單 Lua VM，require 即共享。menu 爲「本輪渲染的候選動作表」，
-- 與 translator 產出順序一一對應，processor 按選鍵索引執行。
-- 交互原則（2026-11-04 v3）：一切在候選欄展開時進行——無後台模式、無隱式跟蹤；
-- 打出缺詞後敲 /add，尾部連綴（最近 4 字）直接列出，選中即收錄進 spool。
local function user_dir()
  -- librime-lua 暴露的是 get_user_data_dir（不是 get_user_dir）；後者 exists→pcall 失敗，
  -- 會落到下面的環境變量兜底，在無 HOME 的沙箱/安卓進程裏就寫錯地方。2026-11-07 修。
  for _, fn in ipairs({ 'get_user_data_dir', 'get_user_dir' }) do
    if rime_api[fn] then
      local ok, d = pcall(function() return rime_api[fn]() end)
      if ok and d and d ~= '' then return d end
    end
  end
  -- 兜底：HOME 可能不存在（模擬安卓/沙箱會剝離環境變量），nil 拼接會直接崩，
  -- 故逐級降級，最後用相對路徑。2026-11-07 修（sim_test T1/T5 因此報 Lua autoload 失敗）。
  local base = os.getenv('XDG_CONFIG_HOME')
  if not base or base == '' then
    local home = os.getenv('HOME')
    base = (home and home ~= '') and (home .. '/.config') or '.'
  end
  return base .. '/ibus/rime'
end

local function exists(path)
  local f = io.open(path, 'r')
  if not f then return false end
  f:close()
  return true
end

local function tools_dir()
  local base = user_dir()
  local tools = base .. '/tools'
  -- 舊版同文部署包只建立原有的暫存目錄。桌面一律優先使用新工具目錄。
  if exists(tools .. '/handpick_commit.sh') or exists(tools .. '/dict_pipeline/.') then
    return tools
  end
  local legacy = base .. '/lua/codelllc09/tools'
  if exists(legacy .. '/dict_pipeline/.') then return legacy end
  return tools
end

return {
  tools_dir = tools_dir,
  menu = {},     -- {{kind='word'|'commit'|'clear'|'noop', text=...}}
  banner = nil,  -- 動作後一次性提示（首次渲染即消耗）
}
