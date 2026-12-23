# নতুন installer নিজে পরীক্ষা করার তালিকা

নতুন installer বানানোর পরে এই তালিকা ধরে একবার দেখে নিন: PC reset-এর পরে,
নতুন version-এ, বা media_kit/libmpv বদলানোর পরে। BDIX server শুধু
বাংলাদেশের ISP থেকে পাওয়া যায়, তাই এই পরীক্ষাগুলো automated test দিয়ে হয়
না; নিজের PC-তেই করতে হয়।

## ১. Installer

1. Checksum মেলান। নিচের command-এর ফল `dist\Dhara-Setup-<version>.exe.sha256`
   file-এর মানের সাথে মিলতে হবে:

   ```powershell
   (Get-FileHash dist\Dhara-Setup-*.exe -Algorithm SHA256).Hash
   ```

2. `dist\Dhara-Setup-<version>.exe` চালান। Admin prompt আসার কথা নয়, আর
   install-এর folder বেছে নিতে বলার কথা নয়।
3. Start Menu-তে "Dhara" আছে, আর app বসেছে
   `%LOCALAPPDATA%\Programs\Dhara`-তে।
4. Start Menu থেকে Dhara খুলুন। আগে ব্যবহার করে থাকলে library, settings,
   My List আর History আগের মতোই থাকবে।
5. Taskbar-এ আর window-এর title-এ app-এর নিজের icon আর "Dhara" নাম আছে;
   Settings-এ installer-এর নামের version-টাই লেখা।

## ২. Production build-এর প্রথম start

Installer-এ থাকে production build। তার প্রথম start নিজের PC-তে আসল
library নষ্ট না করে দেখতে একটা test installer বানান: সেটা "Dhara Test"
নামে পাশে বসে আর নিজের folder-এ data রাখে।

```powershell
pwsh tool/package.ps1 -SnapshotUrl "<Drive link>" -TestDataDir D:\tmp\dhara-first-start
```

1. `dist\Dhara-Test-Setup-<version>.exe` চালিয়ে Start Menu থেকে "Dhara
   Test" খুলুন। কিছু টিপবেন না।
2. Home-এ "Getting your library ready" দেখাবে: আগে "Fetching the library
   … MB", তারপর "Putting the library in place … %"। Title bar-এ নামের পাশে
   ছোট একটা চিহ্ন একই কথা বলবে ("Getting ready 45%")।
3. কয়েক মিনিটের মধ্যে Home-এ banner আর সারি আসবে। Title bar-এর ডান দিকে
   কয়টা server online তা দেখাবে।
4. Home আসার ১৫ সেকেন্ড পরে নামের পাশের চিহ্নে "Reading servers 3/29"-এর
   মতো লেখা আসবে, সংখ্যা বাড়বে, আর শেষ হলে চিহ্নটা চলে যাবে। এই সময়ে
   film চালানো যাবে।
5. Rail-এ "Titles and matching" আর "Library index" নেই; Settings-এ
   "Library and metadata" অংশ নেই। Server Discovery আছে।
6. Key দিয়ে বানানো installer হলে (`-TmdbKeyFile`): নতুন পাওয়া title-এ
   poster আসবে, আর চিহ্নে "Finding posters" দেখা যাবে। Settings-এ key
   কোথাও দেখানো হবে না।
7. App বন্ধ করে আবার খুলুন: Home সাথে সাথে আসবে, আবার কিছু নামাবে না।
8. মাঝপথে কাটা পড়লে কী হয় দেখতে: `D:\tmp\dhara-first-start` folder মুছে
   আবার খুলুন, "Putting the library in place" চলার সময় app বন্ধ করে দিন,
   তারপর আবার খুলুন। Window খুলতে একটু দেরি হবে, তারপর শুরু থেকে পড়ে শেষ
   করবে; আবার download করবে না।
9. Internet ছাড়া কী হয় দেখতে: folder-টা মুছে, internet বন্ধ রেখে খুলুন।
   Home বলবে "The library could not be fetched"। Internet চালু করে **Try
   again** চাপুন: library ভরে যাবে।
10. শেষে Windows Settings, Apps থেকে "Dhara Test" uninstall করুন আর
    `D:\tmp\dhara-first-start` folder মুছে দিন।

