# Dhara: roadmap after 1.0.2

What the user asked for on 2026-11-20, with what was found while answering
and what is still to be decided. Nothing on this list is started. The phases
that are done are in the status table of [DEVELOPMENT.md](DEVELOPMENT.md).

## Confirmed

- The green band under a 4K HEVC film is gone in 1.0.2 (`hwdec=auto-copy-safe`).

## Asked for

### 1. Two builds: development and production

- **Development**: for the user only. Server list, Server Discovery, Library
  index, "Titles and matching", Needs review and the TMDB key stay as they are.
  A first piece is in since 2026-11-21: a development build (every build
  but a release, or `--dart-define=DHARA_DEV=true`) has Library index and
  Titles and matching on the rail.
- **Production**: to install on another PC or to give to a friend. Ready to
  use: no three steps on Home (`_GetStarted` in
  `lib/features/home/ui/home_screen.dart`), no indexing by hand, no API key.
- While the library fills by itself: a loader with a message, or a small
  progress display in the header, and Home is shown as soon as some films
  are there.

Decided by the user on 2026-11-21 (the work itself is not started):

- One codebase, two builds chosen at build time (`--dart-define`; the
  switch `DHARA_DEV` is there already). On the user's own PC both use the
  same data folder, as the installed app and `flutter run` do today.
- The development build writes a **snapshot** of the library (videos,
  folders, titles with their TMDB data, episodes) and the production build
  starts from it. Measured on 577,000 videos and 90,778 titles: about 50 MB
  packed (videos 15.5, titles 14.7, episodes 12.5, the rest 8).
- **Where the snapshot comes from:** the user keeps it on their Google
  Drive, shared with everyone who has the link, and a newly installed
  production build fetches it from there. This changes two rules of the
  brief's section 7 (the app contacts a host that is neither a source nor
  TMDB nor AniList; what it fetches fills the library), so the brief gets a
  line for it. To be found out first: a file of this size is not handed out
  by Drive's plain download address without a confirmation step, and that
  step is nothing Google documents. The address is a build-time value, so
  another place (a release on GitHub) can stand in. A snapshot inside the
  installer stays possible as an option of `tool/package.ps1`, for a PC
  without a connection to Google; the installer is then about 100 MB.
  Whatever a snapshot says, a video's address is only taken if it lies on
  a server of the source list.
- **A TMDB key is built into the production build**, so that titles found
  after the snapshot get their posters and a title page its details. The
  user's reasoning: the app goes only to people they trust. What a key that
  is read out of the program can do: use up the request allowance, or get
  the key suspended by TMDB; then posters stop until a build with a new key
  is made. It gives no way into the user's TMDB account as long as it is
  the API key or the read-only token. It is given to the build from
  outside the repository (never committed), and it changes section 7's
  rule on secrets for this build only; the development build keeps asking
  for the key and keeping it in Windows' Credential Manager.
- On first start the production build fetches the snapshot, tests the
  servers of the starter list by itself (not the unchecked candidates),
  switches on the ones the app can read, and lists only titles that have a
  copy on one of them. After that it re-reads the servers in the
  background, with the progress in the header.
- The user ran the matching once more in the development build before the
  first snapshot (2026-11-21).
- Not part of it: updates of the app from inside the app (point 2).

The increments, as proposed: (1) what a production build hides, and a
development installer; (2) writing a snapshot; (3) reading one into an
empty library, with progress; (4) fetching it, and the first start of a
production build; (5) the key built in; (6) reading the servers again in
the background; (7) packaging, docs, version 1.1.0.

Found out on 2026-11-21, before the work began: **Google Drive does hand
a large file to a program.** The address
`https://drive.usercontent.google.com/download?id=<id>&export=download&confirm=t`
answered with the file itself for a public file of 476 MB and for one of
5 bytes: no cookie, no sign-in, no redirect, one host, with its length
and with ranges; 50 MB came in 106 seconds on the user's connection. The
plain download address gives the large file only as a page that asks to
confirm. None of this is documented by Google, so it can stop working;
the address is a build-time value, and a production build that cannot
fetch its snapshot is to read the servers by itself. The user's
repository on GitHub is public and has no release yet, so a release asset
can stand in later (it needs a second host: GitHub redirects). To put a
newer snapshot under the same link: Drive, "Manage versions", "Upload new
version".

Agreed with the user on 2026-11-23: the seven increments as above, and
three lines for section 7 of the brief, each written into it with the
increment that needs it (a production build fetches its snapshot from the
one address built into it and tests the starter servers by itself; a
snapshot is untrusted input; a production build carries a TMDB key given
at build time).

Done:

- **(1), 2026-11-23.** A release is a production build unless it is made
  with `DHARA_DEV`: no Titles and matching, Library index, Needs review or
  TMDB key, no three steps and no key notice on Home.
  `tool/package.ps1 -Dev` makes the development installer ("Dhara Dev",
  beside the production app). See "Development and production builds" in
  DEVELOPMENT.md. Until (4) to (6) are in, a production build cannot fill
  an empty library.
- **(2), 2026-11-24.** The Library index page of a development build has
  **Write snapshot**: the library as one gzip file of JSON lines, without
  what only this PC should know. On the user's library it is 76.6 MB (not
  the 50 MB estimated: the folders and what the file names say are in it
  too), written in 14 seconds.
- **(3), 2026-11-24.** A snapshot is read into an empty library
  (`readSnapshot`; **Read snapshot** on the Library index page of a
  development build, for trying it with a data folder of its own). It is
  read as untrusted input, and the brief says so now: only what lies on a
  server of the source list is taken. The user's snapshot went in whole
  (1.81 million rows, none left out) in about a minute and a half.
