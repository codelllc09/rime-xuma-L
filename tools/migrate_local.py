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
SPOOL_PATH = Path('dict_pipeline/spool_pending.txt')
LEGACY_SPOOL = LEGACY / SPOOL_PATH
SPOOL_BACKUP = LEGACY_SPOOL.with_suffix('.before-tools-move.txt')
SPOOL = TOOLS / SPOOL_PATH
SPOOL_LINK = os.path.relpath(SPOOL, LEGACY_SPOOL.parent)


def ignored_files():
    paths = {}
    for directory in ('dict_pipeline', 'std_tables/download'):
        for source in sorted((LEGACY / directory).rglob('*')):
            if source.name == '.add_commit.lock' or not source.is_file():
                continue
            if source == SPOOL_BACKUP or (source == LEGACY_SPOOL and source.is_symlink()):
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


def link_spool():
    # 舊版同文回收腳本會往舊路徑追加。連結也可跟上意願台的原子更新。
    if LEGACY_SPOOL.is_symlink():
        return
    if LEGACY_SPOOL.is_file() and not SPOOL_BACKUP.exists():
        os.link(LEGACY_SPOOL, SPOOL_BACKUP)
        note(str(SPOOL_BACKUP.relative_to(ROOT)), '備份', '保留遷移前的暫存。')
    LEGACY_SPOOL.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=LEGACY_SPOOL.parent) as temp:
        link = Path(temp) / 'spool'
        link.symlink_to(SPOOL_LINK)
        os.replace(link, LEGACY_SPOOL)
    note(str(LEGACY_SPOOL.relative_to(ROOT)), '遷移', '舊版同文回收暫存連到新的共用暫存。')


def main():
    if LEGACY_SPOOL.is_symlink() and os.readlink(LEGACY_SPOOL) != SPOOL_LINK:
        raise SystemExit(f'請先檢查暫存連結 {LEGACY_SPOOL}。')
    if SPOOL.is_symlink() or (SPOOL.exists() and not SPOOL.is_file()):
        raise SystemExit(f'請先檢查新暫存路徑 {SPOOL}。')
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
    link_spool()
    print(f'已複製 {copied} 件本機資料。')


if __name__ == '__main__':
    main()