আসল installer (`-TestDataDir` ছাড়া) এমন PC-তে পরীক্ষা করুন যেখানে Dhara
আগে চলেনি: আপনার নিজের PC-তে library আগে থেকেই ভরা, তাই সেখানে production
build প্রথম start-এর কিছুই করে না, সরাসরি Home দেখায়।

## ৩. Development build: server আর library

এই ধাপগুলো `flutter run -d windows` বা `tool/package.ps1 -Dev`-এর
installer ("Dhara Dev") দিয়ে।

1. Server Discovery খুলে **Test all** চাপুন: আপনার connection থেকে যে
   server-গুলো পাওয়া যায় সেগুলো reachable দেখাবে।
2. Rail থেকে **Library index**, **Update index**: progress দেখাবে আর শেষ
   হবে।
3. **Write snapshot** চেপে একটা folder বাছুন: নিচে কত row লেখা হলো দেখাবে,
   শেষে file-এর আকার আর জায়গা। এই file-টাই Drive-এ তুলতে হয়
   ("Manage versions", "Upload new version" দিলে link একই থাকে)।
4. Ctrl+K চেপে একটা film-এর নাম লিখুন: লিখতে লিখতেই result আসবে।
5. Home-এ উপরে-নিচে জোরে scroll করুন: আটকাবে না, আর banner-এর ছবি
   banner-এর বাইরে বের হবে না।

## ৪. Player

1. একটা film-এ **Play** চাপুন: ২ সেকেন্ডের মধ্যে শুরু হওয়ার কথা।
2. **I** চাপুন: কোন server থেকে চলছে, কত সময়ে শুরু হলো, আর decoder-এর
   লাইনে graphics card decode করছে কি না দেখাবে।
3. → আর ← চাপুন, তারপর seek bar-এর মাঝখানে click করুন: ছবি তাড়াতাড়ি
   ফিরে আসবে।
4. Subtitle আছে এমন একটা film-এ **S** চাপুন: subtitle দেখা যাবে।
5. একাধিক ভাষার audio আছে এমন film-এ audio panel থেকে অন্য track বেছে
   নিন: শব্দ বদলাবে।
6. একাধিক copy আছে এমন film-এ **Switch server** চাপুন: একই জায়গা থেকে
   অন্য server-এ চলবে।
7. একটা episode-এর শেষ মিনিটে যান: "Up next" countdown আসবে, আর পরের
   episode নিজে থেকেই শুরু হবে।
8. মাঝপথে player বন্ধ করুন, app বন্ধ করে আবার খুলুন: Home-এর Continue
   Watching থেকে একই জায়গা থেকে চলবে।
9. History খুলুন: server বদলে দেখা film-টা একবারই আছে।
10. (Version 1.5.1 থেকে) Server-এ যত রকম video আছে তার প্রতিটার একটা করে
    চালান: MKV, MP4, AVI, TS, আর Emby server-এর একটা। সবগুলো আগের মতোই
    শুরু হওয়ার কথা। কোনোটায় "Playback error: the server did not send a
    video file." দেখালে সেই film-এর নাম আর server লিখে রাখুন: app এখন
    প্রতিটা video-র শুরুটা নিজে পড়ে দেখে, আর চেনা ধরনের video file না হলে
    player-কে দেয় না।
11. বন্ধ বা খুব ধীর একটা server-এর film চালান: app প্রথমে ২ সেকেন্ড, তারপর
    আরেকবার ১৫ সেকেন্ড পর্যন্ত server-কে জিজ্ঞেস করে; কেউ উত্তর না দিলে
    কিছুই খোলে না, আর কারণটা লেখা থাকে।

## ৫. Uninstall

1. Windows Settings, Apps থেকে Dhara uninstall করুন: Start Menu-র shortcut
   আর `%LOCALAPPDATA%\Programs\Dhara` folder চলে যাবে।
2. `%APPDATA%\com.dhara\dhara` folder থেকে যাবে। আবার install করলে library
   আগের মতোই ফিরে আসবে।

## ৬. App-এর ভেতর থেকে update

এটা test copy ("Dhara Test") দিয়ে দেখুন, যাতে আসল app আর আসল library-তে হাত
না পড়ে। Test-এর জন্য আলাদা একটা key বানান; আসল key দিয়ে test installer sign
করবেন না।

প্রস্তুতি (একবার):

