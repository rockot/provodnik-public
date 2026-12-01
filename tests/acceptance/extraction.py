import argparse
import hashlib
import os
from pathlib import Path, PurePosixPath
import stat
import struct
import subprocess
import warnings
import zipfile


def archive(path, entries):
    with warnings.catch_warnings(), zipfile.ZipFile(path, 'w') as result:
        warnings.filterwarnings('ignore', message='Duplicate name:')
        for name, value in entries:
            result.writestr(name, value)


def link(name):
    item = zipfile.ZipInfo(name)
    item.create_system = 3
    item.external_attr = (stat.S_IFLNK | 0o777) << 16
    item.compress_type = zipfile.ZIP_DEFLATED
    return item


def create(root):
    for folder in ('А', 'Б', 'Назначение', 'Занятая папка', 'Замена', 'Локальные проверки'):
        (root / folder).mkdir()
    for item in ('Занятая папка/Рядом.txt', 'Замена/Рядом.txt', 'Сторож.txt'):
        (root / item).write_text('Сохранить\n', encoding='utf-8')
    archive(root / 'Отчёт №3.zip', [
        ('Папка/', b''), ('Папка/Пустая/', b''), ('Папка/файл «1» "два".txt', b'one'),
        ('Документы/0 байт.txt', b''), ('Данные.txt', b'data'),
    ])
    archive(root / 'Пример.ZIP', [('один.txt', b'uppercase')])
    archive(root / 'Пусто.zip', [])
    with zipfile.ZipFile(root / 'Поток.zip', 'w', compression=zipfile.ZIP_DEFLATED) as result:
        with result.open('большой.bin', 'w') as output:
            for block in range(48):
                output.write(bytes([block]) * (1024 * 1024))
    limit = zipfile.ZIP64_LIMIT
    try:
        zipfile.ZIP64_LIMIT = 1024
        archive(root / 'Широкий.zip', [('wide.bin', bytes(range(256)) * 8)])
    finally:
        zipfile.ZIP64_LIMIT = limit
    assert b'PK\x06\x06' in (root / 'Широкий.zip').read_bytes()
    for label, marker in [('А', b'first'), ('Б', b'second')]:
        archive(root / label / 'Совпадение.zip', [('маркер.txt', marker)])
    for label in ('Остановить', 'Ошибка записи', 'Источник удалён', 'Источник заменён', 'Смена назначения',
                  'Отмена повтора', 'Прерывание', 'Параллельная работа', 'Остановить свойства'):
        archive(root / (label + '.zip'), [('first.txt', b'first'), ('second.txt', b'second')])

    valid = root / 'Пример.ZIP'
    (root / 'Другое.zip').write_bytes(b'Not a ZIP')
    (root / 'Обрезан.zip').write_bytes(valid.read_bytes()[:-16])
    damaged = root / 'Контрольная сумма.zip'
    archive(damaged, [('data.txt', b'controlled bytes')])
    data = bytearray(damaged.read_bytes())
    name_size, extra_size = struct.unpack_from('<HH', data, 26)
    data[30 + name_size + extra_size] ^= 1
    damaged.write_bytes(data)
    subprocess.run(['/usr/bin/zip', '-q', '-P', 'fixture-password', str(root / 'Пароль.zip'), 'Сторож.txt'],
                   cwd=root, check=True)

    fixtures = root / 'Локальные проверки'
    for label, name in [('Абсолютный', str(root / 'Сторож.txt')), ('Родитель', '../Сторож.txt'),
                        ('Windows', 'D:/Сторож.txt'), ('Разделитель Windows', 'logs\\Сторож.txt')]:
        archive(fixtures / (label + '.zip'), [('first.txt', b'valid'), (name, b'test only')])
    archive(fixtures / 'Внутренняя ссылка.zip', [
        ('a/файл.txt', b'payload'), (link('b/ссылка'), '../a/файл.txt'),
    ])
    for label, entries in [
        ('Внешняя ссылка', [(link('link'), '../Сторож.txt')]),
        ('Цикл ссылок', [(link('a'), 'b'), (link('b'), 'a')]),
        ('Цикл каталогов', [(link('a/link'), '../b'), (link('b/link'), '../a')]),
        ('Путь через ссылку', [('a/file', b'first'), (link('link'), 'a'), ('link/extra', b'second')]),
        ('Две записи', [('same', b'1'), ('same', b'2')]),
        ('Регистр', [('Same', b'1'), ('same', b'2')]),
        ('Unicode', [('café.txt', b'1'), ('cafe\u0301.txt', b'2')]),
        ('Файл или папка', [('branch', b'1'), ('branch/child', b'2')]),
    ]:
        archive(fixtures / (label + '.zip'), entries)
    (root / 'Не ZIP.txt').write_bytes(b'Text')
    (root / 'Папка.zip').mkdir()
    (root / 'Ссылка.zip').symlink_to('Пример.ZIP')


def sha256(stream):
    digest = hashlib.sha256()
    for chunk in iter(lambda: stream.read(1024 * 1024), b''):
        digest.update(chunk)
    return digest.hexdigest()


def verify(source, destination):
    expected = {}
    with zipfile.ZipFile(source) as reader:
        for member in reader.infolist():
            path = PurePosixPath(member.filename.rstrip('/'))
            for parent in path.parents:
                if parent != PurePosixPath('.'):
                    expected[parent] = ('directory',)
            if member.is_dir():
                expected[path] = ('directory',)
            elif stat.S_ISLNK(member.external_attr >> 16):
                expected[path] = ('link', reader.read(member).decode())
            else:
                with reader.open(member) as original:
                    expected[path] = ('file', member.file_size, sha256(original))

    actual = {}
    assert destination.is_dir() and not destination.is_symlink()
    for parent, directories, files in os.walk(destination, followlinks=False):
        for name in (*directories, *files):
            child = Path(parent) / name
            path = PurePosixPath(child.relative_to(destination).as_posix())
            if child.is_symlink():
                actual[path] = ('link', os.readlink(child))
            elif child.is_dir():
                actual[path] = ('directory',)
            else:
                with child.open('rb') as written:
                    actual[path] = ('file', child.stat().st_size, sha256(written))
    assert actual == expected, (actual, expected)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('command', choices=['create', 'verify'])
    parser.add_argument('paths', nargs='+', type=Path)
    options = parser.parse_args()
    if options.command == 'create':
        create(*options.paths)
    else:
        verify(*options.paths)