- **(4), 2026-11-24.** A production build makes itself ready the first
  time it starts: it fetches the snapshot from the address it was built
  with (`tool/package.ps1 -SnapshotUrl`, which takes a Google Drive share
  link), reads it, and meanwhile tests the hand-checked servers of the
  starter list and switches on the ones it can read. Home shows how far
  that is, and what to do if it fails. The brief has its line for this.
  Tried with a real production build on a data folder of its own, with the
  snapshot file laid into it: Home filled by itself in under two minutes;
  killed half way and started again, it cleaned up and filled again. Two
  faults that trial found were put right before the commit (a snapshot
  lying in the folder was not read by a build without an address; nothing
  kept a crawl from starting while a snapshot was being read).
  **Tried for real on 2026-11-24**, after the user put their snapshot on
  Google Drive: a production build given that address fetched it (76.65
  MB), read it and showed Home by itself, about a minute and a half after
  it was started on an empty folder. The link is not written into the
  repository, which is public: it is given to `tool/package.ps1
  -SnapshotUrl` when building.
- **(5), 2026-11-24.** A production build carries a TMDB key if it is
  built with one (`tool/package.ps1 -TmdbKeyFile`, from a file outside the
  repository; never printed, and what the build leaves of it on the PC is
  removed), and looks titles up by itself. The brief has its line for
  this. **No real key was used**: tried with made-up keys against a
  stand-in for TMDB. The installer with the real key should be made after
  the PC is set up anew.

- **(6), 2026-11-24.** A production build reads the enabled servers
  again by itself: it looks every hour whether the index is more than a
  day old, the first time 15 seconds after its first start has made it
  ready. A pill in the title bar says what is being done in the
  background and how far it is. Tried with a real production build after
  it had fetched the user's snapshot: the reading began by itself, and
  the library grew by 5,818 videos in three minutes.

- **(7), 2026-11-24.** Version 1.1.0. `tool/package.ps1 -SnapshotFile`
  puts a snapshot into the installer, which the app reads before it
  fetches one. The README (English and Bangla) says what the installed
  app does by itself and how to make such an installer, and the manual
  test list has the first start of a production build. Two test
  installers were made with the script and their programs run: one that
  fetched the user's snapshot from Google Drive (48.3 MB), one with the
  snapshot inside and a made-up key (120.9 MB).

All seven increments are done. What is left for the user: make the real
installer after the PC is set up anew, with a TMDB key made after that
(`tool/package.ps1 -SnapshotUrl "<the Drive link>" -TmdbKeyFile <file>`),
and try it on a second PC with the list in `docs/manual-test.bn.md`.

Seen while this was built, and left as it is:

- Reading a snapshot takes a minute and a half, three quarters of it for
  the search index of the videos. A snapshot that carried the index
  ready-made would be faster and larger.
- After a reading that was cut off, the window opens only once the half
  that was read is taken out (more than nine seconds for 320,000 videos),
  with nothing on the screen meanwhile.
- A fetch that is cut off starts from the beginning the next time; the
  part that was saved is not used.
- The pill in the title bar cannot be clicked, and a production build
  has no way to stop a reading of the servers but to close the app.
- The count in the title bar ("29 / 467 servers online") takes the
  unchecked candidates into its total, which a production build never
  asks.

### 2. Updates from inside the app

- Wanted if it is not hard. Proposed: releases on GitHub; the app asks once a
  day for the latest version, shows "Update available", and on a click
  downloads the installer, checks its signature against a public key built
  into the app, and starts it. Never silent.
- Needs: a change to the brief (a new host, and running a downloaded
  installer after the check), a public place for the releases, and a signing
  key that never lives on the PC as it is now (so: after the reset).
- An unsigned installer shows Windows' SmartScreen warning on another PC.

Agreed with the user on 2026-11-25 (the plan, and five lines for section 7
of the brief, each written into it with the increment that needs it):

- **Where:** the user's Google Drive, like the snapshot, not a release on
  GitHub. The production installer carries the user's TMDB key and the
  snapshot's address, and a public release would hand both to everyone;
  and a release asset answers with a redirect from `github.com` to
  `release-assets.githubusercontent.com` (seen on 2026-11-25), which the
  brief's rule on redirects does not allow. Drive is one host without a
  redirect, and the address is a build-time value, so no host is named in
  the code. Two files: an **update notice** under a link that stays
  (a new version of it is uploaded for each release), and each release's
  installer as a file of its own.
- **The check:** the notice is signed (ECDSA P-256 over SHA-256) and holds
  the version, the installer's address, its size and its SHA-256. The app
  checks the notice against the public key it was built with, then the
  installer it fetched against the notice. The version is signed too, so
  an older installer cannot be passed off as a newer one. Done by Windows'
  own CNG, with no new package.
- **The public key** is given at build time (`tool/package.ps1`); a build
  without it, or without the address, has no updater at all. The private
  half is made after the PC is set up anew and never enters the
  repository; until then tests make their own key pairs.
- **Handing over:** after the check the app starts the installer, which
  shows its usual pages (per user, no admin rights, nothing silent), and
  closes itself.
- A development build does none of it.

The increments: (1) the signature check; (2) the update notice, its
reader, and `tool/sign-update.ps1`; (3) asking once a day, the build
options, Settings; (4) fetching and checking the installer; (5) starting
it on a click, the pill in the title bar, the dialog; (6) docs, the
manual test list, the security review, version 1.2.0, and a try of the
whole way with a test copy.

Done:

- **(1), 2026-11-25.** SHA-256 and the signature check, through Windows'
  CNG (`lib/features/update/update_signature.dart`). Tested against
  published signatures and against key pairs made inside the tests.
- **(2), 2026-11-25.** The update notice and its reader
  (`lib/features/update/update_notice.dart`), and `tool/sign-update.ps1`,
  which makes the key pair and signs a release. The script was run by the
  tests with keys of their own; no real key exists.