1. Test key বানান:

   ```powershell
   pwsh tool/sign-update.ps1 -NewKey D:\keys\dhara-update-test
   ```

2. Google Drive-এ `dhara-update.json` নামে যেকোনো ছোট একটা file তুলুন,
   "anyone with the link" share করুন, link copy করুন। এটা notice-এর link।
3. Test installer বানান:

   ```powershell
   pwsh tool/package.ps1 -TestDataDir D:\tmp\dhara-update -UpdateUrl "<notice-এর link>" -UpdateKeyFile D:\keys\dhara-update-test.public.txt
   ```

4. `dist\Dhara-Test-Setup-<version>.exe` Drive-এ তুলুন, share করুন, link copy
   করুন। এখন আপনার হাতে দুটো link: ২ নম্বর ধাপের notice-এর link আর এই
   installer-এর link। Sign করার সময় `-InstallerLink`-এ **installer-এর**
   link দিন, notice-এর নয়। সেটাকে একটা উঁচু version বলে sign করুন (হলুদ
   একটা লাইন বলবে installer-এর নিজের version আলাদা; test-এ সেটাই চাই):

   ```powershell
   pwsh tool/sign-update.ps1 -Installer dist\Dhara-Test-Setup-<version>.exe -InstallerLink "<installer-এর link>" -KeyFile D:\keys\dhara-update-test.private.pem -Version 9.9.9 -Notes "Test update."
   ```

   Script আগে link-এ যা আছে তা নামিয়ে installer-এর সাথে মিলিয়ে দেখে, আর
   "It is this installer." বলে তবেই sign করে। ভুল link দিলে বলে সেখানে কী
   পেয়েছে, আর কিছু লেখে না।

5. Drive-এ notice file-এ right-click, "File information", "Manage versions",
   "Upload new version" দিয়ে `dist\dhara-update.json` তুলুন। আগে জানা
   notice app মনে রাখে, তাই নতুনটা পেতে Settings-এ **Check now** চাপুন।

পরীক্ষা:

1. `dist\Dhara-Test-Setup-<version>.exe` চালিয়ে "Dhara Test" খুলুন। আধা
   মিনিট পরে title bar-এ নামের পাশে **Update** আসবে। (না এলে Settings,
   Privacy and security, Updates-এ **Check now** চাপুন; সেখানে লেখা থাকবে
   "Version 9.9.9 is available"।)
2. এ পর্যন্ত কিছু নামেনি: `D:\tmp\dhara-update\update` folder নেই বা খালি।
3. **Update** চাপুন। Dialog-এ version, installer-এর আকার, "Test update." আর
   কী ঘটবে তা লেখা থাকবে। **Later** চাপলে কিছুই হবে না।
4. আবার খুলে **Download and install** চাপুন: bar ভরবে ("… of … MB"), তারপর
   "Checking…", তারপর installer-এর window খুলবে আর Dhara Test নিজে বন্ধ হবে।
   Admin prompt আসার কথা নয়।
5. Installer শেষ করুন, শেষ পাতা থেকে Dhara Test আবার খুলুন: library আর
   settings আগের মতোই আছে। (এটা একই version আবার বসাল, তাই **Update** আবার
   দেখাবে; আসল release-এ নতুন version বসার পরে আর দেখায় না।)
6. ভুল file ধরা পড়ে কি না: Drive-এ installer file-এ "Manage versions" দিয়ে
   অন্য যেকোনো file তুলুন। **Download and install** চাপুন: dialog বলবে "What
   came is not the installer its maker signed…", কোনো installer খুলবে না, আর
   `D:\tmp\dhara-update\update` খালি থাকবে।
7. নামানোর মাঝখানে **Stop** চাপুন: dialog আগের অবস্থায় ফিরবে, folder খালি।
8. Internet বন্ধ করে **Check now** চাপুন: "did not answer" লেখা আসবে, আর
   আগে জানা version-এর কথা থেকে যাবে।
9. Development build-এ (`flutter run -d windows`) Settings-এর Updates সারিতে
   "MANUAL" লেখা, **Check now** নেই, title bar-এ **Update** নেই।
10. শেষে "Dhara Test" uninstall করুন, `D:\tmp\dhara-update` folder আর
    Drive-এর test file দুটো মুছে দিন। Test key আর কোথাও ব্যবহার করবেন না।

