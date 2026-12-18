"""自動辨識 Windows 或 Linux，將對應的 Rime 設定匯出到新目錄。"""
import argparse
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parent
# 只納入方案使用的模組，避免夾帶本機尚未提交的私人腳本。
ACE = 'helper lib/basic lib/rime os_tools xuma_postpone_fullcode xuma_spelling'.split()
USER = ('bopomofo common_chars datetime dx_amount lunar_data menu menu_proc menu_state '
        'no_simple no_simple_data pinyin_tone py_stroke rvlk_code unicode word_mode').split()
LINUX_ONLY = 'mode_hint add_word add_word_proc add_state'.split()


def detect_platform():
    if sys.platform == 'win32':
        return 'windows'
    if sys.platform.startswith('linux'):
        return 'linux'
    raise ValueError(f'無法自動辨識 {sys.platform}，請指定 --platform windows 或 linux')


def isolate(text):
    # 與徐碼·QS 的同名模組隔離，包含 Lua 內部 require 的路徑。
    return text.replace('ace/', 'xuma_l_ace/').replace('codelllc09/', 'xuma_l_user/')


def windows_schema():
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


def linux_tools():
    # /add 依賴的工具及可公開的輸入。暫存、日誌、語料與快取不隨設定搬移。
    for name in ('handpick_commit.sh', 'gen_freq_dict.py', 'check_acceptance.py',
                 '_ledger.py', '_provenance.py', 'PROVENANCE.json'):
        yield 'tools/' + name
    for name in ('handpicked.txt', 'manual_overrides.txt', 'corpus/README.md',
                 'corpus/SHA256SUMS', 'corpus/sources/BUILD.md', 'corpus/sources/build_sources.py',
                 'archive/rulings/rejected.txt', 'archive/rulings/reviewed.txt',
                 'archive/rulings/reviewed_done.txt', 'archive/rulings/用詞傾向.txt',
                 'archive/rulings/驗收基準.txt'):
        yield 'tools/dict_pipeline/' + name


def export(dest, platform, qs=False):
    if platform not in ('linux', 'windows'):
        raise ValueError(f'不支援的平台 {platform}')
    win = platform == 'windows'
    if qs and not win:
        raise ValueError('--with-qs 僅適用於已安裝徐碼·QS 的 Windows')

    files = {name: (ROOT / name).read_bytes() for name in (
        'xuma_L.dict.yaml', 'xuma_spelling_pseudo.schema.yaml',
        'xuma_spelling_pseudo.dict.yaml', 'luna_pinyin.extended.dict.yaml',
        'luna_pinyin.hanyu.dict.yaml')}
    if win:
        files['xuma_l_symbols.yaml'] = (ROOT / 'symbols.yaml').read_bytes()
        files['xuma_L.schema.yaml'] = windows_schema().encode()
    else:
        for name in ('symbols.yaml', 'xuma_L.schema.yaml', *linux_tools()):
            files[name] = (ROOT / name).read_bytes()

    modules = {'ace': ACE, 'codelllc09': USER if win else USER + LINUX_ONLY}
    for group, names in modules.items():
        for module in names:
            name = f'lua/{group}/{module}.lua'
            data = (ROOT / name).read_bytes()
            if win:
                text = data.decode()
                if module == 'helper':
                    text = ''.join(line for line in text.splitlines(True) if '/add' not in line)
                    text = text.replace('Super+F', 'Ctrl+Shift+F')
                name, data = isolate(name), isolate(text).encode()
            files[name] = data

    schemas = ['xuma_L', 'luna_pinyin'] if win else ['luna_pinyin', 'xuma_L']
    if qs:
        schemas.append('xuma_qshare')
        files['xuma_qshare.custom.yaml'] = (ROOT / 'windows/qs.yaml').read_bytes()
    defaults = """patch:
  ascii_composer/switch_key/Caps_Lock: noop
  ascii_composer/switch_key/Shift_L: commit_code
  ascii_composer/switch_key/Shift_R: commit_code
  menu/page_size: 7
  schema_list:
"""
    defaults += ''.join(f'    - {{schema: {name}}}\n' for name in schemas)
    files['default.custom.yaml'] = defaults.encode()
    pinyin = 'patch:\n'
    if not win:
        pinyin += '  engine/processors/@before 0: lua_processor@*codelllc09/mode_hint\n'
    pinyin += '  "switches/@0/reset": 1\n  translator/dictionary: luna_pinyin.extended\n'
    files['luna_pinyin.custom.yaml'] = pinyin.encode()

    dest.mkdir(parents=True, exist_ok=False)
    for name, data in files.items():
        target = dest / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    if not win:
        for subdir in ('log', 'archive/reports'):
            (dest / 'tools/dict_pipeline' / subdir).mkdir(parents=True, exist_ok=True)
        (dest / 'tools/handpick_commit.sh').chmod(0o755)


def main(default_platform=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path, help='尚不存在的輸出目錄')
    parser.add_argument('--platform', choices=('windows', 'linux'), default=default_platform,
                        help='指定目標系統，預設辨識目前執行 Python 的系統')
    parser.add_argument('--with-qs', action='store_true', help='保留已安裝的舊版徐碼·QS')
    args = parser.parse_args()
    try:
        platform = args.platform or detect_platform()
        export(args.directory, platform, args.with_qs)
    except (OSError, ValueError) as exc:
        parser.error(str(exc))
    print(f'{platform} -> {args.directory}')


if __name__ == '__main__':
    main()
