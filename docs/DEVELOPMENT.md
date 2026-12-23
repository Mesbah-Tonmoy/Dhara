# Dhara: development notes

How the app is built, why it is built that way, what was measured and what
is still open. It was written phase by phase while the app was made. What
the app is and how to install and use it is in the [README](../README.md)
([বাংলা](../README.bn.md)).

The full project brief lives in [BRIEF.md](../BRIEF.md) (mirrored in
`CLAUDE.md`); the review against its security rules is in
[security-review.md](security-review.md).

## Status

| Phase | State |
|---|---|
| 0. Setup | Done: empty app window builds and opens on Windows |
| 1. Design prototype | Done and approved ("Aurora Glass" direction): `design/prototype/index.html` |
| 2. Player | Done and tested on real BDIX links. Not yet tried: HEVC / 4K files and `https://` links (none found so far) |
| 3. Sources and server discovery | Done: starter list of 38 checked servers (52 since 2026-11-21), Server Discovery screen (BDIX Tester, add / edit / remove, JSON import and export), adapters for folder listings, h5ai and Emby/Jellyfin. Tried from one BDIX connection on 2026-11-13: all 38 answered, 18 are readable. The 20 custom websites have no adapter yet. Since 2026-11-20 the app also ships candidates from a public list (416 after sorting); a test run over all 619 that night found one new media server. A look at the websites on the list the same day found file servers behind three of them that the app reads as they are (CircleFTP, AmaderFTP, Ctgstream), and two websites have an adapter of their own since 2026-11-21 (FlixHub, Khulnaplex); 16 websites are left without one |
| 4. Indexer | Done: SQLite + FTS5 library database, crawler in a background isolate, Library index screen with a plain search. A full crawl of three enabled servers (2026-11-13) found 23,389 videos in 15 to 20 minutes; a second run was much faster |
| 5. Metadata and dedupe | Done in code and in automated tests; see [Titles and metadata](#titles-and-metadata). On the real library: names read and copies merged (19,854 films, 72 shows), and a first TMDB run that matched about nine titles in ten. **Not yet tried on a real library:** the matching rules as they are now, episode data, posters from TMDB's image server, and anime on a server that has any |
| 6. Real UI | Under way: design tokens and window scale, the shared widgets, the app shell (own title bar, navigation rail), the frameless window, My List and watch history in the database, Home (banner, Continue Watching, rows of posters), the page of a title (film, or show with its episodes), film details from TMDB (genres, length, director, cast), search and browse, and the Anime page with AniList's covers are in; see [Shell and window](#shell-and-window), [Home](#home), [Title page](#title-page), [Search and browse](#search-and-browse) and [Anime](#anime). My List and History have their page, and so has Settings; Server Discovery, Library index, "Titles and matching", Needs review and the TMDB key dialog have the new look; the keyboard reaches everything (see [Keyboard](#keyboard)); the library's reads were timed on the real library and made faster. Frame rate while scrolling and cold start were measured in Phase 7 (see [Keeping frames cheap](#keeping-frames-cheap)). **Not yet looked at in the real Windows build:** the pages restyled last (they were checked as pictures drawn by the widget tests) |
| 7. Smart playback | Done in code and in automated tests, and tried in the running app against a web server on this PC that can be slow, stall, drop the connection or send no video: the player is set up for streaming (buffer size and hardware decoding in Settings), seeks to keyframes where that is quicker, has an info panel, a title's copies are pinged live, Settings has a preferred quality and the languages a video starts in, Play starts on the fastest copy, a video that stalls goes on from another copy by itself, the next episode's copy is chosen before this one ends, and files of Emby and Jellyfin servers are fetched with a session; see [Smart playback](#smart-playback) and what was [measured](#measured-in-phase-7). Tried on real BDIX servers on 2026-11-17 (two folder-listing servers and an Emby server answering, one h5ai server down): see [Tried on real servers](#tried-on-real-servers). **Not yet tried there:** a server that stalls in the middle of a video (it cannot be made to), and a real Dolby TrueHD file |
| 8. Packaging, security review and docs | Done: the app was gone through against section 7 of the brief ([security-review.md](security-review.md)), there is a per-user installer with a checksum (see [Installer](#installer)), and the README is there in English and Bangla, with how to keep the player up to date and a list of what to try by hand ([manual-test.bn.md](manual-test.bn.md)). On 2026-11-18 the libmpv of 2023 was replaced by a current build (see [Player hardening](#player-hardening)). **Not yet tried:** the installer on a PC without the Visual C++ runtime, an update over an older version, and the newer libmpv on real BDIX servers. The installer is to be made again after the PC it was built on is reset |
| 9. Downloads for offline viewing (version 1.4.0, 2026-12-10) | Done in code and in automated tests, and tried once in a running copy against a server on this PC (the plan, its steps and what the try covered are in [ROADMAP.md](ROADMAP.md), point 6). On 2026-12-23 the user reported that they tried it and that downloads from real BDIX servers work (the list of what to try is `docs/manual-test.bn.md`, section 8; which of its steps were run was not said). What there is: what a file is called on the disk, the check a saved file has to pass before the player is given its path, a fetch that goes on where it broke off, the tables the downloads are kept in (schema version 8), the queue that fetches them, the Downloads page and the Download buttons (which ask which copy where there are several), and playing a saved video from the disk; see [Downloads](#downloads) |
| Production build (version 1.1.0, 2026-11-24) | Done: one code, two builds. The installer holds the production build, which fills its library by itself on its first start (a snapshot fetched from the address it was built with, or one that came in the installer), finds the servers that answer, carries a TMDB key if it was built with one, looks titles up and reads the servers again by itself. Tried with real builds, with test installers the script made and with the user's snapshot on Google Drive; see [The first start of a production build](#the-first-start-of-a-production-build). **Not yet tried:** an installer run on a second PC, a build with a real TMDB key (none was used: the PC is to be set up anew first), and matching in a production build against TMDB itself |
| The user's data on several PCs (version 1.3.0, 2026-11-26) | Done in code and in automated tests: with a sync folder named in Settings, My List, the watch history and where videos were left are merged with what other copies of the app wrote there, and written out for them (the library database is at schema version 7 for it); see [The user's data on several PCs](#the-users-data-on-several-pcs). **Not yet tried:** a folder that a cloud program carries between two real PCs |
| Syncing through the user's Google Drive (version 1.5.0, 2026-12-18 to 2026-12-23) | Done in code and in automated tests: the user signs in to Google with a code, in a browser of their own, and the app keeps its sync file in a folder it makes in their Drive; see [Signing in to Google](#signing-in-to-google). How to make a build that can is in the [README](../README.md#building-it), and what to try by hand in [manual-test.bn.md](manual-test.bn.md), section 9. Tried by the user with a real account: a development build on 2026-12-22 (a code, the sign-in, the folder in Drive), and on 2026-12-23 they reported a production build made with `-GoogleClientFile` as "all fine". This session saw neither and has no record of which steps were run |
| Updates from inside the app (version 1.2.0, 2026-11-25) | Done in code and in automated tests: a production build that was given an address and a key asks once a day whether a newer version exists and says so; on a click it fetches the installer, checks it against the signed notice, starts it and closes; see [Updates from inside the app](#updates-from-inside-the-app). How to make such a release is in the [README](../README.md#building-it), and what to try by hand in [manual-test.bn.md](manual-test.bn.md). **Not yet tried:** any of it in a real build against a real address (it needs a notice and an installer put on a host, and a key, which are the user's to make), an update over an older version, and whether Google Drive hands an `.exe` to a program as it does the snapshot |

## Prerequisites (Windows)

1. **Visual Studio 2022 Build Tools** with the *Desktop development with C++* workload
2. **Flutter SDK** (stable channel) on `PATH`
3. **Developer Mode** enabled (plugins need symlink support)

Run `flutter doctor` and fix anything it reports under "Windows toolchain".

## First-time setup

The `windows/` runner is committed, so no `flutter create` is needed.

```powershell
flutter pub get
flutter analyze
flutter test
flutter run -d windows
```

The first build (and the first `flutter test`) needs internet access: the
`sqlite3` package downloads its prebuilt SQLite library from its GitHub
release and checks it against a SHA-256 that is part of the pinned package
(see [Library database](#library-database)).

If `flutter run` fails with hundreds of `Undefined name` errors in packages
(`immutable`, `visibleForTesting`, `sqlite3` …), or the app starts but
reports `No available native assets`, a package was missing when the build
first ran and the build cache remembers that. Run `flutter pub get`, delete
`.dart_tool\flutter_build` (or run `flutter clean`) and start again.

## Development and production builds

One codebase, two builds, chosen when building (`_devTools` in
`lib/main.dart`, passed down as `ShellController.devTools`):

| | Development | Production |
|---|---|---|
| Is | every build but a release (so `flutter run`), and a release made with `--dart-define=DHARA_DEV=true` | a release without that |
| For | working on the library | using it: another PC, a friend |
| Titles and matching, Needs review, the TMDB key, Library index | on the rail and in Settings | not there, and `ShellController.open` refuses them |
| Home with an empty library | the three steps that fill it | how far the first start is with fetching the library; after that "Nothing to watch yet", with the way to Server Discovery |
| Home's notice that posters need a TMDB key | shown | not shown |
| Server Discovery, Settings, everything to watch | there | there |

Both keep their data in the same folder (`%APPDATA%\com.dhara\dhara`), so
on a PC that has both only one should be open at a time.

A production build fills its library by itself the first time it starts
(see [The first start of a production build](#the-first-start-of-a-production-build)).
It carries a TMDB key if it was built with one (see [TMDB key](#tmdb-key)),
looks titles up by itself, and reads the servers again in the background
once a day, with a small pill in the title bar that says how far that is
(see [Library index screen](#library-index-screen)).

## Installer

```powershell
pwsh tool/package.ps1        # the production build
pwsh tool/package.ps1 -Dev   # the development build
```

needs Flutter, the Visual Studio Build Tools and
[Inno Setup 6](https://jrsoftware.org/isinfo.php)
(`winget install --id JRSoftware.InnoSetup -e`), and makes, in `dist/`:

- `Dhara-<version>/`: the release as it will be installed. The C++ runtime
  (`msvcp140.dll`, `vcruntime140.dll`, `vcruntime140_1.dll`, checked to be
  signed by Microsoft) lies beside the program, so nothing of Microsoft's
  has to be installed with admin rights. Two files a release does not use
  are left out: `kernel_blob.bin` (80 MB a debug build leaves among the
  assets) and media_kit's `zlib.dll` (nothing loads it, and it is a debug
  build).
- `Dhara-Setup-<version>.exe`: the installer (`installer/dhara.iss`).
- `Dhara-Setup-<version>.exe.sha256`: its SHA-256. To check a copy of the
  installer: `(Get-FileHash Dhara-Setup-<version>.exe -Algorithm SHA256).Hash`
  must be the value in that file.

`-Dev` makes `Dhara-Dev-<version>/` and `Dhara-Dev-Setup-<version>.exe`:
the development build, called "Dhara Dev", with an id of its own, so it
installs beside the production app (`%LOCALAPPDATA%\Programs\Dhara Dev`)
and never over it. It cannot be combined with `-TestDataDir`. **Not yet
tried:** making and installing a development installer (the script and the
Inno Setup file were changed, and the Inno Setup file was compiled once
with `/DDevCopy`).

`-SnapshotUrl <address>` gives the production build the address it fetches
its library from on its first start
(see [The first start of a production build](#the-first-start-of-a-production-build)):

```powershell
pwsh tool/package.ps1 -SnapshotUrl "https://drive.google.com/file/d/<id>/view?usp=sharing"
```

It takes an https address, or the link Google Drive gives for a file that
is shared with "anyone with the link", which it turns into
`https://drive.usercontent.google.com/download?id=<id>&export=download&confirm=t`:
the address Drive answers with the file itself (its plain download link
answers a large file with a page that asks to confirm). The address is
handed to the build in a file in the temp folder (it holds "&"), which is
removed after the build; it is not in the repository, but it can be read
out of the built program, so everyone who has the installer can fetch the
snapshot. Without `-SnapshotUrl` the build fetches nothing, and the script
says so. To put a newer snapshot under the same link: in Drive,
right-click the file, "File information", "Manage versions", "Upload new
version".

`-SnapshotFile <file>` puts a snapshot into the installer itself
(`data\library.snapshot.gz` beside the program). The installed app reads
it on its first start before it fetches anything and leaves it where it
is; a snapshot that was fetched and lies in the data folder goes first.
It is for a PC that cannot reach the address, or instead of an address.
The installer is then as much larger as the file is, and the snapshot is
as old as the installer.

`-TmdbKeyFile <file>` builds a TMDB key into the production build:

```powershell
pwsh tool/package.ps1 -SnapshotUrl "<link>" -TmdbKeyFile D:\keys\dhara-tmdb.txt
```

The file holds the key and nothing else (the v3 API key or the API Read
Access Token) and must lie outside the repository; the script refuses a
file inside it, checks the shape of the key and never prints it. The key
goes to the build in the same temp file as the address, never on a
command line. A build writes the values it is given into its own files
(`build\windows`, `.dart_tool\flutter_build`,
`windows\flutter\ephemeral\generated_config.cmake`): after a build with
a key the script removes those, also when it fails, so the next build
starts from nothing and takes a few minutes longer. Until that next
build the tests against the real libmpv have no player library to load
(they take it from `build\windows`) and nine of them fail: run
`flutter build windows` once before `flutter test`. The key stays where it
is meant to be: in `dist\`, in the staged folder and the installer.
Without `-TmdbKeyFile` the build has no key of its own, and the script
says so.

`-GoogleClientFile <file>` builds a Google client into the production
build, so that whoever installs it signs in to their own Google account
for the sync through Drive without a Google Cloud project of their own
(see "Signing in to Google" below). The file is the one Google Cloud
gives for the OAuth client ("Download JSON"), or two lines, the client ID
and then the client secret. It is handled as the TMDB key is: it must lie
outside the repository, its shape is checked (an ID that ends in
`apps.googleusercontent.com`, a secret of letters, digits, "-" and "_"),
neither part is printed, both go to the build in the temp file, and what
the build left of them is removed afterwards. Without it the build cannot
sign in to Google, shows nothing of it, and the script says so. A
development build is never given one. The user made such a build on
2026-12-23 and reported that it signed in. This session did not run the
script with `-GoogleClientFile` itself (a build with it removes
`build\windows`, and the user's development app was running from
there); what reads the file was tried alone on 2026-12-22 with made-up
clients: Google's JSON, the two parts
without the name around them, and two lines were taken, and swapped
lines, one line, three lines, broken JSON, a missing secret and a secret
with a blank or a quote in it were refused.

Tried on 2026-11-24, each time as a test copy (`-TestDataDir`), whose
staged program was then started off-screen on its empty data folder:

- `-SnapshotUrl` with the user's Google Drive share link: the script
  turned the link into the download address, the installer came to 48.3
  MB, and the program fetched the 76.65 MB, read them and showed Home
  (577,306 videos) 102 seconds after it was started;
- `-SnapshotFile` and `-TmdbKeyFile` with a made-up key: the installer
  came to 120.9 MB, the program filled its library from the file beside
  it without fetching anything and left the file there, and the script
  took the key out of the build's own files (`build\windows`,
  `.dart_tool\flutter_build` and `generated_config.cmake` were gone; a
  search of the repository's folder found the made-up key in the staged
  `app.so` only). A key file inside the repository was refused.

**Not yet tried:** running one of these installers (the staged program
was started, not the installer), a second PC, and a real TMDB key (see
[TMDB key](#tmdb-key)).

`-UpdateUrl <address>` and `-UpdateKeyFile <file>` go together and let
the production build ask whether a newer version exists
(see [Updates from inside the app](#updates-from-inside-the-app)):

```powershell
pwsh tool/package.ps1 -UpdateUrl "<link of the update notice>" -UpdateKeyFile D:\keys\dhara-update.public.txt
```

The address is an https address or a Google Drive share link, like
`-SnapshotUrl`; the file is the public half of the signing key, as
`tool/sign-update.ps1 -NewKey` wrote it. The script refuses one option
without the other, a development build, and a file that holds a private
key or anything else. Both values go to the build in the same temp file
as the snapshot's address. Neither is a secret, but the address is the
user's own and so not in the repository. Without the two the build never
asks for updates, and the script says so.

`-Logo <name>` makes another drawing the logo the installed app starts
with, and `-LogoFromSettings` takes the one chosen in Settings on the PC
the script runs on (`--dart-define=DHARA_LOGO`); Settings can still change
it, and the icon stays.

Before the installer is made, every bundled library is compared with
`tool/bundled-libraries.sha256`; a file that differs, or is not on the
list, stops the script. After a deliberate update of Flutter, media_kit or
sqlite3, look at where the new file comes from and put its hash there.

**What the installer does.** It copies the app to
`%LOCALAPPDATA%\Programs\Dhara`, adds a Start Menu shortcut (a desktop
shortcut if ticked) and registers its uninstaller for the user who ran it.
It asks for no admin rights and cannot: no service, no start-up entry, no
scheduled task, no updater, nothing under Program Files or `HKLM`, nothing
downloaded (`test/security/code_rules_test.dart` reads the script and fails
if that changes). A newer version is installed over the older one: run its
installer.

**Uninstalling** (Settings, Apps, or the Start Menu's right-click) removes
the app and its shortcuts. Your data stays:

- the library, settings, sources and pictures in
  `%APPDATA%\com.dhara\dhara`: delete that folder to remove them
- the TMDB key: Control Panel, Credential Manager, Windows Credentials,
  `Dhara/tmdb`, Remove

**Tried on 2026-11-17** with a copy that keeps its data elsewhere
(`tool/package.ps1 -TestDataDir <folder>` makes "Dhara Test", which
installs beside the real app): a silent install wrote one uninstall entry
under `HKCU` and one shortcut in the user's Start Menu, nothing under
`HKLM` or Program Files, no start-up entry, service or task; the installed
app started and loaded the C++ runtime from its own folder; the uninstaller
removed all of it and left the data folder. On 2026-11-18 the user
installed 1.0.0 on a second PC, one without Visual Studio but with
Microsoft's Visual C++ runtime installed, and it ran well there. Not
tried: a PC without that runtime, and an update over an older version.

**How far to trust it.** The PC the installers so far were made on was found
to hold old malware (2026-11-16) and has not been reset yet. The checksum
says the file is the one the script made; it cannot say the build was
clean. After the reset, run the script again and use that installer.

## Player hardening

Every player is created in `lib/features/player/secure_player.dart`. Before a
URL is opened, the app sets the restricted mpv options, reads each one back
from libmpv and refuses to play if any value is not what it expects:

- `ytdl=no`, `load-scripts=no`, `osc=no` and every other `load-…` option
  the libmpv at hand lists: no script runs, neither the user's nor one of
  the scripts mpv starts by itself (the yt-dlp hook, a statistics overlay,
  a console, menus)
- `load-unsafe-playlists=no`, and no external file loaded on mpv's own
  initiative
- `curl-enabled=no`: http(s) is opened by FFmpeg and not by the libcurl
  newer mpv has, so that the next two hold
- FFmpeg `protocol_whitelist=http,https,tcp,tls,crypto`
- `max_redirects=0`: the player follows no redirect. The app follows
  redirects first, under its own rule (same host or a configured source,
  at most 5), refuses to play if the chain breaks it, and hands the player
  the final address (the live ping does this, see
  [Starting on the fastest copy](#starting-on-the-fastest-copy))

`flutter test` also runs these checks against the real `libmpv-2.dll` once a
Windows build exists (`test/features/player/libmpv_hardening_test.dart`).

**Which libmpv.** media_kit's plugin bundles mpv 0.36 with FFmpeg 6.0 of
2023-09-24, the last build its authors made
(`media-kit/libmpv-win32-video-build`, archived in October 2024). Since
2026-11-18 the app ships a current build in its place: mpv 0.42 of
2026-11-11, one fixed archive of `shinchiro/mpv-winbuild-cmake`, checked
by SHA-256 (`windows/libmpv.cmake`; the plugin's own file is left out of
the bundle in `windows/CMakeLists.txt`). media_kit 1.2.6 works with it
unchanged. How to take a newer build is under "Keeping the player up to
date" in the [README](../README.md#keeping-the-player-up-to-date).

What changed with it, besides the decoders:

- that build is a whole mpv with Lua and libcurl in it, which is why the
  list above grew (findings 11 and 12 of the
  [security review](security-review.md))
- asked for `hwdec=auto-safe`, it decodes straight into what is drawn
  (`d3d11va` in the info panel, where the old build said `d3d11va-copy`),
  and a 4K HEVC film then had a green band under the picture. The app
  asks for `auto-copy-safe` now, which is `d3d11va-copy` again (see
  [Streaming set-up](#streaming-set-up))
- it has a decoder for Dolby TrueHD
- `libmpv-2.dll` is 122 MB where it was 30 MB

Tried with it on 2026-11-18: all automated tests, and in the running app
a video from a web server on this PC (played, hardware decoding, a seek).
On 2026-11-19 the user went through the list of
[manual-test.bn.md](manual-test.bn.md) with version 1.0.1 on real BDIX
servers and found everything working, among it a 4K HEVC film with
Dolby TrueHD sound (8 channels), which the old build could not play.
That film showed the green band named above, and took 7.5 s to start
(13 copies asked, 2 answered); why so long has not been looked into.
**Not yet tried with it:** an `https` server.

Known gaps:

- *(Closed on 2026-12-24.)* A playlist that a server sends in place of a
  video could name a video on another http(s) host, and the player
  fetched it. Now the app reads the start of every video itself and the
  player is told the one container to read it as: see
  [What the player reads a file as](#files-of-this-pc-and-what-the-player-reads-them-as).
- If no server answers beforehand within 2 s, the copies are asked once
  more with 15 s. If none answers then, nothing is opened, and the
  player's page says why. (Until 2026-12-24 the first copy was handed to
  the player unasked.)

### Files of this PC, and what the player reads them as

mpv has one setting for what it reads a file as (`demuxer`,
`demuxer-lavf-format`), and it holds for every file it opens. Left to
itself it goes by what a file holds, and it has readers of lists. So:

- A saved video is looked at (`checkSavedVideo`) and the player told its
  container (`VideoContainer.mpvOptions`).
- A video on a server is looked at as well (since 2026-12-24): the
  request that pings a copy (`CopyProber`) asks for its first 1,024
  bytes, `videoContainerOf` says what they are, and a copy that starts
  as no video file is no copy to play. `chooseCopy` hands back the
  container with the copy, and `PlayerScreen` tells the player before it
  opens the address. A server can send a playlist or an edit list under
  a video's name, and a player left to itself follows it to any host;
  one that was told a container does not, whatever the server sends it
  later. Nothing sets the player back to finding out by itself.
- A subtitle file, saved with a video or picked by the user, is looked at
  too (`subtitleKindOf` in `lib/features/player/subtitle_file.dart`: it
  must start as SubRip, SubStation Alpha or WebVTT does), and the player
  is told to read it as that kind (`SubtitleKind.mpvOptions`:
  `sub-demuxer=lavf` and FFmpeg's reader of that kind). A download keeps
  a subtitle file only if it starts as one.
- `PlayerReader` (`lib/features/player/player_reader.dart`) is the one
  thing that sets these. Every change waits for the one before; after a
  subtitle file it puts back what the video is read as. Without that, a
  real subtitle file beside a saved MP4 was read with the MP4 reader and
  never loaded.

Tried against the real libmpv in `libmpv_hardening_test.dart`.

## Smart playback

### Measured in Phase 7

On the PC the app is made for (Ryzen 5 5500U, integrated graphics,
Windows 11), release build, the real library (2026-11-16):

| Target of the brief | Goal | Measured |
|---|---|---|
| Cold start | under 2 s | 0.85 to 0.9 s to the window (1.6 s the first time after a build) |
| Search | under 100 ms over 100k files | 2 to 7 ms by title over 23,389 videos (Phase 5); the browse page counts and lists 19,749 titles in 71 ms |
| Playback start | under 2 s on a good BDIX link | 1.5 s on a real server before Play chose the fastest copy (the user's info panel: the server answered in 320 ms); 0.3 to 0.8 s from a server on this PC, 0.3 s for a next episode asked ahead of time |
| Seeking | feels instant | inside the buffer no request goes to the server; a jump to the middle or to the end of a film on a real server showed the picture within the 3 s before the next look at it (2026-11-17), not timed more finely |
| Idle memory | report | 196 to 210 MB working set, 381 to 389 MB private, 24 and 45 s after start on Home (release build with the newer libmpv, window 1920×1020, 2026-11-18); with the libmpv of 2023 it was 213 to 225 MB and 376 to 394 MB (2026-11-17). About 40 MB of it is Home keeping all its rows built, which is what makes a fast scroll smooth: without that, 170 to 184 MB and 325 to 333 MB were measured. On 2026-11-16, before that change, 136 MB and 219 MB were measured 12 s after start |
| Installer size | about 80 MB at most | 48.2 MB (version 1.0.1); the app's files are 167 MB, of which libmpv is 122 MB and the Flutter engine 20 MB. With the libmpv of 2023, which is a quarter of that size, the installer was 24.9 MB and the files 80 MB |

### Tried on real servers

2026-11-17, a copy of the real library, from the connection the app is
made for; ICC FTP ftps2 and ftps3 (folder listings) and Emby 146.196.48.9
answered, DhakaFlix 7 (h5ai) did not:

| What | What happened |
|---|---|
| Play on a film with 6 copies on 4 servers | started in 0.7 s on the first copy of the best quality to answer (22 ms); the two copies on the server that was down were passed over |
| Play on a film that was left unfinished | went on from the copy it was left on, at its position, in 2.5 s |
| Switch server, pressed again and again | each press went to another server, at the position; then "No other copy answers." when only the copies on the server that was down were left, and the next press started the round again |
| A film whose only server is down | its page says "none of their servers answers right now"; Play says "This copy does not start." with Try again after 10 s |
| The end of an episode | "Up next" with a countdown; the next episode's server had been asked ahead of time and it started in 0.6 s |
| Emby | films play with the session the app signs in for |
| A film with English and Hindi sound | started in English with "Original"; both are in the audio panel |
| Fast typing into the search field | found a fault: letters typed while Search opened landed in the wrong order. Fixed |

A file's name can say more than the file holds: "(Hindi & English)" on a
file with one Hindi track, "TrueHD" on a file with AAC sound. The audio
panel lists what is in the file.

### Streaming set-up

After the hardening and before a URL is opened, every player is also set
up for streaming (`lib/features/player/player_tuning.dart`). media_kit's
own choices are replaced where they do not suit a desktop player:

| mpv option | Value | media_kit's own | Why |
|---|---|---|---|
| `hwdec` | `auto-copy-safe` (`no` with Hardware decoding off) | `auto` | the graphics card decodes, but only with decoders mpv lists as safe, and the frames are copied back to memory. Without the copy (`auto-safe`), mpv 0.42 showed a green band under a 4K HEVC film: the rows of the decoder's surface that hold no picture |
| `cache-on-disk` | `no` | `yes` | what was read stays in memory; nothing of a video is written to disk |
| `demuxer-max-bytes` | 112.5 MB | 32 MB | how far the player reads ahead |
| `demuxer-max-back-bytes` | 37.5 MB | 32 MB | what stays behind, for skipping back without asking the server |
| `cache`, `demuxer-seekable-cache` | `yes` | `yes`, `auto` | read ahead always; skips inside the buffer do not go to the server |
| `network-timeout` | 5 s | 5 s | a silent server is asked again (FFmpeg reconnects where it was) |
| `hr-seek-framedrop` | `yes` | `no` | an exact seek does not finish the frames on the way to its target |

The two sizes are one buffer, split three to one: the Buffer size of
Settings, 150 MB unless changed. With the cache
on, mpv reads ahead until that is full, so read-ahead needs no option of
its own. Each value is read back from libmpv; one that did not take does
not stop the video (this is about smoothness, not safety). `flutter test`
checks the options against the real `libmpv-2.dll` and plays a short video
through them from a local web server
(`test/features/player/libmpv_tuning_checks.dart`, run by
`libmpv_hardening_test.dart` so that all libmpv checks share one process).

### Live ping

`CopyProber` (`lib/features/playback/copy_probe.dart`) asks the servers
for the copies of one film or episode, all at the same time, and reports
each as it answers: how long the server took, where the file really is
(after redirects), or why it cannot be played (gone, refused, no answer
within 2 s, a redirect to a host that is no source).

- One small request per copy: the first byte of the file is asked for
  (`Range: bytes=0-0`) and the connection is dropped once the answer's
  head is in. It goes through `SafeHttpClient`, so only to the configured
  sources, with redirects under the app's rules.
- The copies of a film, and of an episode in its side sheet, are asked as
  their list comes up, if there are at most 12 of them; trailers, samples
  and copies that cannot be played are not asked.
- A copy that answered counts as online and shows its time; one that did
  not shows "No answer" (the reason on hover) and goes to the end. Where
  nothing was asked, the server's last test counts, as before.

### Starting on the fastest copy

A video of the player's queue comes with every copy it can be played from
(`PlayEntry`, `lib/features/playback/smart_start.dart`). When it is
opened, the player asks all of their servers at once (the live ping
above, 2 s at most) and `chooseCopy` picks:

- the copy it was left unfinished on, if that server answers: the same
  file is gone on with
- otherwise the quality that suits **Preferred quality** best, and of
  that quality the copy that answered first. All are asked at the same
  moment, so the first to answer is the fastest; the slower servers are
  not waited for
- a copy that is gone, refused or redirected away is passed over, and so
  is one that does not start as a video file does (the app reads the
  first 1,024 bytes of each). If no server answers with the video, the
  copies are asked once more with more patience (15 s); if none answers
  then, nothing is played and the page says what was wrong with the
  first copy

If the copy it was left on is gone, another copy goes on from the same
position, and the old copy's position is forgotten once the new one has
its own. A copy picked from a title's list, and a pasted address, are
played from exactly there (one request, for where it leads). The answer
is also where the player is sent: it replaces the redirect check that
ran before every video.

### Files of Emby and Jellyfin servers

A folder listing gives its files to anyone; a media server gives them to
a signed-in session only. `MediaSessions`
(`lib/features/playback/media_sessions.dart`) signs in to such a server
the first time one of its videos is pinged or played (the adapter's
sign-in: the server's guest user) and hands out the request headers of
that session. The live ping and the player send them with every request
for a file of that server:

- the token is kept in memory only: never saved, never logged, and gone
  when the app closes
- it goes to the server that gave it and to no other host. The app's own
  requests do not carry headers across a redirect to another host, and
  where the chosen copy leads to another host the player is given no
  headers. A redirect the server sends the player itself is not
  followed (see [Player hardening](#player-hardening)), so the headers
  go nowhere else
- if the sign-in does not work (no guest user, server down), the file is
  asked for without a session, the server refuses it, and the copy counts
  as not answering
- if the server no longer takes a session (it answers 401 or 403), that
  copy counts as not answering this once, and the app signs in afresh
  the next time

Checked with a stand-in server in the automated tests, and with the real
libmpv fetching a file that is only given for the right header. On a real
Emby 4.8 server (2026-11-17) films started in 0.7 to 1.8 s, were sought
in, and were switched to and from.

### The next episode, ahead of time

In the last 60 seconds of a video that has a successor in the queue, the
player asks the servers for the copies of that next video and chooses one,
exactly as it would on Play (`_readyNext` in
`lib/features/player/player_screen.dart`). When the next video starts,
by itself or with **Next**, it is opened from that copy at once, without
the wait for the servers. The answer counts for five minutes; each video
is asked for ahead of time once, and if nothing answered it is asked
again when it is opened. The info panel says "asked ahead of time".

Only the choice is made ahead: the video itself is not opened or read
before its turn. (mpv's own `prefetch-playlist` would do that, but its
manual calls it highly experimental, and the app does not hand mpv a
playlist.)

### When a video does not play on

`StallWatch` (`lib/features/player/stall_watch.dart`) is told the player's
state once a second and notices three kinds of trouble:

- the video was opened and nothing came within 10 s
- it should be playing and for 10 s its position does not move (a video
  the user paused is never in trouble). Only the position counts: after a
  seek into a part that never arrives, libmpv reports neither buffering
  nor an error
- libmpv says that it cannot open the copy at all (no video in it): that
  counts at once
- it "ends" far from its end: the server broke off and the player ran
  out of what it had read ahead. Such a video is not marked as watched,
  and the next episode does not start

If the video has a copy that has not had its turn, the player **goes on
from that copy by itself**, at the position the video was at, and says so
for a moment ("The server stopped sending. Switched to …"): the servers
of the remaining copies are asked again and the fastest is taken, as on
Play. Every copy gets one turn. The video it leaves stays as it is until
another copy has answered; if none does, or none is left, the player says
what is wrong and offers **Try another copy** (starts the round again)
and **Try again** (asks every copy, this one too). If the video moves on
by itself, the message goes away.

Where a video has more than one copy, the control bar also has a
**Switch server** button that goes to the next copy at any time. A video
that was paused stays paused; "No other copy answers." if none does.

A video that is switched (by the button or by itself) asks the copies on
other servers first, and another file on the server it plays from only if
none of those answers (`switchTurns`): a server that is slow or stuck is
no better with its other file. Every copy has its turn before the round
starts again.

Checked in the running app against a local web server that stalls, drops
the connection, or sends bytes that are no video (2026-11-16): each time
the video went on from the other copy at its position.

The position follows the video: the copy that was left keeps its
position until the new one has one of its own, then forgets it.

### Seeking

A video can only start decoding at a keyframe, and those lie some seconds
apart. An exact seek decodes from the keyframe before its target, which
takes a moment; a keyframe seek shows the keyframe at once but lands a few
seconds off. The player picks per seek (`lib/features/player/seek_math.dart`):

- a skip of up to 15 s (buttons, ← →) is exact: "back 10 seconds" is 10
  seconds
- a longer skip goes to a keyframe, beyond its target in the direction of
  the skip: 30 s forward lands 30 s or a few more ahead. Within the last
  30 s of a video every skip is exact
- a click or drag on the seek bar goes to the keyframe at or before the
  spot

Skips inside what is buffered (ahead, and the part kept behind) do not go
back to the server at all. media_kit's own seek is always exact.

### Playback info

`I` in the player opens a small panel, top left, that says where the video
comes from and how playing it goes (`lib/features/player/playback_info.dart`).
It is there for trying things on a real connection, where only numbers
tell what happened:

- the server (its name and address), how long it took to answer when it
  was asked for the video, how many copies were asked for and how many
  answered, and how long the video took to start (from opening it to the
  first moving picture)
- picture size, format and frame rate; whether the graphics card decodes
  (and with which decoder) or the processor does; the sound format
- how much lies buffered ahead (seconds and megabytes), how fast the
  server delivers, and how many frames were dropped
- any streaming option libmpv did not take

The numbers are read from libmpv once a second, and only while the panel
is open.

## Player keyboard shortcuts

| Key | Action |
|---|---|
| Space | Play / pause |
| ← / → | Skip back / forward by the configured seek step (repeats while held; see [Seeking](#seeking)) |
| ↑ / ↓ | Volume up / down by 5% |
| M | Mute / unmute |
| S | Next subtitle track (Off → first → ... → Off) |
| F | Fullscreen on / off (also: double-click the picture) |
| N | Next video in the queue |
| I | Playback info on / off (see [Playback info](#playback-info)) |
| Esc | Close the open panel, then the info panel, then leave fullscreen, then leave the player |

## Resume and "up next"

- The position of each video is saved every few seconds and when you leave;
  opening it again resumes there ("Start over" jumps back to the beginning).
  Positions in the first moments or the last 5% are not kept.
- "Play a URL" (on Home, or Ctrl+O) takes several URLs, one per line, and
  plays them in order. In the last 15
  seconds a countdown offers "Play now" / "Cancel"; otherwise the next video
  starts when the current one ends.
- Positions are kept for the 2,000 most recently watched videos in the
  library database (table `playback`). Positions an older build kept in the
  settings file are moved over once, at start-up. If the database file is
  ever replaced because it was damaged, the positions go with it.
- What was watched is noted in the watch history (table `watch_history`,
  the last 5,000 videos): a video enters it once it was watched far enough
  to be resumed, and is marked as watched when it ends or is left during
  the last 5%. It is written by the player together with the position
  (`lib/features/player/resume_store.dart`) and read through
  `lib/features/history/history_store.dart`.

## My List and History

One page with two tabs (`lib/features/my_list/ui/lists_screen.dart`), both
on the rail.

- **My List** is a grid of the titles saved with the My List button (on
  the banner and on a title's page), the one added last first. The round
  button on a poster takes it off. A title stays on the list while its
  videos are gone from every server.
- **History** lists the videos watched, day by day, the latest first:
  title, episode, when, on which server, and how much is left. A click
  (or Resume) plays it on from there; "Watch again" starts a finished one
  over. The bin takes one video out, "Clear history" (after asking) all of
  them; both also forget where the video was left, so it is no longer
  offered under Continue Watching.
- Both live in the library database on this PC and nowhere else.

## Settings

The cog at the foot of the rail (`lib/features/settings/ui/settings_screen.dart`).
Every control does something and is saved as it is changed
(`lib/core/settings/settings_controller.dart`).

- **Playback:** the seek step back and forward (5/10/15/30/60/90/120 s or
  a typed 1–600 s; the same values the player's own panel changes), the
  preferred quality (Auto, 4K, 1080p, 720p; see [Title page](#title-page)),
  autoplay of the next episode, subtitle size, the default subtitles
  (Off, English, Bangla) and the preferred audio (Original, English,
  Bangla, Hindi; see [Subtitles and audio tracks](#subtitles-and-audio-tracks)),
  the player's buffer size (50–500 MB) and hardware decoding (see
  [Streaming set-up](#streaming-set-up)). The last four count from the
  next video.
- **Appearance:** interface size (90/100/110/125%, on top of the size the
  window gives), which of its six drawings the logo in the title bar is
  (it starts as "Dark water", which is also the program's icon in
  Windows; the icon does not follow the choice), whether the banner on
  Home rotates, and Reduce motion
  (hover zooms, fades and the banner change at once; the system's own
  setting does the same).
- **Keyboard:** the keys that do something, in the app and in the player
  (see [Keyboard](#keyboard)).
- **Library and metadata** (a development build only): the way to "Titles
  and matching" (TMDB key, matching, Needs review) and "Library index";
  Back leads from them to Settings. They also stand at the foot of the
  rail. See [Development and production builds](#development-and-production-builds).
- **Sources:** the way to Server Discovery.
- **Sync between PCs:** the sync folder, where it stands, **Sync now**,
  **Change…** and **Stop**
  (see [The user's data on several PCs](#the-users-data-on-several-pcs)).
- **Privacy and security:** what the app never does, "Clear history",
  and, in a production build that can ask for updates, what it knows
  about them with **Check now** and, when there is one, **Install…**
  (see [Updates from inside the app](#updates-from-inside-the-app)).

## Subtitles and audio tracks

- Subtitles are drawn by libmpv itself (libass), so styled ASS subtitles and
  picture-based ones (PGS, VobSub) work. While the control bar is showing
  they stand just above it (`lib/features/player/subtitle_place.dart`);
  a wide film that ends above the bar keeps them at its foot, since
  libmpv cannot draw them outside the picture.
- Size (50–200%) is saved; delay (±0.1 s steps) applies to the current video.
- Which tracks a video starts with follows Settings: **Default
  subtitles** asks mpv for that language (`slang`); a video without it
  gets the subtitles its file marks as the default, if any
  (`subs-fallback=default`; media_kit's own setting takes any subtitles
  there are), and "Off" starts without (`sid=no`). **Preferred audio**
  asks for the sound track in that language (`alang`); "Original" leaves
  the choice to the file. Both are only where a video starts: the
  panels change them while it plays. Checked that libmpv takes the
  options; a film with English and Hindi sound started in English with
  "Original" (2026-11-17).
- A sound track in a format libmpv has no decoder for says "cannot be
  played" in the list, and when libmpv picks one, the player switches to
  another track by itself (the same language if there is one) and says so
  (`lib/features/player/track_options.dart`). The libmpv of 2023 had none
  for Dolby TrueHD (or MLP), the first sound track of many 4K films; the
  build shipped since 2026-11-18 has one, not yet tried on a real file.
- A long track name is shown on up to three lines.
- What libmpv reports as an error goes away after 8 seconds once the video
  plays; it stays while nothing is playing.
- "Load external subtitle…" accepts a local `.srt`, `.ass`, `.ssa` or `.vtt`
  file up to 20 MB. The file is checked (type, regular file, size) and is only
  ever handed to the player as a subtitle.

## Fonts

Inter (interface) and Plus Jakarta Sans (titles) are bundled in
`assets/fonts` as variable fonts and declared in `pubspec.yaml`; nothing is
fetched at runtime. Sources, licences (OFL 1.1) and checksums are in
[assets/fonts/README.md](../assets/fonts/README.md). In code use
`DharaFonts.ui` / `DharaFonts.display`; a button `textStyle` replaces the
theme's, so name the family there explicitly.

## Design tokens and scale

`lib/theme/tokens.dart` holds every token of the approved prototype
(colours, text sizes, spacing, radii, shadows, motion, layout measures).
Sizes are written once, for a window 1280 wide, where one `rem` of the
prototype is 15 pixels. `test/theme/tokens_test.dart` reads the prototype's
token block and fails if a value differs or a token is missing.

`DharaScale` (`lib/theme/scale.dart`) sits above the app's navigator and
draws everything larger on wider windows, by the prototype's rule: 100% up
to 1280, about 118% at 1920, about 172% at 3840. Widths are in logical
pixels, so with Windows display scaling at 125% a 1920-pixel screen counts
as 1536 (107%). Text, artwork and spacing grow together; widgets never ask
for the window size to pick a font size.

## Shared widgets

`lib/widgets` holds the building blocks of the prototype, each drawn from
the tokens: `DharaButton` and `DharaIconButton`, `PillChip`,
`SegmentedPills`, `DharaBadge`, `DharaSwitch`, `GlassCard`, `Skeleton`
(the loading shimmer), `EmptyState`, `ToastHost` (short messages at the
bottom of the window) and `DharaLogo`. `page_parts.dart` has what the
working pages share: `PageHead`, `StatTile`, `NoticeBar`, `RowCard` (a
line of a list, a button if it can be opened), `DharaField` (the text
field) and `DharaDialog`.

Everything clickable is built on `Pressable`: it reacts to the mouse, is
reached by Tab and the arrow keys, is pressed by Enter or Space, and shows
the focus outline only while the keyboard is in use. Animations take no
time when the system asks for reduced motion.

`PlaceholderArt` draws a picture from a title's name, for titles without a
poster: a port of the prototype's generator, so the same name always gives
the same picture and nothing is downloaded. Icons are the rounded Material
icons that ship with Flutter, named in one place (`lib/widgets/icons.dart`).

### Keeping frames cheap

**The renderer.** Flutter's newer renderer, Impeller, runs on OpenGL ES
(through ANGLE) on Windows, and on the PC this app is made for that is
the slower choice by far. The Windows runner therefore switches it off
(`windows/runner/main.cpp`), and the app is drawn by Skia. Measured on
2026-11-16 (Ryzen 5 5500U with integrated graphics, the real library of
19,750 titles, window maximised at 1920×1020):

| | Impeller | Skia |
|---|---|---|
| start of the process to the first line of Dart | 1.6 to 1.7 s | 0.2 s |
| cold start of the release build (window on screen) | 2.1 to 2.4 s | 0.85 to 0.9 s (1.6 s the first time after a build) |
| memory after 12 s on Home (working set / private) | 524 / 684 MB | 136 / 219 MB |
| drawing a frame while the browse grid scrolls over rows it has shown | 8.2 ms (90% under 10.3) | 4.2 ms (90% under 5.5) |
| the same, into rows not shown before | 14.2 ms, 9% of frames over 16.7 ms, the worst 180 ms | 4.8 ms, 1% over, the worst 23 ms |

(The drawing times are from profile builds, read from the engine's
timeline; they include the wait for the display.) Look at this again when
Flutter drops Skia on Windows, or Impeller gets a Direct3D backend.

**What repeats on a page.** Under Impeller, every gradient that is drawn
costs about two render passes of its own, on every frame, and a blurred
shadow is filled pixel by pixel: a grid of 23 poster cards took 117
render passes a frame, 102 of them for the two fades on each card. What
repeats on a page therefore avoids both (it costs Skia less to begin
with, and nothing is lost by it):

- the fade over a card is a small picture made once and stretched over
  each card (`lib/widgets/shade.dart`); it is a gradient only until that
  picture exists
- a card has a shadow only while the pointer or the keyboard is on it
- the name on a card without a poster has an unblurred shadow
- artwork drawn for a title without a poster (several gradients) is drawn
  into a small image once it has been on screen for 0.4 s, and the image
  is shown from then on (`lib/widgets/placeholder_art.dart`; the 120 used
  last are kept, about 20 MB)
- an anime the library lacks is dimmed by a tinted box, not by `Opacity`

Under Impeller the same grid then took 36 passes a frame, and the work
per frame on the graphics side was about half. The rail and the title bar
still blur what is behind them.

`flutter run` starts a debug build, which builds new rows many times
slower than a release build does (frames of 40 ms and more while a grid
scrolls into new rows, against 2 to 5 ms in a profile build). For daily
use, run `flutter run --release`.

## Shell and window

`AppShell` (`lib/shell`) is the frame every page sits in: the app's own
title bar (Back, brand, search field, state of the servers, window
buttons), the navigation rail on the left, and the page between them. In
a production build the title bar also has a small pill beside the brand
while the app works on the library in the background, and an **Update**
pill once a newer version is known (see
[Installing, on a click](#installing-on-a-click)). The first
(`lib/shell/activity_chip.dart`): "Getting ready 45%", "Reading servers
12/29", "Reading names 30%", "Finding posters 75%", the first of them
that applies, with a ring that fills and a sentence for whoever points at
it. It is not there when nothing is being done, and it never spins, so it
asks for no frame while the numbers stand still. The
pages have a navigator of their own; no routing package is used. Home is
always the first page, a place of the rail opens on top of it and replaces
the place that was open, so Back always leads toward Home. The player is
not a page of the shell: it opens above it and takes the whole window.

The title bar and the rail are glass. A page may let artwork run on under
them, to the window's corner (`ArtUnderShell` in `lib/shell/page_bleed.dart`:
Home's banner, the backdrop of a title); while that artwork is at the top,
the bar is clear over it, and once the page has scrolled the bar blurs what
passes beneath. These two and the copies sheet are the only places that
blur what is behind them.

### Keyboard

Everything can be done without the mouse; Settings lists these keys too.

| Key | Action |
|---|---|
| Ctrl+K or / | Put the keyboard into the search field; the results follow what is typed |
| Enter or ↓ in the search field | Go to the first result, past the filters; the arrow keys walk on from there |
| Ctrl+O | Play a URL |
| Alt+← , the mouse's back button | Back |
| Esc | Leave a text field or close a dialog, otherwise Back |
| Tab, arrow keys, Enter / Space | Move between and press buttons, cards and rows |
| Page Up, Page Down, Home, End | Scroll the page, wherever the keyboard is (`lib/shell/page_keys.dart`); in a text field Home and End move the caret |

Tab goes through a page first, then the title bar, then the rail. On
Settings it walks the list on the left before the settings themselves.
What takes the keyboard is scrolled into view, and Back returns it to the
card or row it left from. The player has its own keys (see
[Player keyboard shortcuts](#player-keyboard-shortcuts)).

On Windows the app draws the title bar itself. The runner
(`windows/runner/flutter_window.cpp`) takes the caption out of the window
frame when the app asks for it over the `dhara/window` channel and keeps
the system's left, right and bottom borders, so resizing, snapping, the
shadow and the rounded corners stay the system's. Moving the window, the
top resize edge and the three window buttons are the app's
(`lib/core/window`); while the player is open, its top strip takes that
role. No window package is used. If the runner does not answer (another
system, or a failure), the system's title bar stays and the app draws no
window buttons. The window cannot be made smaller than 940 by 560.

Not done: the snap layouts fly-out of Windows 11 over the maximize button
(Win+Z and dragging to a screen edge work), and the window cannot be moved
while a dialog is open.

### Trying a build without touching the real data

A build made with `--dart-define=DHARA_DATA_DIR=<folder>` keeps its
library, sources and pictures in that folder, its settings in memory, and
neither reads nor writes the TMDB key in Windows Credential Manager. A
build made without it has no such switch.

```powershell
flutter run -d windows --dart-define=DHARA_DATA_DIR=D:\tmp\dhara-test
```

## Sources

A source is one BDIX media server (`lib/features/sources/source.dart`). The
app ships a starter list, [assets/sources](../assets/sources/README.md), which
also documents the JSON format and what the parser checks. Beside it lies
`candidate_sources.json`: 415 servers left of 619 taken from a public list
on 2026-11-20, sorted once after a test run (that README says what went
and why). They are loaded after the starter list. A test of the whole list
found one new media server among them; see [ROADMAP.md](ROADMAP.md) for
what that means.

`SourceStore` keeps the starter list with the user's changes on top and
saves **only the changes** (added or edited sources, removed starter ids,
enabled ids) plus the last test result of each source to
`%APPDATA%\com.dhara\dhara\sources.json`. Untouched starter entries
therefore keep following the starter list across app updates. Nothing is
enabled by default. A damaged saved file is renamed to `sources.json.bad`
and the app carries on with the starter list; if the data folder cannot be
found, changes last for that run only.

Source lists never hold passwords: URLs with a user name or password are
refused.

The data folder is asked for through `path_provider_platform_interface`,
which `shared_preferences` already brings along with its Windows and Linux
implementations. The usual `path_provider` front package would add about a
dozen packages for platforms this app does not target; switch to it if
macOS support is added.

### Talking to servers

Everything the app fetches from a source goes through `SafeHttpClient`
(`lib/core/net/safe_http_client.dart`), built on `dart:io` with no extra
package:

- `http`/`https` only, and only to hosts the caller allows (the configured
  sources). Private addresses are not blocked; BDIX servers live there.
- Redirects are followed by hand, at most 5, and only to the first host or
  another allowed one. Request headers are not passed on to another host.
- One total time limit (15 s) and one size limit (4 MB, counted after
  decompression) per request; folder pages get 8 MB.
- No cookies, no proxy settings, and error messages never contain a URL.
- What it sends goes out with its length, in one piece: JSON
  (`postJson`), a form (`postForm`), or bytes as they are (`postBytes`,
  `patchBytes`). None of these follows a redirect, so a body reaches the
  host that was asked and nobody else. The form and the bytes are there
  for the sign-in to Google Drive ([ROADMAP.md](ROADMAP.md), point 9);
  nothing in the app calls them yet.

### Adapters

One adapter per server type, all behind `SourceAdapter.list(folder)`
(`lib/features/sources/adapters`). An adapter only returns entries directly
inside the folder it was asked for: links to other hosts, other schemes,
upper levels or names hiding a `/` are dropped. Server HTML is parsed with
`package:html` and never rendered or run.

| Type | Adapter | Checked against |
|---|---|---|
| `directory_listing` | `DirectoryListingAdapter`: Apache (table and plain), nginx, IIS | real Apache and IIS pages; nginx and IIS-with-dates pages written by hand |
| `h5ai` | `H5aiAdapter`: reads the plain table every h5ai page carries | real DhakaFlix and CircleFTP pages |
| `emby`, `jellyfin` | `EmbyAdapter`: signs in (guest user by default) and reads the library API | a real Emby 4.8.5 server (2026-11-13): guest sign-in, library listing, item fields and the stream address. The automated tests use a stand-in server. **Jellyfin has not been tried on a real server** |
| `flixhub` | `FlixHubAdapter`: the website flixhub.net. It has no folders, so the adapter makes them up: "Movies" (every film a file, read from the site's paged list) and "TV Shows" (a folder a show, a file an episode). Of a page only the name in a card's link is used; the addresses are put together by the adapter | cut-down real pages (`test/fixtures/flixhub`), and the real site on 2026-11-21: 1,897 films in ten seconds, 115 shows. **Not yet tried:** indexing and playing in the app |
| `khulnaplex` | `KhulnaplexAdapter`: the website khulnaplex.net. "Movies" and "TV Shows" hold a folder for every card of the site's numbered pages; a film's folder holds its one file, a show's a folder for each episode with its one file. Every film and episode is a page of its own to read; such a folder carries one fixed date, so the crawler reads it once (and again on a full crawl). The address of the video is taken from the page only if it is a video file of the site itself | cut-down real pages (`test/fixtures/khulnaplex`), and the real site on 2026-11-21: 1,252 films listed in eleven seconds, 113 shows, a film's page in a seventh of a second. **Not yet tried:** indexing and playing in the app |
| `custom_site` | none: every other website | |

The sample pages are in `test/fixtures` (see
[test/fixtures/listings/README.md](../test/fixtures/listings/README.md)).

### Server Discovery (BDIX Tester)

Open it from the rail, or by a click on the server count in the title bar. It lists every source with what the last
test found and offers:

- **Test all** (or "Test now" on one row), and **Enable all reachable**,
  which switches on every source the app could read. Custom websites answer
  but stay off: there is no adapter for them yet. One can still be switched
  on by hand; the app then says that nothing of it will be in the library,
  and Library index lists it as a website it cannot read.
- **Linked servers**, in the menu of a website whose test found links to
  other hosts. Some entries are an operator's front page with no videos of
  its own (FTPmedia at `http://10.1.1.1/` is one: it points to five other
  servers). The row says "Links to 5 other servers"; the dialog lists them
  by what the page calls them, says which are in the list already, and
  "Add as source" opens the usual form filled in. A linked server is only
  named, never contacted, until it is a source of its own and tested.
- **Add source**, and Edit / Remove from a row's menu. The form uses the
  same checks as the list parser.
- **Import** and **Export** of the list as JSON. An import shows how many
  sources are new or changed before anything happens, never enables
  anything, and switches off a source it replaces until that is tested
  again. An export does not say which sources are enabled.

Enabled sources are tested again when the app starts once their last test
is a week old, so dead servers get marked. Nothing is switched off
automatically.

`SourceTester.testAll(sources)` (`lib/features/sources/source_tester.dart`)
fetches the first page of every base URL, sixteen sources at a time, and
reports each source as soon as it is done:

- reachable or not, and the response time ("ping")
- the detected server type, whatever the list claims: h5ai, folder listing,
  Emby/Jellyfin (asked through its public info address), or "other website"
- the server software, how many entries the first page lists and the first
  few names
- for an "other website": its title and the other servers it links to
  (`portalLinks` in `lib/features/sources/portal_links.dart`: `http`/`https`
  links to another host, the first per host, at most 12)
- for anything unusable, the reason in plain English

A source is *readable* when it answered, an adapter exists for what it
turned out to be, and listing it worked. Each run uses an HTTP client that
only knows the hosts of the sources being tested: no port scanning, no
address sweeps, and a redirect to any other host is refused.

When a run ends, a readable source whose list entry names another type
gets the type the test found (`SourceStore.correctTypes`): the type picks
the adapter, and the candidates come without one. Its test result and
whether it is enabled stay as they are. For a starter source or a
candidate only the type is saved (`types` in `sources.json`), so the
source goes on following the shipped list and goes when the list drops it. A page the app could not read
changes nothing. Server Discovery filters its list by All, Reachable,
Readable, Unreachable, Never tested and Enabled, and by what is typed into
its search field: every word must be in a server's name, operator, ISP or
one of its addresses.

Emby/Jellyfin video URLs need the session token as a request header; the
player and the live ping send it (see
[Files of Emby and Jellyfin servers](#files-of-emby-and-jellyfin-servers)).
Known gap: `https` servers with self-signed certificates are refused.

## Home

Home (`lib/features/home`) starts with a banner of up to five featured
titles (the newest well rated films and shows that have a backdrop; the
same five for a whole day), then Continue Watching, then the library as
rows of posters, each row scrolling sideways: Recently Added, Movies,
Series, Anime and Top Rated. A row with nothing in it is left out, and so
is the banner when no title has a backdrop (no TMDB key yet).

- The banner moves on every nine seconds, holds while the pointer is over
  it, and does not move when animations are switched off. Its small
  pictures pick a title. Play (or Resume) plays without asking for a copy,
  My List keeps the title, the round button opens its page.
- Continue Watching lists the videos left unfinished, a film or show once,
  with how much is left. A click plays it on; for an episode the ones
  after it follow. A video played from a pasted address is listed too.

| Row | What is in it |
|---|---|
| Recently Added | Titles by their newest video: the date the server gives the file, or else when the app first saw it. A date later than that is not believed |
| Movies, Series | The newest year first; within a year, the ones most people voted on |
| Anime | Animation from Japan (TMDB genre and language), and what AniList knows |
| Top Rated | By TMDB rating, both kinds; only titles with at least 300 votes |

- Only titles with a video on an **enabled** server are shown, and a card
  counts only those videos.
- Titles TMDB was asked about and does not know are left to search; titles
  not looked up yet are shown, with artwork drawn from their name. So Home
  works without a TMDB key, and says once where posters would come from.
- A card shows the best quality any of its videos has and the rating; under
  the pointer (or the keyboard) it also shows year, genres and how many
  copies or episodes there are. A click opens the [title page](#title-page).
- With nothing to show, a development build's Home lists the three steps
  that fill the library (servers, index, TMDB key) and where each stands.
  A production build's says how far its first start is with making the
  library ready, or what went wrong with that
  (see [The first start of a production build](#the-first-start-of-a-production-build));
  with neither to say, that there is nothing to watch yet, and leads to
  Server Discovery.
- `HomeController` reads all of it in the library isolate, keeps it in
  memory so that Home opens at once, and reads again when sources are
  switched, names were read or titles were matched (at most every 12 s
  while a matching run is under way).
- The rows walk an index in the order they are shown in and stop when they
  are full. In the automated test, all of Home is read from 100,000 videos
  (20,000 titles) in 10 to 30 ms on the development PC, the slower end
  while other tests run beside it (the aim was 50 ms). On the real library
  (23,393 videos, 19,750 titles, three servers) it takes about 11 ms.
- Posters are fetched in TMDB's `w342` size, decoded no larger than they
  are drawn, and not asked for while a row is being flung. Cards never blur
  what is behind them.

## Title page

The page of a film or show (`lib/features/details`): backdrop under soft
glass, poster, rating, year, genres, description, Play and My List, a few
facts, and "More like this" (same kind and first genre; for a title without
genres, about the same year and language).

- **A film** lists every copy the enabled servers hold: server, file,
  quality, size and its **live ping**: as the list comes up, each copy's
  server is asked for that file, and the list is put in order by the
  answers (see [Live ping](#live-ping)). "Ping again" asks once more.
- **A show** lists its episodes by season (only those a server holds), with
  TMDB's name, still and description where it has them, and marks what was
  watched. A click plays the episode; the chip at its end opens a side
  sheet with that episode's copies. Videos that are no episode, trailers
  and samples are listed apart.
- **Which copy plays** when none is picked
  (`lib/features/playback/copy_choice.dart`): one on a server that answers
  (a live ping where there is one, else its last test), then the quality
  that suits the **Preferred quality** of Settings best, then the quicker
  server, then the larger file. "Auto (best)" takes the sharpest; a named
  quality takes that one, then the nearest below it, then the nearest
  above.
- **What Play plays** (`lib/features/details/next_to_play.dart`): the video
  watched last if it was left unfinished; after an episode that ended, the
  next one; otherwise the film, or the first episode. After an episode the
  following ones are queued, and the player counts down to the next as
  before. Each video is then played from its fastest copy (see
  [Starting on the fastest copy](#starting-on-the-fastest-copy)); a row of
  the copies list plays that very copy. The player shows the title
  ("The Bay · S1 · E2 · …") instead of the file name.
- "Fix match" opens the same dialog as Needs review, for any title.
- Director (or creators), cast, genres and length show once TMDB's page of
  the title was read (see [Film details](#film-details)).
- Not there yet: the subtitles a copy has.

## Search and browse

One page (`lib/features/browse`) is the search and the way to browse
Movies and Series: what is typed into the title bar and the filters on the
page narrow one grid of posters as they change. The rail's Movies and
Series open it with the type set.

- **What is found:** every film and show with a video on an enabled server,
  also the ones TMDB does not know (artwork drawn from the name); only what
  was set aside by hand is left out. Videos that are neither (clips, songs)
  are found by file name on the Library index screen, as before.
- **Search** is over the titles' names (and original names) with SQLite
  FTS5: every word must match, the last one as a prefix. What is typed is
  quoted, so it cannot act as query syntax.
- **Filters:** type (All, Movies, Series, Anime), quality (has a copy at
  least that sharp on an enabled server), TMDB rating (7+, 8+), year (this
  year, the two before, or older), and genres (all of the chosen ones).
  **Order:** relevance (with a search; otherwise newest), rating, newest,
  A–Z.
- The "Filters" button beside the heading folds the filters away and
  brings them back; folded, they still count, and the button says how many
  are on ("Filters · 2"). Which way they were left is kept in the settings.
- A query is answered with the ids of all titles that fit, so the grid
  knows its length at once; the cards are read sixty at a time as the grid
  scrolls, and only those in view are built.
- Typing waits 120 ms for the next key before it asks; a filter asks at
  once; only the latest answer counts. A search typed on another page
  starts over everything: the filters of the last browse are taken off.
- Measured in the automated test, on 20,000 titles with 100,000 videos, on
  the development PC: a search 20 to 25 ms, listing everything 35 to 45 ms,
  several filters at once about 40 ms, a page of 60 cards about 1 ms (the
  aims were 100 ms for a search and 20 ms for a page).
- On a copy of the real library (23,393 videos, 19,750 titles), best of
  five: a search for a name ("spider man") 0.3 ms, for one letter 32 ms,
  three filters at once 17 ms, listing everything 66 ms, a title page
  13 ms. Before two changes the same took 57, 83, 91, 73 and 36 ms:
  how many titles there are in all, and which genres, is now asked once
  and again only when the library has changed (counting took longer than
  searching), and SQLite may keep 16 MB of the file in memory instead of
  2 MB. The very first read after the PC starts waits for the disk and
  took over a second in one measurement.

## Library index

The index is the list of every video on the enabled servers, kept so that
search is instant and nothing has to be asked of a server while browsing.

### Library database

`%APPDATA%\com.dhara\dhara\library.db` is one SQLite file
(`lib/core/db/library_db.dart`): the crawl state of each source, every
folder (which is also the crawl queue), the video files, their subtitles, a
full-text index (FTS5) over file names and folder paths, the playback
positions, since schema version 2 the titles those videos are copies
of (see [Titles and metadata](#titles-and-metadata)), and since version 3
My List, the watch history and the indexes Home reads by, since
version 4 who made a title and when TMDB's page of it was read, and since
versions 5 and 6 the same in less room (below), and since version 7
(2026-11-26) what the user took out of the history and off My List, with
when (see [The user's data on several PCs](#the-users-data-on-several-pcs)),
and since version 8 (2026-12-10) the videos saved to the disk (see
[Downloads](#downloads)).
A database of an
older version is upgraded in place and keeps what it holds (from version 2:
the unfinished videos start the history). **A build older than the file
cannot open it:** it runs with an empty index for that run and leaves the
file alone. The schema carries a version; a file made by a newer version of
the app is refused and left untouched, and a damaged file is set aside as
`library.db.bad` and replaced, since the index can be crawled again. If no
database can be opened at all (the file is not reachable, or SQLite itself
did not load), the app still starts, without index and search, and the
Library index screen says so.

SQLite comes from the `sqlite3` package (pinned), which bundles the native
library through its build hook: at build time it downloads the prebuilt
`sqlite3.dll` of that release from GitHub and checks it against a SHA-256
held in the package. Nothing else needs installing, and `sqlite3_flutter_libs`
is not used. To update SQLite, raise the `sqlite3` version in `pubspec.yaml`;
`test/core/db/library_db_test.dart` checks that FTS5 is still there.

**Size (schema versions 5 and 6, 2026-11-21).** With 577,000 videos and
86,000 titles the file was 768 MB. Version 5 brought a copy of it to
465 MB in 31 seconds, version 6 the user's own 476 MB to 406 MB in 14
seconds; searches, the history and a title page read as fast as before.
What changed:

- *Finding a video by its address* (the history does) took an index over
  every address: 120 MB, a second copy of them all. Now `files.url_key` is
  indexed, a 48-bit number made from the address (`urlKey`, FNV-1a; SQL
  knows it as `dhara_url_key`): 9 MB. Two addresses can share a number,
  so a query compares the address too.
- *The addresses themselves* (version 6). Four videos in five have an
  address that starts with the address of their folder, which the folder's
  row holds already; `files.url` keeps only what follows (38 million
  characters in place of 89 million). An address that does not start so
  (a file of an Emby server) is kept whole and told by its `://`. A video
  is put in with its whole address; the trigger `files_address` cuts it
  short and notes its number. Queries read the whole address with
  `fileUrlSql('f', 'd')`, or `fileUrlAloneSql` where only `files` is at
  hand. Checked on the copy: for all 577,063 videos the number kept is the
  number of the address put together again.
- *The search index over file names* (`files_fts`, used by the Library
  index page) kept where in a name each word stands: 137 MB. With
  `detail = none` it keeps only which words a name has: 36 MB. It can no
  longer be asked for words in a row or in one column, so its queries name
  every word by itself (`ftsWordsQueryFor`). The index over titles, which
  the app's search uses, is small and unchanged.
- *The providers' answers* (`metadata_cache`, 89,000 of them) are deflated
  (`dhara_pack` and `dhara_unpack`) and lie in an ordinary table: 103 MB
  became about 40.
- *Free space.* What deleting leaves empty stayed in the file for good
  (260 MB at one point). The upgrade writes the file anew once (`VACUUM`),
  and from then on `LibraryDb.releaseFreeSpace` gives empty pages back
  after a source is removed and at the end of every crawl
  (`auto_vacuum = INCREMENTAL`).

Two things follow. A program other than the app cannot read the `files`
table unless it defines `dhara_url_key` (SQLite calls the schema malformed
otherwise). And the first start after the upgrade takes about half a
minute on a large library, during which Home shows its loading state.

`package:sqlite3` is synchronous, so the database lives in a background
isolate that holds the only connection (`lib/core/db/library_isolate.dart`).
The UI sends it work as top-level functions and never touches SQLite or
parses a folder page itself. All SQL takes its values as parameters.

### Crawler

`Crawler` (`lib/features/indexer/crawler.dart`) walks the folders of the
enabled sources through their adapters and keeps the index in step
(`IndexStore`, `lib/features/indexer/index_store.dart`):

- **What is kept:** files with a video extension (`mkv`, `mp4`, `m4v`,
  `avi`, `mov`, `webm`, `ts`, `m2ts`, `mpg`, `mpeg`, `wmv`, `flv`) and the
  subtitle files (`srt`, `ass`, `ssa`, `vtt`) that belong to one by name, in
  the same folder or in a `Subs` folder next to it. Everything else is
  ignored: never stored, never fetched.
- **Polite:** two folders of a source at a time, sources on one host in
  turn, six hosts side by side. A timeout, a connection error or a 408, 429
  or 5xx answer is tried again after 2 s and 8 s. After three folders in a
  row failed that way the source is left for the next run.
- **Limits:** 12 levels below a base URL, 50,000 folders per source, 20,000
  entries per folder, 15 s and 8 MB per folder page.
- **Allowed hosts:** the crawl's HTTP client only knows the hosts of the
  sources being crawled; a redirect or link elsewhere is refused. An
  Emby/Jellyfin session token stays in the isolate's memory and is never
  written to the database.
- **Incremental:** everything is saved folder by folder, so a crawl that
  was stopped (or the app closed) carries on where it was. A later crawl
  starts at the base URLs again but does not re-read a folder that held no
  folders last time and still shows the same date. Files and folders are
  removed from the index only after the folder that held them was read
  successfully and no longer lists them; a folder that cannot be read keeps
  what the index has.
- **Sources:** a disabled source keeps its files but is left out of search;
  a source removed from the list is removed from the index.

### Library index screen

A development build's page: open it from the rail or from Settings. It
lists the enabled servers with what the
index holds of each, shows the progress of a crawl, and offers **Update
index**, **Stop** and **Full re-check** (reads every folder again, also
those that look unchanged), and **Write snapshot** and **Read snapshot** (see
[Library snapshot](#library-snapshot)). An enabled source without an
adapter (a custom website) is listed too, as one the app cannot read: it is not crawled and
not counted in "Servers indexed". The search box searches file names and
folder paths while you type (every word must match, the last one may be
unfinished); a result opens in the player. Titles are looked for on the
Search page; this box is for finding a file.

Once the index has been built, the app brings it up to date by itself: 15
seconds after start-up, if an enabled server was last crawled to the end
more than a day ago. The very first crawl only starts when you ask for it.

A production build has no such page. Once its first start has made it
ready it looks every hour, for as long as it runs, whether an enabled
server was last read to the end more than a day ago
(`IndexController.keepFresh`), and reads the enabled servers again if so:
the same crawl, which passes over folders that have not changed. After a
first start that is at once, because the times in a snapshot are those of
the development build's crawls. What it finds gets its names read and,
with a key, is looked up, and Home follows. The pill in the title bar is
all that shows of it; closing the app stops it, and the next start goes
on from there. An empty library is still only read when the user asks
("Read the servers" on Home).

Tried on 2026-11-24 with a real production build that had just fetched
the user's snapshot: 15 seconds after Home appeared the pill said "Reading
servers", 22 of 28 were done within a minute and 27 after three, and the
library had 5,818 videos more than the snapshot. The last server was
still being read when the copy was closed.

Measured with the automated tests: search over 100,000 files answers in
under 30 ms, and writing 100,000 files takes about 5 s.

Known gaps:

- Servers that give no dates (the ICC FTP IIS servers) are read in full on
  every crawl.
- A change inside a folder that does not change the folder's date (a file
  replaced under the same name, a new subtitle in `Subs`) is only noticed
  by a full re-check.
- Subtitles kept in one folder per episode (`Subs/<episode>/English.srt`)
  are not linked to their videos.
- In this screen's search the same file on two servers is two entries; the
  Search page has them under one title. The Emby server at
  `146.196.48.9` holds the same files as the folder-listing source
  `146.196.48.10`, so with both enabled every film of theirs has two
  copies.
- The 16 custom websites in the starter list have no adapter and are not
  indexed ([ROADMAP.md](ROADMAP.md) says what each of them is). FTPmedia (`http://10.1.1.1/`) was looked at on 2026-11-16: it is
  a front page with no media, so no adapter can read it; what it links to
  can be added from Server Discovery. Its "Media Live Movies" server
  (`http://10.50.50.51/`) did not answer from the connection it was tried
  on.

### Library snapshot

What a production build starts from: the library of a development build,
written to one file. **Write snapshot** on the Library index page asks
where to save it (`dhara-library.snapshot.gz` is suggested) and says how
far it is; the button waits while a crawl, the reading of file names or a
run of matching is changing the library.

The file is gzip over JSON lines (`lib/features/snapshot/`):

- the first line names the format (`dhara-library-snapshot`, version 1),
  the schema and the app that wrote it, and how many rows each table has;
- a line `{"table": …, "columns": […]}` starts a table, and every row of it
  is one array in the order of those columns. A reader takes the tables and
  columns it knows, so a later version can add some without a new format;
- the last line is `{"end": true, "rows": n}`: a file without it was cut
  short.

In it: `sources` (which servers were read, and when), `folders`, `files`,
`subtitles`, `titles` (with what TMDB and AniList said of them),
`title_keys`, `seasons`, `episodes` and `file_meta`. Not in it, because
only this PC should know: what was watched and where it was left, My List,
the kept answers of the metadata providers, the errors of crawls, and
which servers are switched on. It is written under `<name>.part` and gets
its name once it is whole.

Measured on the user's library on 2026-11-24 (577,233 videos, 183,102
folders, 90,201 titles, 228,563 episodes; 1.81 million rows): 76.6 MB,
written in 14 seconds. Unpacked it is 319 MB, a third of it the videos.
The highest gzip level saves one megabyte and takes six seconds more, so
the usual one is used.

**Reading one.** `readSnapshot` fills an **empty** library from such a file
(a library that holds a server or a title is left as it is). A development
build has **Read snapshot** on the Library index page for trying it: start
a copy with its own data folder (see
[Trying a build without touching the real data](#trying-a-build-without-touching-the-real-data)),
whose library is empty, and pick the file. A production build does the
same by itself when it first starts (below).

A snapshot comes from the internet, so it is read like the answer of a
server (BRIEF section 7, Untrusted input):

- only the tables and columns of `snapshot_format.dart` are read; every
  value is checked for its type, size and range, and the database's own
  strict types, checks and foreign keys apply. A row that fails is left
  out and counted, and so is every row that points at it;
- a server is taken only if the source list has it; the folder a crawl
  starts from only if it is a base URL of that server; every other
  folder, every video and every subtitle only if it lies on a server
  (scheme, host and port) of its source, written the one way an address is
  written. A video's address is checked whole, after what the library
  keeps of it is put behind the address of its folder;
- pictures are taken as paths of TMDB's image server in the one shape
  those have, or not at all;
- a line may be 64 KB long, the whole 4 GB unpacked and 20 million rows;
- a file that does not hold together (not gzip, no first or last line,
  another number of rows than the last line says, something that is
  neither a table nor a row) is refused as a whole, and what was read of
  it is taken out of the library again.

Rows are written 16,000 to a transaction, and between two of those other
work on the library gets its turn. Measured on the snapshot above: all
1,813,681 rows taken and none left out, in about a minute and a half
(1:29 to 1:43; with one transaction per 1,500 rows it was 1:43 to 2:13).
Three quarters of that go to the videos, each of which is put into the
search index; a larger SQLite cache changed nothing. The library file
that comes of it is 414 MB.

### The first start of a production build

A production build makes itself ready the first time it starts, with
nothing for the user to do (`FirstStartController`,
`lib/features/snapshot/first_start_controller.dart`). Two things happen at
the same time, and Home says how far they are ("Getting your library
ready"):

- **The library is fetched and read.** A snapshot that came in the
  installer (`-SnapshotFile`, see [Installer](#installer)) is read where
  it lies. Otherwise the snapshot comes from the one
  address the build was given (`DHARA_SNAPSHOT_URL`), is saved as
  `library.snapshot.gz` in the data
  folder (under `.part` until it is whole), read into the library as
  above and removed. `SnapshotFetcher` asks that address and no other: a
  redirect to another host is refused, the request carries no cookie and
  nothing about the user or the library, the file may be 512 MB at most,
  and the fetch gives up when nothing has arrived for 30 seconds. An
  answer that is not the file (another status, a page, something that
  does not start like gzip) counts as "not there". The body goes to the
  disk as it arrives (`SafeHttpClient.download`).
- **The servers are found.** The servers of the starter list that were
  checked by hand are tested like a run of the BDIX Tester, at their
  listed addresses only, and the ones the app can read are switched on.
  The unchecked candidates and the websites without an adapter are not
  asked.

It only acts on what is not there yet: a library that holds a server or a
title is left alone; the servers are not tested once one of them is
switched on; and once a snapshot was read (`library.snapshotReadAt` in the
settings) none is fetched again unless the user asks. So on a PC where
Dhara is in use, a production build does none of this.

When it goes wrong, Home says what and offers **Try again**, **Read the
servers** (the crawl a development build starts by hand; it takes much
longer, and the titles appear when it is done) and Server Discovery. A
build made without an address fetches nothing and only finds the servers.

A reading that is cut off (the app is closed, the PC goes off) leaves the
library marked: while a snapshot is read, `PRAGMA application_id` of
`library.db` holds a number, 0 at all other times. Every build looks for
it as it starts (`removeCutOffSnapshot`, before anything else uses the
library) and takes the half-read rows out, so the next first start begins
with an empty library; the file that was fetched is still there and is
read without asking for it again. Taking out half a library takes a while,
and the window only opens after it: more than nine seconds for 320,000
videos.

While a snapshot is read the library is held (`IndexController.hold`):
no crawl starts and no file names are read until it is in, because both
would write into the tables the snapshot is filling.

A release asset on GitHub cannot be the address yet: GitHub answers with
a redirect to another host, which the fetcher refuses.

**Tried on 2026-11-24.** With the automated tests: the whole first start
against a web server on this PC (fetching, reading, the servers, every
failure above). With a real production build, release, with a data folder
of its own and the user's snapshot of 76 MB laid into it as a fetch would
leave it:

- started on the empty folder, it found 29 servers from this connection
  and switched them on within seconds, read the snapshot in under two
  minutes with Home saying how far it was, and then showed Home with its
  banner and rows. Nobody touched it. The library held exactly what the
  snapshot holds (577,233 videos, 90,201 titles, 28 servers);
- killed in the middle of the reading (322,856 videos in), the library
  carried the mark; started again, it took the half out, read the file
  again and ended with the same full library and no mark.

- built with the address of the user's snapshot on Google Drive (given on
  2026-11-24) and started on an empty folder, it fetched the 76.65 MB from
  Drive in seconds, read them and showed Home: 577,306 videos, 90,228
  titles, 29 servers switched on, in about a minute and a half from the
  start, with nobody touching it.

- made by `tool/package.ps1` itself, with `-SnapshotUrl` and with
  `-SnapshotFile`: see [Installer](#installer).

**Not tried:** a second PC, and so an installer that is run on a PC where
Dhara never was.

## Updates from inside the app

Under way since 2026-11-25; the plan and what is done are in
[ROADMAP.md](ROADMAP.md), point 2. A production build asks and says whether a
newer version exists, and on the user's click fetches its installer,
checks it, starts it and closes. All of it is tested piece by piece; the
whole way with a real installer from a real address has **not been
tried** yet. The steps for making a release that updates are in the
[README](../README.md#building-it); the list for trying it by hand, with
a test copy and a key made for the test, is section 6 of
[manual-test.bn.md](manual-test.bn.md).

### Checking a signature

An update is believed because it is signed, not because of where it comes
from. `lib/features/update/update_signature.dart` has the two things that
takes:

- `Sha256` (`sha256Of` for bytes at hand): the SHA-256 of something that
  comes piece by piece, such as a file too large for memory.
- `UpdateKey`: the public half of the signing key (a point of the curve
  P-256, its X and Y as 64 bytes in base64), and `signed(message,
  signature)`, which says whether a signature was made over that message
  with the private half. A signature is ECDSA over the SHA-256 of the
  message, as the two numbers r and s, 32 bytes each: what .NET's
  `SignData` writes, so PowerShell 7 can make one with nothing installed.

Both are done by Windows itself (CNG, `bcrypt.dll`, called through
`dart:ffi`). Dart's own libraries have neither, the `win32` package does
not bind these functions, and a package for it would be the app's first
piece of cryptography written in Dart; so the nine functions used are
bound in that one file, and `test/security/code_rules_test.dart` names it
as the second place that calls native code (the first keeps the TMDB key)
and `bcrypt.dll` as the only library opened by name. The check is
Windows-only, as the installer is.

Why this kind of signature: Windows has P-256 built in on every version
the app runs on; Ed25519 it has not, and a signature Windows checks by
itself (Authenticode) needs a bought certificate.

Tested (`test/features/update/update_signature_test.dart`): the digests
the SHA-256 standard gives; two published signatures (RFC 6979, A.2.5),
so the check is held against something this PC did not make; and key
pairs Windows makes inside the test (`test/support/update_keys.dart`,
in memory only, never written), whose signatures fit their message and
key, and do not fit after one bit of the message or of the signature is
another, with another key, or in another length.

### The update notice

What the app will ask for is a small file, the **update notice**
(`lib/features/update/update_notice.dart`):

```json
{"dhara_update": 1, "signed": "<base64>", "signature": "<base64>"}
```

`signed` holds, as UTF-8, what the notice says, and `signature` the
signature over exactly those bytes:

```json
{"version": "1.2.0", "installer": "https://…", "size": 50651234,
 "sha256": "<64 hex digits>", "notes": "What is new."}
```

`readUpdateNotice` treats it as untrusted input, in this order:

1. More than 64 KB, no JSON object, or not these three fields in their
   types: **not a notice** (a page that asks to sign in ends here).
   Nothing of it goes to the signature check.
2. The signature is checked over the bytes of `signed` as they came. If
   it does not fit the key: **not signed**, whatever the bytes say. They
   are not read as content before this.
3. What was signed is then still taken apart strictly, and is **not
   usable** if it is a kind of notice this version does not know
   (`dhara_update` other than 1), if a field is missing or of another
   type, if the version is not three numbers, the size is not between 1
   byte and 1 GB, the digest is not 64 lower-case hex digits, or the
   installer's address is not an https address on the very host and port
   the notice was asked from (no user name, no fragment, at most 2,000
   characters). So a notice cannot send the app to another host, to plain
   http or to a file of this PC, even a signed one.

The notes are kept as plain text: control characters become spaces, and
4,000 characters are kept at most. Fields this version does not know are
passed over, so a later version can say more.

Because the version, the size and the digest are inside what is signed,
the signature on the notice is also the signature on the installer: a
file that is not that long or has another SHA-256 is not the installer.
And an older notice, which is signed just as well, names an older
version, which the app will not take for a newer one (`AppVersion`
compares the three numbers).

### Signing an update

`tool/sign-update.ps1` makes the key pair, once, and the notice for each
release. It needs PowerShell 7 and nothing else: the signing is .NET's.

```powershell
pwsh tool/sign-update.ps1 -NewKey D:\keys\dhara-update
```

writes `dhara-update.private.pem` (the private half, PKCS#8, not
encrypted) and `dhara-update.public.txt` (the public half as the app
takes it). It refuses a place inside the repository and never writes over
a key that is there: a key that is replaced cannot sign for the copies
that were built with the old one.

```powershell
pwsh tool/sign-update.ps1 -Installer dist\Dhara-Setup-1.2.0.exe -InstallerLink "<link of the uploaded installer>" -KeyFile D:\keys\dhara-update.private.pem -Notes "What is new."
```

writes `dist\dhara-update.json`. The link is an https address or a Google
Drive share link, turned into the address Drive hands the file out at, as
for `-SnapshotUrl` (both scripts share `tool/download-address.ps1`). The
version is read from the installer (Inno Setup writes it in) unless
`-Version` says it. Before it signs, the script fetches what lies at the
link once, the way the app will (no cookie, no redirect followed), and
holds its length and SHA-256 against the installer; if another file lies
there (the notice's own link given by mistake, an installer built anew
after the upload, a file that is not shared) it says what it found and
signs nothing. `-NoCheck` leaves that out. The script checks its own
signature before it writes anything, prints the public half the notice is
signed for, never prints the private one, and uploads nothing.

**No real key exists yet.** The PC is to be set up anew first (see
[Installer](#installer), "How far to trust it"); until then every key is
made inside a test and gone with it.

Tested (`test/features/update/update_notice_test.dart`): every refusal
above with a stand-in for the signature check; with key pairs made in
the test, that a notice signed with another key or changed after signing
is refused; and the script itself, run by the test in a temporary
folder: the notice it writes is taken by `readUpdateNotice` with the
public half it wrote, and not with another key; it refuses a key inside
the repository, a second key under the same name, a link that is not
https, a version that is none, the public half as a signing key, and a
link at which nothing answers.

### Asking whether a newer version exists

Only a production build does, and only one that was built with both an
address to ask and the public half of the key (`_updateController` in
`lib/main.dart`; see [Installer](#installer) for `-UpdateUrl` and
`-UpdateKeyFile`). A development build, a build without the two, and a
build on another system than Windows have nothing that asks.

- `UpdateChecker` (`lib/features/update/update_checker.dart`) fetches
  the update notice from that one address: https only, its client knows
  that host and no other (a redirect elsewhere is refused), 64 KB and 20
  seconds at most. The request is a plain GET without a cookie, a
  parameter or a header of its own: it says nothing about the user, the
  library or the version that is installed. Anything but a "200 OK" with
  a notice that passes `readUpdateNotice` is no notice.
- `UpdateController` (`update_controller.dart`) asks by itself once a
  day at most: 30 seconds after the app started, if the last asking is a
  day old, and it looks every hour whether it is. The time of an asking
  is noted before the answer comes (`update.askedAt` in the settings),
  so an asking that failed counts too and is not made again and again.
  **Check now** in Settings asks at once.
- A notice that names a version newer than this copy is kept as it came
  (`update.notice` in the settings), so the app knows of it again at its
  next start without asking. It is read back through the same check as
  a fresh one, and dropped once this copy is that version.

Settings, Privacy and security, **Updates** says what is known
(`updateStatus` in `update_words.dart`): that it asks once a day; that
this copy is the newest, and when that was asked; that a version is
available; or why the last asking gave nothing (no answer, no notice
there, an answer that is not signed, a notice this version cannot use).
In a build that cannot ask, the row says what it always did: the app
never updates itself.

Tested: the checker against a web server on this PC (the headers a
request really carries, a page in place of the file, a redirect to
another host, an answer that is too large, no answer), the controller
with a stand-in for it (once a day, what is kept and dropped), and the
row in Settings. A test copy made by `tool/package.ps1` with the two
options held the address and the key in its program. **Not yet tried:**
a real build asking a real address; that needs a notice put somewhere,
which is the user's to do.

### Fetching the installer, and checking it

`InstallerFetcher` (`lib/features/update/installer_fetcher.dart`)
fetches the installer a notice names, when
`UpdateController.fetchInstaller` is called. Nothing calls that by
itself: asking for updates fetches the notice and no more.

- It goes into `update` in the data folder
  (`%APPDATA%\com.dhara\dhara\update`), as
  `Dhara-Setup-<version>.exe.part`. The name is made from the three
  numbers of the version; nothing a server says goes into a path.
- The request goes to the host the notice was asked from and to no
  other (a redirect elsewhere is refused), without a cookie or a header
  of its own, and takes no byte more than the notice says the file is
  long. Anything but a "200 OK" with a body that is not `text/…` is
  "not there".
- Then the file is read back **from the disk** and its length and
  SHA-256 are held against the notice. Only if both are exactly the
  ones that were signed does it get its name without `.part`, and only
  then is there a `CheckedInstaller`: a type nothing else can make, so
  what starts an installer later cannot be handed an unchecked file.
- Whatever else came (a byte more or less, one bit another, a page, a
  fetch that broke off or was ended) is removed at once, and nothing
  comes of it.
- No installer is kept from one run to the next: the folder is cleared
  of installers and their parts as the app starts and before each
  fetch. Other files that may lie there are left alone.

The controller says how far a fetch is (`step`, `bytesFetched`), why
the last one gave nothing (`installerProblem`), and can end one
(`stopFetching`).

Tested (`test/features/update/installer_fetcher_test.dart`, against a
web server on this PC, with Windows' own SHA-256): the right file is
kept; a file with one bit changed, a shorter one, a longer one (whether
the server announces its length or not, and even with the "right"
digest for the longer file), another file of the same length, a page,
a redirect to another host and a notice that names another host are all
refused, with nothing left in the folder; so is a fetch that is ended
half way.

### Installing, on a click

While a newer version is known, the title bar has a small **Update**
pill (`lib/features/update/ui/update_chip.dart`) and the Updates row of
Settings an **Install…** button. Both open the same dialog
(`update_dialog.dart`) and fetch nothing: the dialog says which version
there is, how large its installer is, what its maker wrote about it
(the notice's notes, as plain text) and what will happen. **Later**,
Esc or a click beside it leave everything as it was.

**Download and install** is the one click that does it
(`UpdateController.install`):

1. the installer is fetched (a bar and "12.3 of 48.3 MB"; **Stop** ends
   it, and while it runs the dialog cannot be closed);
2. it is checked against the notice, as above;
3. `InstallerLauncher` (`installer_launcher.dart`) starts it;
4. the app closes its window, so that the installer can replace its
   files.

If any step fails, the dialog says which and that nothing was
installed, the file is removed, and **Try again** does the whole of it
again. Nothing is started unless the check passed.

The launcher is the one place in the app that starts a program
(`Process.start`), and the rule test holds it to that: it takes a
`CheckedInstaller` and nothing else, runs the file as it is by its full
path, without a shell and without an option. So the installer is not
silent: it shows the pages it showed the first time and asks before it
changes anything, runs as the user and needs no admin rights (see
[Installer](#installer)). Its last page offers to start Dhara again.
What it leaves in `update` is removed when the new version starts.

A file the app writes itself carries no mark that it came from the
internet, so Windows SmartScreen is not expected to ask about it here
as it does about an installer saved by a browser; that is a guess, not
something seen.

Tested: the launcher with a small program of Windows itself
(`whoami.exe`, copied into a folder with a space in its name) standing
in for an installer, and that a file that is no program is not
started; the controller (nothing is started before the check, nor
after a failed one, nor by asking or by starting the app); the dialog,
the pill and the Settings button in widget tests, with the window's
close noted. **Not yet tried:** a real installer started this way, an
update over an older version, and what SmartScreen does.

### Tried with a real installer

On 2026-11-25, with a key pair made for the try and removed after it:

- `tool/package.ps1 -TestDataDir … -UpdateUrl … -UpdateKeyFile …` made
  a test installer of version 1.2.0 (48.4 MB); the address and the
  public key were in its program.
- `tool/sign-update.ps1` signed that installer: it read the version
  (1.2.0) out of the installer itself, and said so when told to call
  it 9.9.9.
- The notice it wrote was taken by `readUpdateNotice` with that key.
- `InstallerFetcher` fetched the 48.4 MB installer from a web server
  on this PC and checked it against the signed notice: 0.6 s to fetch,
  0.15 s to read it back and work out its SHA-256. The same installer
  with one byte changed in its middle was refused and removed.
- `UpdateChecker`, asked for a file that does not exist on the host
  Google Drive hands files out at, said "not there" within half a
  second: the https request to the real host works, and what comes
  back in place of a notice is not taken for one.

On 2026-11-26 the user went through section 6 of the manual test list
with a test copy, a key made for it and two files on Google Drive:

- The installed test copy asked its address, took the signed notice
  and showed **Update** and the dialog ("Dhara 9.9.9 is available").
- **Download and install** then said "What came is not the installer
  its maker signed", started nothing and left `update` empty. That was
  right: the notice had been signed with the link of the notice file
  in place of the installer's, so what the app fetched was the notice
  (495 bytes). The script could not have known then; it checks the
  link since (see [Signing an update](#signing-an-update)), and with
  that same wrong link it now stops with "there it is
  'dhara-update.json', 495 bytes; the installer is 50718928 bytes".
- Google Drive does hand an `.exe` to a program: the uploaded
  installer came back whole from the address the script makes of a
  share link, with the length and SHA-256 of the file that was built.

**Still not tried:** the fetch and the start of a real installer by
an installed copy (the notice was signed anew with the right link; it
has to be put on Drive by the user); an update over an older version;
and what Windows SmartScreen does.

## The user's data on several PCs

Built on 2026-11-26 (version 1.3.0); the plan and its steps are in
[ROADMAP.md](ROADMAP.md), point 7, how to set it up is in the
[README](../README.md#on-several-pcs), and what to try by hand in section
7 of [manual-test.bn.md](manual-test.bn.md). With a **sync folder** named in
Settings, My List, the watch history and where videos were left are the
same on every PC whose copy of the app uses that folder. The app contacts
nobody for it: it reads and writes files in the folder, and what carries
the folder from PC to PC is a program of the user's own (OneDrive, Google
Drive for desktop, another). Without a folder nothing is written anywhere.

### The sync file

Every copy of the app will write one file of its own into a folder the
user names, and read the files the other copies wrote there
(`lib/features/sync/sync_file.dart`). It is called
`dhara-sync-<device>.json.gz`, where the device is a name made up at
random, and holds, as JSON packed with gzip:

- **history**: a video that was watched (its address), with when, where
  it was left, how long it is, and whether it was watched to the end.
  Where a video is resumed from is this too, so positions have no list of
  their own;
- **my_list**: a film or show, named so that another PC can find its own
  entry for it (its TMDB id, and the names its files give it: the keys of
  the library, such as `m|vivarium|2019`), with when it was put on;
- when the whole history was cleared last.

Each entry carries the time it last changed, and what was removed stays
in the file marked as gone: that is what lets two copies agree on the
newer of two states without ever writing the same file.

`readSyncFile` treats a file as untrusted input (the folder is one other
programs write to):

- at most 16 MB as it lies there, and it is unpacked piece by piece and
  dropped once it passes 96 MB, so a small file cannot fill the memory;
- no gzip, no JSON, a head that is not what it must be (a device name
  that is not `[a-z0-9-]`, a time that is none, a list that is no list),
  or half a file the cloud program has not brought over yet: **not a
  sync file**, refused whole. A file of a newer kind says so;
- at most 50,000 rows of a kind;
- a row is taken only if every value is of its type and in its range,
  and a video's address only if it is an http(s) address without a user
  name **on a server of the source list** (the caller says which those
  are). A row that fails is left out and counted; nothing of it is asked
  about, and no other scheme or path gets in;
- fields this version does not know are passed over.

A history of 5,000 videos is under 200 KB packed.

Tested (`test/features/sync/sync_file_test.dart`): what is written is
read back as it was; every refusal above, a file cut in half, and a file
of 120 KB that unpacks to 120 MB.

### Writing out and merging

`SyncStore` (`lib/features/sync/sync_store.dart`) runs in the library
isolate. `export` makes the file of this copy; `merge` takes in the files
of the others, in one transaction.

**What is taken out has to be remembered**, or the next merge brings it
back from a copy that still has it. Since schema version 7 the library
notes it (`lib/core/db/library_db.dart`):

- `history_gone`: a video taken out of the history, with when
  (`HistoryStore.forget` and `remove`). The note goes when the video is
  watched again.
- `my_list_gone`: a title taken off My List, with when
  (`MyListStore.remove`). It goes when the title is put on again, and
  with the title.
- `marks`, `history_cleared_at`: when the whole history was cleared last
  (`forgetAll`). One time says it for everything watched before.

Dropping the oldest videos to keep the history at 5,000 is no taking out
and leaves no note. Notes older than 180 days are dropped when a file is
written; a copy that was not opened for longer can bring such a thing
back.

**What goes into the file:** the history and the notes of videos on a
server of the source list (scheme, host and port: `syncServerOf`), so
what was played from a pasted address stays on its PC; and My List with
its notes, each title named by its TMDB id and up to 32 of its keys.

**How files are merged:** of two states of one thing the one that changed
later holds, and "taken out" is a state like any other.

- The history is cleared up to the latest clearing any copy knows of.
- For each video the latest of what the files say is held against what
  this copy has (the video's entry, or its note). If it is newer it is
  taken: the entry with its time, or the taking out. With it goes where
  the video is resumed from (`playback`): nowhere once it was watched to
  the end or taken out, else the place of that watching.
- A title of another copy's list is found here by its TMDB id, else by
  one of its keys, and only as the same kind (film or show) and not in a
  title known to be another film. If this library does not have it,
  nothing is kept of it: the other copy's file stays in the folder, so
  the next merge finds the title once the library has it. `SyncMerged`
  says how many such titles wait.
- A time more than a day ahead of this PC's clock is not believed: it
  would win against everything from then on.

Merging is the same whatever the order and however often: the same files
give the same library. It rests on the PCs' clocks being roughly right;
of two changes made within the clocks' difference, the wrong one can win.

After a merge the positions the player keeps in memory are read again
(`ResumeStore.reload`).

Tested (`test/features/sync/sync_store_test.dart`) with two and three
libraries standing in for PCs, each with the same titles under numbers
of its own, handing each other files through the real writer and reader:
history and positions travel; the later watching wins on both; a video
finished elsewhere is no longer resumed; a video taken out, a title taken
off and a cleared history stay out and do not come back from the other
side; watched or listed again later, they are back on both; a title the
other library lacks waits and is found once it is there; three PCs merged
in two different orders end the same.

### Syncing with the folder

`SyncController` (`lib/features/sync/sync_controller.dart`) does a sync
ten seconds after the app started, every five minutes after that, twenty
seconds after something changed here (the player was closed, a title was
put on My List or taken off, a video was taken out of the history: `soon`,
which makes one sync of a row of changes), when the folder is named, and
on **Sync now**. Both builds have it. A sync:

1. lists the folder (no link is followed) and reads the regular files
   whose name is one a copy gives its file, none larger than 16 MB. Other
   files and folders there are not looked at;
2. hands the bytes to the library isolate, which reads each as untrusted
   input and takes it only if the copy it names is the one its file name
   names, then merges them;
3. has the library write out what this copy knows now, and, **only if
   that differs** from the copy's file as it lies in the folder, writes it:
   under `.tmp` first, then renamed, so nobody reads half a file. A copy
   that has nothing new leaves its file alone, and the cloud program has
   nothing to carry;
4. if the merge changed anything, has the app read again what it holds
   in memory: positions, history, My List, Home.

The copy's name (`dhara-<16 hex digits>`) is made up at random the first
time and kept with the library (`marks`, `sync_device`), so a library has
one name whatever becomes of the settings. The folder is a setting of
the PC (`sync.folder`).

What the app does not do there: make the folder (if it is not there, the
sync says so and tries again), remove anything, or write any other file.
**Stop** forgets the folder and leaves the copy's file where it is: what
it says still holds for the others.

What is watched is written out when the player is closed, not while a
video plays. If the app is closed within twenty seconds of that, or
while a video plays, the last watching goes out at the next start.

Settings, **Sync between PCs**, says where it stands (`syncStatus` in
`sync_words.dart`): off and what switching it on means ("What you watched
then lies in that folder"); the folder, when it was last synced and with
how many other copies; titles that wait; files that could not be read;
or what is wrong (the folder is not there, it cannot be written), each
with "tries again in a few minutes".

Tested (`test/features/sync/sync_controller_test.dart`) with two
controllers, each with a library and settings of its own, sharing a real
folder on disk: what one knows reaches the other and comes back no second
time; removals travel; a file that says the same is not written again; a
pasted address stays out of the file; other files in the folder are left
alone; a file that only looks like a copy's (not gzip, or naming another
copy than its file name) is counted and not taken; a folder that is not
there is said and tried again; stopping leaves the file; a row of changes
makes one sync, a little later; and, with each library in a background
isolate of its own and its file on disk as in the app, what one PC knows
crosses to the other.

### Signing in to Google

Built from 2026-12-18 to 2026-12-23 (version 1.5.0), so that the sync also works without a
program that carries a folder ([ROADMAP.md](ROADMAP.md), point 9): the
app keeps its sync file in a folder of its own in the user's Google
Drive. A development build signs in, in Settings, as a client the user
types there. A production build signs in as the client it was made with
(`tool/package.ps1 -GoogleClientFile`); one made without a client cannot
sign in, and shows nothing of it. Without a sign-in Google is never
contacted.

**What a real account has shown so far (2026-12-22):** the user's first
try was refused. Google's page on this flow lists `drive.appdata` (a
folder only the app sees) among the scopes it may ask for, and Google's
service answers it with `invalid_scope`, "Invalid device flow scope". So
the app asks for `drive.file` instead: the files the app itself made,
which lie in the user's Drive where the user sees them. The brief was
changed for it with the user's word. With `drive.file` Google gave the
user a code the same day, in a development build; they typed it on
Google's page, the app was signed in, and the folder "Dhara" was in
their Drive. On 2026-12-23 the user made a production build with a
client (`-GoogleClientFile`), was given the list of what to try (sign
in, close and open the app, sign out, a second PC with the same
account) and reported "all fine". **Which of those steps were run was
not said, and this session saw none of them:** a restart, a second PC
and signing out are not known to have been tried one by one. Still
open as well: whether Drive ever answers a file's bytes by sending the
app to another host (the app would refuse that and say so), and what a
sign-in looks like once the Google Cloud project is published (the user
published it on 2026-12-24; how the sign-in looks since was not
reported).

The sign-in is Google's flow for devices, the only one that needs neither
a page inside the app nor a port on this PC. `GoogleAuth`
(`lib/features/google/google_auth.dart`) speaks it:

- `requestCode` asks `oauth2.googleapis.com` for a code, naming the
  client and the one scope, `drive.file`. The answer holds what the
  user types and where: Google's page for it, which the user opens in a
  browser of their own. An address is shown only if it is https and on
  `www.google.com`; anything else in the answer is replaced by the one
  the app knows.
- `ask` asks whether the user has typed the code: not yet, not yet and
  asking too often, or the sign-in (a token that renews, and one that a
  request carries for an hour). A sign-in without the first, or for
  another scope than the one asked, is refused.
- `renew` gets a new hourly token, and `revoke` tells Google that a
  sign-in is over.

Everything goes out as a form through `SafeHttpClient.postForm`, which
follows no redirect. Every answer is untrusted input: codes and tokens
are visible ASCII of a bounded length, times are whole seconds within
bounds, and what is not as Google documents it is
`GoogleFailure.unexpected`. A `GoogleException` says its kind and nothing
else.

`GoogleSignIn` (`lib/features/google/google_sign_in.dart`) is the
sign-in as the app keeps it. `begin` and `waitFor` make one: it asks as
often as Google said (less often when told to slow down), a connection
that is gone for a moment does not end the wait, and it ends when the
user said no, when the code ran out, or when the caller says that nobody
waits any more (a sign-in that arrives just then is revoked, not kept).
The renewing token is kept in the secure storage (`SecretStore`, the
name `google`) and nowhere else; the hourly one stays in memory, is
renewed a minute before it runs out, and once for however many callers
wait. A sign-in Google no longer takes is removed. `signOut` removes it
from this PC first and then tells Google, and says whether Google heard.

The client the app signs in as (`GoogleApp`: an id and a secret of the
kind "TVs and Limited Input devices", from the user's own Google Cloud
project) is given by the caller; where it comes from is the step that
builds Settings. It is in no file of the repository.

Tested (`test/features/google/`) against a stand-in for Google's service
on the loopback interface (`test/support/stand_in_google.dart`): what is
sent for each question, every answer Google documents, dozens of answers
that are refused, that nothing is sent on where Google points and no
cookie is kept, and the sign-in through waiting, slowing down, a refusal,
a code that ran out, a restart of the app, renewal and signing out.
**Not tried:** Google itself.

### The app's folder on Drive

`GoogleDrive` (`lib/features/google/google_drive.dart`) is the app's own
folder in the user's Drive, as far as the sync needs it: a folder called
"Dhara" that the app makes itself and the user sees. With `drive.file`
Drive shows the app only what the app made, so a folder of that name the
user made is not found and not used; of two the app made (two PCs, each
the first to write, at the same moment) the one made first is the one,
on every PC. It talks to `www.googleapis.com` through a `SafeHttpClient`
that may ask no other host, and sends the hourly token of the sign-in
with every request; if Drive does not take it ("401"), a new one is
asked for, once.

- `list` looks for the folder (each time: the user may have taken it
  away), and lists nothing if there is none. Otherwise it reads the
  listing of what lies in it and is not in the bin, a hundred files a
  page and ten pages at most, and keeps the entries that are sync files:
  a name
  a copy gives its own (`syncDeviceOf`), an id of letters, digits, "-"
  and "_" (it goes into an address), and a time. Drive can hold two files
  of one name; of such the one written last is listed.
- `read` gives a file's bytes, up to the limit the caller names; a file
  that is gone, or longer than that, gives nothing. What the bytes hold
  is for `readSyncFile` to judge, as with a file from the sync folder.
- `write` sends new bytes for a file the listing gave (`PATCH`), or
  makes a new file in the folder: one request of two parts, the name and
  the folder, then the bytes, parted by a line made up at random each
  time. If there is no folder it is made first, and if the one the
  listing found is gone since, it is looked for or made once more. Only
  a sync file's name is written, and at most 5 MB, which is what Drive
  takes in one piece.

Nothing is removed, shared or moved there. A refusal of Drive becomes a
`GoogleFailure`: no room left (`driveFull`), too many requests or a
server error (`unreachable`, to be tried again), the Drive API not
switched on in the Google Cloud project (`appRefused`), anything else
`unexpected`. A redirect to another host is refused; **whether Drive
sends a download on to another host is not known** until it is tried
with a real account.

Tested (`test/features/google/google_drive_test.dart`) against a
stand-in for the Drive API that holds files in memory
(`test/support/stand_in_drive.dart`): the listing (other names, two
files of one name, pages, entries and listings that are not as
documented), reading byte for byte, a file that is gone or too long,
writing a new file and new bytes, a file that went missing in between,
names that are refused, the token and its renewal, every refusal, and
that no request removes anything. **Not tried:** Drive itself.

### Syncing with Drive

`SyncController` syncs with two places, or one of them: the folder, as
before, and the app's folder on Drive, if it was handed a `GoogleDrive`
(`drive`) and Drive is switched on (`setDrive`, kept as the setting
`sync.drive`; the sign-in itself is in the secure storage, not there).
`GoogleAccountController` does both when the user signs in.

A sync reads each place; one that cannot be read is left out and the
other goes on. What the other copies wrote in both is merged in one go (a
copy that wrote to both is merged twice, which changes nothing, and is
counted once), and this copy's file is written to each place where the
one lying there says something else. On Drive a file that has the id and
the time it had when it was last read is not fetched again: a sync in
which nothing changed is two requests, the look for the folder and the
listing.

What went wrong is said for each place: `problem` for the folder and the
library, `driveProblem` (a `GoogleFailure`) for Drive. A sign-in that is
over is `signInEnded`, and nobody to ask Google as (no `drive`) is
`appRefused`. The time of the last sync is set when one place at least
went through. Switching a place off leaves this copy's file there, and
what was said of the last sync as long as the other place is on. Handing
the controller another `GoogleDrive` (another sign-in) forgets what was
read from the old one.

Tested (`test/features/sync/sync_drive_test.dart`) with two and three
libraries over one stand-in Drive: what one PC knows reaches the other
and comes back no second time, removals, an address of no source, files
that are not taken, a sign-in that is over, a Drive that does not answer
or is full, a folder and Drive at once (a PC of the one hears of a PC of
the other through a third that has both), switching off, and another
Drive.

### The account, and Settings

`GoogleAccountController` (`lib/features/google/google_account.dart`) is
the user's Google account in this copy: the client the app signs in as,
the sign-in, and what Settings shows of both. `main` makes one for a
development build, and for a production build that was given a client;
a production build without one has none. Either keeps what it keeps in
Windows Credential Manager (in memory on other systems and in a copy
with a data folder of its own). That is not the store a production build
has for its TMDB key, which only hands out the key the build was given
and can keep nothing.

- **The client** is the OAuth client of the user's own Google Cloud
  project (type "TVs and Limited Input devices"). Its id and its secret
  are typed in Settings, checked to be visible characters without a
  blank, and kept in the secure storage as `google-client-id` and
  `google-client-secret`; they are not shown again and are in no setting.
  It cannot be changed or removed while signed in.
- **The client of a production build** is given when it is built
  (`DHARA_GOOGLE_CLIENT_ID` and `DHARA_GOOGLE_CLIENT_SECRET`, read in
  `lib/main.dart` and nowhere else, and taken only if both have the
  shape of one: `appOf`). The controller is handed it as `builtIn`: it
  then reads no client from the storage, saves and removes none, and the
  dialog has no fields for one and no "Remove client". The storage holds
  the sign-in alone. The two are part of the program, as the TMDB key
  is, so whoever has the installer can read them out. They say which app
  asks, not who the user is: with them alone nobody reaches anybody's
  Drive, since Google gives a token only after the user has agreed on
  its page.
- **Signing in** (`signIn`) asks Google for a code, shows it (`code`) and
  waits; when the user has agreed, the sign-in is kept, the
  `SyncController` gets a `GoogleDrive` that asks as them, and Drive is
  switched on, which syncs at once. `cancel`, closing the dialog and
  closing the app give the try up; a yes that comes after that is handed
  back to Google. A client Google does not take is said as what it is,
  since the user has to mend it: `clientUnknown` when the code is asked
  for (only the id is sent then: it is wrong, or the client is of
  another type), `secretRefused` when the code is asked about (the secret
  goes along there), `scopeRefused` and `appRefused` for the rest. This
  was added on 2026-12-22, after the user's first try with a real client
  was answered "Google does not accept this client" and nothing more.
- **At the next start** (`load`) a sign-in that is kept gives the sync
  its Drive back; Google is asked nothing until it syncs.
- **A sign-in Google has ended** shows when a sync asks for a token: the
  controller sees `driveProblem == signInEnded`, takes the Drive from the
  sync and counts as signed out. `sync.drive` stays switched on, so that
  Settings says "sign in again" and nothing is asked of Google meanwhile.
- **Signing out** (`signOut`) removes the sign-in from this PC, tells
  Google, takes the Drive from the sync and switches it off. If Google
  could not be told, Settings says so. The file on Drive stays.

In Settings, "Sync between PCs" has a second row, "Google Drive", if the
app has such a controller: what `driveStatus` (`sync_words.dart`) says,
and "Sign in…" (or "Sign in again…" and "Stop"), or "Sync now" and "Sign
out". "Sign in…" opens the dialog of
`lib/features/sync/ui/drive_sign_in.dart`: the fields for the client
until one is saved, then "Get a code", then the address of Google's page
and the code, each with a button that copies it. The app opens no page:
the user does, in a browser of their own. The Network row of Privacy says
that Google is contacted too, if the user signs in.

Tested: the controller against the stand-ins for Google and Drive
(`test/features/google/google_account_test.dart`), the row and the
dialog in the whole app with stand-ins that touch no network
(`test/features/sync/ui/drive_sign_in_test.dart`). **Not tried:** a real
Google account, and the window itself.

## Downloads

Phase 9, built on 2026-12-10 (version 1.4.0); the plan and its steps are
in [ROADMAP.md](ROADMAP.md), point 6. A film or an episode is saved to
the disk on a click and played from there without a connection. Below,
in the order it was built: the name of a file on the disk, the look at a
saved file before the player gets it, a fetch to a file that can go on
after it broke off, the tables the downloads are kept in, the queue that
fetches them, the page and the buttons, and playing a saved video.

### Names on the disk

`lib/features/downloads/download_names.dart`; it works on text alone and
opens nothing. A name on a server and the name of a title are text
somebody else wrote, and nothing of them reaches a path but through here.

- `safeNamePart` makes one part of a path of any text: what parts a path
  or is forbidden in a name on Windows (`<>:"/\|?*`) becomes a space;
  control characters, marks that turn the direction text is shown in and
  halves of a character are taken out; spaces and dots at both ends go
  (so `..` is no name at all); a name Windows keeps for a device (`CON`,
  `NUL`, `COM1` …) gets a `_` in front; and it is cut to a length.
- `savedVideoName` is that for the name a server gives a video, with the
  extension in lower case, and gives nothing unless the extension is one
  of the twelve of the index (`videoFileExtensions`): `film.mkv.exe` has
  no name to be saved under. `savedSubtitleName` does the same for the
  four subtitle types the player takes.
- `titleFolderName` names the folder the videos of one title lie in
  ("Vivarium (2019)"), and `downloadPath` puts the downloads folder, that
  folder and the file's name together. It takes only parts that are
  already safe and checks the result once more with `liesInside`, which
  says whether a path lies inside a folder going by the text of both (no
  `..`, no `.`, every part of the folder at the start).
- A file being fetched will carry `.part` at its end.

A title's folder may be 80 characters long and a file's name 120 before
its extension, so a path stays under 260 characters in a downloads folder
of ordinary depth.

### Is it a video

What a server sends under a video's name need not be a video, and the
player goes by what a file holds, not by its name. Tried on 2026-11-26 and
2026-12-10 with the libmpv the app ships, hardened as the app hardens it:

- **A file of this PC plays under the protocol whitelist as it is.** mpv
  reads a path with a reader of its own, not with FFmpeg's `file`
  protocol, and media_kit hands the path over as it is. So nothing is
  added to `http,https,tcp,tls,crypto`, and no `file://` address is ever
  made.
- **A list on the disk is followed.** A text saved as `film.mkv` that is
  a playlist (`#EXTM3U`), one of mpv's edit lists (`# mpv EDL v0`) or a
  cue sheet made the player open the file of this PC the list named; a
  playlist naming an http address made it fetch that address; and given
  a folder's path it played what lay in the folder.
  `load-unsafe-playlists=no` stops this for a list that comes over http
  (the tests of [Player hardening](#player-hardening)), not for one that
  lies on the disk.
- `access-references=no`, mpv's option against following anything, cannot
  be used: media_kit's `open` itself gives mpv a short list, and with
  that option nothing opens at all.

So two things stand between a saved file and the player, in
`lib/features/downloads/`:

- **The check** (`checkSavedVideo`, `saved_video.dart`). The path must lie
  inside the downloads folder, also once every link on the way is
  followed; be a file and no link; have a name with a video's extension;
  and start as a video file does (`videoContainerOf`,
  `video_signature.dart`): Matroska/WebM, MP4/MOV, AVI, ASF (WMV), FLV,
  an MPEG program or video stream, or an MPEG transport stream, each told
  by bytes at a fixed place. A list is text and starts as one; an MP4's
  first byte is a zero, which no text has (a cue sheet can begin `REM
  free`, and `free` is the name of an MP4 box). Only this check makes a
  `SavedVideo`, the one thing the player will take a path from.
- **The reader** (`VideoContainer.mpvOptions`). The player is told to
  read a saved file as the container the check found and as nothing
  else: `demuxer=mkv`, or `demuxer=lavf` with `demuxer-lavf-format` naming
  the one reader of FFmpeg's. A reader of video files follows no list, so
  a list that got past the check (the four bytes before the first packet
  of an M2TS file can be anything) is not opened as one. Before anything
  else is opened the two options are emptied again
  (`anyContainerMpvOptions`).

`test/features/player/libmpv_hardening_test.dart` shows both against the
real library: a saved Matroska file and a saved MP4 play by their path,
each read as what it is and not at all as the other; a playlist, an edit
list and a cue sheet saved as `film.mkv` are followed by a player left to
itself, refused by the check, and opened by no reader. A folder is
another matter: the player plays what lies in one whatever reader it is
told, so there the check is all there is (a saved video must be a file,
and no link). **Tried with real files:** Matroska and MP4 only. The names of
FFmpeg's other readers (`avi`, `asf`, `flv`, `mpeg`, `mpegvideo`,
`mpegts`) are its documented ones, and a file of each kind is still to be
played.

A file that does not start as one of these is not kept as a download; it
can still be streamed.

### Going on where a download broke off

`SafeHttpClient.download` (`lib/core/net/safe_http_client.dart`) with
`resume:`; without it a download is what it was for the snapshot and the
installer. No second client and no new rule: the same hosts, the same
redirects by hand, no cookies.

- **What is kept to go on from** is three things the caller holds
  (`ResumeFrom`): how many bytes on the disk are good, what the server
  called that version of the file (`SafeHttpResponse.validator`: its
  `ETag`, or its `Last-Modified` if it gives no `ETag` or only a weak
  one, which may stay the same while bytes change), and how long the
  whole file was said to be.
- **What is asked.** `Range: bytes=<length>-` together with `If-Range:
  <validator>`, so the server itself decides: the rest (206) if the file
  is still that one, the whole file (200) if it is not. Without a
  validator, or with less on the disk than the length named, the whole
  file is asked for. A download that may be gone on with also asks for
  the file unpacked (`Accept-Encoding: identity`), since a packed body's
  bytes are not the file's. These headers are no secret and go along on
  a redirect; the caller's own headers still go to the first host only.
- **What is taken.** A 206 is written only if it is the rest that was
  asked for: it starts at that byte, runs to the end of the file, is as
  long as it says, and the file is as long as it was. The file on the
  disk is then cut to the length named and the rest written behind it.
  A 200 replaces what was there. Anything else (a part from another
  place, a packed body, 416, an error) leaves the file as it was and
  says so: `SafeHttpResponse.savedFrom` is `null`, 0 for a whole file,
  or the length gone on from.
- **Limits.** `maxBytes` is for the whole file. A rest may be as long as
  the server said and no longer; a body that ends before the file is
  whole is a failure even where the connection did not say so (a body
  sent in pieces), and what came stays on the disk to go on from. The
  time limits are the ones of every download: one for the whole call,
  and one for how long nothing may arrive.

Tried against a server on this PC only (`safe_http_client_test.dart`,
"taking a download up again"). The user reported on 2026-12-23 that
downloads from real BDIX servers work; whether one that broke off went
on there, and so what those servers answer to `If-Range`, was not said.
A server that knows no ranges, or
names its files in no way, costs a fresh start and nothing else.

### What is kept of a download

Two tables of the library database, since schema version 8, read and
written by `DownloadStore` (`lib/features/downloads/download_store.dart`).
The store touches no file and fetches nothing.

- **`downloads`**, one row for a video: its address (once only: a video
  is saved once, and it is by this address that playback and the history
  know it), what to call it, the film or show it belongs to with season
  and episode, the downloads folder as it was when the video was added,
  the title's folder and the file's name in it, how long the file is and
  how much of it is on the disk, what the server called that version of
  the file, and where it stands. A row holds all it takes to show and to
  play the video: it hangs on no row of the index, so a title that is
  matched anew or a source that is removed leaves it alone. A snapshot
  does not carry it (`snapshotTables` names what one holds), and the sync
  file knows nothing of it.
- **`download_subtitles`**, the subtitle files saved beside a video,
  which go when the video's row goes.
- **Where it stands** is one of four: in the queue, stopped by the user,
  failed (with why, as shown), whole. That a download is being fetched
  right now is not kept: after a break every one in the queue is simply
  taken up again, from what `received` and `validator` say. One that is
  whole is changed by nothing but its removal.
- **Names are given once, when a video is added.** `add` takes the
  server's name through `savedVideoName` (no name, no download), the
  title through `titleFolderName`, and gives a second file of a name in a
  folder a number ("Film (2).mkv"), going by the names without regard to
  case as Windows does. A subtitle file is named after its video
  (`subtitleNameBeside`): "film.en.srt" beside a video saved as
  "Film.mkv" is "Film.en.srt". What is read back is not trusted either:
  `Download.path` goes through `downloadPath`, which makes no path of a
  name that is not a safe one.
- A change of the downloads folder in Settings will not move what is
  there: each row keeps the folder it was added under.

### The queue

`DownloadController` (`download_controller.dart`) holds the queue for the
UI; `fetchDownload` (`download_fetch.dart`) fetches one download and runs
in the library isolate, like a crawl, so the many pieces a fast server
sends hold up no frame. The two talk through a port: the fetch first
sends a port that stops it, then how far it is, four times a second at
most.

- **How many at once:** two, or one to three (`downloads.atOnce`), in the
  order they were asked for. What is in the queue when the app starts is
  taken up again; what the user stopped stays stopped.
- **Where to:** the folder the user named (`downloads.folder`, a whole
  path with no `..` in it), or else `Dhara` in the system's Downloads
  folder. Without either, nothing is added.
- **From where:** the fetch is given the hosts of the sources that are
  switched on at that moment and talks to no other, also when a server
  sends it on. The session of an Emby or Jellyfin server is asked of
  `MediaSessions` at each start and handed over for that fetch; it is not
  kept with the download, and goes to the video's own server only (a
  subtitle file on another server is asked without it). A server that
  refuses the file (401, 403) is signed in to once more.
- **One try:** the subtitle files that are still to be fetched (20 MB
  each at most, a minute each), then the video into `<name>.part`,
  from where the database says the good bytes end, and never from
  further than the file on the disk is long. Before a body is written
  the database is told what is coming (`onSaving` of
  `SafeHttpClient.download`, `DownloadStore.saving`): from which byte,
  how long the whole file is, what the server calls this version. So what
  the part file holds is always of the version the database names, also
  after a crash; how far it got is then noted every two seconds.
- **At its end** the part must be as long as the server said and start as
  a video file does (`videoContainerOf`); a page or a list under a video's
  name is removed and the download has failed. Only then is the file
  given its name. A file of that name that is already there and not the
  app's is left alone, and the download fails.
- **When a try breaks off** (nothing for 30 s, a dropped connection, a
  5xx), the next one waits 2 s, then 8 s, then 30 s; a try that brought
  more of the file starts the count again. After three tries in vain the
  download has failed, with why in plain English, and what came stays on
  the disk for "try again". A file its server no longer has (404, 410), a
  server that is not switched on, and a disk that cannot be written fail
  at once. One try may take six hours; a file may be 128 GB.
- **Stopping** sets the download to "stopped" and ends the request under
  way; taking one out stops it first and then removes its files
  (`removeDownload`): the video, whole or in part, its subtitle files,
  and the title's folder if that leaves it empty. Only paths made anew
  through `downloadPath` are removed.

### The Downloads page, the pill and Settings

`main` makes one `DownloadController` and calls `load` once the window
is up, so what was on its way goes on. Its default folder is `Dhara` in
the system's Downloads folder (asked of the platform interface, like the
data folder); a copy that was given a data folder (`DHARA_DATA_DIR`)
keeps its downloads in `downloads` there, so a test copy never writes
into the user's. The player and the queue share one `MediaSessions`.

- **Downloads** (`lib/features/downloads/ui/downloads_screen.dart`) is
  a place of the rail in both builds: what is on the way first, then
  what is saved, the newest first. A line says where a download stands
  (`download_words.dart`: so much of so much, the speed, the time left,
  or why it failed) and has its buttons: Pause, Resume, Try again, and
  a cross that cancels or removes, which asks first because files go.
  A saved video has **Play** (see "Playing a saved video") and **Copy
  path**; no other program is started to show the folder. The bar fills and never runs, so a still page costs no
  frames.
- **The pill** in the title bar (`downloads_chip.dart`) is there while
  something waits or is fetched, says how many and how far together,
  and opens the page.
- **Settings › Downloads**: the folder (a picker; "Use the default"
  goes back) and how many run at once. A new folder counts for what is
  added from then on; what is saved stays where it is.
- **The rail** has one place more. In a window too low for all of them
  (a development build, which has the most) it scrolls; where it fits
  it is no list, so Page Up and Page Down from the rail still move the
  page.

### The Download buttons

`DownloadButton` (`lib/features/downloads/ui/download_button.dart`) is
the one way a video gets into the queue. It stands

- on a film's page beside My List;
- on every episode's line, as an icon (a show's page has no button of
  its own);
- on every line of a list of copies, on the page and in the sheet of an
  episode's copies, for that very copy.

**Which copy.** Where a film or an episode has one copy that can be
saved, the first two save it. Where it has several, they ask
(`showDownloadChoice`, `download_choice.dart`): the copies with their
server, file name, quality and size, in the order playback would take
them (`rankCopies`: a server that answered its last test, then the
preferred quality, then the faster server), the first marked BEST.
Nothing is added until one is picked. The message that follows names the
server, and every line of the Downloads page says which file it is and
which server it is from (`serverNameOf`: the source whose address the
video's begins with).

A trailer or a sample has none, nor has a file whose name on its
server is not a video's (an Emby or Jellyfin item without an
extension): such a file would be refused when it is added anyway.

Once a video was asked for the button says where it stands
("Downloading 42%", "Download paused", "Download failed",
"Downloaded") and a click leads to the Downloads page; in the sheet,
which lies above the shell, a message says it instead. The buttons of
a film's page and of an episode's line also speak for the other copies
of the same video, so that a film saved from one server is not saved
again from another by accident; a line of a list of copies speaks for
its own copy only, and from there the user may.

What is asked of the queue is the copy's address, its server's name
for the file, the title and its year (the folder), the label the
player would give it, and what the index knows of its size and
picture. The subtitle files are not handed over by the page: the store
reads the ones the index found beside that file (`subtitles`, 40 at
most) in the same transaction that adds the download.

### Playing a saved video

The player's queue is made as it always was: every video with the
addresses of its copies. `PlayerScreen._open` then looks, before any
server is asked, whether one of those copies is a download that is whole
(`savedCopyOf`, `saved_copy.dart`). If so:

1. the file is looked at (`checkSavedVideo`), and so is every subtitle
   file that was saved with it (`checkSavedSubtitle`: inside the folder,
   a file and no link, a subtitle's extension, not empty, at most 20 MB);
2. the player is set to read the file as the container the check found,
   and the two options are read back (`_readAs`); the file is opened only
   if they stand;
3. it is opened by its path (`Media(saved.video.path)`), paused, and its
   subtitle files are added by their paths (`sub-add`). One of them is
   switched on only where the setting asks for subtitles and the video
   started with none of its own: the first in the wanted language by its
   name (`film.en.srt`), or else the first whose name says no language
   (`subtitleToStartWith`);
4. it starts where the video was left. The position and the history stay
   with the copy's address in the library, as when it is streamed, so a
   film begun from its server goes on from the disk and the other way
   round.

No server is asked, so a saved video plays without a connection; the
next episode is not asked ahead for either if it is saved. The info
panel names "This PC (saved video)" as where it plays from.

If the check refuses the file, or the file does not play, the video is
played from its servers as if it had not been saved, and a notice says
why ("The saved file is not there any more. Playing it from ..."). The
file is not tried again for that video in that player. Before an address
is opened after a saved file, the player is set back to finding out by
itself what it is given (`anyContainerMpvOptions`).

A saved line of the Downloads page has **Play**: the same player, with
that one video in its queue.

**Not tried on real servers:** all of this was run against a server on
this PC (`download_fetch_test.dart`, `download_controller_test.dart`).
`PlayerScreen` has no widget test (it needs libmpv); what it does with a
saved file is covered piecewise: the look-up (`saved_copy_test.dart`),
the options and `sub-add` against the real library
(`libmpv_hardening_test.dart`), and the rule tests.

**An older build and this file:** a 1.3.0 that meets a library at schema
version 8 runs with an empty index for that run and leaves the file
alone, as with every raise of the version.

## Titles and metadata

The index is a list of files. This part works out which film or show each
file is a copy of, puts all copies under one title, and fetches posters and
descriptions for the titles. Everything but the pictures happens in the
library isolate.

### From file names to titles

`parseReleaseName` (`lib/features/metadata/release_name.dart`) reads a
file or folder name: title, year, season and episode (`S01E02`,
`S01E01-E03`, `1x02`, `Season-01 Episode-09`, `Episode 02`, `EP01`, and
`Show - 05` for anime), CD parts, trailers and samples, resolution, source,
codec, audio and release group. `identifyVideo` (`video_identity.dart`)
adds the folders: a folder named like a film names the one video in it,
season folders name the show, and folders like "Movies" or "TV Shows"
decide between film, show and "other" (clips, songs, tutorials). Every
video gets a key (`m|vivarium|2019`, `s|the bay`); videos with the same
key are copies of one title.

The names are read by themselves whenever the index has changed and no
crawl is running. `test/fixtures/names/library_names.tsv` holds 156 real
paths and names with the expected result.

### TMDB key

Posters and descriptions come from The Movie Database, with your own key,
in a development build: "Titles and matching", "Add TMDB key". Paste the *API Read Access Token* (or the
v3 API key) from your TMDB account settings. The key is kept in **Windows
Credential Manager** (entry `Dhara/tmdb`), through `win32` and `ffi`
directly; it is never written to the settings file, the database or a log,
and never shown again. The app checks it with TMDB when it is saved.
Without a key everything else works; titles simply have no pictures.

**A production build has no page for a key.** It carries one if it was
built with one (`tool/package.ps1 -TmdbKeyFile`, see
[Installer](#installer)): `DHARA_TMDB_KEY`, read in `lib/main.dart` and
held by `BuiltInSecretStore`, which gives it to the requests that need it
and can neither be written to nor emptied. It is never shown, logged or
written anywhere by the app, and Credential Manager is not touched. It is
part of the program, though: whoever has the installer can read it out
and use up its allowance or get it suspended by TMDB, after which posters
stop until a build with a new key is made. It gives no way into the TMDB
account as long as it is the API key or the read access token. A
production build made without a key uses the one saved on the PC, if
there is one (so on the developer's own PC it finds theirs), and none
otherwise. A development build never uses the built-in key.

No real key was given to any build while this was written (2026-11-24):
the PC it was written on has been infected since before 2026-11-16 (see
the security review, finding 8), and a key that passes through it should
be counted as known to others. Make the installer that carries the real
key after the PC is set up anew, with a key made after that.

This product uses the TMDB API but is not endorsed or certified by TMDB.

### Matching

A production build looks titles up by itself, as soon as their names are
read and whenever it has a key
(`MatchController.startsByItself`). In a development build the first run
waits to be asked: "Match now" on the "Titles and matching" page (which
also counts the films, shows and other videos) looks every title up
(`MatchController`, `title_matcher.dart`): by name and year, then without
the year, then by the name the file gives it. Candidates get up to 70
points for the name, 20 for the year and 10 for standing clear of the
runner-up:

- **85 and above:** the title takes TMDB's name, poster and description.
  Two spellings that turn out to be one film become one title.
- **60 to 84:** it takes them too, but is listed under Needs review.
- **below 60:** not found; tried again after 30 days.

A film two years off is never a sure match, nor is a name that only ends
like the one asked for. If the search by name and year comes back with
exactly one film of that year, it is taken as an unsure match even if the
names differ: TMDB also searches the other titles a film goes by, which is
how Hindi dub titles find their originals.

The run asks at most about 16 times a second (TMDB allows about 40), waits
as long as TMDB asks when told to slow down, and can be stopped and carried
on. What a search found is kept for 30 days, so nothing is asked twice;
each run first judges unsure and not-found titles again from those kept
answers, without a request. Once every title has been looked up the button
reads "Check again" and starts a run that does only that. The first run
starts when asked for; titles that later crawls add are looked up by
themselves.

After a run, the seasons and episodes of matched shows are fetched for the
seasons the library has (`EpisodesController`), and again every 14 days.

### Needs review

Opened from "Titles and matching". Lists the unsure and not-found titles:
all of them are counted in its heading, and the list is read 500 at a
time as it is scrolled ("Show more" does the same).
A title opens with the candidates
TMDB offered (no new request); pick one, search by another name and year,
or leave the title as its files name it. A decision made by hand is final:
no later run changes it.

### Pictures

`RemoteImageStore` (`lib/core/images`) downloads a poster once and keeps it
in `%APPDATA%\com.dhara\dhara\images`. Only `image.tmdb.org` over https,
a fixed set of sizes and paths of the shape TMDB uses are asked for, and
covers of anime from `s4.anilist.co` (https, and only paths of the shape
AniList's covers have); a
download is at most 3 MB and is kept only if it starts like a JPEG, PNG or
WebP file. The folder is held below 300 MB by removing what was not looked
at for the longest. Four downloads run at a time, the picture asked for
last first (it is the one on screen). A download that broke off or timed
out is tried again after 15 s, and the picture on screen asks again by
itself up to three times; one the server refused is left alone for ten
minutes.

### Film details

A match (a search answer) brings name, year, description, rating and
pictures, but not genres, length or people. So TMDB's page of every matched
film is read once more, by id, in the background
(`film_details_controller.dart`): genres, length, director and the first of
the cast. Shows get their creators and cast with their seasons.

- One request per film, about fourteen a second: a library of 18,000
  matched films takes roughly twenty minutes the first time. It starts by
  itself after titles were matched or counted, makes way for a run of
  matching, and goes on next time from where it stopped.
- What was read is kept for good (`titles.details_at` says when). A title
  that is matched to another film has its page read again.
- With the genres in, Japanese animated films count as anime, and "More
  like this" goes by genre.

### Anime

The Anime page shows the anime the library holds (animation from Japan,
and what AniList's lists matched), then AniList's list of the season under
way and its trending list as rows of covers, each anime marked with whether
the library has it (a season of a show finds its show). One that is in the
library opens its page. AniList needs no key; the two lists are fetched
when the page is opened, twice a day at most, and nothing about the library
is sent. Covers come from AniList's picture server and are kept on disk
like posters; lists kept by an older build have no covers until they are
fetched again ("Ask again").

### What the app contacts for this

| Host | For | When |
|---|---|---|
| `api.themoviedb.org` | search, film, show and season details, key check | only with a key: during a match run, after it for details, or a search in Needs review |
| `image.tmdb.org` | posters, backdrops, stills | when a matched title is shown |
| `graphql.anilist.co` | two lists of anime | when the Anime page is opened |
| `s4.anilist.co` | covers of the anime on those lists | when the Anime page shows them |

All over https, each through its own client that knows no other host. Only
titles and years are sent.

A production build also contacts the address it fetches its snapshot
from, and the one it asks for updates, if it was built with them (see
[The first start of a production build](#the-first-start-of-a-production-build)
and [Updates from inside the app](#updates-from-inside-the-app)). Neither
is named in the code.

### Measured

On the real library of 2026-11-14 (three servers, 23,389 videos):

- Upgrading the database from version 1 and reading every name: 6 s, in
  the background. Result: 19,854 films, 72 shows, 631 other videos; 874
  films are on more than one server.
- A search by title: 2 to 7 ms.
- The first matching run, under the first version of the rules and before
  the run was made faster: about 258 titles a minute. The pace of the run
  as it is now has not been measured against TMDB. Of 10,587 titles looked
  up by then, 9,349 were matched, 621 unsure and 617 not found. Judged
  again by the rules as they are now (from the kept answers), 382 of the
  unsure became sure and 171 of the not found became matches.

### Known gaps

- Bangla dramas whose episodes are numbered at the end of the name
  (`Uccho_Maddhomik_Shomadhan_02`) are not recognised as episodes unless
  the folder has the same name. Dated shows (`WWE Main Event
  (2018.12.06)`) come out as films without a year.
- Many Bangla natok and telefilms are not on TMDB and stay "not found".
- A title cannot yet be marked "not a film or show", nor changed from film
  to show; "Leave it as it is" takes it off the review list. A wrong match
  can be put right from the title's own page ("Fix match"). The database
  is ready for the first (`titles.set_aside`, which Home already honours);
  the second needs no new column. Neither has a button yet.
- Episodes numbered straight through (anime) get no episode names.
- The anime parts were tested with made-up names and a real AniList
  answer: none of the three servers tried so far has an anime folder.

## Settings file

User settings (skip steps, volume, subtitle size) are saved by `shared_preferences` in
`%APPDATA%\com.dhara\dhara\shared_preferences.json`. Values are validated on
load, so a broken file falls back to defaults. No secrets are stored there:
the TMDB key is in Windows Credential Manager (see [TMDB key](#tmdb-key)).

## Layout

```
lib/                 app code
lib/theme/           design tokens, theme, window scale
lib/widgets/         shared widgets of the prototype
lib/shell/           title bar, navigation rail, navigation
lib/features/home/   Home: its queries, controller, banner, rows and cards
lib/features/details/  the page of a title: copies, episodes, what to play
lib/features/browse/   search and browse: query, controller, grid
lib/features/playback/ which copy to play, and opening the player
lib/features/        the other features: sources, indexer, metadata,
                     player, history, my_list, snapshot, update, sync,
                     google
windows/runner/      the Windows window (frameless title bar support)
test/                automated tests (run anywhere)
test/fixtures/       saved server answers the adapter tests run against
design/prototype/    Phase 1 clickable HTML prototype (no network calls)
assets/fonts/        bundled Inter and Plus Jakarta Sans
assets/sources/      starter BDIX source list (Phase 3)
```