আসল release-এ একই ধাপ, শুধু `-TestDataDir` আর `-Version` ছাড়া, আসল key
দিয়ে: README-র "নিজে build করা" অংশে লেখা আছে।

## ৭. একাধিক PC-তে My List আর history

আগে এক PC-তেই দুটো test copy দিয়ে দেখুন, তারপর দুটো আসল PC-তে।

এক PC-তে, cloud ছাড়া:

1. একটা খালি folder বানান, ধরুন `D:\tmp\dhara-sync`। দুটো test installer
   বানানো যায় না (দুটোই "Dhara Test" নামে বসে), তাই একটা copy হবে test
   installer আর অন্যটা `flutter run`:

   ```powershell
   pwsh tool/package.ps1 -SnapshotUrl "<Drive link>" -TestDataDir D:\tmp\dhara-pc-a
   ```

   ```powershell
   flutter run -d windows --release --dart-define=DHARA_DATA_DIR=D:\tmp\dhara-pc-b
   ```

   দ্বিতীয়টার library খালি থাকবে যদি না তাকেও snapshot দেন; My List মেলাতে
   দুই copy-তেই একই title থাকা লাগে, history-র জন্য লাগে না।
2. দুই copy-তেই Settings, **Sync between PCs**, **Choose folder…**, তারপর
   `D:\tmp\dhara-sync` বেছে দিন। (Test copy settings মনে রাখে না, তাই
   প্রতিবার চালু করে folder আবার বেছে দিতে হয়; আসল app-এ একবারই।)
3. Folder-এ দুটো file আসবে: `dhara-sync-dhara-….json.gz`। Settings-এ লেখা
   থাকবে "Synced just now, with one other copy of Dhara."
4. প্রথম copy-তে একটা film কয়েক মিনিট দেখে player বন্ধ করুন। আধা মিনিট পরে
   দ্বিতীয় copy-তে **Sync now** চাপুন: History-তে film-টা আসবে, আর Play
   চাপলে একই জায়গা থেকে চলবে।
5. প্রথম copy-তে একটা title My List-এ দিন; আধা মিনিট পরে দ্বিতীয়টায় **Sync
   now**: My List-এ title-টা আছে (দুই library-তেই title-টা থাকলে)।
6. দ্বিতীয় copy-তে ওই title My List থেকে সরান আর History থেকে film-টা মুছুন;
   আধা মিনিট পরে প্রথমটায় **Sync now**: দুটোই চলে গেছে, আর ফিরে আসে না।
7. Folder-এ একটা অন্য file রাখুন (`notes.txt`): app সেটা ছোঁয় না।
8. **Stop** চাপুন: Settings-এ "Off" লেখা, folder-এর file থেকে যায়।
9. শেষে "Dhara Test" uninstall করুন আর `D:\tmp\dhara-pc-a`,
   `D:\tmp\dhara-pc-b`, `D:\tmp\dhara-sync` মুছে দিন।

দুটো আসল PC-তে:

1. দুই PC-তেই OneDrive বা Google Drive for desktop চালু আর sign-in করা; তার
   ভেতরে একটা `Dhara` folder বানান।
2. দুই PC-তেই Dhara 1.3.0 বা তার পরের version; Settings থেকে ওই folder বেছে
   দিন।
3. এক PC-তে কিছু দেখে player বন্ধ করুন। এক-দুই মিনিটের মধ্যে অন্য PC-র
   History আর Continue Watching-এ সেটা আসার কথা (cloud program যত দ্রুত
   file আনে তার ওপর নির্ভর করে; তাড়া থাকলে **Sync now**)।
4. Cloud program বন্ধ থাকলে বা folder না থাকলে Settings বলবে "The folder is
   not there … tries again in a few minutes", কিছু হারাবে না।
5. দুই PC-র ঘড়ি ঠিক আছে কি না দেখে নিন: ভুল ঘড়ির PC-র পুরোনো বদল নতুন
   বদলকে হারিয়ে দিতে পারে।

## ৮. Download আর connection ছাড়া দেখা

আসল BDIX server লাগে, তাই এটা আপনার PC-তেই করতে হবে। Development build
(`flutter run -d windows`) বা install করা app, দুটোতেই একই।

