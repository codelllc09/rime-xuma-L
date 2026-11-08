#!/usr/bin/env bash
# handpick_commit.sh — spool 攢批入庫：校驗→併入 handpicked.txt（## 日收）→重跑詞頻管道→部署
# Wish 用 --apply 應用現有裁定，--no-deploy 略過部署。
# 流程：spool 暫存 → 校驗（2-4 字純漢字·不在詞典·不在清單）→ 追加 handpicked.txt（## 日收）
# 運行全量明細由調用方 add_word_proc.lua 重定向至 add_commit.log（兩級記錄：明細在 log，索引自動記台賬）
set -euo pipefail
TOOLS="$(cd "$(dirname "$0")" && pwd -P)"
RIME_ROOT="$(cd "$TOOLS/../../.." && pwd -P)"
RIME_PYTHON=${RIME_PYTHON:-python3}
APPLY_EXISTING=false
DEPLOY=true
for option in "$@"; do
  case "$option" in
    --apply) APPLY_EXISTING=true ;;
    --no-deploy) DEPLOY=false ;;
    *) echo "未知選項：$option" >&2; exit 2 ;;
  esac
done
SPOOL="$TOOLS/dict_pipeline/spool_pending.txt"
HP="$TOOLS/dict_pipeline/handpicked.txt"
LOCK="$TOOLS/dict_pipeline/.add_commit.lock"
if [[ ! -f "$SPOOL" && "$APPLY_EXISTING" = false ]]; then
  echo "無 spool：$SPOOL"
  exit 0
fi
exec 9>"$LOCK"
flock -n 9 || { echo "詞庫應用進行中，稍後再試" >&2; exit 1; }

if [ "$DEPLOY" = true ]; then
  # 在動暫存前確認前端。Niri 和 GNOME 各用自己的前端。
  case ":${XDG_CURRENT_DESKTOP:-}:" in
    *:niri:*) FRONTEND=fcitx5 ;;
    *:GNOME:*) FRONTEND=ibus ;;
    *)
      if [ "$(busctl --user call org.freedesktop.DBus /org/freedesktop/DBus \
          org.freedesktop.DBus NameHasOwner s org.fcitx.Fcitx5 2>/dev/null)" = 'b true' ]; then
        FRONTEND=fcitx5
      else
        FRONTEND=ibus
      fi
      ;;
  esac
  if [ "$FRONTEND" = fcitx5 ]; then
    FCITX_RIME_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/fcitx5/rime"
    if ! [[ "$FCITX_RIME_DIR" -ef "$RIME_ROOT" ]]; then
      echo 'Fcitx 5 的 Rime 資料目錄未指向這份方案，暫停應用。' >&2
      exit 1
    fi
    if ! busctl --user --auto-start=no call org.fcitx.Fcitx5 /rime \
        org.fcitx.Fcitx.Rime1 ListAllSchemas >/dev/null; then
      echo 'Fcitx 5 的 Rime 尚未就緒，暫停應用。' >&2
      exit 1
    fi
  elif ! ibus engine >/dev/null 2>&1; then
    echo 'IBus 尚未就緒，暫停應用。' >&2
    exit 1
  fi
fi

if [ -s "$SPOOL" ]; then
  "$RIME_PYTHON" - "$SPOOL" "$HP" "$TOOLS" <<'PY'
import sys, io, re, datetime, subprocess, os
spool, hp, dictp = sys.argv[1:4]
def dict_words(p):
    s = set(); started = False
    for l in io.open(p, encoding='utf-8'):
        if not started:
            if l.rstrip('\n') == '...': started = True
            continue
        c = l.split('\t')
        if len(c) >= 2 and not l.startswith('#'): s.add(c[0])
    return s
HAN = re.compile(r'^[\u3400-\u4dbf\u4e00-\u9fff]{2,4}$')
hp_words = {l.split()[0] for l in io.open(hp, encoding='utf-8')
            if l.strip() and not l.startswith('#')}
d_words = dict_words(os.path.join(dictp, '..', '..', '..', 'xuma_L.dict.yaml'))
cands = [w.strip() for w in io.open(spool, encoding='utf-8') if w.strip()]
take, skip = [], []
for w in cands:
    (take if HAN.match(w) and w not in hp_words and w not in d_words else skip).append(w)
for w in take:
    print(f'[handpick] 收詞 1：{w}')
if not take:
    print('（無可入庫詞）')
    sys.exit(0)
with io.open(hp, 'a', encoding='utf-8') as f:
    today = datetime.datetime.now().strftime('%Y-%m-%d')
    f.write(f'## 日收（{today}，spool 攢批）\n' + '\n'.join(take) + '\n')
io.open(spool, 'w', encoding='utf-8').write('')
PY
  "$RIME_PYTHON" "$TOOLS/_ledger.py" spool_pending.txt 入庫 '處理 /add 與 Wish 共用的手收暫存。' >/dev/null
