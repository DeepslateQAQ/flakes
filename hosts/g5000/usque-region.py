"""Control the isolated usque-app engine over its per-user protobuf socket."""

import argparse
import os
import shutil
import socket
import struct
import subprocess
import sys
import time
import uuid
from pathlib import Path

from babel import Locale
from wcwidth import wcswidth

from usque.v1 import control_pb2 as api

SOCKET = Path(os.environ["XDG_RUNTIME_DIR"]) / "usque-mihomo/control.sock"
LISTENER = "127.0.0.1:1081"
# EndpointPresetRegion in usque-app also offers these helpers on IPv6 links.
IPV6_PRESETS = {"US", "DE", "FI", "NL", "GB", "MY"}
COLOR = sys.stdout.isatty() and "NO_COLOR" not in os.environ and os.getenv("TERM") != "dumb"
ZH = Locale.parse("zh_Hans").territories
EN = Locale.parse("en").territories


def style(text, attrs):
    return f"\033[{attrs}m{text}\033[0m" if COLOR else text


def region_name(code):
    return f"{ZH.get(code, code)} ({code})" if code else "自动分配"


def readable_bytes(size):
    for unit in ("B", "KiB", "MiB", "GiB", "TiB"):
        if size < 1024 or unit == "TiB":
            return f"{size:.0f} B" if unit == "B" else f"{size:.1f} {unit}"
        size /= 1024


def request(method, **fields):
    message = api.ControlRequest(request_id=str(uuid.uuid4()), **{method: fields})
    data = message.SerializeToString()
    with socket.socket(socket.AF_UNIX) as sock:
        sock.settimeout(30)
        sock.connect(str(SOCKET))
        sock.sendall(struct.pack("!I", len(data)) + data)
        with sock.makefile("rb") as stream:
            length, = struct.unpack("!I", stream.read(4))
            if length > 4 * 1024 * 1024:
                raise RuntimeError("引擎响应超出协议限制")
            response = api.ControlResponse.FromString(stream.read(length))
    if response.request_id != message.request_id:
        raise RuntimeError("引擎响应与请求不匹配")
    if response.HasField("error"):
        raise RuntimeError(f"{response.error.code} {response.error.message}")
    return getattr(response, response.WhichOneof("payload"))


def directory(refresh=False):
    if refresh:
        request("refresh_vpn_gate")
        deadline = time.monotonic() + 90
        while True:
            stage = request("list_vpn_gate", status_only=True).refresh_stage
            if stage == "complete":
                break
            if stage in {"failed", "cancelled"} or time.monotonic() >= deadline:
                raise RuntimeError(f"VPN Gate 更新未完成（{stage}），可用 list 查看已有目录")
            time.sleep(0.5)
    # Country counts cover the whole pool, independent of the server page size.
    return request("list_vpn_gate", limit=1)


def countries(pool):
    return {item.country_code: item for item in pool.countries if item.verified_count}


def choose_region(available, current):
    if not (sys.stdin.isatty() and sys.stdout.isatty()):
        raise RuntimeError("交互选区需要终端，请使用 usque-region switch JP 指定地区")
    narrow = shutil.get_terminal_size().columns < 65
    width = 15 if narrow else 34
    tips = "↑↓ 选择  Enter 确认  Esc 取消" if narrow else "↑↓ 选择    输入筛选    Enter 确认    Esc 取消"

    def row(code):
        if not code:
            return "auto  自动分配  ·  直接连接 WARP"
        title = ZH.get(code, code)
        if not narrow:
            title += f"  {EN.get(code, '')}"
        info = f"VPN Gate {available[code]}" if available[code] else "IPv6 预设"
        return f"{code}    {title}{' ' * max(2, width - wcswidth(title))}{info}"

    ordered = sorted(available, key=lambda code: (-available[code], code))
    ordered.insert(0, "")
    if current in ordered:
        ordered.remove(current)
        ordered.insert(0, current)
    rows = [row(code) + ("  ✓ 当前" if code == current else "") for code in ordered]
    options = [
        "fzf", "--height=~12", "--layout=reverse", "--cycle", "--no-multi",
        "--info=hidden", "--no-separator", "--no-scrollbar", "--no-hscroll", "--gutter= ",
        "--header-first", f"--header=  {tips}",
        "--prompt=? 选择 WARP 出口地区  ", "--pointer=>", "--accept-nth=1",
        "--color=prompt:2:bold,pointer:6:bold,fg+:6:bold,bg+:-1,hl:6,hl+:6:underline,header:8"
        if COLOR else "--color=bw",
    ]
    # Keep personal fzf bindings from changing the returned selection or running actions.
    env = {key: val for key, val in os.environ.items() if not key.startswith("FZF_")}
    result = subprocess.run(options, input="\n".join(rows), text=True, stdout=subprocess.PIPE, env=env)
    if result.returncode in (1, 130):
        return None
    if result.returncode:
        raise RuntimeError("无法打开地区选择器")
    return result.stdout.strip()