- **(3), 2026-11-25.** A production build asks once a day whether a newer
  version exists, and Settings says what it found and has **Check now**.
  `tool/package.ps1 -UpdateUrl` and `-UpdateKeyFile` give a build the
  address and the key; without them it never asks. The brief has its
  lines on the network, on untrusted input and on secrets. Nothing is
  fetched or installed yet. A test copy was made with the two options and
  the values were found in its program; **not tried:** a build asking a
  real address (there is no notice anywhere yet).
- **(4), 2026-11-25.** Fetching the installer a notice names into the
  data folder and checking it: its length and SHA-256, read back from
  the disk, must be the ones that were signed, or it is removed
  (`lib/features/update/installer_fetcher.dart`). Nothing in the app
  calls it yet; the button comes with (5).
- **(5), 2026-11-25.** A newer version is offered: an **Update** pill in
  the title bar and **Install…** in Settings open a dialog that says
  what will happen, and its **Download and install** fetches the
  installer, checks it, starts it and closes the app. The brief has its
  two last lines (the exception to "nothing is ever executed", and that
  an update is only ever offered). The start itself was tried with a
  small program of Windows standing in for an installer. **Not tried:**
  the whole way with a real installer and a real notice, which needs
  files put on a host by the user; that is part of (6).
- **(6), 2026-11-25.** Version 1.2.0. The README (English and Bangla)
  says how to make the key, a release that updates, and the notice for
  each later version; the manual test list has a section for trying it
  with a test copy and a key made for the test. A test installer of
  1.2.0 was made with the script and signed with a key made for that
  and thrown away: the script read the version out of the installer, the
  app's reader took the notice, and the fetcher took the 48 MB installer
  from a web server on this PC and refused it with one byte changed (see
  "Tried with a real installer" in DEVELOPMENT.md).

- **2026-11-26.** The user tried it with a test copy (section 6 of the
  manual test list). Asking, the notice, the pill and the dialog worked
  in the installed copy; the installer was refused, rightly, because
  the notice had been signed with the notice's own link in place of
  the installer's. `tool/sign-update.ps1` now fetches what lies at the
  link and signs nothing unless it is the installer. Google Drive does
  hand an `.exe` to a program.

All six increments are done. What is left, and is the user's: the whole
way once with a test copy (section 6 of `docs/manual-test.bn.md`; it
needs two files on a host); and, after the PC is set up anew, the real
key pair and the first real installer with `-UpdateUrl` and
`-UpdateKeyFile`. Copies of 1.1.0 and older have nothing that asks: the
first installer with an updater in it is installed by hand.

Seen while this was built, and left as it is:

- A fetch that breaks off starts from the beginning the next time.
- The app asks once a day, also after an asking that failed: a PC that
  was offline at that moment hears of an update a day later, or with
  **Check now**.
- The private key is kept as a plain file; the script has no passphrase
  for it (its prompt could not be tried from here).
- Whoever can change what the address answers can keep a copy from
  seeing a newer version (by answering with an old notice or none), but
  cannot make it take anything unsigned.


### 3. A longer server list

- Source: <https://sites.google.com/view/bdixftpserverlist/media-ftp-servers>.
  Read on 2026-11-20: about 800 different addresses on about 670 hosts, under
  roughly 400 names. The starter list has 38 servers on 43 hosts, 29 of which
  are on that page.
- Many are inside one ISP's network (10.x, 172.16.x) and will only answer
  its customers.
- Step 1, done on 2026-11-20: 619 of them are in the app as candidates
  (`assets/sources/candidate_sources.json`, switched off, type not known
  yet); left out are the servers the starter list has, social networks and
  the like, and home-network addresses.
- Step 2, done on 2026-11-20: what the test finds a readable server to be
  becomes its type, a test run asks sixteen servers at a time in place of
  six, and Server Discovery can show only the readable servers or only
  those never tested.
- The user's test run, 2026-11-20 about 02:50 at night: of 657 servers 328
  answered and the app called 20 readable. Of the starter list 11 were
  readable and 15 did not answer, DhakaFlix and FTPBD among them, which
  answered on 13 and 17 Nov: that night's "did not answer" says little.
- Step 3, done on 2026-11-20: the front page of each candidate that
  answered was looked at once. One is a media server (CTGMovies' file
  server, now `ctgmovies-media` in the starter list). 203 candidates went
  (ISP company websites, domains that changed hands, empty web hosting);
  416 were left (415 since one more moved to the starter list). Also: a
  type a test finds is now saved by itself, so a
  candidate that is dropped does not stay behind as a copy.
- What it means: that page is a list of ISPs, not of media servers. More
  to watch will not come from a longer list but from reading the media
  websites the ISPs' pages point to (point 4). Most linked from the pages
  that answered: DhakaFlix (24 pages), ICC (13), CircleFTP's new site (8),
  moviemazic.xyz (7), CTGMovies, MovieHaat, FlixHub and Discovery FTP (5
  or 6 each), DhakaMovie, TimepassBD and eBox (4 each).
- Open: a second test run at another time of day, to see which of the 314
  silent candidates and the 15 silent starter servers answer then; taking
  in the servers the ISPs' pages link to that no list has yet.

### 4. Custom websites

- 20 of the 38 starter servers were custom websites without an adapter;
  18 of 51 are since 2026-11-20.
- Cost per site: saved sample pages, a parser of a few hundred lines, tests.
  The installed app barely grows; the codebase and the upkeep do (a site
  that changes its pages breaks its adapter). A site that only works by
  running JavaScript or after a login stays out (no WebView).
- Proposed: not all of them. After the longer list is tested, pick the few
  with the most content that is not already readable through a file server.
