"""舊版小狼毫匯出命令，預設仍以 Windows 為目標。"""
from pathlib import Path
import sys

if __name__ == '__main__':
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    from export_rime import main
    main('windows')
