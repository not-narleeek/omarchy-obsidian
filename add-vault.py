#!/usr/bin/env python3
"""Safely create or register an Obsidian vault in obsidian.json.

Prints one JSON object to stdout:
  {"ok": true, "id": "...", "path": "...", "name": "...", "createdDir": true|false}
  {"ok": false, "code": "...", "path": "...", "detail": "...", "createdDir": true|false}
"""

import argparse
import json
import os
import secrets
import signal
import sys
import tempfile
import time

MAX_PATH_LENGTH = 512
MAX_CONFIG_SIZE = 262144
STOP_TIMEOUT_SEC = 6.0
STOP_POLL_SEC = 0.1


def emit(payload, exit_code=0):
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()
    return exit_code


def is_safe_abs_path(raw_path):
    if not isinstance(raw_path, str):
        return False
    if not raw_path or len(raw_path) > MAX_PATH_LENGTH:
        return False
    if any(ord(ch) < 32 or ord(ch) == 127 for ch in raw_path):
        return False
    if not raw_path.startswith("/"):
        return False
    parts = [p for p in raw_path.split("/") if p != ""]
    if any(p in (".", "..") for p in parts):
        return False
    return True


def normalize_abs_path(raw_path):
    cleaned = os.path.normpath(raw_path)
    if len(cleaned) > 1:
        cleaned = cleaned.rstrip("/")
    return cleaned


def is_obsidian_main_cmdline(argv):
    if not argv:
        return False
    joined = " ".join(argv)
    if "add-vault.py" in joined or "omarchy-shell" in joined or "obsidian-vaults" in joined:
        return False
    if any(arg.startswith("--type=") for arg in argv):
        return False

    for arg in argv:
        lower = arg.lower()
        if lower.endswith("/obsidian/app.asar") or lower.endswith("/obsidian.asar"):
            return True
        if lower.endswith("/obsidian") or lower == "obsidian":
            return True
        if "/obsidian-" in lower and lower.endswith(".asar"):
            return True
    return False


def find_obsidian_main_pids(proc_root="/proc", uid=None, self_pid=None):
    target_uid = os.getuid() if uid is None else uid
    my_pid = os.getpid() if self_pid is None else self_pid
    pids = []

    try:
        entries = os.listdir(proc_root)
    except OSError:
        return pids

    for name in entries:
        if not name.isdigit():
            continue
        pid = int(name)
        if pid == my_pid:
            continue
        pid_dir = os.path.join(proc_root, name)
        try:
            if os.stat(pid_dir).st_uid != target_uid:
                continue
            with open(os.path.join(pid_dir, "cmdline"), "rb") as fh:
                raw = fh.read(4096)
        except OSError:
            continue

        if not raw:
            continue
        argv = [part.decode("utf-8", "replace") for part in raw.split(b"\x00") if part]
        if is_obsidian_main_cmdline(argv):
            pids.append(pid)

    return pids


def stop_obsidian_gracefully(timeout_sec=STOP_TIMEOUT_SEC):
    pids = find_obsidian_main_pids()
    if not pids:
        return True

    for pid in pids:
        try:
            os.kill(pid, signal.SIGTERM)
        except ProcessLookupError:
            pass
        except OSError:
            return False

    deadline = time.monotonic() + timeout_sec
    while time.monotonic() < deadline:
        if not find_obsidian_main_pids():
            return True
        time.sleep(STOP_POLL_SEC)
    return not find_obsidian_main_pids()


def read_obsidian_config(config_path):
    if not os.path.exists(config_path):
        return {"vaults": {}}, None

    try:
        size = os.path.getsize(config_path)
        if size > MAX_CONFIG_SIZE:
            return None, "config_too_large"
        with open(config_path, "r", encoding="utf-8") as fh:
            raw = fh.read(MAX_CONFIG_SIZE + 1)
    except OSError:
        return None, "config_unreadable"

    if len(raw) > MAX_CONFIG_SIZE:
        return None, "config_too_large"
    if not raw.strip():
        return {"vaults": {}}, None

    try:
        data = json.loads(raw)
    except json.JSONDecodeError:
        return None, "invalid_config"

    if not isinstance(data, dict):
        return None, "invalid_config"

    vaults = data.get("vaults")
    if vaults is None:
        data["vaults"] = {}
    elif not isinstance(vaults, dict):
        return None, "invalid_config"

    return data, None