- Looked at on 2026-11-20, one front page each and a page or two more where
  it helped. No adapter was needed for the first three:
  - **CircleFTP** (new site, Circle HD): the films lie on its h5ai file
    servers. Twelve more of those are in the starter list now, so the two
    websites need no adapter.
  - **AmaderFTP**: an IIS server that lists its own folders. Read as that.
  - **Ctgstream**: Emby with a password-less user. Read as that.
  - **CTGMovies**: a Next.js app; its file server is in the starter list.
  - **FlixHub**: the first adapter, written on 2026-11-21
    (`FlixHubAdapter`). The film list comes a page at a time as JSON
    (`/movies?page=N`, 68 pages), every show's episodes are on its one
    page, and a video is one address (`/stream/movie/<name>`,
    `/stream/episode/<name>`) that answers with ranges and without
    signing in. Read from the real site: 1,897 films, 115 shows. Left out:
    subtitles (the site lists them per video, a request each) and the
    kids' section (it asks to sign in). Not yet tried: indexing and
    playing in the app.
  - **Khulnaplex**: the second adapter, written on 2026-11-21
    (`KhulnaplexAdapter`). Lists on numbered pages; a film or an episode
    is a plain file of the site, but its address stands only on a page of
    its own and the folders cannot be listed, so each costs a request
    (about 2,500 for a first crawl; later crawls read only the lists and
    the shows). Read from the real site: 1,252 films, 113 shows. Not yet
    tried: indexing and playing in the app.
  - **Elaach** (a candidate): films are plain mp4 files on
    `content.elaach.com`, which did not answer from this connection.
  - **NowHDTime** (behind Cloudflare, with accounts), **SunPlex**
    (WordPress with a sign-in form), **MojaLoss** (membership): not looked
    into further; likely to need an account, which the app does not do.
  - **FastPlex**, **Halum**, CTG Hub (a candidate): front pages that only
    link to other servers. No adapter can read them.
  - Did not answer that night, so not looked at: DFLIX, iHub, NaturalBD,
    MovieHaat, Funtime, FTPmedia, Radiant, Relax Time.
- Next: after a test run at another time of day, look at DFLIX and
  MovieHaat (among the most linked), then write the first adapter.

### 5. Renewing the libmpv pin

- Done on 2026-11-20: `tool/update-libmpv.ps1`, one command that finds the
  newest build, downloads it, checks the published SHA-256, rewrites
  `windows/libmpv.cmake`, `tool/bundled-libraries.sha256` and the build's
  name in the docs, builds, and runs the real-libmpv tests. Tried in a copy
  of the repository up to the rewriting; the build and test part has not
  run yet (the pinned build was the newest).
- Still open: a monthly job that does the same and opens a pull request,
  possible once there is CI.

### 6. Phase 9: downloads for offline viewing

- Built on 2026-12-10 (version 1.4.0), in the eight increments below and
  one the user asked for on the way (which copy is saved). Not tried
  against a BDIX server yet: `docs/manual-test.bn.md`, section 8.

Agreed with the user on 2026-12-10 (the plan, and four lines for the brief,
each written into it with the increment that needs it):

- **Playing a saved file:** by its path, with the protocol whitelist as it
  is (mpv reads a file of this PC by itself; tried). Only after the app
  looked at the file: in the downloads folder, a regular file, a video's
  extension, and starting as a video file does. A list saved under a
  video's name would otherwise be followed by the player (tried too).
- **Where:** `Downloads\Dhara` unless the user picks another folder in
  Settings; one folder per title; the server's name made safe; `.part`
  until a file is whole.
- **Fetching:** through `SafeHttpClient`, with `Range` and `If-Range` so
  that a broken download goes on only if the file is still the same; two
  at a time (one to three in Settings), the rest in a queue; in a
  background isolate; three tries, then "Failed". Files of Emby and
  Jellyfin servers with the session of `MediaSessions`, which is never
  saved. The subtitle files the library knows of come along.
- **Kept in** the library database (schema version 8, a table of its
  own): a download keeps its own label, so it outlives its server's entry
  in the index. Positions and history stay under the video's address on
  its server, and so travel with the sync of point 7.
- **Shown** on a Downloads page of the rail, in a pill in the title bar,
  and on the buttons of a title's page. The folder is shown with a button
  that copies its path; no program is started to open it.
- Both builds get it.

The increments: (1) safe names and the check of a saved file; (2)
resuming in `SafeHttpClient`; (3) the database; (4) the queue and what
fetches; (5) the Downloads page, the pill and Settings; (6) the buttons
on a title's page and in the list of copies; (7) playing a saved video;
(8) docs, the manual test list, the security review, version 1.4.0, and
a try of the whole way with a test copy.

Done:

- **(1), 2026-12-10.** What a file is called on the disk
  (`lib/features/downloads/download_names.dart`) and the check a saved
  file passes before the player gets its path (`saved_video.dart`,
  `video_signature.dart`). The brief has its lines under Player and
  Files. Found while building it: a cue sheet is followed like a
  playlist, and a look at a file's first bytes cannot be made tight for
  every container, so the player is also told which one reader to read a
  saved file with (see "Is it a video" in DEVELOPMENT.md). Nothing is
  fetched or played from the disk yet.
- **(2), 2026-12-10.** `SafeHttpClient.download` can go on where a
  download broke off: it asks for the rest on the condition that the
  file is still the same (`Range` with `If-Range`), writes a rest only
  if it is the one asked for, and starts again otherwise. The brief has
  its line under Network. Nothing calls it for a video yet.
- **(3), 2026-12-10.** Schema version 8: the tables `downloads` and
  `download_subtitles`, and `DownloadStore`, which gives a video and its
  subtitle files their names on the disk when they are added and keeps
  how far each one is. A 1.3.0 cannot open a library at version 8. Nothing
  fills the tables yet.
- **(4), 2026-12-10.** The queue: `DownloadController` and, in the
  library isolate, `fetchDownload`. A few at once, tries again by
  itself, goes on after a break, keeps nothing that does not start as
  a video, stops and removes. `SafeHttpClient.download` got `onSaving`
  for it.