1. Rail-এ **Downloads** খুলুন: খালি থাকলে লেখা থাকে কী করতে হবে। Settings,
   **Downloads**-এ folder দেখুন (না বদলালে আপনার Downloads folder-এর
   `Dhara`) আর "at once" ২।
2. যে film-এর একটাই copy আছে তার page-এ **Download** চাপুন: সাথে সাথে শুরু
   হয়, বার্তায় server-এর নাম থাকে, button-এ "Downloading …%" আর title
   bar-এ pill আসে।
3. যে film-এর কয়েকটা copy আছে তার page-এ **Download** চাপুন: একটা তালিকা
   আসে (server, file-এর নাম, quality, size), Play যেটা নিত সেটা ওপরে আর
   BEST চিহ্ন দেওয়া। একটা বেছে নিন; **Cancel** চাপলে কিছু জমা হয় না।
   Copy-র তালিকার সারির তীর চিহ্ন চাপলে জিজ্ঞেস না করে ওই copy-ই নামে।
4. একটা series-এর episode-এর সারির তীর চিহ্ন চাপুন (দুই-তিনটা episode)।
   Downloads page-এ দুটো নামছে, বাকিগুলো "Waiting"; প্রতি সারিতে file-এর
   নাম আর server লেখা।
5. একটা চলতি download **Pause** করুন, কিছুক্ষণ পরে **Resume**: যেখানে
   থেমেছিল সেখান থেকে চলে (শতাংশ শূন্যে ফেরে না)। App বন্ধ করে আবার চালু
   করুন: অসমাপ্তগুলো নিজে থেকে আবার চলে, একই জায়গা থেকে।
6. Download চলার সময় network cable খুলুন বা Wi-Fi বন্ধ করুন: কয়েক বার
   চেষ্টার পর "Failed: …"। Network ফিরিয়ে **Try again**: যেখানে ছিল সেখান
   থেকে চলে।
7. একটা চলতি download-এর cross চাপুন, তারপর নিশ্চিত করুন: সারি চলে যায় আর
   folder-এ তার `.part` file থাকে না।
8. Download শেষ হলে সারি "Saved"-এর নিচে যায়। Explorer-এ folder খুলে দেখুন:
   title-এর নামে folder, ভেতরে video আর (server-এ থাকলে) subtitle file।
   **Copy path** চাপলে path clipboard-এ আসে।
9. **Connection ছাড়া:** network বন্ধ করুন। Saved সারিতে **Play** চাপুন:
   video সাথে সাথে চলে। **I** panel-এ server-এর জায়গায় "This PC (saved
   video)"। Seek করুন, subtitle menu-তে জমা করা subtitle file আছে কি না
   দেখুন। কয়েক মিনিট দেখে বন্ধ করুন।
10. Network ফিরিয়ে ওই film-এর page খুলুন: button-এ "Downloaded", আর
    **Play** চাপলে disk থেকেই চলে, আগের জায়গা থেকে। History আর Continue
    Watching-এ film-টা আছে।
11. জমা করা series-এর প্রথম episode শেষ পর্যন্ত দেখুন: পরের episode-ও জমা
    থাকলে countdown-এর পর সেটাও disk থেকে চলে।
12. Explorer-এ একটা জমা করা video-র নাম বদলে দিন বা সরিয়ে ফেলুন, তারপর
    তার **Play** চাপুন: বার্তা আসে "The saved file is not there any more.
    Playing it from …", আর video server থেকে চলে।
13. Saved সারির cross চাপুন, নিশ্চিত করুন: video আর তার subtitle file disk
    থেকে মুছে যায়, film-এর page-এ আবার **Download**।
14. Settings, Downloads, **Choose folder…** দিয়ে অন্য folder দিন (যেমন
    `D:\Films`): নতুন download সেখানে যায়, পুরোনোগুলো আগের জায়গায় থাকে আর
    চলে।

## ৯. Google Drive দিয়ে sync

এর জন্য Google client দিয়ে বানানো installer লাগে (`-GoogleClientFile`;
client কীভাবে বানাতে হয় তা README-র "নিজে build করা" অংশে)। Development
build-এ client ID আর secret sign-in dialog-এ লিখতে হয়। এটা আসল Google
account-এ চলে, তাই test copy দিয়ে নয়, আসল app দিয়ে দেখুন: test copy
sign-in মনে রাখে না।

