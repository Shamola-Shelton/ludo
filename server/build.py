"""Collects the files the online server needs into build/server (a Godot project of its own).

The rules are the same files the game uses, so server and game can never disagree.
Run it from anywhere: python server/build.py
Then: godot --headless --path build/server --import
      godot --headless --path build/server -s res://server/server_main.gd -- 8910 <data_dir>
"""
import pathlib
import shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "build" / "server"
FILES = ["server/server_main.gd", "scripts/net/GameServer.gd", "scripts/rules", "data/board.json", "data/ruleset_v1.json"]

if OUT.exists():
    shutil.rmtree(OUT)
OUT.mkdir(parents=True)
shutil.copy(ROOT / "server" / "project.godot", OUT)
for name in FILES:
    src, dst = ROOT / "client" / name, OUT / name
    dst.parent.mkdir(parents=True, exist_ok=True)
    if src.is_dir():
        shutil.copytree(src, dst)
    else:
        shutil.copy(src, dst)
print("Server project written to", OUT)