- **(5), 2026-12-10.** The app has the queue: the Downloads page on the
  rail (where each one stands, pause, resume, try again, cancel and
  remove after asking, copy the path), the pill in the title bar while
  something is on its way, and the folder and "how many at once" in
  Settings. A test copy keeps its downloads in its own data folder.
  The rail scrolls where a window is too low for it.
- **(6), 2026-12-10.** The Download buttons: on a film's page, on every
  episode's line and on every line of a list of copies. They say where
  a download stands once it was asked for, and the subtitle files the
  index found beside a video come along. A saved video is not played
  from the disk yet: that is (7).
- **(6b), 2026-12-10, asked for by the user after trying (6).** Which
  copy is saved is the user's to say: where a film or an episode has
  several, the button asks, the best first; a line of the Downloads page
  names the file and its server.
- **(7), 2026-12-10.** A saved video is played from the disk, by its
  path, once the file was looked at and the player set to read it as the
  container it is; no server is asked, so it plays without a connection.
  Its saved subtitle files come along, its position and its place in the
  history are the ones of its address in the library, and a saved line
  of the Downloads page has Play. A file that is gone or does not play
  falls back to the servers. Not tried with a video from a BDIX server
  then; on 2026-12-23 the user reported that downloads from real BDIX
  servers work.
- **(8), 2026-12-10.** Version 1.4.0. The brief has its Phase 9 section;
  the READMEs have Downloads; the manual test list has section 8; the
  review is up to date. Tried once in a running copy (a debug build on a
  scratch data folder, off the screen) against a stand-in server on this
  PC that sends one folder slowly: the question which copy; pause at 464
  KB and resume from there (`Range: bytes=475136-` with `If-Range`, the
  file the same as the original afterwards); a copy with its subtitle
  file from a line of the list; Play from the Downloads page (the file's
  path, no request to the server, the subtitle shown, "This PC (saved
  video)"); the position kept ("Resumed from 0:09"); with the saved file
  moved away, the notice and the video from its server; with the server
  stopped, Play on the film's page from the disk, and a saved episode
  followed by the next saved one; Remove, which deleted the file.
  **Not tried in a running copy:** cancelling while a file is fetched, a
  failure and Try again, going on after the app was closed, another
  folder in Settings, an Emby or Jellyfin file, and anything on a BDIX
  server. Those are covered by automated tests only.

### 7. The user's data on several PCs

- Wanted: free. What has to travel is small (My List, history and resume
  positions, settings, the source list), not the library database.
- Proposed: a sync file in a folder that the user's own cloud program
  (OneDrive, Google Drive) keeps in step; the app reads and merges it. No
  account in the app, no new host, no secret.
- Other ways looked at: Supabase's free tier (live, but an account, a login
  and a stored secret; a free project is paused after a week without use);
  Firebase (weak on Windows desktop).

Agreed with the user on 2026-11-26 (the plan, and two lines for section 7
of the brief, written into it with the increment that needs them):

- **Where:** a "sync folder" the user names in Settings, inside whatever
  keeps a folder in step between their PCs (OneDrive, Google Drive for
  desktop, another such program). The app contacts nobody for it. Writing
  to Google Drive itself would need a sign-in to Google inside the app,
  which the brief rules out (no accounts, no browser, a stored secret).
- **One file per copy of the app:** each writes only its own and reads
  the others', so no two PCs ever write one file and the cloud program
  has no conflict to make copies of.
