"""Run with kitty +runpy, like tests/kitty_dock_toggle.py."""
import importlib.util
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, call, patch

path = Path(__file__).resolve().parents[2] / 'kitty/herdr_navigate.py'
spec = importlib.util.spec_from_file_location('herdr_navigate', path)
assert spec is not None and spec.loader is not None
helper = importlib.util.module_from_spec(spec)
spec.loader.exec_module(helper)

EDGE = b'{"result":{"type":"pane_focus_direction","focus":{"changed":false,"reason":"no_neighbor"}}}'
MOVED = b'{"result":{"type":"pane_focus_direction","focus":{"changed":true}}}'


class HerdrNavigateTests(unittest.TestCase):
    def setUp(self):
        self.tab = Mock()
        self.env = {'XDG_CONFIG_HOME': '/test/config'}
        self.window = SimpleNamespace(user_vars={'nvim_dock': 'herdr-10'},
                                      tabref=lambda: self.tab, is_focused=True, last_focused_at=1,
                                      child=SimpleNamespace(argv=['/bin/herdr', '--session', 'nvim'], final_env=self.env))
        self.boss = SimpleNamespace(active_window=self.window, window_id_map={42: self.window})
        self.timers = []
        self.removed = Mock()
        self.spawn = Mock(side_effect=self.process)
        self.children = []
        self.now = 0
        self.override(helper, 'add_timer', lambda fn, interval, repeat: self.timers.append((fn, interval, repeat)))
        self.override(helper, 'remove_timer', self.removed)
        self.override(helper, 'monotonic', lambda: self.now)
        self.override(helper.subprocess, 'Popen', self.spawn)

    def override(self, obj, name, value):
        p = patch.object(obj, name, value)
        p.start()
        self.addCleanup(p.stop)

    def process(self, command, **opts):
        output = opts['stdout']
        self.addCleanup(output.close)
        proc = SimpleNamespace(output=output, poll=Mock(return_value=None), kill=Mock())
        self.children.append(proc)
        return proc

    def move(self, direction='down'):
        helper.handle_result(['herdr_navigate.py', direction], None, 42, self.boss)

    def complete(self, reply=EDGE, status=0):
        child = self.children.pop(0)
        timer, interval, repeat = self.timers.pop(0)
        self.assertEqual((interval, repeat), (0.01, True))
        timer(123)  # Child still in flight; do not wait for it.
        self.assertTrue(self.window._herdr_move_pending)
        child.output.write(reply)
        child.poll.return_value = status
        timer(123)
        self.assertTrue(child.output.closed)

    def test_edge_moves_kitty_and_discards_queued_move(self):
        self.move()
        self.move('left')
        self.complete()
        self.spawn.assert_called_once()
        self.assertEqual(self.spawn.call_args.args[0], ['/bin/herdr', '--session', 'nvim', 'pane', 'focus', '--direction', 'down'])
        self.assertEqual(self.spawn.call_args.kwargs['env'], self.env)
        self.removed.assert_called_once_with(123)
        self.assertFalse(self.window._herdr_move_pending)
        self.tab.neighboring_window.assert_called_once_with('bottom')

    def test_internal_move_runs_only_latest_queued_direction(self):
        self.move('right')
        self.move('down')
        self.move('up')
        self.complete(MOVED)
        self.assertEqual(self.spawn.call_count, 2)
        self.assertEqual(self.spawn.call_args.args[0][-1], 'up')
        self.tab.neighboring_window.assert_not_called()
        self.complete()
        self.tab.neighboring_window.assert_called_once_with('top')
        self.assertEqual(self.removed.call_args_list, [call(123), call(123)])

    def test_failed_process_does_not_move_kitty_or_replay(self):
        self.move()
        self.move('right')
        self.complete(EDGE, status=1)
        self.tab.neighboring_window.assert_not_called()
        self.spawn.assert_called_once()

    def test_timeout_kills_child_once_and_disregards_reply(self):
        self.move()
        self.now = helper.TIMEOUT
        timer = self.timers[0][0]
        timer(123)
        timer(123)
        self.children[0].kill.assert_called_once()
        self.complete()
        self.tab.neighboring_window.assert_not_called()
        self.assertFalse(self.window._herdr_move_pending)

    def test_focus_changed_and_returned_before_result(self):
        self.move('up')
        self.window.last_focused_at += 1
        self.complete()
        self.tab.neighboring_window.assert_not_called()

    def test_dock_closed_before_result(self):
        self.move()
        self.boss.active_window = None
        self.complete()
        self.tab.neighboring_window.assert_not_called()

    def test_non_dock_invalid_direction_and_unexpected_command(self):
        self.move('bottom')
        self.window.user_vars['nvim_dock'] = 'pi-10'
        self.move()
        self.window.user_vars['nvim_dock'] = 'herdr-10'
        self.window.child.argv[0] = '/bin/unexpected'
        self.move()
        self.spawn.assert_not_called()

    def test_reply_validation(self):
        cases = [(EDGE, 'edge'), (MOVED, 'moved'), (b'not JSON', None), (b'[]', None),
                 (b'[' * 5000 + b']' * 5000, None), (EDGE.replace(b'no_neighbor', b'unknown'), None),
                 (EDGE.replace(b'pane_focus_direction', b'unexpected'), None)]
        for output, expected in cases:
            with self.subTest(output=output[:100]):
                self.assertEqual(helper.focus_outcome(output), expected)


if __name__ == '__main__':
    unittest.main()