fi
# 重跑詞頻管道＋部署（明細由調用方重定向；此處僅保證入庫與重跑）
cd "$TOOLS"
echo "$(date '+%F %T') 重跑詞頻管道……"
"$RIME_PYTHON" gen_freq_dict.py

# ── 部署前閘門（2026-11-05 加固）────────────────────────────────
# 此前是「管道跑完就直接 ibus restart」——管道若產出壞詞典，壞詞典會被推上線，
# 用戶下一次打字才發現。這道閘門把「上線」與「生成」分開：生成可以失敗，
# 失敗的生成絕不上線（詞庫文件已更新但引擎未加載，git checkout 即回退）。
echo "$(date '+%F %T') 部署前閘門：詞典完整性 + 首選回歸……"
GATE_OK=1
"$RIME_PYTHON" - 2>/dev/null <<'PYGATE' || GATE_OK=0
import io, os, sys
p = os.path.join('..', '..', '..', 'xuma_L.dict.yaml')   # 腳本已 cd 到 tools/
try:
    n = sum(1 for l in io.open(p, encoding='utf-8') if '\t' in l)
except Exception as e:
    print('詞典不可讀:', e); sys.exit(1)
if n < 150000:
    print(f'詞典數據行僅 {n}（正常約 19.8 萬）——疑似半截或空表'); sys.exit(1)
print(f'詞典數據行 {n}')
PYGATE
"$RIME_PYTHON" check_acceptance.py >/tmp/gate-acceptance.log 2>&1 || GATE_OK=0
if [ "$GATE_OK" != 1 ]; then
  echo "✗ 部署前閘門未過，**中止部署**（引擎仍跑舊詞典；詞庫文件已更新，git checkout 可回退）"
  tail -3 /tmp/gate-acceptance.log | sed 's/^/    /'
  "$RIME_PYTHON" "$TOOLS/_ledger.py" xuma_L.dict.yaml 部署中止 \
    "詞庫應用閘門未過：詞典完整性或首選回歸失敗（詳 /tmp/gate-acceptance.log）" >/dev/null
  exit 1
fi
echo "閘門通過"

if [ "$DEPLOY" = false ]; then
  echo "（--no-deploy：未部署）"
  exit 0
fi

echo "$(date '+%F %T') 部署（$FRONTEND）……"
if [ "$FRONTEND" = fcitx5 ]; then
  # Fcitx 的部署呼叫會先返回，Rime 在完成方案編譯後寫入 user.yaml。
  BEFORE=$(stat -c '%y' "$RIME_ROOT/user.yaml" 2>/dev/null || true)
  busctl --user --auto-start=no call org.fcitx.Fcitx5 /controller \
    org.fcitx.Fcitx.Controller1 SetConfig sv fcitx://config/addon/rime/deploy 'a{sv}' 0
  for ((attempt = 0; attempt < 120; attempt++)); do
    AFTER=$(stat -c '%y' "$RIME_ROOT/user.yaml" 2>/dev/null || true)
    if [ -n "$AFTER" ] && [ "$AFTER" != "$BEFORE" ] &&
        [ -s "$RIME_ROOT/build/xuma_L.table.bin" ]; then
      break
    fi
    sleep 0.5
  done
  if [ "$attempt" -eq 120 ]; then
    "$RIME_PYTHON" "$TOOLS/_ledger.py" fcitx5 部署未確認 \
      'Fcitx 5 已收到重新部署請求，但未在限時內確認徐碼編譯產物更新。' >/dev/null
    echo '未能確認 Fcitx 5 部署完成，請查閱 Fcitx 5 日誌。' >&2
    exit 1
  fi
  "$RIME_PYTHON" "$TOOLS/_ledger.py" fcitx5 部署 \
    'Fcitx 5 Rime 重新部署，已確認方案編譯批次結束。' >/dev/null
else
  ibus restart
  sleep 3
  # grep 計數為零時退出碼是 1，保留輸出的數字。
  L=$(ls -t /tmp/rime.ibus.*.log.INFO.* 2>/dev/null | head -1 || true)
  ERR='NA'
  if [ -n "$L" ]; then
    ERR=$(grep -icE "error|E[0-9]{4}" "$L" 2>/dev/null || true)
    [ -z "$ERR" ] && ERR=0
  fi
  "$RIME_PYTHON" "$TOOLS/_ledger.py" ibus 部署 "ibus restart；引擎日誌錯誤計數 ${ERR}；樣例碼位見 add_commit.log" >/dev/null
  [ "$ERR" = 0 ] || echo "⚠ 部署後引擎日誌錯誤計數 ${ERR}（$L）"
fi
echo "$(date '+%F %T') 詞庫應用完成"
