"""One temporary folder and one preferences suite per scenario, shared only for a restart."""
from pathlib import Path
import subprocess
import sys
import tempfile
import uuid
import zipfile


def fixture(root):
    for name in ["Север", "Юг"]:
        folder = root / name / "Общие файлы"
        folder.mkdir(parents=True)
        for i in range(75):
            (folder / f"{i:02}.txt").write_bytes(b"x" * (i + 1))
        with zipfile.ZipFile(folder / "Я архив.zip", "w") as archive:
            archive.writestr("Маркер.txt", name.encode())
    (root / "Юг" / "Общие файлы" / ".скрытый.txt").write_bytes(b"hidden")
    (root / "Пустая").mkdir()
    (root / "Новая пустая").mkdir()
    for i in range(21):
        (root / "История" / str(i)).mkdir(parents=True)
    (root / "Юг" / "Общие файлы" / "Вложенная" / "Глубже").mkdir(parents=True)


def snapshot(root):
    return {p.relative_to(root): p.read_bytes() if p.is_file() else None
            for p in root.rglob("*")}


def check(binary, name, info):
    with tempfile.TemporaryDirectory(dir=binary.parent) as tmp:
        base = Path(tmp)
        root = base / "Данные"
        fixture(root)
        before = snapshot(root)
        domain = "dev.rockot.provodnik.planned." + uuid.uuid4().hex
        phases = ["save", "resume"] if name == "VIEW-05" else ["single"]
        for phase in phases:
            try:
                result = subprocess.run([binary, root, domain, name, phase, info], timeout=25)
            except subprocess.TimeoutExpired:
                print(f"ERROR {name} timeout during {phase}", flush=True)
                return 2
            if before != snapshot(root):
                print(f"FAIL {name} fixture contents changed during {phase}", flush=True)
                return 1
            if result.returncode:
                if result.returncode != 1:
                    print(f"ERROR {name} process exit {result.returncode}", flush=True)
                    return 2
                return 1
        print(f"PASS {name}", flush=True)
        return 0


def main():
    binary, group, info = sys.argv[1:]
    suites = {
        "51": ["SVC-01", "SVC-03", "SVC-05", "SVC-06", "SVC-07"],
        "21": [f"VIEW-{i:02}" for i in range(1, 9)],
        "53.1": [f"TABMENU-{i:02}" for i in range(1, 10)],
        "53.2": ["TABMENU-12", "TABMENU-13", "TABMENU-15"],
    }
    suites["53"] = suites["53.1"] + suites["53.2"]
    suites["all"] = suites["51"] + suites["21"] + suites["53"]
    suites["control"] = []
    binary = Path(binary).resolve()
    if check(binary, "CONTROL", info):
        return 2
    results = [check(binary, name, info) for name in suites[group]]
    print(f"Feature checks: {results.count(0)} PASS, {results.count(1)} FAIL, {results.count(2)} ERROR")
    return max(results, default=0)


if __name__ == "__main__":
    sys.exit(main())