def find_existing_vault_id(data, target_path):
    vaults = data.get("vaults", {})
    for vid, entry in vaults.items():
        if not isinstance(entry, dict):
            continue
        ep = entry.get("path")
        if isinstance(ep, str) and normalize_abs_path(ep) == target_path:
            return str(vid)
    return ""


def generate_vault_id(existing_vaults):
    for _ in range(64):
        candidate = secrets.token_hex(8)
        if candidate not in existing_vaults and candidate != "obsidian":
            return candidate
    raise RuntimeError("failed to generate unique vault id")


def write_config_atomic(config_path, data):
    config_dir = os.path.dirname(config_path)
    os.makedirs(config_dir, exist_ok=True)

    existing_mode = None
    try:
        existing_mode = os.stat(config_path).st_mode & 0o777
    except OSError:
        pass

    serialized = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
    fd, tmp_path = tempfile.mkstemp(prefix=".obsidian.json.", suffix=".tmp", dir=config_dir)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(serialized)
            fh.flush()
            os.fsync(fh.fileno())
        os.chmod(tmp_path, existing_mode if existing_mode is not None else 0o644)
        os.replace(tmp_path, config_path)
    except Exception:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def main():
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--config", required=True)
    parser.add_argument("--path", required=True)
    parser.add_argument("--mode", choices=("create", "existing"), default="create")
    parser.add_argument("--restart-obsidian", action="store_true")
    args = parser.parse_args()

    if not is_safe_abs_path(args.config) or not args.config.endswith(".json"):
        return emit({"ok": False, "code": "invalid_config_path"})

    if not is_safe_abs_path(args.path):
        return emit({"ok": False, "code": "invalid_path"})

    config_path = normalize_abs_path(args.config)
    target_path = normalize_abs_path(args.path)
    home_dir = normalize_abs_path(os.path.expanduser("~"))

    if target_path == "/" or (home_dir and target_path == home_dir):
        return emit({"ok": False, "code": "invalid_path", "path": target_path})

    if args.mode == "existing":
        if not os.path.isdir(target_path):
            return emit({"ok": False, "code": "not_a_directory", "path": target_path})
    else:
        if os.path.exists(target_path) and not os.path.isdir(target_path):
            return emit({"ok": False, "code": "path_is_file", "path": target_path})

    data, err = read_obsidian_config(config_path)
    if err is not None:
        return emit({"ok": False, "code": err, "path": target_path})

    existing_id = find_existing_vault_id(data, target_path)
    if existing_id:
        return emit({
            "ok": False,
            "code": "already_exists",
            "existingId": existing_id,
            "path": target_path,
        })

    created_dir = False
    running_pids = find_obsidian_main_pids()

    if running_pids and not args.restart_obsidian:
        if args.mode == "create" and not os.path.exists(target_path):
            try:
                os.makedirs(target_path, exist_ok=True)
                created_dir = True
            except OSError as exc:
                return emit({
                    "ok": False,
                    "code": "mkdir_failed",
                    "path": target_path,
                    "detail": str(exc),
                })
        return emit({
            "ok": False,
            "code": "obsidian_running",
            "path": target_path,
            "createdDir": created_dir,
        })

    if running_pids and args.restart_obsidian:
        if not stop_obsidian_gracefully():
            return emit({
                "ok": False,
                "code": "obsidian_stop_timeout",
                "path": target_path,
            })
        # Re-read obsidian.json after Obsidian flushes and exits.
        data, err = read_obsidian_config(config_path)
        if err is not None:
            return emit({"ok": False, "code": err, "path": target_path})
        existing_id = find_existing_vault_id(data, target_path)
        if existing_id:
            return emit({
                "ok": False,
                "code": "already_exists",
                "existingId": existing_id,
                "path": target_path,
            })

    if args.mode == "create" and not os.path.exists(target_path):
        try:
            os.makedirs(target_path, exist_ok=True)
            created_dir = True
        except OSError as exc:
            return emit({
                "ok": False,
                "code": "mkdir_failed",
                "path": target_path,
                "detail": str(exc),
            })

    vault_id = generate_vault_id(data["vaults"])
    data["vaults"][vault_id] = {
        "path": target_path,
        "ts": int(time.time() * 1000),
    }

    try:
        write_config_atomic(config_path, data)
    except OSError as exc:
        return emit({
            "ok": False,
            "code": "write_failed",
            "path": target_path,
            "detail": str(exc),
        })

    return emit({
        "ok": True,
        "id": vault_id,
        "path": target_path,
        "name": os.path.basename(target_path),
        "createdDir": created_dir,
    })


if __name__ == "__main__":
    sys.exit(main())
