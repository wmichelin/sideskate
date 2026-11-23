#!/usr/bin/env python3
"""Prepare versioned trick footage and share frame notes in a local review room."""
import argparse
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import sqlite3
import subprocess
from tempfile import TemporaryDirectory
from urllib.parse import urlsplit


HERE = Path(__file__).resolve().parent
DEFAULT_DATA = HERE.parents[1] / "artifacts/trick-review"
TAKE_ID = r"[a-z0-9]+(?:-[a-z0-9]+)*"


def positive(value):
    number = int(value)
    if number < 1:
        raise argparse.ArgumentTypeError("Expected a positive integer")
    return number


def complete_jpeg(path):
    try:
        with path.open("rb") as image:
            if image.read(2) != b"\xff\xd8" or image.seek(0, os.SEEK_END) < 4:
                return False
            image.seek(-2, os.SEEK_END)
            return image.read(2) == b"\xff\xd9"
    except FileNotFoundError:
        return False


def ensure_frame_sheets(folder: Path, frames: int, ffmpeg: str):
    """Build 4×4 JPEG sheets from the same decoded frames used in the review."""
    if type(frames) is not int or frames < 1:
        raise ValueError(f"{folder.name} needs a positive frame count")
    names = [f"sheet-{i}.jpg" for i in range((frames + 15) // 16)]
    if all(complete_jpeg(folder / name) for name in names):
        return
    # Each tile keeps its source dimensions up to 1024px per side. The sheet
    # therefore fits a 4096px image even for portrait or large imported takes.
    scale = "scale='min(iw,1024)':'min(ih,1024)':force_original_aspect_ratio=decrease"
    with TemporaryDirectory(dir=folder, prefix=".sheets-") as temporary:
        stage = Path(temporary)
        subprocess.run([ffmpeg, "-hide_banner", "-loglevel", "error", "-nostdin",
                        "-i", str(folder / "take.webm"), "-map", "0:v:0",
                        "-vf", f"{scale},tile=4x4", "-vsync", "0", "-q:v", "2",
                        "-start_number", "0", str(stage / "sheet-%d.jpg")], check=True)
        if len(list(stage.glob("sheet-*.jpg"))) != len(names) or not all(complete_jpeg(stage / name) for name in names):
            raise ValueError(f"{folder.name} did not yield the expected {len(names)} frame sheets")
        # Never expose a partially encoded JPEG, including after an interrupted backfill.
        for name in names:
            (stage / name).replace(folder / name)


def prepare(args):
    slug = re.sub(r"[^a-z0-9]+", "-", args.name.lower()).strip("-")
    if not slug or args.first < 0:
        raise ValueError("Supply a trick name and a nonnegative starting frame")
    take = f"{slug}-v{args.revision}"
    dest = args.data / take
    if dest.exists():
        raise ValueError(f"{take} exists. Use a new revision to keep its frame notes intact.")
    if args.reference and urlsplit(args.reference).scheme not in ("http", "https"):
        raise ValueError("The reference must be a web URL")
    poses = {}
    for entry in args.pose:
        frame, _, label = entry.partition("=")
        if not frame.isdecimal() or not label.strip() or not 0 <= int(frame) < args.frames or int(frame) in poses:
            raise ValueError(f"Invalid or duplicate keyframe: {entry!r}")
        poses[int(frame)] = label.strip()
    filters = [f"fps={args.fps}", f"trim=start_frame={args.first}:end_frame={args.first + args.frames}", "setpts=PTS-STARTPTS"]
    if args.crop:
        if not re.fullmatch(r"[0-9]+:[0-9]+:[0-9]+:[0-9]+", args.crop):
            raise ValueError("Crop uses pixel width:height:left:top")
        filters.append("crop=" + args.crop)
    filters.append("scale='min(960,iw)':-2")
    metadata = {"id": take, "name": args.name.strip(), "revision": args.revision, "fps": args.fps,
                "frames": args.frames, "reference": args.reference, "first": args.first,
                "poses": [{"frame": n, "label": poses[n]} for n in sorted(poses)]}
    ffmpeg = [args.ffmpeg, "-hide_banner", "-loglevel", "error", "-nostdin"]
    with TemporaryDirectory(dir=args.data, prefix=".preparing-") as temporary:
        stage = Path(temporary) / take
        stage.mkdir()
        movie = stage / "take.webm"
        result = subprocess.run([*ffmpeg, "-i", str(args.movie), "-vf", ",".join(filters), "-an", "-c:v", "libvpx-vp9",
                                 "-crf", "22", "-b:v", "0", "-g", "1", "-pix_fmt", "yuv420p",
                                 "-progress", "pipe:1", str(movie)], check=True, capture_output=True, text=True)
        counts = re.findall(r"^frame=(\d+)$", result.stdout, re.MULTILINE)
        if not counts or int(counts[-1]) != args.frames:
            raise ValueError("The source ends before the requested last frame")
        ensure_frame_sheets(stage, args.frames, args.ffmpeg)
        selection = "+".join(f"eq(n\\,{n})" for n in sorted(poses))
        subprocess.run([*ffmpeg, "-i", str(movie), "-vf", f"select={selection},scale=240:-2",
                        "-vsync", "0", "-start_number", "0", str(stage / "pose-%d.jpg")], check=True)
        (stage / "review.json").write_text(json.dumps(metadata, indent=2) + "\n", encoding="utf-8")
        stage.rename(dest)
    print(f"Prepared {take} with {len(poses)} keyframes.")


class ReviewHandler(BaseHTTPRequestHandler):
    def send_data(self, body, kind, status=HTTPStatus.OK):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def send_json(self, value, status=HTTPStatus.OK):
        self.send_data(json.dumps(value).encode(), "application/json", status)

    def send_video(self, file):
        size = file.stat().st_size
        start, end = 0, size - 1
        requested = self.headers.get("Range", "") if self.command == "GET" else ""
        match = re.fullmatch(r"bytes=([0-9]{0,20})-([0-9]{0,20})", requested)
        status = HTTPStatus.OK
        if match and any(match.groups()):
            first, last = match.groups()
            if first:
                start = int(first)
                if last:
                    end = min(end, int(last))
            else:
                start = max(0, size - int(last))
            if start > end:
                self.send_response(HTTPStatus.REQUESTED_RANGE_NOT_SATISFIABLE)
                self.send_header("Content-Range", f"bytes */{size}")
                self.end_headers()
                return
            status = HTTPStatus.PARTIAL_CONTENT
        self.send_response(status)
        self.send_header("Content-Type", "video/webm")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(end - start + 1))
        if status == HTTPStatus.PARTIAL_CONTENT:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.end_headers()
        if self.command == "GET":
            with file.open("rb") as movie:
                movie.seek(start)
                self.wfile.write(movie.read(end - start + 1))

    def take_dir(self, take):
        folder = self.server.data / take
        return folder if re.fullmatch(TAKE_ID, take) and (folder / "review.json").is_file() else None

    def local_request(self):
        host = self.headers.get("Host")
        port = self.server.server_port
        if host in (f"127.0.0.1:{port}", f"localhost:{port}") and self.headers.get("Origin", f"http://{host}") == f"http://{host}":
            return True
        self.send_error(HTTPStatus.FORBIDDEN)
        return False

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        if not self.local_request():
            return
        path = urlsplit(self.path).path
        if path == "/":
            return self.send_data((HERE / "trick_review.html").read_bytes(), "text/html; charset=utf-8")
        if path == "/api/takes":
            files = self.server.data.glob("*/review.json")
            takes = [json.loads(p.read_text()) for p in files if re.fullmatch(TAKE_ID, p.parent.name)]
            return self.send_json(sorted(takes, key=lambda t: (t["name"].casefold(), t["revision"])))
        parts = path.strip("/").split("/")
        if len(parts) == 3 and self.take_dir(parts[1]):
            kind, take, resource = parts
            if kind == "api" and resource == "notes":
                with sqlite3.connect(self.server.database) as db:
                    db.row_factory = sqlite3.Row
                    rows = db.execute("SELECT frame, author, body FROM notes WHERE take = ? ORDER BY id", (take,))
                    return self.send_json([dict(row) for row in rows])
            if kind == "media" and re.fullmatch(r"take\.webm|(?:pose|sheet)-[0-9]+\.jpg", resource):
                file = self.server.data / take / resource
                if file.is_file():
                    if resource == "take.webm":
                        return self.send_video(file)
                    return self.send_data(file.read_bytes(), "image/jpeg")
        self.send_error(HTTPStatus.NOT_FOUND)

    def do_POST(self):
        if not self.local_request():
            return
        match = re.fullmatch(rf"/api/({TAKE_ID})/notes", self.path)
        folder = self.take_dir(match[1]) if match else None
        if not folder:
            return self.send_error(HTTPStatus.NOT_FOUND)
        try:
            size = int(self.headers.get("Content-Length", 0))
            if self.headers.get_content_type() != "application/json" or not 0 < size <= 16384:
                raise ValueError("Expected a JSON note")
            note = json.loads(self.rfile.read(size))
            frame, author, body = note["frame"], note.get("author", "You"), note["body"].strip()
            count = json.loads((folder / "review.json").read_text())["frames"]
            if type(frame) is not int or not 0 <= frame < count or author not in ("You", "Codex") or not 0 < len(body) <= 2000:
                raise ValueError("Choose a frame and enter a note of up to 2000 characters")
        except (ValueError, KeyError, TypeError, AttributeError) as exc:
            return self.send_json({"error": str(exc)}, HTTPStatus.BAD_REQUEST)
        try:
            with sqlite3.connect(self.server.database) as db:
                db.execute("INSERT INTO notes(take, frame, author, body) VALUES (?, ?, ?, ?)", (folder.name, frame, author, body))
        except sqlite3.Error:
            return self.send_json({"error": "Could not save the note. Your draft is still here."}, HTTPStatus.INTERNAL_SERVER_ERROR)
        self.send_json({"saved": True}, HTTPStatus.CREATED)


def serve(args):
    for review in sorted(args.data.glob("*/review.json")):
        if re.fullmatch(TAKE_ID, review.parent.name):
            ensure_frame_sheets(review.parent, json.loads(review.read_text())["frames"], args.ffmpeg)
    database = args.data / "notes.sqlite3"
    with sqlite3.connect(database) as db:
        db.execute("CREATE TABLE IF NOT EXISTS notes (id INTEGER PRIMARY KEY, take TEXT, frame INTEGER, author TEXT, body TEXT)")
    with ThreadingHTTPServer(("127.0.0.1", args.port), ReviewHandler) as server:
        server.data, server.database = args.data, database
        print(f"Trick review: http://127.0.0.1:{server.server_port}/", flush=True)
        server.serve_forever()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=DEFAULT_DATA)
    commands = parser.add_subparsers(dest="command", required=True)
    add = commands.add_parser("prepare", help="Prepare a recording of one trick for review")
    add.add_argument("movie", type=Path)
    add.add_argument("--name", required=True)
    add.add_argument("--revision", required=True, type=positive)
    add.add_argument("--first", type=int, default=0, help="First frame after conversion to the review frame rate (zero-based)")
    add.add_argument("--frames", type=positive, required=True)
    add.add_argument("--fps", type=positive, default=60)
    add.add_argument("--pose", action="append", required=True, help="Frame relative to the start and pose name, e.g. '5=Pop'")
    add.add_argument("--crop", help="Optional close-up in source pixels, width:height:left:top")
    add.add_argument("--reference", default="", help="Timed link to the source reference")
    add.add_argument("--ffmpeg", default=os.environ.get("FFMPEG", "ffmpeg"))
    web = commands.add_parser("serve")
    web.add_argument("--port", type=int, default=8175)
    web.add_argument("--ffmpeg", default=os.environ.get("FFMPEG", "ffmpeg"))
    args = parser.parse_args()
    try:
        args.data.mkdir(parents=True, exist_ok=True)
        if args.data.resolve() == DEFAULT_DATA:
            (args.data / ".gdignore").touch()
        (prepare if args.command == "prepare" else serve)(args)
    except subprocess.CalledProcessError as exc:
        parser.exit(1, (exc.stderr or str(exc)) + "\n")
    except (ValueError, OSError) as exc:
        parser.exit(1, str(exc) + "\n")
