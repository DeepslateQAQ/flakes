import json
import select
import signal
import subprocess
import sys
from contextlib import ExitStack


def diagnostic(line: bytes) -> bytes | None:
    if not line.startswith(b"@nix "):
        return line
    try:
        event = json.loads(line[5:])
    except ValueError:
        return line
    if not isinstance(event, dict) or "action" not in event:
        return line
    if event["action"] == "msg":
        # msg 包含完整的错误上下文和源码位置，raw_msg 只有摘要。
        text = event["msg"]
        if event["level"] in (0, 1) or text.startswith("trace:"):
            return (text if text.endswith("\n") else text + "\n").encode()
    return None


def main() -> None:
    # 只等管道挂断。快速求值即使还有未读消息，也无需切屏。
    eof = select.poll()
    eof.register(sys.stdin, 0)
    diagnostics = []
    try:
        with ExitStack() as view:
            nom_stdin = None
            if not eof.poll(80):
                view.callback(print, "\033[?2026l\033[0m\033[?1049l\033[?25h", end="", flush=True)
                project = ''.join(c for c in sys.argv[2] if c.isprintable())
                print(f"\033[?1049h\033[H\033[33m⏵ devShell  \033[1;36m{project}\033[0m", flush=True)
                try:
                    nom_stdin = view.enter_context(
                        subprocess.Popen([sys.argv[1], "--json"], stdin=subprocess.PIPE, bufsize=0)
                    ).stdin
                except OSError as error:
                    view.close()
                    print(f"无法启动 nom：{error}", file=sys.stderr)

            for line in sys.stdin.buffer:
                message = diagnostic(line)
                if message is not None:
                    diagnostics.append(message)
                if nom_stdin is not None:
                    try:
                        nom_stdin.write(line)
                    except BrokenPipeError:
                        # nom 提前退出时仍需读完 Nix 的诊断。
                        view.close()
                        nom_stdin = None
    finally:
        sys.stdout.buffer.writelines(diagnostics)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    signal.signal(signal.SIGHUP, signal.default_int_handler)
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(130)
