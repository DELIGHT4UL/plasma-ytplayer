#!/usr/bin/env python3
import json
import os
import random
import re
import signal
import socket
import subprocess
import sys
import threading
import time
import urllib.parse

DEFAULT_BROWSER = "firefox"
UID = os.getuid()
SOCK_PATH = f"/tmp/mpv-yt-{UID}.sock"
PID_PATH = f"/tmp/mpv-yt-{UID}.pid"
STATE_PATH = f"/tmp/mpv-yt-{UID}.json"
CMD_PATH = f"/tmp/mpv-yt-{UID}.cmd"
APPEND_PATH = f"/tmp/mpv-yt-{UID}.append"


def send_ipc(cmd_list):
    if not os.path.exists(SOCK_PATH):
        return None
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            s.settimeout(0.35)
            s.connect(SOCK_PATH)
            payload = json.dumps({"command": cmd_list}) + "\n"
            s.sendall(payload.encode("utf-8"))
            data = s.recv(4096).decode("utf-8", errors="ignore")
            for line in data.splitlines():
                obj = json.loads(line)
                if "data" in obj or "error" in obj:
                    return obj
    except Exception:
        return None
    return None


def write_json_atomic(path, data):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False)
    os.replace(tmp, path)


def read_state():
    if not os.path.exists(STATE_PATH):
        return {"state": "stopped", "error": "", "queue": [], "currentIndex": 0}
    try:
        with open(STATE_PATH, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return {"state": "stopped", "error": "", "queue": [], "currentIndex": 0}


def is_daemon_running():
    if not os.path.exists(PID_PATH):
        return False
    try:
        with open(PID_PATH, "r") as f:
            pgid = int(f.read().strip())
        os.killpg(pgid, 0)
        st = read_state()
        return st.get("state") in ("playing", "paused", "loading")
    except Exception:
        return False


def stop_player():
    if os.path.exists(PID_PATH):
        try:
            with open(PID_PATH, "r") as f:
                pgid = int(f.read().strip())
            os.killpg(pgid, signal.SIGTERM)
        except Exception:
            pass
    for p in (PID_PATH, SOCK_PATH, STATE_PATH, CMD_PATH, APPEND_PATH):
        if os.path.exists(p):
            try:
                os.remove(p)
            except OSError:
                pass


def resolve_input_target(raw_input, browser=DEFAULT_BROWSER):
    """
    Определяет тип ввода:
    1. Ссылка на канал (@handle, /channel/, /c/, /user/) -> последние 10 видео со вкладки /videos.
    2. Текстовый запрос или @handle -> поиск канала на YouTube и загрузка его последних 10 видео.
    3. Обычная ссылка на видео или плейлист -> стандартная нормализация.
    """
    text = raw_input.strip()
    md_match = re.search(r"\((https?://[^)]+)\)", text)
    if md_match:
        text = md_match.group(1)

    # Случай 1: не URL (название канала или @handle)
    if not re.match(r"^https?://", text, flags=re.I):
        if text.startswith("@"):
            handle = text.split()[0]
            return f"https://www.youtube.com/{handle}/videos", True, 10

        # Поиск канала по названию через YouTube search filter (sp=EgIQAg== -> Channels)
        search_url = (
            "https://www.youtube.com/results?search_query="
            + urllib.parse.quote(text)
            + "&sp=EgIQAg%253D%253D"
        )
        cmd = [
            "yt-dlp",
            "--cookies-from-browser", browser,
            "--flat-playlist",
            "--dump-single-json",
            "--no-warnings",
            "--playlist-end", "1",
            search_url,
        ]
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode == 0 and res.stdout.strip():
            try:
                data = json.loads(res.stdout)
                entries = data.get("entries") or []
                if entries and entries[0]:
                    ch = entries[0]
                    ch_url = ch.get("url") or ch.get("channel_url") or ""
                    ch_id = ch.get("channel_id") or ch.get("id") or ""
                    if ch_url and ch_url.startswith("http"):
                        return ch_url.rstrip("/") + "/videos", True, 10
                    if ch_id.startswith("UC"):
                        return f"https://www.youtube.com/channel/{ch_id}/videos", True, 10
            except Exception:
                pass
        return f"ytsearch10:{text}", True, 10

    # Случай 2: URL канала
    parsed = urllib.parse.urlparse(text)
    path = parsed.path.rstrip("/")
    if re.match(r"^/(@[^/]+|channel/[^/]+|c/[^/]+|user/[^/]+)$", path):
        clean_ch = urllib.parse.urlunparse(parsed._replace(path=path + "/videos", query=""))
        return clean_ch, True, 10

    # Случай 3: URL плейлиста или видео
    qs = urllib.parse.parse_qs(parsed.query)
    list_id = qs.get("list", [""])[0]
    has_video = bool(qs.get("v")) or "youtu.be" in parsed.netloc

    if "/playlist" in path and list_id:
        return text, True, 50

    if has_video and list_id.startswith("RD"):
        qs.pop("list", None)
        qs.pop("start_radio", None)
        qs.pop("index", None)
        clean_query = urllib.parse.urlencode(qs, doseq=True)
        clean_url = urllib.parse.urlunparse(parsed._replace(query=clean_query))
        return clean_url, False, 1

    is_playlist = bool(list_id)
    return text, is_playlist, (50 if is_playlist else 1)


def fetch_entries(raw_input, browser=DEFAULT_BROWSER):
    target_url, is_playlist, limit = resolve_input_target(raw_input, browser=browser)
    cmd = [
        "yt-dlp",
        "--cookies-from-browser", browser,
        "--flat-playlist",
        "--dump-single-json",
        "--no-warnings",
        "--playlist-end", str(limit),
    ]
    if not is_playlist:
        cmd.append("--no-playlist")
    cmd.append(target_url)

    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0 or not res.stdout.strip():
        err_line = ""
        for line in (res.stderr or "").splitlines():
            if "ERROR:" in line:
                err_line = line.split("ERROR:", 1)[-1].strip()[:75]
                break
        return [], err_line or "Failed to load YouTube stream"

    data = json.loads(res.stdout)
    entries = []
    if "entries" in data and data["entries"]:
        for item in data["entries"]:
            if not item:
                continue
            vid = item.get("id") or ""
            if not vid or len(vid) != 11 or item.get("title") in ("[Deleted video]", "[Private video]"):
                continue
            artist = item.get("uploader") or item.get("channel") or data.get("uploader") or data.get("title") or ""
            artist = re.sub(r"\s*-\s*Topic$", "", artist, flags=re.I).strip()
            entries.append({
                "id": vid,
                "title": item.get("title") or vid,
                "artist": artist,
                "duration": float(item.get("duration") or 0),
                "url": f"https://www.youtube.com/watch?v={vid}",
            })
    else:
        vid = data.get("id") or ""
        if vid:
            artist = data.get("uploader") or data.get("channel") or ""
            artist = re.sub(r"\s*-\s*Topic$", "", artist, flags=re.I).strip()
            entries.append({
                "id": vid,
                "title": data.get("title") or vid,
                "artist": artist,
                "duration": float(data.get("duration") or 0),
                "url": f"https://www.youtube.com/watch?v={vid}",
            })
    return entries, ""


def fetch_random_related(seed_video_id, played_ids, browser=DEFAULT_BROWSER):
    mix_url = f"https://www.youtube.com/watch?v={seed_video_id}&list=RD{seed_video_id}"
    cmd = [
        "yt-dlp",
        "--cookies-from-browser", browser,
        "--flat-playlist",
        "--dump-single-json",
        "--no-warnings",
        "--playlist-end", "18",
        mix_url,
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0 or not res.stdout.strip():
        return None
    try:
        data = json.loads(res.stdout)
        candidates = []
        for item in (data.get("entries") or []):
            if not item:
                continue
            vid = item.get("id") or ""
            if not vid or len(vid) != 11:
                continue
            artist = item.get("uploader") or item.get("channel") or ""
            artist = re.sub(r"\s*-\s*Topic$", "", artist, flags=re.I).strip()
            candidates.append({
                "id": vid,
                "title": item.get("title") or vid,
                "artist": artist,
                "duration": float(item.get("duration") or 0),
                "url": f"https://www.youtube.com/watch?v={vid}",
            })
        fresh = [c for c in candidates if c["id"] not in played_ids]
        if fresh:
            return random.choice(fresh)
        fallback = [c for c in candidates if c["id"] != seed_video_id]
        if fallback:
            return random.choice(fallback)
    except Exception:
        pass
    return None


def build_full_queue(entries, current_idx):
    queue = []
    for i, t in enumerate(entries):
        queue.append({
            "index": i,
            "title": t["title"],
            "artist": t["artist"],
            "duration": t["duration"],
            "isCurrent": (i == current_idx),
        })
    return queue


def run_daemon(raw_input, autoplay_flag=False, browser=DEFAULT_BROWSER):
    write_json_atomic(STATE_PATH, {"state": "loading", "error": "", "queue": [], "currentIndex": 0})

    entries, err = fetch_entries(raw_input, browser=browser)
    if not entries:
        write_json_atomic(STATE_PATH, {"state": "stopped", "error": err, "queue": [], "currentIndex": 0})
        return

    entries_lock = threading.Lock()
    idx = 0
    volume = 75
    autoplay_enabled = autoplay_flag
    played_ids = set()

    def sync_state(current_index, state_str="playing"):
        with entries_lock:
            tr = entries[current_index]
            total = len(entries)
            q_copy = build_full_queue(entries, current_index)
        write_json_atomic(STATE_PATH, {
            "state": state_str,
            "id": tr["id"],
            "title": tr["title"],
            "artist": tr["artist"],
            "thumb": f"https://i.ytimg.com/vi/{tr['id']}/hqdefault.jpg",
            "url": tr["url"],
            "volume": volume,
            "pos": 0,
            "duration": tr["duration"],
            "plIndex": current_index + 1,
            "plCount": total,
            "currentIndex": current_index,
            "autoplay": autoplay_enabled,
            "queue": q_copy,
        })

    def append_worker(query_to_add):
        new_items, _ = fetch_entries(query_to_add, browser=browser)
        if new_items:
            with entries_lock:
                entries.extend(new_items)
                cur_i = idx
                total = len(entries)
                q_copy = build_full_queue(entries, cur_i)
            st = read_state()
            if st.get("state") in ("playing", "paused"):
                st["plCount"] = total
                st["queue"] = q_copy
                write_json_atomic(STATE_PATH, st)

    while True:
        with entries_lock:
            if idx < 0 or idx >= len(entries):
                break
            track = entries[idx]

        vid = track["id"]
        played_ids.add(vid)

        for p in (SOCK_PATH, CMD_PATH):
            if os.path.exists(p):
                try:
                    os.remove(p)
                except OSError:
                    pass

        sync_state(idx, "playing")

        ytdl_proc = subprocess.Popen(
            [
                "yt-dlp",
                "--cookies-from-browser", browser,
                "-f", "bestaudio/best",
                "--no-playlist",
                "--no-warnings",
                "-o", "-",
                track["url"],
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
        mpv_proc = subprocess.Popen(
            [
                "mpv",
                "--no-config",
                "--no-video",
                f"--input-ipc-server={SOCK_PATH}",
                f"--volume={volume}",
                "-",
            ],
            stdin=ytdl_proc.stdout,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        ytdl_proc.stdout.close()

        nav_action = None
        jump_target = None

        while mpv_proc.poll() is None:
            if os.path.exists(APPEND_PATH):
                try:
                    with open(APPEND_PATH, "r", encoding="utf-8") as f:
                        pending_add = f.read().strip()
                    os.remove(APPEND_PATH)
                    if pending_add:
                        threading.Thread(
                            target=append_worker,
                            args=(pending_add,),
                            daemon=True,
                        ).start()
                except OSError:
                    pass

            if os.path.exists(CMD_PATH):
                try:
                    with open(CMD_PATH, "r") as f:
                        cmd_raw = f.read().strip()
                    os.remove(CMD_PATH)
                except OSError:
                    cmd_raw = ""

                if cmd_raw in ("next", "prev"):
                    nav_action = cmd_raw
                    mpv_proc.terminate()
                    ytdl_proc.terminate()
                    break
                elif cmd_raw.startswith("jump:"):
                    try:
                        jump_target = int(cmd_raw.split(":", 1)[1])
                        nav_action = "jump"
                        mpv_proc.terminate()
                        ytdl_proc.terminate()
                        break
                    except ValueError:
                        pass
                elif cmd_raw.startswith("autoplay:"):
                    autoplay_enabled = (cmd_raw.split(":", 1)[1] == "1")
                    cur_st = read_state()
                    cur_st["autoplay"] = autoplay_enabled
                    write_json_atomic(STATE_PATH, cur_st)

            vol_res = send_ipc(["get_property", "volume"])
            if vol_res and "data" in vol_res:
                volume = int(round(vol_res["data"]))
            time.sleep(0.3)

        ytdl_proc.wait()
        mpv_proc.wait()

        with entries_lock:
            total_len = len(entries)

        if nav_action == "prev":
            idx = max(0, idx - 1)
        elif nav_action == "jump" and jump_target is not None:
            idx = max(0, min(total_len - 1, jump_target))
        else:
            idx += 1

        with entries_lock:
            at_end = (idx >= len(entries))

        if at_end and autoplay_enabled:
            cur_st = read_state()
            cur_st["title"] = "Finding related track..."
            cur_st["artist"] = "YouTube Radio Mix"
            write_json_atomic(STATE_PATH, cur_st)

            next_related = fetch_random_related(vid, played_ids, browser=browser)
            if next_related:
                with entries_lock:
                    entries.append(next_related)

    write_json_atomic(STATE_PATH, {"state": "stopped", "error": "", "queue": [], "currentIndex": 0})


def handle_play_or_append(raw_input, autoplay_str="0", browser=DEFAULT_BROWSER):
    if is_daemon_running():
        with open(APPEND_PATH, "w", encoding="utf-8") as f:
            f.write(raw_input.strip())
        return

    stop_player()
    write_json_atomic(STATE_PATH, {"state": "loading", "error": "", "queue": [], "currentIndex": 0})
    proc = subprocess.Popen(
        [sys.executable, os.path.abspath(__file__), "_daemon", raw_input, autoplay_str, browser],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    with open(PID_PATH, "w") as f:
        f.write(str(proc.pid))


def get_status():
    st = read_state()
    if st.get("state") in ("playing", "paused"):
        pause_res = send_ipc(["get_property", "pause"])
        pos_res = send_ipc(["get_property", "time-pos"])
        vol_res = send_ipc(["get_property", "volume"])
        if pause_res and "data" in pause_res:
            st["state"] = "paused" if pause_res["data"] else "playing"
        if pos_res and "data" in pos_res:
            st["pos"] = float(pos_res["data"] or 0)
        if vol_res and "data" in vol_res:
            st["volume"] = int(round(vol_res["data"]))
    print(json.dumps(st, ensure_ascii=False))


if __name__ == "__main__":
    action = sys.argv[1] if len(sys.argv) > 1 else "status"
    if action == "_daemon" and len(sys.argv) > 2:
        ap = (sys.argv[3] == "1") if len(sys.argv) > 3 else False
        br = sys.argv[4] if len(sys.argv) > 4 else DEFAULT_BROWSER
        run_daemon(sys.argv[2], autoplay_flag=ap, browser=br)
    elif action == "play" and len(sys.argv) > 2:
        ap = sys.argv[3] if len(sys.argv) > 3 else "0"
        br = sys.argv[4] if len(sys.argv) > 4 else DEFAULT_BROWSER
        handle_play_or_append(sys.argv[2], autoplay_str=ap, browser=br)
    elif action == "toggle":
        send_ipc(["cycle", "pause"])
    elif action in ("next", "prev"):
        with open(CMD_PATH, "w") as f:
            f.write(action)
    elif action == "jump" and len(sys.argv) > 2:
        with open(CMD_PATH, "w") as f:
            f.write(f"jump:{sys.argv[2]}")
    elif action == "autoplay" and len(sys.argv) > 2:
        with open(CMD_PATH, "w") as f:
            f.write(f"autoplay:{sys.argv[2]}")
    elif action == "stop":
        stop_player()
    elif action == "vol" and len(sys.argv) > 2:
        send_ipc(["set_property", "volume", float(sys.argv[2])])
    elif action == "seek" and len(sys.argv) > 2:
        st = read_state()
        dur = float(st.get("duration") or 0)
        if dur > 0:
            target_sec = (float(sys.argv[2]) / 100.0) * dur
            send_ipc(["seek", target_sec, "absolute"])
    elif action == "open":
        st = read_state()
        url = st.get("url", "")
        pos_res = send_ipc(["get_property", "time-pos"]) or {}
        sec = int(pos_res.get("data") or st.get("pos") or 0)
        if url:
            subprocess.Popen(["xdg-open", f"{url}&t={sec}s"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    else:
        get_status()
