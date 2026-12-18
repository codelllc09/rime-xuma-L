"""匯出小狼毫部署檔案。只建立新目錄，不直接寫入使用者資料夾。"""
import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LINUX_ONLY = {'mode_hint.lua', 'add_word.lua', 'add_word_proc.lua', 'add_state.lua'}


def isolate(text):
    # 與徐碼·QS 的同名模組隔離，包含 Lua 內部 require 的路徑。
    return text.replace('ace/', 'xuma_l_ace/').replace('codelllc09/', 'xuma_l_user/')


def schema():
    source = (ROOT / 'xuma_L.schema.yaml').read_text(encoding='utf-8')
    omit = ('- lua_processor@*codelllc09/mode_hint',
            '- lua_processor@*codelllc09/add_word_proc',
            '- lua_translator@*codelllc09/add_word', 'add:')
    lines = [line for line in source.splitlines() if not line.strip().startswith(omit)]
    text = '\n'.join(lines) + '\n'
    for old, new in [
        ('import_preset: symbols', 'import_preset: xuma_l_symbols'),
        ('"Super+f"', '"Control+Shift+F"'),
        ('(?!add$|menu$)', '(?!menu$)'),
        ('xuma_qshare.custom:/key_bindings?', 'xuma_L.custom:/key_bindings?'),
    ]:
        if text.count(old) != 1:
            raise ValueError(f'請核對上游方案中的 {old}')
        text = text.replace(old, new)
    text = text.replace('Super+F', 'Ctrl+Shift+F').replace('/add、/menu', '/menu')
    text = text.replace('原 Control+Shift+F，已让给 WezTerm 搜索', '小狼毫簡繁切換')
    return isolate(text)


def export(dest, qs):
    # 先讀完所需來源，絕不把 build、裝置資訊、使用者狀態或學習記錄匯出。
    files = {name: (ROOT / name).read_bytes() for name in (
        'xuma_L.dict.yaml', 'xuma_spelling_pseudo.schema.yaml',
        'xuma_spelling_pseudo.dict.yaml', 'luna_pinyin.extended.dict.yaml',
        'luna_pinyin.hanyu.dict.yaml')}
    files['xuma_l_symbols.yaml'] = (ROOT / 'symbols.yaml').read_bytes()
    files['xuma_L.schema.yaml'] = schema().encode()
    for path in (ROOT / 'lua').rglob('*.lua'):
        if path.name in LINUX_ONLY:
            continue
        text = path.read_text(encoding='utf-8')
        if path.name == 'helper.lua':
            text = ''.join(line for line in text.splitlines(True) if '/add' not in line)
            text = text.replace('Super+F', 'Ctrl+Shift+F')
        files[isolate(path.relative_to(ROOT).as_posix())] = isolate(text).encode()

    defaults = """patch:
  ascii_composer/switch_key/Caps_Lock: noop
  ascii_composer/switch_key/Shift_L: commit_code
  ascii_composer/switch_key/Shift_R: commit_code
  menu/page_size: 7
  schema_list:
    - {schema: xuma_L}
    - {schema: luna_pinyin}
"""
    if qs:
        defaults += '    - {schema: xuma_qshare}\n'
        files['xuma_qshare.custom.yaml'] = (ROOT / 'windows/qs.yaml').read_bytes()
    files['default.custom.yaml'] = defaults.encode()
    files['luna_pinyin.custom.yaml'] = b"""patch:
  "switches/@0/reset": 1
  translator/dictionary: luna_pinyin.extended
"""
    dest.mkdir(parents=True, exist_ok=False)
    for name, data in files.items():
        target = dest / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path, help='尚不存在的輸出目錄')
    parser.add_argument('--with-qs', action='store_true', help='保留已安裝的舊版徐碼·QS')
    args = parser.parse_args()
    export(args.directory, args.with_qs)
