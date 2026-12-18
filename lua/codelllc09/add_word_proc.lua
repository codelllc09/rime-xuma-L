-- add_word_proc.lua —— /add 菜單按鍵處理器（processor）
--
-- 職責：input=='/add' 時攔截選鍵（數字 1-9、空格首選、分號次選、引號三選——
--       與 key_binder 的 has_menu 映射對齊），按 add_state.menu 執行動作後清空組稿，
--       不讓選中內容作爲文本上屏。其餘按鍵一律放行（Esc 交給下游取消菜單）。

if not require('codelllc09/platform').linux then
  return function() return 2 end
end

local state = require('codelllc09/add_state')

-- 本機 librime 1.16：kRejected=0, kAccepted=1, kNoop=2（librime-lua 未暴露 k* 全局量，
-- 與 mode_hint.lua 的 `return 2 -- kNoop` 同源）
local K_NOOP, K_ACCEPTED = 2, 1

local TOOLS = state.tools_dir()
local SPOOL  = TOOLS .. '/dict_pipeline/spool_pending.txt'
local COMMIT = TOOLS .. '/handpick_commit.sh'

-- 純方案安裝可能沒有工具，公開倉庫也不含語料。只在要求入庫時
-- 檢查清單中的檔案是否在場，避免無語料重排或提前清空暫存。
local function readable(path)
  local f = io.open(path, 'r')
  if not f then return false end
  local first = f:read(1)
  f:close()
  return first ~= nil
end

local function corpus_available()
  local base = TOOLS .. '/dict_pipeline/corpus/'
  local manifest = io.open(base .. 'SHA256SUMS', 'r')
  if not manifest then return false end
  local found = false
  for line in manifest:lines() do
    local path = line:match('^%x+%s+%*?(sources/[^\r\n]+)')
    if path then
      found = readable(base .. path)
      if not found then break end
    end
  end
  manifest:close()
  return found
end

local function shell_quote(path)
  return "'" .. path:gsub("'", "'\\''") .. "'"
end

local function append_spool(w)
  local seen = {}
  local f = io.open(SPOOL, 'r')
  if f then
    for line in f:lines() do
      local word = line:match('^%s*(%S+)')
      if word then seen[word] = true end
    end
    f:close()
  end
  if seen[w] then return false end
  local g = io.open(SPOOL, 'a')
  if not g then return false end
  local written = g:write(w .. '\n')
  return g:close() and written ~= nil
end

local function processor(key, env)
  local ctx = env.engine.context
  if ctx.input ~= '/add' then return K_NOOP end

  -- 本機 librime-lua 的 KeyEvent 惯用法（同 mode_hint）：解析 repr 字符串
  local r = key:repr()                      -- 形如 "Shift+Release+space"
  if r:find('Release', 1, true) then return K_NOOP end
  if r:find('Control', 1, true) or r:find('Alt', 1, true) then return K_NOOP end
  local parts = {}
  for t in r:gmatch('[^+]+') do parts[#parts + 1] = t end
  local keyname = parts[#parts]
  if keyname:match('_[LR]$') or keyname == 'Caps_Lock' then return K_NOOP end

  -- 固定直達鍵（2026-11-05 增設）：s=入庫重跑 / x=清空暫存，不受位次影響
  local direct
  if keyname == 's' then direct = 'commit'
  elseif keyname == 'x' then direct = 'clear'
  end
  local idx
  if direct then
    for i, it in ipairs(state.menu) do
      if it.kind == direct then idx = i end
    end
    if not idx then return K_NOOP end
  elseif keyname == 'space' or keyname == 'Return' or keyname == 'KP_Enter' then idx = 1   -- 空格/回車＝首選
  elseif keyname:match('^%d$') then idx = tonumber(keyname)  -- 數字
  elseif keyname == 'semicolon' then idx = 2            -- 分號＝次選（對齊 key_binder）
  elseif keyname == 'apostrophe' then idx = 3           -- 引號＝三選（對齊 key_binder）
  else return K_NOOP
  end
  if not idx or idx == 0 then return K_NOOP end

  local item = state.menu[idx]
  if not item then return K_NOOP end

  if item.kind == 'word' then
    if append_spool(item.text) then
      state.banner = '✓ ' .. item.text .. ' 已入暫存'
    else
      state.banner = '✗ ' .. item.text .. ' 暫存寫入失敗（或已在暫存）'
    end
  elseif item.kind == 'clear' then
    local f = io.open(SPOOL, 'w')
    state.banner = f and f:close() and '暫存已清空' or '✗ 無法清空暫存，請檢查目錄與權限'
  elseif item.kind == 'commit' then
    if not readable(COMMIT) then
      state.banner = '✗ 未安裝收詞工具'
    elseif not corpus_available() then
      state.banner = '✗ 語料不齊，未執行入庫重跑'
    else
      local log = TOOLS .. '/dict_pipeline/log/add_commit.log'
      local cmd = shell_quote(COMMIT)
      local ok = os.execute('test -x ' .. cmd .. ' && (nohup ' .. cmd ..
                            ' </dev/null 2>&1 &) >>' .. shell_quote(log))
      state.banner = ok and '已提交入庫重跑，請查閱日誌' or '✗ 請檢查收詞工具與日誌權限'
    end
  else -- noop：橫幅/指引項，選中即關閉
    ctx:clear()
    return K_ACCEPTED
  end

  ctx:clear()
  ctx:push_input('/add')   -- 重新拉起菜單展示橫幅與更新後列表
  return K_ACCEPTED
end

return processor
