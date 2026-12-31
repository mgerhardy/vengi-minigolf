# Clover Green

[Play in the browser](https://vengi-voxel.de/minigolf/play/)

Use `make deploy-web` to publish the complete browser site under a dedicated
`DEPLOY_DIR`. Keep the Discord Activity in its own directory.

Clone with `--recurse-submodules` or run `git submodule update --init --recursive`.
Run `make run` to build the pinned vengi player and start a game.
`make` alone builds `build/clover-green.vengi`. It uses `vengi-voxconvert` on
your PATH when available, otherwise it builds the converter from the submodule.

Choose **Quick round**, select the holes and drag back to shoot. Press
**1**, **2** or **3** to switch clubs. Use **WASD** to move the camera.
Press **Esc** during a round to change shadows, quality or voxel ray casting.
**Auto** adapts quality to the frame rate. **High**, **Medium** and **Low** keep it fixed.

The game follows the player language (English or German). Run `make check-po`
to check menu labels, course hints and power-up descriptions. The original
course names still identify local records and leaderboards.

## How it works

`clover-green.lua` builds the course models from `courses.lua`, `scenery.lua`
and `windmill.lua`. It embeds the course catalog, `putt.lua`, `hazards.lua`,
`powerups.lua` and the sounds in the scene. The player needs only the resulting
`.vengi` file.

`make web` builds the browser player and starts the [local relay](http://127.0.0.1:8080/vengi-scenegame.html).
It requires Python 3.10+ and `websockets` 13+. Choose **Multiplayer**, then
**Host** and **Copy room link** to invite guests.

`make deploy` uploads the scene to an existing player site over SFTP.
Set `DEPLOY_HOST` and `DEPLOY_DIR` in a local `config.mk`.
