"""Select a local logind desktop without replacing the calling shell's identity."""

import argparse
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path


DESKTOP_VARS = (
    "XDG_CURRENT_DESKTOP", "XDG_SESSION_DESKTOP", "DESKTOP_SESSION",
    "WAYLAND_DISPLAY", "DISPLAY", "XAUTHORITY", "NIRI_SOCKET",
    "SWAYSOCK", "HYPRLAND_INSTANCE_SIGNATURE",
)
Session = dict[str, str]


def sessions(systemd: Path) -> tuple[Path, list[Session]]:
    def properties(verb, ids, names):
        output = subprocess.check_output(
            [systemd / "loginctl", verb, *ids, *(f"--property={n}" for n in names)],
            text=True, timeout=5,
        )
        return [dict(line.split("=", 1) for line in block.splitlines())
                for block in output.strip().split("\n\n") if block]

    uid = str(os.getuid())
    user, = properties("show-user", [uid], ["RuntimePath", "Sessions"])
    ids = user.get("Sessions", "").split()
    if not ids or not user.get("RuntimePath"):
        raise RuntimeError("当前用户没有本地图形会话")
    records = properties("show-session", ids, [
        "Id", "User", "Remote", "Class", "State", "Type", "Display", "Desktop",
        "Seat", "TTY", "VTNr", "Scope",
    ])
    local = []
    for row in records:
        if (row["User"] != uid or row["Remote"] != "no" or row["Class"] not in ("user", "user-early", "user-light")
                or row["State"] not in ("active", "online") or row["Type"] not in ("wayland", "x11")):
            continue
        if not row.get("TTY") and row.get("VTNr", "0") != "0":
            row["TTY"] = "tty" + row["VTNr"]
        local.append(row)
    if not local:
        raise RuntimeError("当前用户没有本地图形会话")
    local.sort(key=lambda s: (s["State"] != "active", s["Seat"], int(s["VTNr"]), s["Id"]))
    return Path(user["RuntimePath"]), local


def describe(row: Session) -> str:
    state = "当前活跃" if row["State"] == "active" else "已登录"
    return (f"{row['Id']:<4}  {row['Seat'] or '—':<7}  {row['TTY'] or '—':<6}  "
            f"{row['Desktop'] or '—'}  ·  {row['Type']}  ·  {state}")


def choose_session(rows: list[Session], fzf: str) -> Session:
    if not (sys.stdin.isatty() and sys.stderr.isatty()) or os.getenv("TERM") == "dumb":
        raise RuntimeError("请选择会话。用 --list 查看，再指定 --seat、--tty 或 --session")
    tips = "↑↓ 选择  Enter 确认  Esc 取消"
    if shutil.get_terminal_size().columns >= 65:
        tips = "↑↓ 选择    输入筛选    Enter 确认    Esc 取消"
    result = subprocess.run(
        [fzf, "--height=~12", "--layout=reverse", "--cycle", "--no-multi",
         "--info=hidden", "--no-separator", "--no-scrollbar", "--no-hscroll", "--gutter= ",
         "--header-first", f"--header=  {tips}", "--prompt=? 选择桌面会话  ",
         "--pointer=>", "--accept-nth=1", "--color=bw" if "NO_COLOR" in os.environ else
         "--color=prompt:2:bold,pointer:6:bold,fg+:6:bold,bg+:-1,hl:6,hl+:6:underline,header:8"],
        input="\n".join(map(describe, rows)), text=True, stdout=subprocess.PIPE,
        env={k: v for k, v in os.environ.items() if not k.startswith("FZF_")},
    )
    if result.returncode in (1, 130):
        raise KeyboardInterrupt
    if result.returncode:
        raise RuntimeError("无法打开桌面选择器")
    return next(row for row in rows if row["Id"] == result.stdout.strip())


def filter_sessions(rows: list[Session], seat, tty, session) -> list[Session]:
    if tty is not None:
        tty = tty.removeprefix("/dev/")
        if tty.isdecimal():
            tty = "tty" + tty
    matches = [row for row in rows if (seat is None or row["Seat"] == seat)
               and (tty is None or row["TTY"] == tty) and (session is None or row["Id"] == session)]
    if not matches:
        raise RuntimeError("没有匹配的本地图形会话，请用 desktop-env --list 查看")
    return matches


