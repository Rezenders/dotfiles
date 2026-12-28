"""Move within the active Herdr dock, or fall back to Kitty at a pane edge."""
import os
import re
import subprocess
from json import loads
from tempfile import TemporaryFile
from time import monotonic

# These modules are supplied by Kitty's embedded Python, not system Python.
from kittens.tui.handler import result_handler  # pyright: ignore[reportMissingImports]
from kitty.fast_data_types import add_timer, remove_timer  # pyright: ignore[reportMissingImports]

KITTY_DIRECTION = {'left': 'left', 'down': 'bottom', 'up': 'top', 'right': 'right'}
TIMEOUT = 0.3
MAX_REPLY = 256 * 1024


def main(args):
    pass


def focus_outcome(stdout):
    try:
        reply = loads(stdout)
    except (ValueError, RecursionError):
        return None
    body = reply.get('result') if isinstance(reply, dict) else None
    if not isinstance(body, dict) or body.get('type') != 'pane_focus_direction':
        return None
    focus = body.get('focus')
    if isinstance(focus, dict):
        if focus.get('changed') is True:
            return 'moved'
        if focus.get('changed') is False and focus.get('reason') == 'no_neighbor':
            return 'edge'
    return None


@result_handler(no_ui=True)
def handle_result(args, answer, target_window_id, boss):
    if len(args) != 2 or args[1] not in KITTY_DIRECTION:
        return
    window = boss.window_id_map.get(target_window_id)
    if window is None or boss.active_window is not window or not window.is_focused:
        return
    if not re.fullmatch(r'herdr-[0-9]+', window.user_vars.get('nvim_dock', '')):
        return
    if getattr(window, '_herdr_move_pending', False):
        # Keep at most one follow-up keypress; never build a key-repeat backlog.
        window._herdr_move_next = args[1]
        return
    tab = window.tabref()
    if tab is None:
        return

    # Read the original launch, not a command or session name from the terminal's user vars.
    argv = window.child.argv
    if (len(argv) != 3 or argv[1] != '--session' or not os.path.isabs(argv[0])
            or os.path.basename(argv[0]) != 'herdr' or not re.fullmatch(r'[a-zA-Z0-9_-]+', argv[2])):
        return
    direction = args[1]
    command = [*argv, 'pane', 'focus', '--direction', direction]
    focused_at = window.last_focused_at

    # Poll the child from Kitty's event loop without waiting for it. A temporary file
    # avoids filling a pipe if the CLI returns a large pane layout.
    try:
        output = TemporaryFile()
    except OSError:
        return
    try:
        process = subprocess.Popen(command, env=window.child.final_env, stdin=subprocess.DEVNULL,
                                   stdout=output, stderr=subprocess.DEVNULL)
    except OSError:
        output.close()
        return
    deadline = monotonic() + TIMEOUT
    timed_out = False
    window._herdr_move_pending = True
    window._herdr_move_next = None

    def finish(timer_id):
        nonlocal timed_out
        status = process.poll()
        if status is None:
            if not timed_out and monotonic() >= deadline:
                timed_out = True
                process.kill()
            return
        remove_timer(timer_id)
        window._herdr_move_pending = False
        queued, window._herdr_move_next = window._herdr_move_next, None
        with output:
            # A keypress must not move some other window after a delayed response.
            if (timed_out or status != 0 or boss.active_window is not window or not window.is_focused
                    or window.tabref() is not tab or window.last_focused_at != focused_at):
                return
            output.seek(0)
            reply = output.read(MAX_REPLY + 1)
        outcome = focus_outcome(reply) if len(reply) <= MAX_REPLY else None
        if outcome == 'edge':
            tab.neighboring_window(KITTY_DIRECTION[direction])
        elif outcome == 'moved' and queued is not None:
            handle_result([args[0], queued], None, target_window_id, boss)

    add_timer(finish, 0.01, True)
