# Install and run

There are two ways to run the app:

- **[On Windows with conda, without Docker](#running-on-windows-with-conda-without-docker)**: scripts install the app
  and start it on your own computer. This is the simplest way if you have Anaconda or Miniconda but not Docker.
- **[With Docker](#running-with-docker)**: the production stack, on any platform with Docker.

## Running on Windows with conda, without Docker

The scripts in `scripts\windows` install the app into a conda environment and run it. They start the same processes as
the Docker stack:

- the web app, served by [waitress](https://docs.pylonsproject.org/projects/waitress/) (gunicorn does not run on
  Windows);
- the dispatcher and its background workers, which run the calculations;
- the maintenance scheduler, which backs up the database.

### What you need

- Windows 10 or 11.
- [Miniconda](https://www.anaconda.com/docs/getting-started/miniconda/install) or Anaconda, with a recent conda (update
  it with `conda update -n base conda` if creating the environment fails).
- A copy of this repository: clone it with git, or download it from GitHub (**Code** > **Download ZIP**) and extract it.
  Use a folder whose path has no special characters, such as `C:\NewSEGS\ca-wu-newsegs-model`.
- An internet connection for the installation, and for the app to fetch the weather data of new sites.

You don't need administrator rights.

### Install

Double-click `scripts\windows\install.bat`, or run it from a Command Prompt or Anaconda Prompt in the folder of the
repository:

```bat
scripts\windows\install.bat
```

It takes several minutes, mostly to create the conda environment. It:

1. finds conda, from the prompt it was run in or from the usual install folders;
2. creates the conda environment `ca-wu-newsegs-mod` from `conda-environment.yml` (the environment of the Docker
   image), without gunicorn, unless the environment exists;
3. installs the pip packages, the documentation tools and waitress (`requirements-pip.txt`, `requirements-docs.txt`
   and `requirements-windows.txt`);
4. builds the documentation that the app serves at `/documentation/`;
5. creates the settings file `.env` in the root of the repository, from `scripts\windows\newsegs.env.example`, unless
   `.env` exists.

To create the conda environment again, for example after an update that changes `conda-environment.yml`, run
`scripts\windows\install.bat -Recreate`.

### Configure

Settings are in `.env` in the root of the repository. Open it in a text editor, change what you need, and restart the
app. Each setting is described in the file; the defaults suit one person using the app on their own computer.

| Setting | Default | Purpose |
|---|---|---|
| `NEWSEGS_HOST` | `127.0.0.1` | Address the app listens on. `0.0.0.0` lets other computers open it (see [Access](#access)). |
| `NEWSEGS_PORT` | `8050` | Port of the app. |
| `NEWSEGS_OPEN_BROWSER` | `1` | Open the app in the browser once it has started; `0` not to. |
| `NEWSEGS_MAINTENANCE` | `1` | Back up the database daily, at 02:00 while the app runs; `0` not to. |
| `NEWSEGS_THREADS` | `8` | Number of requests the web server handles at once. |
| `NEWSEGS_ENV` | `production` | [Environment](#selecting-the-environment). Keep `production` unless developing the app. |
| `NEWSEGS_CONDA_ENV` | `ca-wu-newsegs-mod` | Name of the conda environment. |
| `NEWSEGS_CONDA_ROOT` | found automatically | Folder of the conda installation (the folder containing `condabin`), if the scripts don't find it. |
| `DYNACONF_DB_PATH` | `%LOCALAPPDATA%\NewSEGS\db\newsegs_db.db` | The database of projects and configurations. |
| `DYNACONF_RESULTS_STORE` | `%LOCALAPPDATA%\NewSEGS\results_store` | The results of calculations. |
| `DYNACONF_DB_BACKUP_PATH` | `%LOCALAPPDATA%\NewSEGS\db_backups` | Daily backups of the database. |
| `DYNACONF_ENV_CACHE_PATH` | `%LOCALAPPDATA%\NewSEGS\env_cache` | Downloaded weather data, kept so it isn't fetched again. |
| `DYNACONF_FRONTENDPORT`, `DYNACONF_BACKENDPORT` | `8555`, `8556` | Ports on this computer between the app and its workers. |

`%LOCALAPPDATA%` is normally `C:\Users\<you>\AppData\Local`. The default storage is the same as when the app runs
outside Docker in development, so the two share their projects. The backups are then on the same disk as the database;
to protect them from a disk failure, set `DYNACONF_DB_BACKUP_PATH` to another drive, such as a network drive.

Write paths with forward slashes (`C:/NewSEGS/db/newsegs_db.db`), or with backslashes and no quotes. A variable set in
the Windows environment takes precedence over `.env`. Any other setting of `src/settings.toml` can be set in `.env` as
`DYNACONF_<NAME>` (see [Storage locations](#storage-locations)).

### Launch

Double-click `scripts\windows\run.bat`, or run it from a Command Prompt:

```bat
scripts\windows\run.bat
```

It activates the conda environment, then starts the dispatcher, the maintenance scheduler and the web app. The first
start takes a minute or two, while the app loads its models. When the app is ready, the window shows

```text
The NewSEGS app is running at http://127.0.0.1:8050
```

and the app opens in your browser.

The window shows the log of all three processes. **Keep it open while you use the app.** To stop the app, press
**Ctrl+C** in the window (then answer `Y` if asked "Terminate batch job?"), or close the window. If one of the
processes stops by itself, the script stops the others, and the window shows why.

Only one copy of the app can run at a time. If a port is in use, the script says which: the app is probably running in
another window already.

### Access

Open <http://localhost:8050> in a browser on the same computer (or the port set in `NEWSEGS_PORT`). The documentation
is at <http://localhost:8050/documentation/>, and from the app's navigation bar.

To let other computers on the network use the app, set `NEWSEGS_HOST=0.0.0.0` in `.env` and restart it. They then open
`http://<computer name>:8050`; the window shows the address. Windows asks, the first time, whether to let Python
through the firewall: allow it on private networks. The app has no login, so anyone who can reach the computer can use
it and see every project; only do this on a network you trust.

### Update

To update to a later version, replace the repository with the later version (`git pull`, or download and extract it
again, keeping your `.env`), then run `scripts\windows\install.bat` again. If the release notes say that the conda
environment changed, run `scripts\windows\install.bat -Recreate`. Your projects and results are kept: they are stored
outside the repository.

### Troubleshooting

| Problem | What to do |
|---|---|
| `Conda was not found.` | Run the script from an Anaconda Prompt, or set `NEWSEGS_CONDA_ROOT` in `.env` to the conda installation folder. |
| Creating the conda environment fails | Update conda (`conda update -n base conda`), check the internet connection (and proxy settings, if any), and run `install.bat` again. |
| `Port 8050 ... is in use.` | Close the other NewSEGS window, or set another `NEWSEGS_PORT` in `.env`. |
| `The dispatcher did not start` | Check the log above it. A database path that can't be created or written is a common cause. |
| The documentation link shows "The documentation has not been built" | Run `install.bat` again, and check that its documentation step succeeds. |
| A script fails to run at all because of the PowerShell execution policy | Run it through the `.bat` file, not the `.ps1` file. If your organisation's policy still blocks it, ask your IT department. |

To report a problem, copy the text of the window into the report.

## Contributing

Pull requests go to the `development` branch, with a Conventional Commit title (`feat: ...`, `fix: ...`); releases are made by promoting `development` to `canary` (prereleases) and `canary` to `main` (releases). See `docs/development.md`.

## Supported platforms
This program has been tested on the following platforms:

- Python 3.13 running on Microsoft Windows 10
- Python 3.13 running on Ubuntu 2404 LTS

## Installing dependencies by hand

The [Windows scripts](#running-on-windows-with-conda-without-docker) do this for you. To set up the environment
yourself, for example to develop the app:

In order to run this model, it is recommended that you set up a virtual execution environment. Using conda or miniconda, it is recommended you do so from the relevant `conda-lock.yml` file using the command:

```
conda env create -f conda-lock.yml
```

There are a small number of `pip` dependencies that must be installed after creating this environment, listed in `requirements-pip.txt` and `requirements-docs.txt`

```
pip install -r requirements-pip.txt -r requirements-docs.txt
```

## Environment variables

It is suggested that the following variables are set in a .env file:

- PYTHONPATH = ./src
- PVLIB_USE_NUMBA = "1"

### Selecting the environment

A single variable, `NEWSEGS_ENV`, selects the environment: `development` (the default when unset), `testing` or `production`. (`spraketest`, a variant of `testing` that reproduces the original Sprake model, is also accepted.)

It selects the matching section of `src/settings.toml` (it is dynaconf's environment switcher, replacing `ENV_FOR_DYNACONF`), and it controls behaviour outside dynaconf: the Dash debug tools are only enabled in `development`. Code can query it through `config.environment` (e.g. `environment.is_production()`).

The tests select `testing` themselves (see `test/__init__.py`), whatever `NEWSEGS_ENV` is set to, unless it is `spraketest`.

### Storage locations

`DB_PATH`, `RESULTS_STORE` and `DB_BACKUP_PATH` can be set in `src/.secrets.toml`, in `src/settings.toml`, or with `DYNACONF_DB_PATH` etc. When they are not set, and the environment is not `production`, they default to a per-user data directory (see `src/config/default_paths.py`):

| Platform | Directory |
|---|---|
| Windows | `%LOCALAPPDATA%\NewSEGS` |
| macOS | `~/Library/Application Support/NewSEGS` |
| Linux | `$XDG_DATA_HOME/newsegs`, normally `~/.local/share/newsegs` |

holding `db/newsegs_db.db`, `results_store/` and `db_backups/`. These are adequate for local use, but the backups sit on the same disk as the database. In `production` there are no defaults, and the three must be configured (`docker-compose.yml` does so).

## Running with Docker

The production stack is the default `docker-compose.yml`:

```
docker compose up --build --detach
```

This runs the Dash app under gunicorn (configured in `gunicorn.conf.py`) with `NEWSEGS_ENV=production`, using the code baked into the image. The dozzle log viewer and the sqlite-web database browser are not started.

The image (`newsegs-app:latest`) is built once, by the `dash-app` service; the dispatcher and maintenance services run the same image. To start one of them on its own, build the image first with `docker compose build dash-app`.

For development, layer `docker-compose.dev.yml` on top. This sets `NEWSEGS_ENV=development`, mounts the working copy for live code changes, runs the Flask development server with debug tools, and adds dozzle (port 9090) and sqlite-web (port 9080):

```
docker compose -f docker-compose.yml -f docker-compose.dev.yml up --build
```

Setting `COMPOSE_FILE=docker-compose.yml:docker-compose.dev.yml` in your local `.env` makes plain `docker compose up` use the development stack.

To debug the Dash app, add `docker-compose.debug.yml` as well (the VS Code task "Start Dash app in Docker for debugging" does this), then attach with the "Attach to Dash app in Docker" launch configuration.