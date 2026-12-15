# Lamplighter

Night creeps into the city through its gates. Run the streets and light lamps so villagers can walk home.
Design and code: Claude. Playtesting: the user. Godot 4.7.

Play: open `project.godot` in Godot 4.7 and press F5. WASD or arrows to run, Space to light a lamp.

Tests:
- `tests/balance_test.gd` plays every night with no player and with a greedy bot (`godot --headless --path . -s tests/balance_test.gd`).
- `tests/screenshot.gd` renders the title and a night in progress to /tmp (needs a display; use `xvfb-run` on Linux).