এক PC-তে:

1. Settings, **Sync between PCs**: **Google Drive** সারি আছে, লেখা "Off.
   Sign in to Google …"। (Client ছাড়া বানানো installer-এ সারিটাই নেই।)
   Privacy-র **Network** সারিতে লেখা "Google too, but only if you sign in
   …"।
2. **Sign in…** চাপুন, তারপর **Get a code**। ঠিকানা
   (`https://www.google.com/device`) আর একটা code দেখা যাবে; app নিজে কোনো
   browser খোলে না।
3. **Copy address** আর **Copy code** দিয়ে নিজের browser-এ ঠিকানা খুলে code
   বসান, Google account বেছে রাজি হোন। রাজি হওয়ার পাতায় Dhara শুধু একটা
   অনুমতি চায়: নিজের বানানো Drive file। "Google hasn't verified this app"
   দেখালে সেটা Testing অবস্থার বা যাচাই না করা project-এর স্বাভাবিক সতর্কতা।
4. কয়েক সেকেন্ডে dialog বলবে "Signed in."; সারিতে "Synced just now …"।
5. drive.google.com-এ `Dhara` নামে একটা folder, তাতে একটা
   `dhara-sync-dhara-….json.gz` file। আপনার অন্য কোনো file বদলায়নি।
6. Control Panel, Credential Manager, Windows Credentials-এ `Dhara/google`
   আছে। `%APPDATA%\com.dhara\dhara\shared_preferences.json`-এ token বা
   client-এর কিছু নেই (Google-এর বলতে শুধু `sync.drive`)।
7. App বন্ধ করে খুলুন: সারি এখনো signed in, **Sync now** কাজ করে।
8. Code চেয়ে **Cancel** চাপুন, বা dialog বন্ধ করুন: sign in হয় না, আর
   Google-কে আর কিছু জিজ্ঞেস করা হয় না।
9. Internet বন্ধ করে **Sync now**: "Google Drive could not be reached.
   Nothing was lost …"; internet ফিরলে পরের sync ঠিক হয়।

দুই PC-তে (একই Google account):

1. দ্বিতীয় PC-তেও sign in করুন। Drive-এর `Dhara` folder-এ এখন দুটো file,
   আর সারিতে "… with one other copy of Dhara."। Folder একটাই থাকার কথা।
2. এক PC-তে কিছু দেখে player বন্ধ করুন, একটা title My List-এ দিন। আধা
   মিনিট পরে অন্য PC-তে **Sync now**: History আর My List-এ সেগুলো এসেছে,
   Play একই জায়গা থেকে চলে।
3. দ্বিতীয় PC-তে সেগুলো সরান; প্রথমটায় **Sync now**: চলে গেছে, ফেরে না।
4. Drive থেকে `Dhara` folder-টা মুছে দিন (bin-এ পাঠান), তারপর **Sync now**:
   app নতুন একটা folder বানিয়ে নিজের file আবার লেখে, কিছু হারায় না।
5. Sync folder-ও বেছে দেওয়া থাকলে দুটোই চলে; একটা বন্ধ করলে অন্যটা থাকে।

Sign out:

1. **Sign out** চাপুন: সারি "Off"। Credential Manager-এ `Dhara/google` আর
   নেই। Drive-এর folder আর file থেকে যায়।
2. নিজের Google account-এ, যেসব app-এর access আছে তার তালিকায় Dhara আর
   নেই। (Sign out-এর সময় internet না থাকলে সারি বলবে Google-কে জানানো
   যায়নি; তখন সেখান থেকে নিজে সরিয়ে দিন।)
3. Google account থেকে Dhara-কে নিজে সরিয়ে দিলে (sign out না করে), পরের
   sync-এ সারি বলবে sign-in শেষ, আর **Sign in again…** আর **Stop** দেখাবে।

## কিছু না মিললে

কোন ধাপে কী দেখলেন লিখে রাখুন, আর player-এর সমস্যা হলে **I** panel-এ যা
লেখা ছিল সেটাও। Installer আবার বানাতে (link আর key-র file নিজের মতো
দিন; key-র file repository-র বাইরে থাকতে হবে):

```powershell
pwsh tool/package.ps1 -SnapshotUrl "<Drive link>" -TmdbKeyFile D:\keys\dhara-tmdb.txt
```
