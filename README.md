# Dhara

**[বাংলায় পড়ুন](README.bn.md)**

Dhara is a Windows desktop app that turns the films, series and anime on
BDIX media servers into one library. It finds what is on the servers your
connection can reach, gives every title a poster and a page of its own,
and plays it from the server that answers fastest.

It is made for one person's own use, and it is a **client only**, like Kodi
or Infuse: it hosts nothing and shares nothing, and it has no accounts, no
ads and no telemetry.

## What it does

- **One library from many servers.** The app ships a list of 52 BDIX
  servers checked by hand, and some 400 more taken from a public list that
  nobody has confirmed yet, and tests which of them answer from your
  connection. It reads
  folder listings (Apache, nginx, IIS), h5ai pages, Emby/Jellyfin
  servers, and two websites of their own kind (FlixHub, Khulnaplex). A film that lies on several servers is one title with several
  copies.
- **Search while you type**, with filters for type, quality, rating, year
  and genre. The library is kept on your PC, so no server is asked.
- **Posters, descriptions, cast and episode names** from TMDB. The Anime
  page adds AniList's seasonal and trending lists.
- **Ready when it is installed.** The installed app fetches a library that
  was made beforehand, finds the servers that answer from your connection
  and keeps the library up to date by itself.
- **The player is inside the app** (libmpv): no VLC or codec pack is
  needed. It plays MKV, MP4 and the other usual files, with styled and
  picture subtitles, several sound tracks and hardware decoding.
- **Play starts on the fastest copy** in the quality you prefer. If a
  server stalls, the video goes on from another copy at the same position.
- **Resume, next episode with a countdown, My List and History.**
- **The same on all your PCs, if you want:** sign in to your Google
  account, or name a folder that OneDrive or another program keeps in
  step, and My List, the history and where you left each video follow
  you.
- **Downloads for watching without a connection.** A film or an episode
  is saved to your disk on a click, with its subtitle files; where it has
  several copies you pick which. A download can be paused and goes on
  where it stopped. A saved video plays in the same player, with its
  position kept, also when no server answers.
- **Seek steps of your own:** separate values for back and forward, used
  by the buttons and the arrow keys.
- **Everything works from the keyboard.**

## Install

Dhara needs Windows 10 or 11 (64-bit). The player and everything else it
uses come with it.

