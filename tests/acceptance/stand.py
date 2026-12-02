"""Подготовка каталогов для ручной приёмки и независимая сверка с диском."""

import argparse
import difflib
import hashlib
import os
from pathlib import Path
import stat
import tempfile
import unicodedata


SOURCE = "Загрузки"
TARGET = "Проект"
CONTRACT = "Договор.txt"
ESTIMATE = "Смета.csv"
FOLDER = "Материалы"
COPY_NAME = "Договор (2).txt"
MARKER = ".provodnik-acceptance-v1"
OLD_TIME = 1764583200
NEW_TIME = OLD_TIME + 86400
FILES = {
    f"{SOURCE}/{CONTRACT}": "Новая редакция договора.\n",
    f"{SOURCE}/{ESTIMATE}": "Статья,Сумма\nРаботы,4200\n",
    f"{SOURCE}/Заметки.txt": "Позвонить в четверг.\n",
    f"{SOURCE}/{FOLDER}/План.txt": "Новый план.\n",
    f"{SOURCE}/{FOLDER}/Эскиз.txt": "Эскиз из загрузок.\n",
    f"{TARGET}/{CONTRACT}": "Договор.\n",
    f"{TARGET}/{FOLDER}/План.txt": "Исходный план проекта.\n",
    f"{TARGET}/{FOLDER}/Архив.txt": "Архив проекта.\n",
}
LINK = f"{SOURCE}/К материалам"
# Relative paths are independent of AppKit selection and drop-target resolution.
DRAG_MOVES = {
    "drag-one-in-folder": ([f"{SOURCE}/{ESTIMATE}"], f"{SOURCE}/{FOLDER}"),
    "drag-top-folder": ([SOURCE], TARGET),
    "drag-in-folder": ([f"{SOURCE}/{ESTIMATE}", f"{SOURCE}/Заметки.txt"], f"{SOURCE}/{FOLDER}"),
    "drag-to-tree": ([f"{SOURCE}/{ESTIMATE}"], f"{TARGET}/{FOLDER}"),
    "drag-folder-between-branches": ([f"{SOURCE}/{FOLDER}"], f"{TARGET}/{FOLDER}"),
}
STATES = ("baseline", "moved", "copied", "kept-both", "skipped", "replaced", "merged", *DRAG_MOVES)


def new_stand(large):
    root = Path(tempfile.mkdtemp(prefix="provodnik-"))
    root.joinpath(MARKER).touch()
    for rel, value in FILES.items():
        path = root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(value.encode())
        timestamp = NEW_TIME if rel.startswith(SOURCE + "/") else OLD_TIME
        os.utime(path, (timestamp, timestamp))
    (root / LINK).symlink_to(FOLDER)
    if large:
        stress = root / "Каталог 10000"
        stress.mkdir()
        for n in range(1, 10001):
            (stress / f"{n:05d}.txt").touch()
    print(root)


def file_entry(data):
    return "файл " + hashlib.sha256(data).hexdigest()


def expected(state):
    entries = {rel: file_entry(value.encode()) for rel, value in FILES.items()}
    entries[LINK] = "ссылка " + FOLDER
    for base in (SOURCE, TARGET):
        entries[base] = entries[f"{base}/{FOLDER}"] = "папка"
    if state in DRAG_MOVES:
        sources, destination = DRAG_MOVES[state]
        for source in sources:
            for path in list(entries):
                if path == source or path.startswith(source + "/"):
                    target = destination + "/" + Path(source).name + path[len(source):]
                    entries[target] = entries.pop(path)
        return entries
    if state == "merged":
        for name in ("План.txt", "Эскиз.txt"):
            entries[f"{TARGET}/{FOLDER}/{name}"] = entries.pop(f"{SOURCE}/{FOLDER}/{name}")
        del entries[f"{SOURCE}/{FOLDER}"]
    if state in ("moved", "copied", "kept-both", "skipped", "replaced"):
        entries[f"{TARGET}/{ESTIMATE}"] = entries[f"{SOURCE}/{ESTIMATE}"]
        if state != "copied":
            del entries[f"{SOURCE}/{ESTIMATE}"]
    if state in ("kept-both", "replaced"):
        name = COPY_NAME if state == "kept-both" else CONTRACT
        entries[f"{TARGET}/{name}"] = entries.pop(f"{SOURCE}/{CONTRACT}")
    return entries


def actual(root):
    entries = {}

    def visit(path):
        key = unicodedata.normalize("NFC", path.relative_to(root).as_posix())
        mode = path.lstat().st_mode
        if stat.S_ISLNK(mode):
            entries[key] = "ссылка " + unicodedata.normalize("NFC", os.readlink(path))
        elif stat.S_ISDIR(mode):
            entries[key] = "папка"
            for child in path.iterdir():
                if child.name != ".DS_Store":
                    visit(child)
        elif stat.S_ISREG(mode):
            with path.open("rb") as handle:
                entries[key] = "файл " + hashlib.file_digest(handle, "sha256").hexdigest()
        else:
            entries[key] = "специальный объект"

    for name in (SOURCE, TARGET):
        path = root / name
        if os.path.lexists(path):
            visit(path)
    return entries


def check(root, state):
    if not (root / MARKER).is_file():
        raise SystemExit("Укажите путь стенда, напечатанный командой new.")
    def lines(entries):
        return [f"{key}  {value}" for key, value in sorted(entries.items())]

    diff = list(difflib.unified_diff(lines(expected(state)), lines(actual(root)),
                                     fromfile="ожидается", tofile="на диске", lineterm=""))
    if diff:
        print("\n".join(diff))
        return 1
    print(f"PASS · {state}")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    new = commands.add_parser("new", help="создать свежий стенд во временной папке")
    new.add_argument("--large", action="store_true", help="добавить каталог с 10 000 файлов")
    verify = commands.add_parser("check", help="сверить две тестовые папки с эталоном")
    verify.add_argument("root", type=Path)
    verify.add_argument("state", choices=STATES)
    args = parser.parse_args()
    if args.command == "new":
        new_stand(args.large)
        return 0
    return check(args.root, args.state)


if __name__ == "__main__":
    raise SystemExit(main())