def session_sources(login: Session, runtime: Path, systemd: Path, single: bool):
    # The manager is shared by all logins. Prefer a live session process with
    # an explicit matching ID, including when systemd --user is unresponsive.
    uid = os.getuid()
    root = Path(f"/sys/fs/cgroup/user.slice/user-{uid}.slice")
    services = root / f"user@{uid}.service/session.slice"
    groups = [root / login["Scope"], services / "xdg-desktop-portal.service"]
    groups.extend(services.glob("*.service"))
    for group in dict.fromkeys(groups):
        try:
            pids = (group / "cgroup.procs").read_text().split()
        except (FileNotFoundError, PermissionError):
            continue
        for pid in pids:
            proc = Path("/proc") / pid
            try:
                if proc.stat().st_uid != uid:
                    continue
                data = (proc / "environ").read_bytes().split(b"\0")
            except (FileNotFoundError, PermissionError, ProcessLookupError):
                continue
            if b"XDG_SESSION_ID=" + login["Id"].encode() not in data:
                continue
            yield {os.fsdecode(k): os.fsdecode(v) for item in data
                   for k, _, v in [item.partition(b"=")] if os.fsdecode(k) in DESKTOP_VARS and v}

    manager = json.loads(subprocess.check_output(
        [systemd / "systemctl", "--user", "--output=json", "show-environment"],
        env={"XDG_RUNTIME_DIR": str(runtime), "DBUS_SESSION_BUS_ADDRESS": f"unix:path={runtime}/bus"},
        timeout=3,
    ))
    if manager.get("XDG_SESSION_ID", login["Id"] if single else None) == login["Id"]:
        yield {name: manager[name] for name in DESKTOP_VARS if manager.get(name)}


def desktop_environment(login: Session, runtime: Path, systemd: Path, single: bool) -> dict[str, str]:
    kind = login["Type"]
    for env in session_sources(login, runtime, systemd, single):
        if kind == "wayland":
            if not (runtime / env.get("WAYLAND_DISPLAY", "")).is_socket():
                continue
            for name in ("NIRI_SOCKET", "SWAYSOCK"):
                if name in env and not Path(env[name]).is_socket():
                    del env[name]
        else:
            for name in ("WAYLAND_DISPLAY", "NIRI_SOCKET", "SWAYSOCK", "HYPRLAND_INSTANCE_SIGNATURE"):
                env.pop(name, None)
            if login.get("Display") and env.get("DISPLAY") != login["Display"]:
                continue

        display = re.fullmatch(r"(?:unix)?:([0-9]+)(?:\.[0-9]+)?", env.get("DISPLAY", ""))
        if not display or not Path(f"/tmp/.X11-unix/X{display[1]}").is_socket():
            if kind == "x11":
                continue
            env.pop("DISPLAY", None)
            env.pop("XAUTHORITY", None)
        env.update(XDG_RUNTIME_DIR=str(runtime), DBUS_SESSION_BUS_ADDRESS=f"unix:path={runtime}/bus",
                   XDG_SESSION_TYPE=kind)
        return env
    raise RuntimeError(f"未找到属于会话 {login['Id']} 的可用桌面环境")


def main() -> int:
    systemd, fzf = Path(sys.argv[1]), sys.argv[2]
    parser = argparse.ArgumentParser(prog="desktop-env", allow_abbrev=False,
        description="导入本地图形会话到 Bash/Zsh，或在该会话环境中运行命令。")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--list", action="store_true", help="列出本地图形会话")
    mode.add_argument("--print", action="store_true", help="输出 Shell 变量，不导入当前终端")
    parser.add_argument("--seat", metavar="SEAT", help="指定座席，例如 seat0")
    parser.add_argument("--tty", metavar="TTY", help="指定终端，例如 tty1 或 /dev/tty1")
    parser.add_argument("--session", metavar="ID", help="指定 logind 会话 ID")
    parser.add_argument("--select", action="store_true", help="仅有一个会话时也显示选择器")
    parser.add_argument("command", nargs=argparse.REMAINDER, help="要运行的命令及参数")
    args = parser.parse_args(sys.argv[3:])
    if args.command and (args.print or args.list):
        parser.error("--print 和 --list 不能与命令同时使用")
    if args.command[:1] == ["--"]:
        args.command.pop(0)
        if not args.command:
            parser.error("-- 后需要指定命令")

    runtime, sessions_all = sessions(systemd)
    rows = filter_sessions(sessions_all, args.seat, args.tty, args.session)
    if args.list:
        print("ID    SEAT     TTY     桌面 · 类型 · 状态")
        print(*map(describe, rows), sep="\n")
        return 0
    login = choose_session(rows, fzf) if args.select or len(rows) > 1 else rows[0]
    env = desktop_environment(login, runtime, systemd, len(sessions_all) == 1)

    # WAYLAND_SOCKET names an inherited file descriptor, never a reusable address.
    unset = [key for key in (*DESKTOP_VARS, "WAYLAND_SOCKET") if key in os.environ and key not in env]
    if not args.command:
        if not args.print and sys.stderr.isatty():
            tick = "✓" if "NO_COLOR" in os.environ or os.getenv("TERM") == "dumb" else "\033[1;32m✓\033[0m"
            print(f"{tick} 已选择桌面会话  {describe(login)}", file=sys.stderr)
        for key in unset:
            print(f"unset {key}")
        for key, value in env.items():
            print(f"export {key}={shlex.quote(value)}")
        return 0

    for key in unset:
        del os.environ[key]
    os.environ.update(env)
    try:
        os.execvp(args.command[0], args.command)
    except OSError as error:
        print(f"desktop-env: {error}", file=sys.stderr)
        return 127 if isinstance(error, FileNotFoundError) else 126


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
    except subprocess.TimeoutExpired:
        sys.exit("desktop-env: 会话管理器响应超时")
    except RuntimeError as error:
        sys.exit(f"desktop-env: {error}")