1. Run `Dhara-Setup-<version>.exe`. It is not published anywhere: it is made
   from this repository (see [Building it](#building-it)) and lies in
   `dist\` afterwards.
2. To check that a copy of the installer is the file that was made,
   compare its SHA-256 with the value in the `.sha256` file beside it:

   ```powershell
   (Get-FileHash dist\Dhara-Setup-*.exe -Algorithm SHA256).Hash
   ```

The installer copies the app to `%LOCALAPPDATA%\Programs\Dhara` and adds a
Start Menu shortcut (a desktop shortcut if you tick it). It installs for
your user only and asks for no admin rights. It adds no service, no
start-up entry and no updater. A newer version is installed over the older
one by running its installer. An app that was built for it also says when
there is a newer version (**Update** in the title bar) and, if you choose
**Download and install** there, fetches that installer, checks that it is
the one its maker signed, and starts it for you.

## First steps

**With the installer there are none.** The first time the installed app
starts it gets itself ready, and Home says how far that is ("Getting your
library ready"):

- it fetches the library (about 77 MB) from the address it was built
  with, and puts it in place, which takes a few minutes;
- meanwhile it tests the servers of its list and switches on the ones
  your connection reaches. Many BDIX servers only answer on certain ISPs.

After that Home shows the films and shows. From then on the app reads the
servers again by itself, once a day at most, and looks new titles up; a
small pill in the title bar says so while it does. If the library cannot
be fetched, Home says why and offers **Try again**, or **Read the
servers**, which builds the library from the servers themselves and takes
much longer.

The installed app is the **production build**: it has no pages for
building a library by hand. Those are in the **development build**, which
is what `flutter run` starts (see [Building it](#building-it)). There Home
shows these three steps, and where each stands, until the library has
something in it.

1. **Servers.** Open Server Discovery on the rail, press **Test all**, then
   **Enable all reachable**. Many BDIX servers only answer on certain ISPs,
   so only the ones your connection reaches are switched on.
2. **Index.** In Settings, open **Library index** and press **Update
   index**. The app reads the folders of the enabled servers; the first run
   over three servers took 15 to 20 minutes. Later runs are much shorter and
   start by themselves, once a day at most.
3. **Posters.** In Settings, open **Titles and matching**, add your TMDB
   key (the *API Read Access Token* of your TMDB account) and press
   **Match now**. Without a key everything else works; titles then have a
   drawn picture where the poster would be.

A single video plays without any of this: press Ctrl+O and paste its
`http://` address.

## Keys

In the app:

| Key | What it does |
|---|---|
| Ctrl+K or / | Go to the search field |
| Enter or ↓ in the search field | Go to the first result |
| Ctrl+O | Play a URL |
| Alt+←, the mouse's back button | Back |
| Esc | Leave a text field or close a dialog, otherwise Back |
| Tab, arrow keys, Enter or Space | Move between buttons, cards and rows, and press them |
| Page Up, Page Down, Home, End | Scroll the page |

In the player:

| Key | What it does |
|---|---|
| Space | Play or pause |
| ← and → | Skip back or forward by your seek step |
| ↑ and ↓ | Volume up or down |
| M | Mute |
| S | Next subtitle track |
| F, or a double-click | Fullscreen |
| N | Next video |
| I | Playback info: server, speed, buffer, decoder |
| Esc | Close the open panel, then leave fullscreen, then leave the player |

## Your data

Everything the app keeps is on this PC, unless you name a sync folder or
sign in to Google for syncing (see [On several PCs](#on-several-pcs)):

| What | Where |
|---|---|
| Library, My List, history and playback positions | `%APPDATA%\com.dhara\dhara\library.db` |
| Settings and your changes to the server list | `shared_preferences.json` and `sources.json` in the same folder |
| Downloaded posters (at most 300 MB) | `images` in the same folder |
| TMDB key | development build: Windows Credential Manager, entry `Dhara/tmdb`. The installed app carries a key of its own if it was built with one, and keeps none |
| My List, history and positions once more, only if you named a sync folder | `dhara-sync-<a random name>.json.gz` in that folder |
| The same file, only if you signed in to Google | a folder called `Dhara` in your Google Drive, which the app makes and you can see there |
| The sign-in to Google, only if you signed in | Windows Credential Manager, entry `Dhara/google`. It is what Google gave the app, never your password, which the app does not see |
| Videos you downloaded, and their subtitle files | `Dhara` in your Downloads folder, one folder per title, unless you pick another folder in Settings. A file that is not whole yet ends in `.part` |

The app contacts the servers you enabled, an address you paste into
"Play a URL", TMDB (only with a key; titles and years are sent) and
AniList (when the Anime page is opened; nothing about your library is
sent). The installed app also asks, on its first start, the servers of its
list whether they answer, and fetches its library from the one address it
was built with: a plain download that sends nothing about you or your PC.
If it was built with an address for updates, it asks there once a day
whether a newer version exists (the same kind of plain request, which does
not even say which version you have) and tells you; it fetches and
installs nothing unless you click for it.
If you sign in to Google for syncing, it also talks to Google
(`oauth2.googleapis.com` to sign in and out, `www.googleapis.com` for
your Drive), and Google then knows what the sync file holds. Without a
sign-in Google is never contacted.
It contacts nothing else and writes no log.

## Downloads

**Download** on a film's page, the arrow on an episode's line or on a
line of the list of copies saves that video. If the film or episode lies
on several servers, the app asks which copy, the one Play would take
first. The **Downloads** page shows what is on the way and what is saved;
the title bar shows the progress while something is fetched.

- Two downloads run at once (one to three, in Settings). They run only
  while the app is open; what was not finished goes on at the next start.
- A download that broke off goes on where it stopped if the server says
  the file is still the same, and starts again otherwise.
- **Play** on a saved line, or Play on the title's page, plays the file
  from the disk: no server is asked. The position and the history are
  the same whether a video is streamed or played from the disk.
- A saved file is only ever opened by the app's own player, after a look
  at it: it must lie in the downloads folder and start as a video file
  does. The app starts no other program with it; **Copy path** gives you
  the path for one of your own.
- The cross on a saved line deletes the video and its subtitle files
  from the disk, after asking. Removing the app does not delete your
  downloads.

## On several PCs

My List, the watch history and where you left each video can be the same
on every PC you use Dhara on. It is off until you switch it on. There are
two ways, and both can be on at once: through your Google Drive, which
needs nothing but a Google account, or through a folder that a program
of yours keeps the same on all PCs.

### Through your Google Drive

This needs a copy of Dhara that was built with a Google client (see
[Building it](#building-it)); a copy built without one does not show the
row. Every PC needs Dhara 1.5.0 or newer.

1. In Dhara: Settings, **Sync between PCs**, row **Google Drive**,
   **Sign in…**, then **Get a code**.
2. Dhara shows an address (`https://www.google.com/device`) and a code.
   Open the address in your own browser, on this PC or on your phone,
   type the code, pick your Google account and agree. **Copy address**
   and **Copy code** save the typing.
3. A few seconds later the dialog says "Signed in." Do the same on your
   other PCs, with the same Google account.

Good to know:

- **Dhara never sees your password.** You type it on Google's page, in
  your browser. Dhara opens no page itself and shows none.
- **All Dhara can reach in your Drive is what it made itself**: a folder
  called `Dhara` with one small file per PC. It cannot see, read or
  change any other file of yours. That is the one permission it asks
  for (Google calls it "See, edit, create, and delete only the specific
  Google Drive files you use with this app").
- **What you watched then lies in your Drive, and Google keeps it**: the
  addresses of the videos and when you watched them. Nothing else of the
  app goes there.
- Do not make a folder called `Dhara` in your Drive yourself for this:
  the app cannot see a folder it did not make, and makes its own. If you
  delete its folder or a file in it, the app writes them again at the
  next sync; nothing is lost.
- **Sign out** removes the sign-in from this PC and tells Google that it
  is over. The folder in your Drive stays; delete it there if you want
  it gone. You can also take Dhara off yourself in your Google account,
  under the apps that have access.
- If the row says the sign-in is over, sign in again: Google ends a
  sign-in that was not used for a long time, and one made while the
  Google Cloud project behind the copy is still in "Testing" after seven
  days.
- A friend signs in to their own Google account and gets their own list.
  Two people who sign in to the same account share one list and history.

### Through a folder

You need no account for this in the app.

1. On each PC, have a program that keeps one folder the same on all of
   them. OneDrive comes with Windows; Google Drive for desktop, Dropbox
   and others do the same. It has to be installed and signed in on every
   PC that is to take part, and it runs by itself in the background.
2. Make a folder in it, say `Dhara`.
3. In Dhara on each PC: Settings, **Sync between PCs**, **Choose
   folder…**, and pick that folder.

From then on each copy of Dhara writes one small file into the folder and
reads the files of the others: when it starts, every five minutes, and a
little after you watched something or changed My List. **Sync now** does
it at once. Of two changes to the same thing the later one counts, so
keep the PCs' clocks right. What you take out of the history or off the
list on one PC goes on the others too.

Good to know:

- Dhara itself contacts nobody for this. It only reads and writes files
  in that folder; your cloud program carries them. So how fast a change
  arrives is up to that program, usually well under a minute.
- **What you watched then lies in that folder**, in your cloud: the
  addresses of the videos and when you watched them. Nothing else of the
  app goes there: not the library, not your settings, not the server
  list, no key. A video you played from a pasted address stays on its PC.
- A title on another PC's list that this PC's library does not have yet
  is put on the list once the library has it.
- Every PC needs Dhara 1.3.0 or newer. An older Dhara cannot open a
  library that a newer one has used.
- A friend who uses Dhara needs none of this unless they want their own
  list on several PCs of their own; they then use a folder in their own
  cloud. Do not share one sync folder between two people, or their lists
  and histories become one.
- **Stop** switches it off on that PC. The file it wrote stays in the
  folder; delete it there if you want it gone.

## Removing it

Uninstall Dhara from Windows Settings, Apps. That removes the app and its
shortcuts and leaves your data. To remove the data too:

- delete the folder `%APPDATA%\com.dhara\dhara`
- in Control Panel, Credential Manager, Windows Credentials, remove
  `Dhara/tmdb`
- if you signed in to Google: press **Sign out** in Settings before you
  uninstall (or remove `Dhara/google` in Credential Manager and take
  Dhara off in your Google account), and delete the `Dhara` folder in
  your Google Drive
- delete the `Dhara` folder in your Downloads folder (or the folder you
  picked), if you no longer want the videos you downloaded

## Security

The servers are not trusted. What they send is parsed, never rendered or
run, and the player is locked down before it opens anything: no scripts,
no yt-dlp, no configuration file, and network protocols limited to
`http` and `https`. The whole review, rule by rule, is in
[docs/security-review.md](docs/security-review.md).

The player is where a hostile file would attack, so the app does not ship
the libmpv that media_kit bundles, a build of September 2023 that gets no
fixes. It ships a current one in its place (mpv 0.42 of November 2026).
That holds only as long as newer builds are taken: see
[Keeping the player up to date](#keeping-the-player-up-to-date).

The app starts one program only, and only when you ask: the installer of
a newer version, after it checked that the file is the one its maker
signed (see [Building it](#building-it)). It never updates by itself.

The app has no accounts of its own. If you sign in to Google for
syncing, you do so in your own browser: the app shows an address and a
code, opens no page, listens on no port and never sees a password. It
keeps what Google gives it in Windows Credential Manager, asks for the
one permission that covers only the files it made itself, and reads
what it finds in your Drive as untrusted input, like a server's answer.

## Keeping the player up to date

The player library is the dependency to watch. This is how it gets into
the app:

- `pubspec.yaml` pins `media_kit`, `media_kit_video` and
  `media_kit_libs_windows_video`. media_kit drives libmpv; the libmpv it
  bundles itself is the one of 2023 and is left out of the app.
- `windows/libmpv.cmake` names one build of libmpv: an archive of the
  Windows builds that mpv.io lists (`shinchiro/mpv-winbuild-cmake` on
  GitHub), its address and its SHA-256. A build of the app downloads that
  archive once, keeps it in `windows/libmpv/` (not in git), uses it only
  if its SHA-256 is the one written there, and puts the `libmpv-2.dll`
  from it beside the app. The app loads that file by its full path and no
  other.
- `tool/bundled-libraries.sha256` holds the SHA-256 of that
  `libmpv-2.dll`, and `tool/package.ps1` makes no installer from a
  different one.

To see which libmpv a build holds, look at the version stamp of the file
(today `v0.42.0-38-gbcde6b93c`):

```powershell
(Get-Item dist\Dhara-*\libmpv-2.dll).VersionInfo.ProductVersion
```

**Every month or two, and before every new installer, take the newest
build:**

1. Run `pwsh tool/update-libmpv.ps1` (`-Check` only says whether there
   is a newer build). It finds the newest
   `mpv-dev-x86_64-<date>-git-<hash>.7z` of
   <https://github.com/shinchiro/mpv-winbuild-cmake/releases> (not the
   `v3` file, which only runs on newer processors), downloads it, and
   goes on only if its SHA-256 is the one GitHub shows beside it. Then it
   writes the three values of `windows/libmpv.cmake` (the file name, the
   date in the address, the SHA-256), the line for `libmpv-2.dll` in
   `tool/bundled-libraries.sha256`, and the build's name in this file
   and in the table of [docs/security-review.md](docs/security-review.md).
2. It then runs `flutter build windows --release` and the tests that
   drive the real `libmpv-2.dll`: every hardening option is set and read
   back, every script mpv starts by itself must be off, a redirect must
   not be followed, a playlist sent in place of a video must not open a
   file of this PC, and a video is played from a local web server. A
   failure here means an option changed its name or its meaning, or mpv
   has begun to do something new by itself. Do not go on until it is
   understood; the script says how to put the old pin back.
3. Run `flutter test`, all of it, and look at `git diff`.
4. Run `pwsh tool/package.ps1`, install what it makes and go through
   [docs/manual-test.bn.md](docs/manual-test.bn.md) (in Bangla): a film,
   a seek, subtitles, a second sound track, the end of an episode, and
   the decoder line of the info panel (the I key).
5. Commit. The script commits nothing.

The script was tried on 2026-11-20 in a copy of the repository that pinned
an older build: it took the build of 2026-11-11 and wrote exactly the
files as they are here. Its last part, the build and the tests, has not
run yet, as there was no newer build to take.

Do not wait much longer than that. On 2026-11-18 that source kept its
last 30 builds, the oldest less than six weeks old. Once the pinned build
is gone from there, a PC without the archive in `windows/libmpv/` cannot
build the app until a newer build is pinned.

Now and then also run `flutter pub outdated` and look at the three
media_kit packages. If one is newer, read its changelog, raise the three
versions together in `pubspec.yaml`, build, and go through steps 3 and 4.

**What the first change of build took (2026-11-18).** mpv 0.42 has things
in it that the build of 2023 lacked, and the app had to switch them off
before it could ship: Lua scripts that mpv starts by itself, among them a
hook that runs `yt-dlp`, and a libcurl that opens `http` addresses past
the protocol whitelist. Findings 11 and 12 of the security review say
what was done. A newer build may bring more of that kind; the tests of
step 3 are there to notice.

**What was tried with it:** all automated tests, and in the running app a
video from a web server on this PC, which played with hardware decoding
and was sought in. **Not tried yet:** real BDIX servers, a file with
several sound tracks or subtitles, a Dolby TrueHD track (this build has a
decoder for it, the old one had none) and an `https` server.

## Building it

You need Flutter (stable channel), Visual Studio 2022 Build Tools with the
*Desktop development with C++* workload, and Windows Developer Mode.

```powershell
flutter pub get
flutter analyze
flutter test
flutter run -d windows --release
```

To make the installer you also need
[Inno Setup 6](https://jrsoftware.org/isinfo.php)
(`winget install --id JRSoftware.InnoSetup -e`):

```powershell
pwsh tool/package.ps1
```

The script builds the release, compares every bundled library with the
SHA-256 list in `tool/bundled-libraries.sha256`, and writes the installer
and its checksum to `dist\`. An installer is only as trustworthy as the PC
it was built on.

There are two builds of the one code. `flutter run` and
`tool/package.ps1 -Dev` give the **development build**, with the pages
that build a library (Server Discovery, Library index, Titles and
matching, the TMDB key). `tool/package.ps1` without `-Dev` gives the
**production build**, which is ready to use and has none of them. To make
one that fills itself:

1. In the development build, open **Library index** and press **Write
   snapshot**. It writes the library to one file (77 MB for 577,000
   videos), without what you watched, your list or your key.
2. Put the file where the installed app can fetch it. On Google Drive:
   upload it, share it with "anyone with the link" and copy the link. A
   newer snapshot goes under the same link with "Manage versions".
3. Make the installer with that link, and with a TMDB key if the app is to
   show posters for what it finds later:

   ```powershell
   pwsh tool/package.ps1 -SnapshotUrl "<the link>" -TmdbKeyFile D:\keys\dhara-tmdb.txt
   ```

   The key file holds the key and nothing else and must lie outside this
   repository. The key becomes part of the program, so everyone who gets
   the installer can read it out: give the installer only to people you
   would give the key. `-SnapshotFile <file>` puts the snapshot into the
   installer itself (it then is about 77 MB larger), for a PC that cannot
   reach the link.

A snapshot is read as untrusted input: only videos on a server of the
app's own list are taken from it.

To let installed copies sync through Google Drive, they need a Google
client: it tells Google which app is asking. You make one, once, in a
Google Cloud project of your own (free; Google renames these pages now
and then):

1. At [console.cloud.google.com](https://console.cloud.google.com) make a
   project.
2. **APIs & Services**, **Library**: find **Google Drive API** and enable
   it.
3. **Google Auth Platform**: fill in **Branding** (a name and your
   e-mail address), and under **Audience** choose "External". While the
   project is in "Testing", only the Google accounts you list there as
   test users can sign in, and their sign-in ends after seven days;
   **Publish app** opens it to any Google account and ends that limit.
4. **Data Access**, "Add or remove scopes": add
   `https://www.googleapis.com/auth/drive.file` and no other.
5. **Clients**, "Create client", application type **TVs and Limited
   Input devices**. Download its JSON, or copy the client ID and the
   client secret into a text file of two lines, the ID first. Keep the
   file outside this repository.
6. Make the installer with it, beside the other options:

   ```powershell
   pwsh tool/package.ps1 -SnapshotUrl "<the link>" -TmdbKeyFile D:\keys\dhara-tmdb.txt -GoogleClientFile D:\keys\dhara-google.json
   ```

The client ID and secret become part of the program, like the TMDB key,
so whoever has the installer can read them out. They say which app
asks, not who the user is: nobody reaches anybody's Drive with them
unless that person agrees on Google's page. What they can be misused
for is asking in your project's name, so give the installer to people
you trust, and if the secret gets out, make a new one in Google Cloud
and build again. The development build takes no client from the
script: there you type the two into the sign-in dialog, and they are
kept in Windows Credential Manager (`Dhara/google-client-id`,
`Dhara/google-client-secret`).

To let installed copies offer the next version themselves, they need an
address to ask and a key to check the answer with. Once:

1. Make the key pair, on a PC you trust, outside this repository:

   ```powershell
   pwsh tool/sign-update.ps1 -NewKey D:\keys\dhara-update
   ```

   `dhara-update.private.pem` signs updates: whoever has it can make
   installers every installed copy takes, so it never goes into the
   repository, an installer or a message, and a copy of it belongs
   somewhere safe (without it no copy can be updated from inside again).
   `dhara-update.public.txt` is no secret.
2. Put a file called `dhara-update.json` (anything will do for now) where
   the app can fetch it, on the same host the installers will lie on. On
   Google Drive: upload it, share it with "anyone with the link" and copy
   the link.
3. Make the installer with both:

   ```powershell
   pwsh tool/package.ps1 -SnapshotUrl "<the link>" -TmdbKeyFile D:\keys\dhara-tmdb.txt -UpdateUrl "<link of dhara-update.json>" -UpdateKeyFile D:\keys\dhara-update.public.txt
   ```

Then, for every later version (raise `version` in `pubspec.yaml` and
`dharaVersion` in `lib/core/app_info.dart` first):

1. Make its installer with the same options, and put it on the same host
   as a file of its own (on Drive: upload, share, copy the link).
2. Sign it, with the link of **the installer** (not of the notice). The
   script first fetches what lies at that link and signs nothing unless
   it is this installer. It writes `dist\dhara-update.json`, the update
   notice:

   ```powershell
   pwsh tool/sign-update.ps1 -Installer dist\Dhara-Setup-<version>.exe -InstallerLink "<link of the installer>" -KeyFile D:\keys\dhara-update.private.pem -Notes "What is new."
   ```

3. Put that notice in the place of the old one, under the same link (on
   Drive: "Manage versions", "Upload new version").

Within a day every installed copy shows **Update**. A copy takes a notice
only if it is signed with the key it was built with, and an installer only
if it is the very file the notice names. Copies made before version 1.2.0,
or without the two options, never ask: they get the newer version by
running its installer.

## Measured

On the PC the app is made for (Ryzen 5 5500U, integrated graphics,
Windows 11), a library of 23,389 videos:

| | Goal | Measured |
|---|---|---|
| Cold start | under 2 s | 0.85 to 0.9 s |
| Search | under 100 ms | 2 to 7 ms by title |
| Playback start | under 2 s | 0.7 to 1.8 s on real BDIX servers |
| Installer | about 80 MB at most | 48.3 MB (the app's files: 168 MB); with a snapshot inside, 120.9 MB |
| First start of the installed app | | Home filled 100 seconds after the start: 577,000 videos fetched (77 MB) and put in place |
| Idle memory | | 196 to 210 MB working set on Home |

## What it cannot do yet

- 16 of the 52 servers in the list are websites of their own kind. The app
  can test them but cannot read them.
- `https` servers with a self-signed certificate are refused.
- It was built and tried on Windows only.
- Syncing through Google Drive needs a copy built with a Google client;
  the app carries none of its own.

## More to read

- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md): how each part works, what
  was measured and tried, and the known gaps
- [docs/security-review.md](docs/security-review.md): the security review
- [docs/manual-test.bn.md](docs/manual-test.bn.md): what to try by hand
  after a new installer is made (in Bangla)
- [assets/sources/README.md](assets/sources/README.md): the format of the
  server list
- [BRIEF.md](BRIEF.md): the brief the app was built from

This product uses the TMDB API but is not endorsed or certified by TMDB.
