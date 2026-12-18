# Windows installer

The Windows build keeps the logs in SQLite files or on an existing MySQL/MariaDB
server (the first start asks which); it never starts a database server itself.
It is installed with Inno Setup.

The installer accepts 64-bit Windows 7 SP1 and newer. Only Windows 10 and 11 are
tested; older versions need the update KB2999226 (Universal C Runtime) for
OpenSSL and the MariaDB client, and the installer says so when it is missing.

1. Build `cqrlog.exe` for x86_64-win64, natively or cross
   (`lazbuild --os=win64 --cpu=x86_64 --ws=win32 src/cqrlog.lpi`; a cross build
   needs the whole repository, not just `src/`, because the project embeds
   `../images/world_borders.png`).
2. Lay out the installation:

   ```
   tools/windows/stage.sh src/cqrlog.exe build/win-stage
   ```

   This downloads `sqlite3.dll`, OpenSSL 3.5 LTS (the FireDaemon build), the
   MariaDB client (from the MariaDB Server zip) and the Hamlib Windows binaries
   (checked against the SHA-256 sums in the script) and adds the data files that `make install`
   puts into `share/cqrlog` on Linux.
3. Compile the installer on Windows with Inno Setup 6:

   ```
   ISCC.exe /DStageDir=%CD%\build\win-stage /DOutputDir=%CD%\build tools\windows\cqrlog.iss
   ```

   Inno Setup reads relative paths from the script's folder, hence `%CD%`.
   The result is `cqrlog-<version>-win64-setup.exe`.

GitHub Actions does all three in `.github/workflows/07-windows.yml`: the
installer is the `windows` artifact of the test packages (02-packages.yml, any
branch but master), goes into the draft release (03-release.yml) and can be
built by hand from the Actions tab.

## What goes where

| Installed to                    | Contents                                         |
|---------------------------------|--------------------------------------------------|
| `{app}\bin`                     | `cqrlog.exe`, `sqlite3.dll`, OpenSSL 3 (`libssl-3-x64.dll`, `libcrypto-3-x64.dll`), MariaDB client (`libmariadb.dll`, `vcruntime140.dll`), Hamlib (`rigctld`, `rotctld`, `rigctl`, `rotctl` and their DLLs) |
| `{app}\lib\plugin`              | authentication plugins of the MariaDB client (`caching_sha2_password` for MySQL 8, `client_ed25519`, ...) |
| `{app}\share\cqrlog`            | ctyfiles, help, members, images, zipcodes, xplanet, voice keyer sample, changelog |
| `{app}\licenses`                | licences of Hamlib, MariaDB Connector/C, OpenSSL and SQLite |
| `%LOCALAPPDATA%\cqrlog`         | logs and settings, created by CQRLOG; uninstall keeps them |

`cqrlog.exe` finds the data in `..\share\cqrlog`, loads `libmariadb.dll` next to
itself (FPC alone would look for `libmysql.dll`) with the plugins in
`..\lib\plugin`, and uses the `rigctld.exe` and
`rotctld.exe` next to it unless the user chose others in Preferences.

TrustedQSL is not bundled. The user installs it, because their installation
holds the LoTW certificates; CQRLOG finds `tqsl.exe` in
`Program Files\TrustedQSL`.

To update Hamlib, MariaDB, OpenSSL or SQLite, change the version, URL and SHA-256 at the top of
`stage.sh`.
