"""Explicit local file operations for Tide. No filename is sent to the shell."""
import argparse
import ctypes
import errno
import json
import lzma
import os
import secrets
import shutil
import socket
import stat
import sys
import tempfile
import time
import zipfile
import zlib
from dataclasses import dataclass
from pathlib import Path

OPERATIONS = {"copy": "コピー", "move": "移動", "zip": "圧縮", "unzip": "展開"}
MAX_ENTRIES = 50000
MAX_OUTPUT = 8 * 1024 ** 3
BLOCK = 512 * 1024


class SelectionError(ValueError):
    """An explanation safe to show on the desktop without revealing names."""


class Progress:
    def __init__(self, op):
        self.label = OPERATIONS[op]
        self.job = "files:" + secrets.token_hex(8)
        self.total = self.consumed = 0
        self.last = -1
        self.next_update = 0
        self.sock = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")) / "tide-island/activity.sock"

    def send(self, op, suffix, **extra):
        data = dict(op=op, id=self.job, app="ファイル", desktop="org.gnome.Nautilus",
                    category="files", title=self.label + suffix, **extra)
        try:
            with socket.socket(socket.AF_UNIX) as client:
                client.settimeout(0.4)
                client.connect(str(self.sock))
                client.sendall((json.dumps(data) + "\n").encode())
                client.recv(128)
        except OSError:
            # File operations keep working if the desktop is restarting.
            pass

    def advance(self, count):
        self.consumed += count
        if not self.total:
            return
        percent = min(99, self.consumed * 100 // self.total)
        now = time.monotonic()
        if percent != self.last and (now >= self.next_update or percent == 99):
            self.last = percent
            self.next_update = now + 0.25
            self.send("progress", "中", value=percent)


@dataclass(frozen=True)
class Entry:
    path: Path
    info: os.stat_result

    def validate(self, current=None):
        current = self.path.lstat() if current is None else current
        attrs = ("st_dev", "st_ino", "st_size", "st_mtime_ns", "st_ctime_ns")
        if any(getattr(self.info, a) != getattr(current, a) for a in attrs):
            raise SelectionError("操作中に元のファイルが変更されました。")

    def open(self):
        fd = os.open(self.path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        try:
            self.validate(os.fstat(fd))
            return os.fdopen(fd, "rb")
        except BaseException:
            os.close(fd)
            raise


def scan(path):
    info = path.lstat()
    if not (stat.S_ISREG(info.st_mode) or stat.S_ISDIR(info.st_mode)):
        raise SelectionError("リンクや特殊ファイルは対象外です。")
    yield Entry(path, info)
    if stat.S_ISDIR(info.st_mode):
        for child in path.iterdir():
            yield from scan(child)


def publish(source, dest):
    # A destination that appears after preflight must not be replaced.
    rename = ctypes.CDLL(None, use_errno=True).renameat2
    rename.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint]
    rename.restype = ctypes.c_int
    if rename(-100, os.fsencode(source), -100, os.fsencode(dest), 1) != 0:
        err = ctypes.get_errno()
        raise OSError(err, os.strerror(err), str(dest))


def pump(reader, writer, length, progress):
    remaining = length
    while remaining:
        part = reader.read(min(BLOCK, remaining))
        if not part:
            raise SelectionError("読み込みが途中で終了しました。")
        if writer.write(part) != len(part):
            raise OSError("書き込みに失敗しました。")
        remaining -= len(part)
        progress.advance(len(part))
    if reader.read(1):
        raise SelectionError("ファイルサイズが変更されました。")


def copy_tree(entries, target, progress):
    root = entries[0].path
    for entry in entries:
        path = target / entry.path.relative_to(root)
        if stat.S_ISDIR(entry.info.st_mode):
            path.mkdir()
        else:
            with entry.open() as reader, path.open("xb") as writer:
                pump(reader, writer, entry.info.st_size, progress)
                entry.validate(os.fstat(reader.fileno()))
                writer.flush()
                os.fsync(writer.fileno())
    for entry in reversed(entries):
        path = target / entry.path.relative_to(root)
        info = entry.info
        os.utime(path, ns=(info.st_atime_ns, info.st_mtime_ns))
        path.chmod(info.st_mode & 0o777)


def remove_copied(entries):
    # Never recursively delete a source directory. Only remove the files that
    # were verified and copied. Newly created children must survive.
    for entry in entries:
        entry.validate()
    for entry in reversed(entries):
        if stat.S_ISDIR(entry.info.st_mode):
            entry.path.rmdir()
        else:
            entry.validate()
            entry.path.unlink()


def pack(trees, target, progress):
    with zipfile.ZipFile(target, "x", zipfile.ZIP_DEFLATED) as archive:
        for entries in trees:
            base = entries[0].path.parent
            for entry in entries:
                name = entry.path.relative_to(base).as_posix()
                if "\\" in name or ":" in name:
                    raise SelectionError("ZIP に使えない名前があります。")
                if stat.S_ISDIR(entry.info.st_mode):
                    archive.mkdir(name)
                else:
                    with entry.open() as reader, archive.open(name, "w", force_zip64=True) as writer:
                        pump(reader, writer, entry.info.st_size, progress)
                        entry.validate(os.fstat(reader.fileno()))


def members(archive):
    seen = set()
    total = 0
    for info in archive.infolist():
        filename = info.filename.removesuffix("/")
        parts = filename.split("/")
        mode = stat.S_IFMT(info.external_attr >> 16)
        valid_type = stat.S_IFDIR if info.is_dir() else stat.S_IFREG
        if (info.orig_filename != info.filename or "\\" in filename or ":" in filename
                or any(p in ("", ".", "..") for p in parts) or filename in seen
                or mode not in (0, valid_type) or info.flag_bits & 1
                or (info.is_dir() and info.file_size)):
            raise SelectionError("安全に展開できない ZIP 項目があります。")
        seen.add(filename)
        total += info.file_size
        if total > MAX_OUTPUT or len(seen) > MAX_ENTRIES:
            raise SelectionError("ZIP の展開上限を超えています。")
        yield info, Path(*parts)


def extract(entry, target, progress):
    target.mkdir()
    with entry.open() as stream, zipfile.ZipFile(stream) as archive:
        items = list(members(archive))
        # ZIP of folder X already contains X/. Avoid nesting it as X/X/.
        strip = all(rel.parts[0] == entry.path.stem and (info.is_dir() or len(rel.parts) > 1)
                    for info, rel in items)
        for info, rel in items:
            path = target / (rel.relative_to(entry.path.stem) if strip else rel)
            if info.is_dir():
                path.mkdir(parents=True, exist_ok=True)
            else:
                path.parent.mkdir(parents=True, exist_ok=True)
                with archive.open(info) as reader, path.open("xb") as writer:
                    pump(reader, writer, info.file_size, progress)
        entry.validate(os.fstat(stream.fileno()))


def operate(op, sources, destination, progress):
    dest = destination.resolve(strict=True)
    if not dest.is_dir():
        raise SelectionError("保存先のフォルダを選んでください。")
    roots = [p.parent.resolve(strict=True) / p.name for p in sources]
    for i, root in enumerate(roots):
        if (root.name in ("", ".", "..") or root == dest or root in dest.parents
                or root in roots[:i] or any(p in root.parents for p in roots)):
            raise SelectionError("元の項目と保存先が重なっています。")
    if op == "zip":
        if len({root.name for root in roots}) != len(roots):
            raise FileExistsError("ZIP 内に同名の項目があります。")
        outputs = [dest / (roots[0].name + ".zip")]
    elif op == "unzip":
        outputs = [dest / p.stem for p in roots]
    else:
        outputs = [dest / p.name for p in roots]
    if any(p.name in ("", ".", "..") or p.parent != dest for p in outputs):
        raise SelectionError("無効な出力名です。")
    if len(set(outputs)) != len(outputs) or any(os.path.lexists(p) for p in outputs):
        raise FileExistsError("同名の項目が既にあります。")

    trees = [list(scan(path)) for path in roots]
    sizes = [sum(e.info.st_size for e in tree if stat.S_ISREG(e.info.st_mode)) for tree in trees]
    if op == "zip" and (sum(sizes) > MAX_OUTPUT or sum(map(len, trees)) > MAX_ENTRIES):
        raise SelectionError("ZIP の作成上限を超えています。")
    if op == "unzip":
        for i, tree in enumerate(trees):
            if not stat.S_ISREG(tree[0].info.st_mode):
                raise SelectionError("ZIP ファイルを選択してください。")
            with tree[0].open() as stream, zipfile.ZipFile(stream) as archive:
                sizes[i] = sum(info.file_size for info, _ in members(archive))
        if sum(sizes) > min(MAX_OUTPUT, shutil.disk_usage(dest).free):
            raise SelectionError("展開に必要な空き容量または展開上限を超えています。")
    progress.total = sum(sizes)
    progress.advance(0)
    for i, output in enumerate(outputs):
        entries = trees[i]
        if op == "move":
            entries[0].validate()
            try:
                publish(roots[i], output)
            except OSError as exc:
                if exc.errno != errno.EXDEV:
                    raise
            else:
                progress.advance(sizes[i])
                continue
        with tempfile.TemporaryDirectory(prefix=".tide-files-", dir=dest) as temp:
            staged = Path(temp) / "staged"
            if op == "zip":
                pack(trees, staged, progress)
            elif op == "unzip":
                extract(entries[0], staged, progress)
            else:
                copy_tree(entries, staged, progress)
            publish(staged, output)
        if op == "move":
            remove_copied(entries)


def main():
    parser = argparse.ArgumentParser(description="Copy, move, pack or extract selected local files with Tide progress")
    parser.add_argument("op", choices=OPERATIONS)
    parser.add_argument("--to", required=True, type=Path, metavar="DIRECTORY")
    parser.add_argument("sources", type=Path, nargs="+")
    args = parser.parse_args()
    progress = Progress(args.op)
    progress.send("working", "を準備中")
    try:
        operate(args.op, args.sources, args.to, progress)
    except KeyboardInterrupt:
        progress.send("remove", "")
        return 130
    except (OSError, ValueError, RuntimeError, zipfile.BadZipFile, zipfile.LargeZipFile, EOFError, lzma.LZMAError, zlib.error) as exc:
        if isinstance(exc, FileExistsError):
            description = "同名の項目が既にあります。"
        elif isinstance(exc, SelectionError):
            description = str(exc)
        else:
            description = "ファイルと保存先を確認してください。"
        print(f"tide-files: {exc}", file=sys.stderr)
        progress.send("done", "に失敗しました", failed=True, body=description)
        return 1
    progress.send("done", "が完了しました")
    return 0


if __name__ == "__main__":
    sys.exit(main())