def show_pool(pool):
    print("VPN Gate · 过去 24 小时通过隧道验证的公网节点")
    for code, item in sorted(countries(pool).items()):
        print(f"{code}  {item.verified_count:4}  {item.country_name}")
    if pool.region_ipv6_available:
        print("另有内置 IPv6 预设", *sorted(IPV6_PRESETS))
    if not pool.cached and not pool.countries:
        print("尚未下载目录，请运行 usque-region refresh")


def profile():
    profiles = request("list_profiles")
    if not any(
        identity.profile_id == profiles.active_profile_id
        and identity.state == api.PROFILE_IDENTITY_STATE_READY
        for identity in profiles.identity_statuses
    ):
        raise RuntimeError("WARP 凭据不可用，请检查登录密钥环")
    return profiles.active_profile_id, profiles.shared_network_profile


def configure(account, config, country):
    # Keep Mihomo as the only system TUN. A regional exit is not a chain proxy.
    values = api.Profile()
    values.CopyFrom(config)
    values.mode = api.OPERATING_MODE_SOCKS5
    values.frontends.CopyFrom(api.FrontendSettings(socks5=True))
    values.proxy.socks5_listeners[:] = [LISTENER]
    values.proxy.system_proxy = False
    values.allow_lan = False
    values.kill_switch = False
    values.transport = api.TRANSPORT_POLICY_HTTP3
    values.ip_policy = api.IP_POLICY_IPV4_ONLY
    values.endpoint.selection = api.ENDPOINT_SELECTION_CUSTOM
    values.endpoint.ipv4 = "162.159.198.2"  # excluded by /etc/mihomo/config.yaml
    if country:
        values.exit_region.CopyFrom(api.ExitRegionSettings(enabled=True, country=country))
    else:
        # A present ExitRegionSettings always requires a country or an explicit helper.
        values.ClearField("exit_region")
    if values == config:
        return
    result = request(
        "save_network_settings",
        operation_id=str(uuid.uuid4()), account_id=account, values=values,
        changed_fields=[
            "frontends.tunnel", "frontends.socks5", "frontends.http", "proxy.socks5_listeners",
            "proxy.system_proxy", "allow_lan", "kill_switch", "transport", "ip_policy",
            "endpoint.selection", "endpoint.ipv4", "exit_region",
        ],
    )
    if not result.persisted:
        raise RuntimeError(result.error_code or "无法保存出口设置")


def show_status(status, target=None):
    phase = api.ConnectionPhase.Name(status.phase).removeprefix("CONNECTION_PHASE_")
    label = {
        "CONNECTED": "已连接", "DISCONNECTED": "未连接", "PREPARING": "准备中",
        "CONNECTING_HTTP3": "正在连接", "CONNECTING_HTTP2": "正在连接",
        "RECONNECTING": "正在重连", "DISCONNECTING": "正在断开",
        "DEGRADED": "连接不稳定", "ERROR": "连接失败",
    }.get(phase, phase)
    connected = phase == "CONNECTED"
    color = "32" if connected else "31" if phase == "ERROR" else "33"
    profiles = request("list_profiles")
    if target is None:
        target = profiles.shared_network_profile.exit_region.country
    plan = next((i.account_type for i in profiles.identity_statuses
                 if i.profile_id == profiles.active_profile_id and i.account_type), "")
    title = "Usque" + (f"  ·  {plan}" if plan else "")
    print(style("● " + label, color + ";1"), style(title, "1"), sep="  ")

    def field(name, value):
        print(f"  {style(name, '2')}  {value}")

    region = status.region
    actual = region.verified_country or status.exit.ipv4_location.country_code
    if connected and actual:
        field("实际出口", style(region_name(actual), "1;36"))
    if not connected or not target or actual != target:
        field("目标地区", region_name(target))
    if region.searching:
        field("引导进度", f"{region.attempts}/{region.max_attempts}")
    elif region.source and connected:
        source = {"vpngate": "VPN Gate", "ipv6": "IPv6 预设"}.get(region.source, region.source)
        field("引导来源", f"{source}  ·  已切回直连")
    if connected:
        transport = {"h3": "HTTP/3", "h2": "HTTP/2"}.get(status.transport, status.transport)
        family = {"ipv4": "IPv4", "ipv6": "IPv6"}.get(status.address_family, status.address_family)
        field("隧道协议", f"MASQUE  ·  {transport}  ·  {family}")
        stats = status.statistics
        hours, rest = divmod(stats.connected_seconds, 3600)
        field("连接时长", f"{hours:02}:{rest // 60:02}:{rest % 60:02}")
        field("会话流量", f"↓ {readable_bytes(stats.bytes_received)}    ↑ {readable_bytes(stats.bytes_sent)}")
    if status.active_listeners:
        field("本地代理", "SOCKS5  " + ", ".join(status.active_listeners))
    if status.error.code:
        print(style(status.error.code, "31"), status.error.message, file=sys.stderr)


