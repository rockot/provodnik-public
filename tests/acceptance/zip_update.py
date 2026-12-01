"""Независимая сверка ZIP для сценариев создания и добавления."""

import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import shutil
import stat
import subprocess
import tempfile
import unicodedata
import zipfile


OLD_FILES = {
    "Договор.txt": b"contract already in the ZIP\n",
    "История/Данные.bin": b"\x00\x01\xff\x02",
}
OLD_EMPTY = {"История/Пусто"}
SOURCE_FILES = {
    "Таблица.csv": b"name,count\nitem,3\n",
    "Пакет/Вложено/Заметка.txt": "Новая запись.\n".encode(),
    "Договор.txt": b"contract from the source folder\n",
}
SOURCE_EMPTY = {"Пакет/Пусто"}
STATES = {
    "original": ({}, set()),
    "single": ({"Таблица.csv": SOURCE_FILES["Таблица.csv"]}, set()),
    "group": (
        {name: data for name, data in SOURCE_FILES.items() if name != "Договор.txt"},
        SOURCE_EMPTY,
    ),
    "keep-both": ({"Договор (2).txt": SOURCE_FILES["Договор.txt"]}, set()),
}


def create_archive(path, files, empty_dirs=()):
    with zipfile.ZipFile(path, "x", compression=zipfile.ZIP_STORED) as archive:
        for name, contents in files.items():
            archive.writestr(name, contents)
        for folder in sorted(empty_dirs):
            archive.writestr(folder + "/", b"")


def new():
    root = Path(tempfile.mkdtemp(prefix="provodnik-zip-add-"))
    sources = root / "Источники"
    archives = root / "Архивы"
    archives.mkdir()
    for name, contents in SOURCE_FILES.items():
        target = sources / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(contents)
    for folder in SOURCE_EMPTY:
        (sources / folder).mkdir(parents=True)

    original = root / "Эталон.zip"
    create_archive(original, OLD_FILES, OLD_EMPTY)
    shutil.copyfile(original, archives / "Готовый архив.zip")
    create_archive(archives / "Замена.zip", {"Чужой.txt": b"external replacement\n"})

    # Keep the ZIP directory intact and alter one stored payload byte so listing still works.
    damaged = bytearray(original.read_bytes())
    damaged[damaged.index(OLD_FILES["Договор.txt"])] ^= 1
    (archives / "Повреждён.zip").write_bytes(damaged)

    # This password protects only a generated test fixture.
    subprocess.run(
        ["/usr/bin/zip", "-q", "-j", "-P", "provodnik-test-password",
         str(archives / "Защищён.zip"), str(sources / "Таблица.csv")],
        check=True,
    )
    print(root)


def canonical_name(name):
    return unicodedata.normalize("NFC", name)


def add_parents(name, entries):
    for parent in PurePosixPath(name).parents:
        if parent != PurePosixPath("."):
            entries.add(parent.as_posix())


def expected_manifest(files, empty_dirs):
    directories = set(empty_dirs)
    for name in (*files, *empty_dirs):
        add_parents(name, directories)
    return {
        **{name: "directory" for name in directories},
        **{name: hashlib.sha256(data).hexdigest() for name, data in files.items()},
    }


def archive_manifest(path, allow_links=False):
    entries = {}
    seen = set()
    directories = set()
    with zipfile.ZipFile(path) as archive:
        for info in archive.infolist():
            name = canonical_name(info.orig_filename.rstrip("/"))
            if not name or "\\" in name or "\0" in name or any(
                part in {"", ".", ".."} for part in name.split("/")
            ):
                raise ValueError(f"Недопустимый путь записи: {name!r}")
            if name in seen:
                raise ValueError(f"Дублирующаяся запись: {name!r}")
            seen.add(name)
            add_parents(name, directories)

            mode = stat.S_IFMT(info.external_attr >> 16)
            if info.is_dir() and mode in (0, stat.S_IFDIR):
                directories.add(name)
            elif not info.is_dir() and mode in (0, stat.S_IFREG):
                with archive.open(info) as entry:
                    entries[name] = hashlib.file_digest(entry, "sha256").hexdigest()
            elif allow_links and not info.is_dir() and mode == stat.S_IFLNK:
                entries[name] = "link:" + archive.read(info).hex()
            else:
                raise ValueError(f"Неожиданный тип записи: {name!r}")
    if entries.keys() & directories:
        raise ValueError("Один путь используется как файл и папка")
    return {**{name: "directory" for name in directories}, **entries}


def source_manifest(root):
    entries = {}
    for path in root.rglob("*"):
        name = canonical_name(path.relative_to(root).as_posix())
        if path.is_symlink():
            raise ValueError(f"Неожиданная ссылка в источниках: {name!r}")
        if path.is_dir():
            entries[name] = "directory"
        elif path.is_file():
            with path.open("rb") as source:
                entries[name] = hashlib.file_digest(source, "sha256").hexdigest()
        else:
            raise ValueError(f"Неожиданный тип источника: {name!r}")
    return entries


def verify(root, state):
    sources = root / "Источники"
    archive = root / "Архивы" / "Готовый архив.zip"
    files, empty_dirs = STATES[state]
    wanted = expected_manifest(OLD_FILES | files, OLD_EMPTY | empty_dirs)
    if archive_manifest(archive) != wanted:
        raise ValueError("Имена, типы или SHA-256 записей ZIP отличаются от ожидаемых")
    if source_manifest(sources) != expected_manifest(SOURCE_FILES, SOURCE_EMPTY):
        raise ValueError("Изменились пути, типы или SHA-256 исходных файлов")
    if state == "original" and archive.read_bytes() != (root / "Эталон.zip").read_bytes():
        raise ValueError("Байты исходного ZIP не восстановились")
    print(f"PASS · ADD · {state}")


def verify_created(path, roots):
    wanted = {}

    def visit(source, name):
        name = canonical_name(name)
        if source.is_symlink():
            wanted[name] = "link:" + os.fsencode(os.readlink(source)).hex()
        elif source.is_dir():
            wanted[name] = "directory"
            for child in source.iterdir():
                visit(child, name + "/" + child.name)
        else:
            with source.open("rb") as handle:
                wanted[name] = hashlib.file_digest(handle, "sha256").hexdigest()

    for name, source in roots.items():
        visit(Path(source), name)
    if archive_manifest(path, allow_links=True) != wanted:
        raise ValueError(f"Новый ZIP отличается от исходников: {path.name}")
    print("PASS · ZIP manifest")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("new")
    check = commands.add_parser("check")
    check.add_argument("root", type=Path)
    check.add_argument("state", choices=STATES)
    created = commands.add_parser("check-created")
    created.add_argument("archive", type=Path)
    created.add_argument("roots", type=json.loads)
    args = parser.parse_args()
    try:
        if args.command == "new":
            new()
        elif args.command == "check":
            verify(args.root, args.state)
        else:
            verify_created(args.archive, args.roots)
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError, zipfile.BadZipFile) as error:
        parser.exit(1, f"FAIL · ZIP · {error}\n")


if __name__ == "__main__":
    main()