- **What travels:** My List, the watch history, and where videos were
  left. Not the settings (buffer and interface size are a PC's own), and
  not the source list for now.
- **Merging:** of two entries the one changed later holds; what was
  removed stays in the file, marked as gone, so another copy does not
  bring it back. This rests on the PCs' clocks.
- **A title** is named by its TMDB id, else by the names its files give
  it; one that a PC's library does not have yet waits there.
- **A sync file is untrusted input:** read strictly, and a video's
  address only if it lies on a server of the source list (so a video
  played from a pasted address does not travel).
- The library database goes to schema version 7 for it, which a 1.2.0
  does not open: every PC needs the new version.

The increments: (1) the sync file, its reader and writer; (2) schema 7,
writing out what a copy knows and merging in what another wrote; (3) the
folder setting, when it writes and reads, Settings, the brief's lines;
(4) removals that reach the other PC, and My List entries that wait;
(5) docs, the manual test list, version 1.3.0.

Done:

- **(1), 2026-11-26.** The sync file (`lib/features/sync/sync_file.dart`):
  what it holds, how it is written (JSON, packed), and a reader that
  takes it apart as untrusted input. Nothing reads or writes one yet.
- **(2), 2026-11-26.** Schema version 7 (what was taken out of the
  history and off My List is noted, with when), writing out what a copy
  knows, and merging in what others wrote (`SyncStore`). Removals are in
  it already, not left for (4): a merge without them would bring back
  what was taken out. A title another library lacks needs no list of its
  own to wait in: the other copy's file stays in the folder and is read
  again. The file lost its list of positions: a history entry says where
  its video was left. Nothing in the app calls any of it yet.
- **(3), 2026-11-26.** Syncing itself (`SyncController`): Settings has
  **Sync between PCs**, where a folder is picked; the app then merges
  what lies there and writes its own file, when it has started, every
  five minutes, and on **Sync now**. Both builds have it. The brief has
  its two lines. Tried with two libraries sharing a folder on this PC, in
  the automated tests; **not tried:** a folder that a cloud program
  carries between two real PCs.
- **(4), 2026-11-26.** What changes on a PC goes out twenty seconds
  later, not only at the next round: when the player is closed, a title
  is put on My List or taken off, or a video is taken out of the history.
  Tried also with each library in an isolate of its own and on disk, as
  the app has it. (Removals and waiting titles, planned for this
  increment, were done in (2).)
- **(5), 2026-11-26.** Version 1.3.0. The README (English and Bangla) has
  "On several PCs": how to set it up, what then lies in the folder, and
  what a friend needs (nothing). The manual test list has section 7: two
  copies on one PC sharing a plain folder, then two real PCs.

All five increments are done. What is left, and is the user's: to try it
with a real cloud folder between two PCs (section 7 of
`docs/manual-test.bn.md`). Every PC needs 1.3.0: a 1.2.0 does not open
a library at schema version 7.

Seen while this was built, and left as it is:

- A copy that is uninstalled leaves its file in the folder, and the
  others go on reading it. Nothing shows which file is whose, and
  nothing removes one; it does no harm, and can be deleted by hand.
- The settings and the source list do not travel.
- A test copy (`DHARA_DATA_DIR`) keeps its settings in memory, so its
  sync folder has to be picked again at every start.
- What is watched goes out when the player is closed, not while a video
  plays; an app closed within twenty seconds of that sends it at its next
  start.
- Two changes to one thing made on two PCs within the difference of
  their clocks can end with the earlier one winning.

### 8. Design

- Done on 2026-11-20: the filters on the search and browse page can be
  folded away (the "Filters" button).
- Done on 2026-11-21: Server Discovery has a search field.
- More versions of the logo to choose from (`lib/widgets/logo.dart`): a
  darker one, one with rounded corners on the play triangle and a changed
  wave under it, and a few more. Six were shown on 2026-11-20 (A is the
  logo as it is; B dark with a coloured mark; C rounded play and two waves;
  D deeper gradient and a longer wave; E dark with a stream of three waves;
  F the play over filled water). Chosen on 2026-11-20: **F** is the logo
  and the app's icon; A, B and C stay in the code as `DharaLogoStyle`
  (`classic`, `dark`, `rounded`) for later use, and so do the two shown
  after them: B with a rounded play triangle (`darkRounded`) and a dark F
  (`darkWater`).

### 9. Signing in to Google Drive, for the sync

Asked for on 2026-12-12: the sync of point 7 without the Google Drive
program on the PC. Google takes no password from another app, so the user
chose a sign-in in the browser with a token that reaches only the app's
own files. The folder way stays.

Found in Google's documentation on 2026-12-15:

- **The sign-in:** Google's flow for devices ("TVs and Limited Input
  devices"). The app shows an address and a code, the user opens the
  address in a browser of their own (on the PC or a phone) and types the
  code. Google allows it for a few scopes only, `drive.appdata` and
  `drive.file` among them. It needs no port on this PC and no page inside
  the app. Google's flow for desktop apps comes back to a port on the PC
  (a listener, and a browser the app starts); pasting a code into the app
  and an address scheme of the app's own are no longer supported.
- **The scope:** `drive.appdata`, the app's own hidden folder in the
  user's Drive. Google calls it non-sensitive. *(Wrong, as the user's
  first try showed on 2026-12-22: see (6a'). The scope is `drive.file`
  now.)*
- **A Google Cloud project in "Testing"** gives a sign-in that ends after
  seven days, to at most 100 listed users. One that is published ("In
  production") is open to any Google account. For non-sensitive scopes
  alone verification is not mandatory; without it the consent page shows
  no name or logo of the app. **Not confirmed:** that such a project
  shows no warning page and has no cap of 100 users; a real sign-in will
  tell.
- A simple upload to Drive takes 5 MB at most; a sync file may be 16 MB
  by the reader's limit, and is far smaller in practice.

Agreed with the user on 2026-12-18:

- The user opens the browser; the app starts nothing.
- Friends sign in with their own Google accounts, through the user's
  Google Cloud project: its client id and secret are given to a
  production build from outside the repository, like the TMDB key, and a
  development build takes them in Settings and keeps them in the
  credential store. They are in no tracked file.
- The lines the brief needs (section 2, and Network, Untrusted input,
  Secrets and Privacy of section 7) were proposed on 2026-12-15; each is
  written into the brief with the increment that needs it, once the user
  has agreed to its words.

The increments: (1) the docs say that downloads were tried on BDIX
servers; (2) `SafeHttpClient` can post a form and send bytes; (3) signing
in: asking for a code, waiting, renewing the token, signing out, the
token in the credential store; (4) the app's folder on Drive: listing,
reading and writing sync files; (5) `SyncController` syncs with Drive as
it does with the folder; (6) Settings, and what a build is given;
(7) tried with a real account, docs, the manual test list, version 1.5.0.

Done:

- **(2), 2026-12-18.** `SafeHttpClient.postForm`, `postBytes` and
  `patchBytes`. Nothing in the app calls them yet.
- **(3), 2026-12-18.** The sign-in (`lib/features/google/`): `GoogleAuth`
  asks for a code, asks whether the user typed it, renews and revokes;
  `GoogleSignIn` waits for the user, keeps the sign-in in the secure
  storage, hands out what a request needs and signs out. The user agreed
  to the brief's lines on 2026-12-18; section 2, Network, Untrusted input
  and Secrets have theirs, the one for Privacy comes with (6). The rule
  tests know Google's hosts, and hold the sign-in to its one scope, its
  one host and the secure storage. Nothing in the app calls it yet, and
  it was not tried against Google itself.
- **(4), 2026-12-18.** The app's folder on Drive (`GoogleDrive`): the
  sync files in it are listed, read and written, nothing is removed. A
  new file goes there in one request of two parts, at most 5 MB. A rule
  test holds it to its host, its four requests and the folder. Nothing in
  the app calls it yet. **Open until a real account is tried:** whether
  Drive sends a download on to another host, which the app would refuse.
- **(5), 2026-12-18.** `SyncController` syncs with the app's folder on
  Drive as it does with the sync folder, with either or with both; each
  place has its own problem to say, and one that fails does not stop the
  other. A file on Drive that has not changed is not fetched again. The
  app hands the controller no Drive yet and nothing switches it on: that,
  and the brief's line for Privacy, come with (6).
- **(6a), 2026-12-18.** (6) is done in two steps, so that the sign-in can
  be tried with a real account before a production build gets it. This
  one: a development build signs in, in Settings ("Sync between PCs",
  row "Google Drive"), as the client the user types there, which is kept
  in the secure storage like the sign-in. The dialog shows the address of
  Google's page and the code; the app opens nothing. The brief has its
  line for Privacy now. A production build shows nothing of it yet.
  **Still to do, (6b):** what a production build is given
  (`tool/package.ps1`), and where it keeps the sign-in, which its store
  for the TMDB key cannot.
- **(6a'), 2026-12-22, after the user's first try with a real client.**
  "Get a code" was refused. The app said only that Google did not accept
  the client; it now says which it is (the id or the client's type, the
  secret, or the scope). Asked directly, Google answered `invalid_scope`,
  "Invalid device flow scope: …/auth/drive.appdata": its service does not
  take that scope from a sign-in with a code, though its page on the flow
  lists it. The plan had gone by that page and had not been tried. The
  user chose `drive.file` over a sign-in that listens on a port: the app
  keeps its sync files in a folder called "Dhara" that it makes in the
  user's Drive, where the user sees them, and still sees none of the
  user's other files. The brief's lines for Network and Privacy were
  changed with the user's word. In the Google Cloud project the scope
  under "Data Access" is `…/auth/drive.file` now. The user tried it the
  same day: with `drive.file` Google gives a code, the development build
  was signed in, and the folder "Dhara" was in their Drive.
- **(6b), 2026-12-22.** A production build can sign in.
  `tool/package.ps1 -GoogleClientFile <file>` gives it the client of the
  Google Cloud project of whoever builds it, from a file outside the
  repository (Google's "Download JSON", or the ID and the secret on two
  lines), handled as the TMDB key is. The app signs in as that client
  with nothing typed, and keeps the sign-in in Windows Credential
  Manager. A production build made without a client shows nothing of
  Google, as before. So the user's friends need no Google Cloud project:
  they install the build and sign in to their own Google account. For
  that the project has to be published ("In production") or name them as
  test users. **Not tried yet:** the script with `-GoogleClientFile`, and
  such a build with a real account; a restart, a second PC and signing
  out. **Still to do, (7):** those, `docs/security-review.md`, the
  READMEs and `docs/manual-test.bn.md`, and the version.
- **(7), 2026-12-23.** Version 1.5.0. The user made a production build
  with `-GoogleClientFile`, went by the list of (6b) and reported "all
  fine"; which steps they ran was not said. Both READMEs say how to sync
  through Google Drive, what Google then knows, and how to make the
  Google client and a build that carries it; `docs/security-review.md`
  has its rows (two hosts, the flow for devices, the one scope, Google's
  answers as untrusted input, the sign-in and the client as secrets, the
  user's Drive under Privacy), with the client in the installer as an
  accepted gap; `docs/manual-test.bn.md` has section 9. **Open:** the
  Google Cloud project is still to be published before friends who are
  not test users can sign in, and a sign-in made in "Testing" ends after
  seven days. *(On 2026-12-24 the user said the project is published.
  How the sign-in looks since, and whether an account that was never a
  test user gets in, was not reported.)* The same day the user said that
  they had tried downloads
  from real BDIX servers and that they work; the docs of Phase 9 say so
  now. The brief's line for Privacy got the comma it lacked, with the
  user's word.

### 10. The audit of 2026-12-23

Asked for by the user before the app is built for macOS and Linux: read
the whole code for holes, take out what is not needed, then commit.

- **Done.** Three readers, one part of the code each, and a search for
  code nothing uses. What they claimed was tried before it was changed;
  two claims about mpv were tried with the libmpv the app ships. The
  findings are 15 to 31 of `docs/security-review.md`. The ones that
  weigh most:
  - A subtitle file of this PC was handed to the player on its name
    alone, and a list under a `.srt` name was followed to another host
    or path. Now it is looked at first and read as the kind it is. The
    same change mends a fault nobody had seen: beside a saved MP4, AVI or
    TS a subtitle file was never loaded.
  - A page made for it could keep the server test or the crawl busy for
    minutes, and four kinds of answer ended a server test without its
    ever finishing (so the first start stayed on "testing"). Pages are
    now parsed in an isolate with ten seconds to do it, and a run always
    ends.
  - Files in the sync folder were read whatever their size and number.
- **Taken out** as used by nothing but tests, or not at all:
  `savedSubtitleName`, `TitlePage.isMatched`,
  `UpdateController.canFetchInstaller`, the two `maybeRead` of the
  update and first-start scopes, `DownloadStore.byUrls`,
  `MediaServerInfo.name`, the second copy of the 20 MB limit for
  subtitle files and of the function that reads a file's first bytes.
- **Left as they are, on purpose:** `Download.partPath` (tests find the
  `.part` file with it), `EpisodesController.showsDone`/`showsToDo`
  (reported by the isolate, shown nowhere yet), `ResumeFrom.start` and
  `SnapshotFetched.bytes` (tests), the `sources` parameter of
  `canPlayCopy` (unused, fourteen callers), `UrlTestResult.software`,
  `SourceIndexStats.failedFolders` and `crawlStartedAt`, the user-name
  and password of `EmbyAdapter` (nothing passes them), and helpers that
  exist twice in the FlixHub and Khulnaplex adapters and four times as
  `_placeholders`.
- **Open, the user's to decide:**
  - Finding 13 had a cure waiting (tell the player the container of a
    video played from a server too, after the app read its first bytes).
    *Done on 2026-12-24, see section 11.*
  - One made-up device id for all Emby and Jellyfin servers (finding 5)
    could become one per server.
  - The commits of the public repository carry the author's mail
    address. `PC-Reset-Guide.md` and `momo-and-me/` lay untracked in the
    folder; the user moved them out on 2026-12-24.
- **Not tried:** nothing of this ran against a real server; the checks
  are the automated tests, among them the ones against the real libmpv.

### 11. A list in place of a video (finding 13), 2026-12-24

Version 1.5.1. Asked for by the user after the audit.

- **What was open.** A server could send a playlist, one of mpv's edit
  lists or a manifest under a video's address, and the player followed
  it to any http(s) host. No setting of mpv says "videos only".
- **Done.** The request the app already sent to every copy before
  playing (the live ping) now asks for the first 1,024 bytes instead of
  one, and the app looks what they are. A copy that does not start as a
  video file does is passed over like one that is gone. The player is
  told to read the chosen copy as that one container and as nothing
  else, as it is for a saved video since 2026-12-10. With the libmpv the
  app ships: a player left to itself follows both kinds of list; one
  that was told a container follows neither, also when the server shows
  the app the start of a real video and the player a list.
- **Changed with it.** If no server answered within two seconds, the
  first copy used to be handed to the player unasked, which then waited
  for it itself. Now the copies are asked once more, with fifteen
  seconds, and nothing is opened if none answers then: what is shown is
  why (not in time, not on the server any more, no video file). Finding
  30 (a jump at the wrong moment could set the player back to finding
  out by itself) went with it, since nothing sets it back any more.
- **What it can cost.** A video that starts with none of the containers
  the app knows is not played any more: an MP4 that begins with a box
  other than `ftyp`, `moov`, `mdat`, `free`, `skip` or `wide`, a
  transport stream that does not begin on a packet, a program stream
  with something in front of its first pack. The message is "the server
  did not send a video file".
- **Not tried:** on a real BDIX server, and in the app's window. For the
  user: play one video of every kind the servers have (MKV, MP4, AVI,
  TS, and from the Emby server), switch servers in the middle, let the
  next episode start by itself, and say which video, if any, is refused.

## Later on 2026-11-21

- **Corrections.** `index.circleftp.net` is not dead: its folder
  `/FILE/` answers (9,304 videos), only its front page passed on to an
  error page that night. It is the 52nd server of the starter list, under
  the id the user's own entry has, so the two do not read it twice. And the
  user's entry was never taken out of the saved list: what a session's
  shell writes into `%APPDATA%` goes to a copy of its own, not to the
  real file. A session cannot change the saved source list; the app can.
- **The folders with `&` or `+` in their names** cannot be read by
  writing the address another way: every spelling tried was refused, and
  the website itself does not link to those films. Only whoever runs the
  server can mend it, by renaming the folders.
- **`library.db`**: schema version 5, 768 MB to 465 MB on a copy of the
  real library (see "Library database" in DEVELOPMENT.md). An installed
  1.0.2 refuses a version 5 library and leaves it alone, so it can no
  longer throw away what a newer build indexed, but it also shows no
  library until it is replaced by a new installer.
- **The logo** can be chosen in Settings, from the six drawings. Since
  1.0.3 the app starts with "Dark water" (F2), which is also the icon, and
  an installer can be made to start with another (`tool/package.ps1 -Logo`
  or `-LogoFromSettings`).
- **Short addresses** (schema 6): 476 MB to 406 MB on a copy of the real
  library.
- **Version 1.0.3**, the first installer with all of the above. Like the
  ones before it, made on the PC that is still to be reset.

## Found on 2026-11-21, after the user indexed the new servers

About 300,000 videos were in the library (Ctgstream 82,000, CTGMovies media
47,000, AmaderFTP 8,800).

- **An older build throws away what a newer one indexed.** The saved
  `sources.json` held test results for the 38 servers of 1.0.2 only and no
  `types`, and the library no longer had CTGMovies media: the installed
  1.0.2 had been opened after the development build. It forgets servers its
  own list does not know, their index with them
  (`IndexStore.removeSourcesExcept`). Until the installed app is as new as
  the list, only one of the two should be opened; a new installer ends it.
- **What "N folders could not be read" means.** Nothing the app can mend:
  folders whose names hold `&` (IIS answers 400) or `+` (404) however the
  address is written, folders behind a password (401), and the h5ai
  software's own folders (`_h5ai`, "not a folder listing"). 68 of 8,912
  folders on AmaderFTP, a handful elsewhere. Could be done: not following
  `_h5ai`, and saying this in calmer words than a warning.
- **Why `library.db` is 725 MB.** 260 MB of it is free space left by the
  index that was thrown away; SQLite keeps it for later and nothing gives
  it back. The rest, about 465 MB: cached TMDB answers 103 MB (88,000),
  the videos 74 MB and a second copy of their addresses for looking up
  what was watched 54 MB (an address is 155 characters on average), the
  search index over names 66 MB, episodes 31 MB, titles 29 MB, folders
  37 MB. Could be done, cheapest first: give free space back when there is
  much of it (`VACUUM`); drop cached search answers of titles that are
  matched; keep a video's address as its folder plus its name.
- The user's own "CircleFTP Index1" (`index.circleftp.net`) was no copy of
  the new `index1` entry: it passes on to CircleFTP's error page. Taken out
  of the saved list at the user's word.
- DFLIX, DhakaFlix and MovieHaat still did not answer from the user's
  connection.

## Still open from before

- The PC is to be reset; installers are made again and the TMDB key is
  replaced after that.
- The 4K film took 7.5 s to start (13 copies asked, 2 answered).
- Poster cards without a hover effect for a while, once, on a second PC.
- "No other copy answers." once or twice on Switch server.