def connect(account, country, wait):
    status = request("connect", profile_id=account, continuous=True, background=True)
    if not wait:
        return
    deadline = time.monotonic() + 130
    previous = ""
    interactive = sys.stderr.isatty() and os.getenv("TERM") != "dumb"
    while True:
        connected = status.phase == api.CONNECTION_PHASE_CONNECTED and LISTENER in status.active_listeners
        verified = connected and (not country or status.region.verified_country == country)
        if verified or status.phase == api.CONNECTION_PHASE_ERROR or time.monotonic() >= deadline:
            if interactive and previous:
                print("\r\033[K", end="", file=sys.stderr)
            show_status(status, country)
            if verified:
                return
            raise RuntimeError("尚未确认目标出口，使用 usque-region status 查看连接进度")
        stage = f"正在连接 {region_name(country)}"
        if status.region.searching:
            stage += f"  ·  引导 {status.region.attempts}/{status.region.max_attempts}"
        elif connected:
            stage = f"正在核验出口 {region_name(country)}"
        if stage != previous:
            if interactive:
                print(f"\r\033[K  {stage}", end="", file=sys.stderr, flush=True)
            else:
                print(stage, file=sys.stderr)
            previous = stage
        time.sleep(0.5)
        status = request("get_status")


def main():
    parser = argparse.ArgumentParser(prog="usque-region", description="选择 Usque 的 WARP 出口地区")
    parser.add_argument("action", nargs="?", default="status", help="status、switch、list、refresh 或 auto")
    parser.add_argument("country", nargs="?", metavar="CC", help="switch 后指定国家代码或 auto，省略则交互选择")
    parser.add_argument("--start", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args()
    action = args.action.lower()
    if args.country is not None and action != "switch":
        parser.error("指定地区请使用 usque-region switch JP")
    if args.start:
        deadline = time.monotonic() + 8
        while not SOCKET.exists() and time.monotonic() < deadline:
            time.sleep(0.1)
        account, config = profile()
        configure(account, config, config.exit_region.country)
        connect(account, config.exit_region.country, wait=False)
    elif action in {"list", "refresh"}:
        show_pool(directory(refresh=action == "refresh"))
    elif action == "status":
        show_status(request("get_status"))
    else:
        selection = args.country if action == "switch" else action
        account, config = profile()
        current = config.exit_region.country
        if selection is None or selection.lower() != "auto":
            pool = directory()
            available = {code: item.verified_count for code, item in countries(pool).items()}
            if pool.region_ipv6_available:
                for code in IPV6_PRESETS:
                    available.setdefault(code, 0)
            if selection is None:
                selection = choose_region(available, current)
                if selection is None:
                    return
            if selection.lower() != "auto" and selection.upper() not in available:
                parser.error("当前没有该地区的可用节点，请运行 usque-region refresh 查看最新列表")
        country = "" if selection.lower() == "auto" else selection.upper()
        status = request("get_status")
        if (country == current and status.phase == api.CONNECTION_PHASE_CONNECTED
                and (not country or status.region.verified_country == country)):
            show_status(status, current)
            return
        configure(account, config, country)
        request("disconnect")
        connect(account, country, wait=True)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(130)
    except (OSError, RuntimeError, struct.error) as error:
        sys.exit(f"usque-region: {error}")
