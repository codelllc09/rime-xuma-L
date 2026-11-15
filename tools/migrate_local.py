#!/usr/bin/env python3
"""複製舊工具目錄中的本機資料，供切換目錄後繼續使用。"""

import filecmp
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from _ledger import note


TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parent
LEGACY = ROOT / 'lua' / 'codelllc09' / 'tools'


def ignored_files():
    paths = {}
    for directory in ('dict_pipeline', 'std_tables/download'):
        for source in sorted((LEGACY / directory).rglob('*')):
            if source.name == '.add_commit.lock' or not source.is_file():
                continue
            target = TOOLS / source.relative_to(LEGACY)
            paths[os.fsencode(target.relative_to(ROOT))] = (source, target)
    if not paths:
        return []
    result = subprocess.run(
        ['git', 'check-ignore', '--stdin', '-z'], cwd=ROOT,
        input=b'\0'.join(paths) + b'\0', stdout=subprocess.PIPE,
    )
    if result.returncode not in (0, 1):
        raise SystemExit('無法確認新位置的忽略規則。')
    return [paths[name] for name in result.stdout.split(b'\0') if name]


def same_file(source, target):
    return target.is_file() and not target.is_symlink() and filecmp.cmp(source, target, shallow=False)


def main():
    files = ignored_files()
    for source, target in files:
        if source.is_symlink() or (os.path.lexists(target) and not same_file(source, target)):
            raise SystemExit(f'本機資料有衝突，請先比對 {source} 和 {target}。')

    copied = 0
    for source, target in files:
        if same_file(source, target):
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=target.parent) as temp:
            shutil.copy2(source, temp.name)
            try:
                os.link(temp.name, target)
            except FileExistsError:
                if not same_file(source, target):
                    raise SystemExit(f'本機資料已變動，請先比對 {source} 和 {target}。')
                continue
        note(str(target.relative_to(ROOT)), '遷移', '從舊 tools 目錄複製本機資料。')
        copied += 1
    print(f'已複製 {copied} 件本機資料。')


if __name__ == '__main__':
    main()
