# Skywire ranks verifier

Runs are posted by the game to an ntfy.sh inbox. Every 10 minutes the
`Verify ranks` workflow pulls new runs, replays each one's recorded inputs
through the game's own simulation (`run.gd`) in headless Godot 4.4.1, and
publishes only the replayed scores to the `data` branch
(`boards/<board>.json`, `ghosts/<board>_<player>.json`).

`run.gd`, `pilot.gd` and `progress.gd` are copies from the game project and
must be updated together with every game deploy.
