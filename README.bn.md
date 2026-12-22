# Dhara

**[Read this in English](README.md)**

Dhara একটা Windows desktop app। BDIX media server-গুলোতে যে film, series
আর anime আছে, সেগুলোকে এটা একটাই library বানিয়ে দেখায়। আপনার connection
থেকে যে server-গুলো পাওয়া যায় সেগুলোতে কী আছে তা খুঁজে বের করে, প্রতিটা
title-কে poster আর নিজের একটা page দেয়, আর যে server সবচেয়ে তাড়াতাড়ি
সাড়া দেয় সেখান থেকে চালায়।

এটা একজনের নিজের ব্যবহারের জন্য বানানো, আর Kodi বা Infuse-এর মতো এটা
**শুধুই একটা client**: নিজে কিছু host করে না, কিছু share করে না; এতে
account, বিজ্ঞাপন বা telemetry নেই।

## কী কী করে

- **অনেক server, একটা library।** App-এর সাথে হাতে যাচাই করা ৫২টা BDIX
  server-এর একটা তালিকা আসে, সাথে একটা public তালিকা থেকে নেওয়া আরও
  প্রায় ৪০০টা, যেগুলো এখনো কেউ নিশ্চিত করেনি; app পরীক্ষা করে দেখে আপনার connection থেকে কোনগুলো সাড়া
  দেয়। এটা folder listing (Apache, nginx, IIS), h5ai page, Emby/Jellyfin
  server আর নিজস্ব ধরনের দুটো website (FlixHub, Khulnaplex) পড়তে পারে। একই film কয়েকটা server-এ থাকলে সেটা একটাই title,
  যার কয়েকটা copy।
- **লিখতে লিখতেই search**, সাথে type, quality, rating, বছর আর genre-এর
  filter। Library আপনার PC-তেই রাখা থাকে, তাই search-এর সময় কোনো server-কে
  জিজ্ঞেস করতে হয় না।
- **Poster, বিবরণ, cast আর episode-এর নাম** আসে TMDB থেকে। Anime page-এ
  AniList-এর seasonal আর trending তালিকাও থাকে।
- **Install করলেই তৈরি।** Install করা app আগে থেকে বানানো একটা library
  নামিয়ে নেয়, আপনার connection থেকে যে server-গুলো সাড়া দেয় সেগুলো খুঁজে
  নেয়, আর library নিজেই হালনাগাদ রাখে।
- **Player app-এর ভেতরেই আছে** (libmpv): VLC বা codec pack লাগে না। MKV,
  MP4 আর অন্য প্রচলিত file চলে; styled আর ছবি-ভিত্তিক subtitle, একাধিক
  audio track আর hardware decoding আছে।
- **Play শুরু হয় সবচেয়ে দ্রুত copy থেকে**, আপনার পছন্দের quality-তে।
  কোনো server আটকে গেলে video একই জায়গা থেকে অন্য copy-তে চলতে থাকে।
- **Resume, countdown সহ পরের episode, My List আর History।**
- **চাইলে আপনার সব PC-তে একই:** নিজের Google account-এ sign in করুন, অথবা
  এমন একটা folder বেছে দিন যা OneDrive বা অন্য কোনো program সব PC-তে একই
  রাখে; My List, history আর কোন video কোথায় থেমেছিল তা আপনার সাথে যায়।
- **Connection ছাড়া দেখার জন্য download।** এক click-এ film বা episode তার
  subtitle file সহ আপনার disk-এ জমা হয়; কয়েকটা copy থাকলে কোনটা নেবেন তা
  আপনি বেছে নেন। Download pause করা যায়, আর যেখানে থেমেছিল সেখান থেকেই চলে।
  জমা করা video একই player-এ চলে, position মনে রেখে, কোনো server সাড়া না
  দিলেও।
- **নিজের মতো seek step:** পেছনে আর সামনে যাওয়ার আলাদা মান, যা button
  আর arrow key দুটোই ব্যবহার করে।
- **সব কাজ keyboard দিয়েই করা যায়।**

## Install

Dhara-র জন্য Windows 10 বা 11 (64-bit) লাগে। Player সহ আর যা কিছু দরকার,
সব app-এর সাথেই আসে।

1. `Dhara-Setup-<version>.exe` চালান। এটা কোথাও প্রকাশ করা হয় না: এই
   repository থেকে বানাতে হয় ([নিজে build করা](#নিজে-build-করা) দেখুন),
   আর বানানোর পরে `dist\` folder-এ থাকে।
2. Installer-এর কোনো copy সত্যিই বানানো file-টাই কি না দেখতে তার SHA-256
   মিলিয়ে নিন পাশের `.sha256` file-এর মানের সাথে:

   ```powershell
   (Get-FileHash dist\Dhara-Setup-*.exe -Algorithm SHA256).Hash
   ```

Installer app-টা `%LOCALAPPDATA%\Programs\Dhara`-তে বসায় আর Start Menu-তে
একটা shortcut দেয় (tick দিলে desktop-এও)। এটা শুধু আপনার user-এর জন্য
install করে, admin rights চায় না। কোনো service, start-up entry বা updater
যোগ করে না। নতুন version বসাতে তার installer চালালেই হয়; পুরনোটার উপরে
বসে যায়। যে app-কে সেভাবে বানানো হয়েছে সে নতুন version এলে জানায়ও (title
bar-এ **Update**), আর সেখানে **Download and install** বেছে নিলে installer-টা
নামায়, সেটা নির্মাতার sign করা file-ই কি না মিলিয়ে দেখে, তারপর চালু করে।

## প্রথমবার যা করতে হবে

**Installer দিয়ে বসালে কিছুই করতে হয় না।** Install করা app প্রথমবার চালু
হলে নিজেই তৈরি হয়ে নেয়, আর Home বলে কতদূর হলো ("Getting your library
ready"):

- যে ঠিকানা দিয়ে তাকে বানানো হয়েছে সেখান থেকে library নামায় (প্রায় ৭৭
  MB), তারপর সেটা জায়গামতো বসায়; এতে কয়েক মিনিট লাগে;
- একই সময়ে তালিকার server-গুলো পরীক্ষা করে, আর আপনার connection যেগুলো
  পায় সেগুলো চালু করে। অনেক BDIX server শুধু নির্দিষ্ট ISP থেকেই সাড়া
  দেয়।

এরপর Home-এ film আর show দেখা যায়। তারপর থেকে app নিজেই server-গুলো আবার
পড়ে, দিনে বড়জোর একবার, আর নতুন title খুঁজে নেয়; তখন title bar-এ একটা ছোট
চিহ্ন তা জানায়। Library নামানো না গেলে Home কারণ বলে আর **Try again**
দেয়, অথবা **Read the servers**, যা server থেকেই library বানায় আর অনেক
বেশি সময় নেয়।

Install করা app হলো **production build**: এতে হাতে library বানানোর page
নেই। সেগুলো আছে **development build**-এ, যা `flutter run` চালায়
([নিজে build করা](#নিজে-build-করা) দেখুন)। সেখানে library-তে কিছু না আসা
পর্যন্ত Home এই তিনটা ধাপ দেখায়, আর কোনটা কতদূর হয়েছে তাও বলে।

1. **Server।** Rail থেকে Server Discovery খুলুন, **Test all** চাপুন,
   তারপর **Enable all reachable**। অনেক BDIX server শুধু নির্দিষ্ট ISP
   থেকেই সাড়া দেয়, তাই আপনার connection যেগুলো পায় শুধু সেগুলোই চালু হয়।
2. **Index।** Settings থেকে **Library index** খুলে **Update index** চাপুন।
   App চালু করা server-গুলোর folder পড়ে নেয়; তিনটা server-এ প্রথমবার ১৫
   থেকে ২০ মিনিট লেগেছিল। পরের বার অনেক কম সময় লাগে, আর app নিজেই করে
   নেয়, দিনে বড়জোর একবার।
3. **Poster।** Settings থেকে **Titles and matching** খুলে আপনার TMDB key
   দিন (TMDB account-এর *API Read Access Token*), তারপর **Match now**
   চাপুন। Key না দিলেও বাকি সব চলে; তখন poster-এর জায়গায় আঁকা একটা ছবি
   থাকে।

এসব ছাড়াও একটা video সরাসরি চালানো যায়: Ctrl+O চেপে তার `http://` ঠিকানা
paste করুন।

## Keyboard

App-এ:

| Key | কী করে |
|---|---|
| Ctrl+K বা / | Search field-এ যায় |
| Search field-এ Enter বা ↓ | প্রথম result-এ যায় |
| Ctrl+O | Play a URL |
| Alt+←, mouse-এর back button | পেছনে যায় |
| Esc | Text field ছাড়ে বা dialog বন্ধ করে, নইলে পেছনে যায় |
| Tab, arrow key, Enter বা Space | Button, card আর সারির মধ্যে চলাফেরা করে, আর চাপে |
| Page Up, Page Down, Home, End | Page scroll করে |

Player-এ:

| Key | কী করে |
|---|---|
| Space | Play বা pause |
| ← আর → | আপনার seek step অনুযায়ী পেছনে বা সামনে যায় |
| ↑ আর ↓ | Volume বাড়ায় বা কমায় |
| M | Mute |
| S | পরের subtitle track |
| F, বা double-click | Fullscreen |
| N | পরের video |
| I | Playback info: server, গতি, buffer, decoder |
| Esc | খোলা panel বন্ধ করে, তারপর fullscreen ছাড়ে, তারপর player থেকে বের হয় |

## আপনার data

App যা কিছু রাখে, সব এই PC-তেই থাকে, যদি না আপনি একটা sync folder বেছে দেন
বা sync-এর জন্য Google-এ sign in করেন ([একাধিক PC-তে](#একাধিক-pc-তে)
দেখুন):

| কী | কোথায় |
|---|---|
| Library, My List, history আর কোন video কোথায় থেমেছিল | `%APPDATA%\com.dhara\dhara\library.db` |
| Settings আর server তালিকায় আপনার পরিবর্তন | একই folder-এর `shared_preferences.json` আর `sources.json` |
| Download করা poster (সর্বোচ্চ ৩০০ MB) | একই folder-এর `images` |
| TMDB key | development build: Windows Credential Manager, `Dhara/tmdb` নামে। Install করা app-এ key দিয়ে বানানো হলে key তার ভেতরেই থাকে; সে আলাদা করে কিছু রাখে না |
| My List, history আর position আরেকবার, শুধু sync folder বেছে দিলে | ওই folder-এ `dhara-sync-<এলোমেলো একটা নাম>.json.gz` |
| একই file, শুধু Google-এ sign in করলে | আপনার Google Drive-এ `Dhara` নামের একটা folder, যা app নিজে বানায় আর আপনি সেখানে দেখতে পান |
| Google-এর sign-in, শুধু sign in করলে | Windows Credential Manager, `Dhara/google` নামে। এটা Google app-কে যা দিয়েছে সেটা; আপনার password নয়, password app কখনো দেখে না |
| আপনার download করা video আর তাদের subtitle file | আপনার Downloads folder-এর ভেতরে `Dhara`, প্রতি title-এর জন্য একটা folder; Settings থেকে অন্য folder বেছে দেওয়া যায়। যে file এখনো পুরো হয়নি তার শেষে `.part` থাকে |

App যোগাযোগ করে আপনার চালু করা server-গুলোর সাথে, "Play a URL"-এ আপনি
যে ঠিকানা paste করেন তার সাথে, TMDB-র সাথে (শুধু key থাকলে; title আর বছর
পাঠানো হয়) আর AniList-এর সাথে (Anime page খুললে; আপনার library-র কিছুই
পাঠানো হয় না)। Install করা app প্রথমবার চালু হলে তালিকার server-গুলো সাড়া
দেয় কি না জিজ্ঞেস করে, আর যে একটা ঠিকানা দিয়ে তাকে বানানো হয়েছে সেখান
থেকে library নামায়: এটা সাধারণ একটা download, আপনার বা আপনার PC-র কিছুই
পাঠানো হয় না। Update-এর ঠিকানা দিয়ে বানানো হলে সে দিনে একবার সেখানে জিজ্ঞেস
করে নতুন version আছে কি না (একই রকম সাধারণ request; আপনার কোন version আছে
সেটাও বলে না) আর আপনাকে জানায়; আপনি click না করলে কিছু নামায় বা install
করে না।
Sync-এর জন্য Google-এ sign in করলে সে Google-এর সাথেও কথা বলে
(sign in আর sign out-এর জন্য `oauth2.googleapis.com`, আপনার Drive-এর জন্য
`www.googleapis.com`), আর sync file-এ যা আছে Google তখন তা জানে। Sign in না
করলে Google-এর সাথে কখনো যোগাযোগ হয় না।
এর বাইরে কারো সাথে যোগাযোগ করে না, আর কোনো log লেখে না।

## Download

Film-এর page-এ **Download**, episode-এর সারিতে বা copy-র তালিকার সারিতে
তীর চিহ্ন: ওই video জমা হয়। Film বা episode কয়েকটা server-এ থাকলে app
জিজ্ঞেস করে কোন copy, Play যেটা নিত সেটা সবার ওপরে। **Downloads** page-এ
দেখা যায় কী নামছে আর কী জমা হয়েছে; কিছু নামতে থাকলে title bar-এ অগ্রগতি
দেখায়।

- একসাথে দুটো download চলে (Settings-এ এক থেকে তিন)। App খোলা থাকলেই
  শুধু চলে; যা শেষ হয়নি তা পরের বার app চালু হলে আবার চলে।
- মাঝপথে ভেঙে যাওয়া download যেখানে থেমেছিল সেখান থেকে চলে, যদি server
  বলে file-টা একই আছে; নইলে গোড়া থেকে শুরু হয়।
- জমা হওয়া সারিতে **Play**, বা title-এর page-এ Play: file disk থেকে চলে,
  কোনো server-কে জিজ্ঞেস করা হয় না। Video stream হোক বা disk থেকে চলুক,
  position আর history একই।
- জমা করা file শুধু app-এর নিজের player-ই খোলে, আগে দেখে নিয়ে: file-টা
  download folder-এর ভেতরে থাকতে হবে আর video file-এর মতো শুরু হতে হবে।
  App তা দিয়ে অন্য কোনো program চালু করে না; নিজের কোনো program-এ খুলতে
  চাইলে **Copy path** path-টা দেয়।
- জমা হওয়া সারির cross চিহ্ন, জিজ্ঞেস করে নিয়ে, video আর তার subtitle
  file disk থেকে মুছে দেয়। App uninstall করলে আপনার download মোছে না।

## একাধিক PC-তে

My List, watch history আর কোন video কোথায় থেমেছিল, এগুলো আপনার সব PC-তে
একই রাখা যায়। আপনি চালু না করা পর্যন্ত এটা বন্ধ থাকে। দুটো উপায় আছে, আর
দুটো একসাথেও চালু থাকতে পারে: আপনার Google Drive দিয়ে, যার জন্য শুধু একটা
Google account লাগে; অথবা এমন একটা folder দিয়ে যা আপনার কোনো program সব
PC-তে একই রাখে।

### আপনার Google Drive দিয়ে

এর জন্য Dhara-র এমন copy লাগে যা Google client দিয়ে বানানো
([নিজে build করা](#নিজে-build-করা) দেখুন); client ছাড়া বানানো copy-তে এই
সারিটা দেখা যায় না। প্রতিটা PC-তে Dhara 1.5.0 বা তার পরের version লাগবে।

1. Dhara-তে: Settings, **Sync between PCs**, **Google Drive** সারি,
   **Sign in…**, তারপর **Get a code**।
2. Dhara একটা ঠিকানা (`https://www.google.com/device`) আর একটা code দেখায়।
   ঠিকানাটা নিজের browser-এ খুলুন (এই PC-তে বা phone-এ), code লিখুন,
   নিজের Google account বেছে রাজি হোন। **Copy address** আর **Copy code**
   দিয়ে টাইপ করা বাঁচে।
3. কয়েক সেকেন্ড পরে dialog বলবে "Signed in."। আপনার অন্য PC-গুলোতেও একই
   Google account দিয়ে একই কাজ করুন।

জেনে রাখুন:

- **Dhara আপনার password কখনো দেখে না।** সেটা আপনি Google-এর পাতায়, নিজের
  browser-এ লেখেন। Dhara নিজে কোনো পাতা খোলে না, দেখায়ও না।
- **আপনার Drive-এ Dhara শুধু নিজের বানানো জিনিসই ছুঁতে পারে**: `Dhara`
  নামের একটা folder, তাতে প্রতি PC-র জন্য ছোট একটা file। আপনার অন্য কোনো
  file সে দেখতে, পড়তে বা বদলাতে পারে না। সে এই একটা অনুমতিই চায়
  (Google এটাকে বলে "See, edit, create, and delete only the specific
  Google Drive files you use with this app")।
- **আপনি কী দেখেছেন তা তখন আপনার Drive-এ থাকে, Google-এর কাছে**: video-র
  ঠিকানা আর কখন দেখেছেন। App-এর আর কিছু সেখানে যায় না।
- এর জন্য নিজে Drive-এ `Dhara` নামে folder বানাবেন না: যে folder app নিজে
  বানায়নি সেটা সে দেখতে পায় না, নিজেরটা বানিয়ে নেয়। তার folder বা ভেতরের
  file মুছে ফেললে পরের sync-এ app আবার লিখে দেয়; কিছু হারায় না।
- **Sign out** এই PC থেকে sign-in সরায় আর Google-কে জানায় যে এটা শেষ।
  Drive-এর folder থেকে যায়; সরাতে চাইলে সেখান থেকে মুছে দিন। নিজের Google
  account-এ, যেসব app-এর access আছে তার তালিকা থেকেও Dhara-কে সরানো যায়।
- সারি যদি বলে sign-in শেষ হয়ে গেছে, আবার sign in করুন: অনেকদিন ব্যবহার না
  হলে Google sign-in শেষ করে দেয়, আর copy-র পেছনের Google Cloud project
  "Testing" অবস্থায় থাকলে সাত দিন পরেই।
- বন্ধু তার নিজের Google account-এ sign in করে, নিজের list পায়। দুজন মানুষ
  একই account-এ sign in করলে তাদের list আর history এক হয়ে যায়।

### একটা folder দিয়ে

এর জন্য app-এর ভেতরে কোনো account লাগে না।

1. প্রতিটা PC-তে এমন একটা program রাখুন যা একটা folder-কে সব PC-তে একই রাখে।
   OneDrive Windows-এর সাথেই আসে; Google Drive for desktop, Dropbox ইত্যাদিও
   একই কাজ করে। যে PC-গুলো অংশ নেবে তাদের সবগুলোতে সেটা install আর sign-in
   করা থাকতে হবে; এরপর সে নিজে থেকেই পেছনে চলে।
2. তার ভেতরে একটা folder বানান, ধরুন `Dhara`।
3. প্রতিটা PC-র Dhara-তে: Settings, **Sync between PCs**, **Choose
   folder…**, তারপর ওই folder-টা বেছে দিন।

এরপর Dhara-র প্রতিটা copy ওই folder-এ ছোট একটা file লেখে আর অন্যদের file
পড়ে: চালু হলে, পাঁচ মিনিট পরপর, আর কিছু দেখার বা My List বদলানোর একটু পরে।
**Sync now** চাপলে সাথে সাথে করে। একই জিনিসের দুটো বদলের মধ্যে পরেরটা থাকে,
তাই PC-গুলোর ঘড়ি ঠিক রাখুন। এক PC-তে history বা list থেকে যা সরান, অন্য
PC-তেও তা সরে যায়।

জেনে রাখুন:

- এর জন্য Dhara নিজে কারো সাথে যোগাযোগ করে না। সে শুধু ওই folder-এ file
  পড়ে আর লেখে; file আনা-নেওয়া করে আপনার cloud program। তাই বদল কত দ্রুত
  পৌঁছাবে তা ওই program-এর ওপর, সাধারণত এক মিনিটের কম।
- **আপনি কী দেখেছেন তা তখন ওই folder-এ, আপনার cloud-এ থাকে**: video-র
  ঠিকানা আর কখন দেখেছেন। App-এর আর কিছু সেখানে যায় না: library নয়,
  settings নয়, server তালিকা নয়, কোনো key নয়। Paste করা ঠিকানা থেকে চালানো
  video তার PC-তেই থাকে।
- অন্য PC-র list-এর যে title এই PC-র library-তে এখনো নেই, library-তে এলে
  সেটা list-এ বসে যায়।
- প্রতিটা PC-তে Dhara 1.3.0 বা তার পরের version লাগবে। নতুন Dhara যে
  library ব্যবহার করেছে, পুরোনো Dhara সেটা খুলতে পারে না।
- আপনার বন্ধু Dhara ব্যবহার করলে তার এসবের কিছুই লাগবে না, যদি না সে নিজের
  list নিজের একাধিক PC-তে চায়; তখন সে নিজের cloud-এর একটা folder ব্যবহার
  করবে। একটা sync folder দুজন মানুষ ভাগ করবেন না, নইলে দুজনের list আর
  history এক হয়ে যাবে।
- **Stop** ওই PC-তে এটা বন্ধ করে। যে file সে লিখেছিল সেটা folder-এ থেকে
  যায়; সরাতে চাইলে সেখান থেকে মুছে দিন।

## সরিয়ে ফেলা

Windows Settings, Apps থেকে Dhara uninstall করুন। এতে app আর তার shortcut
মুছে যায়, আপনার data থেকে যায়। Data-ও মুছতে চাইলে:

- `%APPDATA%\com.dhara\dhara` folder-টা মুছে দিন
- Control Panel, Credential Manager, Windows Credentials থেকে `Dhara/tmdb`
  সরিয়ে দিন
- Google-এ sign in করে থাকলে: uninstall-এর আগে Settings-এ **Sign out**
  চাপুন (অথবা Credential Manager থেকে `Dhara/google` সরান আর নিজের Google
  account থেকে Dhara-কে সরিয়ে দিন), আর Google Drive-এর `Dhara` folder মুছে
  দিন
- Download করা video আর না লাগলে আপনার Downloads folder-এর `Dhara` folder
  (বা যে folder বেছে দিয়েছিলেন) মুছে দিন

## নিরাপত্তা

Server-গুলোকে বিশ্বাস করা হয় না। তারা যা পাঠায় তা শুধু parse করা হয়, কখনো
render বা run করা হয় না। আর player কিছু খোলার আগেই তাকে বেঁধে দেওয়া হয়:
script নেই, yt-dlp নেই, configuration file নেই, আর network protocol শুধু
`http` আর `https`। প্রতিটা নিয়ম ধরে ধরে পুরো review আছে
[docs/security-review.md](docs/security-review.md)-তে (English)।

ক্ষতিকর file আক্রমণ করলে player-এই করবে। তাই media_kit-এর সাথে যে libmpv
আসে (September 2023-এর build, যাতে নতুন কোনো fix আসে না), app সেটা ব্যবহার
করে না; তার জায়গায় চলতি একটা build দেয় (November 2026-এর mpv 0.42)। তবে
এটা ততদিনই ঠিক থাকে যতদিন নতুন build নেওয়া হয়: নিচে
[Player আপডেট রাখা](#player-আপডেট-রাখা) দেখুন।

App-এর নিজের কোনো account নেই। Sync-এর জন্য Google-এ sign in করলে সেটা
আপনি নিজের browser-এ করেন: app একটা ঠিকানা আর একটা code দেখায়, নিজে কোনো
পাতা খোলে না, কোনো port-এ কান পাতে না, আর password কখনো দেখে না। Google যা
দেয় তা সে Windows Credential Manager-এ রাখে, শুধু সেই একটা অনুমতি চায় যা
তার নিজের বানানো file-এ সীমিত, আর আপনার Drive-এ যা পায় তা server-এর
উত্তরের মতোই অবিশ্বস্ত input হিসেবে পড়ে।

## Player আপডেট রাখা

যে dependency-র দিকে সবচেয়ে বেশি নজর রাখা দরকার, সেটা player-এর library।
এটা app-এ ঢোকে এভাবে:

- `pubspec.yaml`-এ `media_kit`, `media_kit_video` আর
  `media_kit_libs_windows_video`-এর version pin করা। media_kit libmpv-কে
  চালায়; সে নিজে যে libmpv সাথে আনে সেটা ২০২৩-এর, আর সেটা app-এ রাখা হয় না।
- `windows/libmpv.cmake`-এ libmpv-র একটা নির্দিষ্ট build লেখা আছে: mpv.io
  যে Windows build-গুলোর তালিকা দেয় তার একটা archive (GitHub-এর
  `shinchiro/mpv-winbuild-cmake`), তার ঠিকানা আর তার SHA-256। App build
  করার সময় ওই archive একবার download হয়, `windows/libmpv/`-এ রাখা হয়
  (git-এ নয়), SHA-256 মিললে তবেই ব্যবহার হয়, আর তার ভেতরের `libmpv-2.dll`
  app-এর পাশে বসে। App ওই file-টাকেই তার পুরো path ধরে load করে, অন্য
  কোনোটা নয়।
- `tool/bundled-libraries.sha256`-এ ওই `libmpv-2.dll`-এর SHA-256 লেখা আছে,
  আর `tool/package.ps1` অন্য কোনো file দিয়ে installer বানায় না।

কোনো build-এ কোন libmpv আছে দেখতে file-টার version stamp দেখুন (এখন
`v0.42.0-38-gbcde6b93c`):

```powershell
(Get-Item dist\Dhara-*\libmpv-2.dll).VersionInfo.ProductVersion
```

**এক-দুই মাস পরপর, আর প্রতিটা নতুন installer বানানোর আগে, সবচেয়ে নতুন
build-টা নিন:**

1. `pwsh tool/update-libmpv.ps1` চালান (`-Check` দিলে শুধু বলে নতুন build
   আছে কি না)। এটা <https://github.com/shinchiro/mpv-winbuild-cmake/releases>
   থেকে সবচেয়ে নতুন `mpv-dev-x86_64-<date>-git-<hash>.7z` খুঁজে নেয়
   (`v3` লেখাটা নয়; ওটা শুধু নতুন processor-এ চলে), download করে, আর
   GitHub তার পাশে যে SHA-256 দেখায় সেটার সাথে মিললে তবেই এগোয়। তারপর
   `windows/libmpv.cmake`-এর তিনটা মান (file-এর নাম, ঠিকানার ভেতরের তারিখ,
   SHA-256), `tool/bundled-libraries.sha256`-এ `libmpv-2.dll`-এর লাইন, আর
   এই file ও [docs/security-review.md](docs/security-review.md)-র table-এ
   build-এর নাম লিখে দেয়।
2. এরপর এটা `flutter build windows --release` আর আসল `libmpv-2.dll`
   চালানো test-গুলো চালায়: প্রতিটা hardening option বসিয়ে আবার পড়ে মেলায়,
   mpv নিজে থেকে যে script চালু করে তার সবগুলো বন্ধ কি না দেখে, redirect
   মানা হয় না তা দেখে, video-র জায়গায় পাঠানো playlist এই PC-র কোনো file
   খুলতে পারে না তা দেখে, আর একটা local web server থেকে video চালায়।
   এখানে কোনো test fail করা মানে কোনো option-এর নাম বা অর্থ বদলেছে, অথবা
   mpv নিজে থেকে নতুন কিছু করতে শুরু করেছে। কারণটা না বোঝা পর্যন্ত আর
   এগোবেন না; পুরনো pin-এ কীভাবে ফিরবেন script-ই বলে দেয়।
3. পুরো `flutter test` চালান, আর `git diff` দেখে নিন।
4. `pwsh tool/package.ps1` চালান, যা তৈরি হয় সেটা install করে
   [docs/manual-test.bn.md](docs/manual-test.bn.md) ধরে দেখে নিন: একটা
   film, seek, subtitle, দ্বিতীয় audio track, episode-এর শেষ, আর info
   panel-এর (I key) decoder লাইন।
5. Commit করুন। Script নিজে কিছু commit করে না।

Script-টা ২০২৬-১১-২০ তারিখে repository-র একটা copy-তে চালিয়ে দেখা হয়েছে,
যেখানে একটা পুরনো build pin করা ছিল: এটা ২০২৬-১১-১১-র build নিয়েছে আর
file-গুলো ঠিক এখানকার মতোই লিখেছে। এর শেষ অংশ, build আর test, এখনো চলেনি,
কারণ নেওয়ার মতো নতুন build ছিল না।

এর চেয়ে বেশি দেরি করবেন না। ২০২৬-১১-১৮ তারিখে ওই উৎস তার শেষ ৩০টা build
রাখছিল, যার সবচেয়ে পুরনোটা ছয় সপ্তাহেরও কম আগের। Pin করা build-টা ওখান
থেকে সরে গেলে, যে PC-র `windows/libmpv/`-এ archive-টা নেই সেখানে নতুন build
pin না করা পর্যন্ত app আর build হবে না।

মাঝে মাঝে `flutter pub outdated`-ও চালিয়ে media_kit-এর তিনটা package দেখুন।
কোনোটার নতুন version থাকলে তার changelog পড়ুন, `pubspec.yaml`-এ তিনটার
version একসাথে বাড়ান, build করুন, আর ধাপ ৩ ও ৪ করুন।

**প্রথমবার build বদলাতে যা লেগেছে (২০২৬-১১-১৮)।** mpv 0.42-এ এমন কিছু
জিনিস আছে যা ২০২৩-এর build-এ ছিল না, আর app ছাড়ার আগে সেগুলো বন্ধ করতে
হয়েছে: Lua script, যা mpv নিজে থেকেই চালু করে (তার একটা `yt-dlp` চালানোর
hook), আর একটা libcurl, যা protocol whitelist এড়িয়ে `http` ঠিকানা খোলে। কী
করা হয়েছে তা security review-র finding 11 আর 12-তে লেখা। আরও নতুন build
এ ধরনের আরও কিছু আনতে পারে; ধাপ ৩-এর test-গুলো সেটা ধরার জন্যই।

**এটা দিয়ে যা পরীক্ষা হয়েছে:** সব automated test, আর চালু app-এ এই PC-র
একটা web server থেকে একটা video, যেটা hardware decoding দিয়ে চলেছে আর
তাতে seek করা গেছে। **এখনো পরীক্ষা হয়নি:** আসল BDIX server, একাধিক audio
track বা subtitle-ওয়ালা file, Dolby TrueHD track (এই build-এ তার decoder
আছে, পুরনোটায় ছিল না) আর `https` server।

## নিজে build করা

লাগবে Flutter (stable channel), Visual Studio 2022 Build Tools (সাথে
*Desktop development with C++* workload) আর Windows Developer Mode।

```powershell
flutter pub get
flutter analyze
flutter test
flutter run -d windows --release
```

Installer বানাতে আরও লাগবে
[Inno Setup 6](https://jrsoftware.org/isinfo.php)
(`winget install --id JRSoftware.InnoSetup -e`):

```powershell
pwsh tool/package.ps1
```

Script-টা release build করে, সাথে দেওয়া প্রতিটা library-কে
`tool/bundled-libraries.sha256`-এর SHA-256 তালিকার সাথে মেলায়, আর installer
ও তার checksum `dist\`-এ লেখে। যে PC-তে installer বানানো হয়, installer-কে
ততটুকুই বিশ্বাস করা যায় যতটুকু সেই PC-কে।

একই code থেকে দুটো build হয়। `flutter run` আর `tool/package.ps1 -Dev`
দেয় **development build**, যাতে library বানানোর page-গুলো আছে (Server
Discovery, Library index, Titles and matching, TMDB key)। `-Dev` ছাড়া
`tool/package.ps1` দেয় **production build**, যা ব্যবহারের জন্য তৈরি আর
যাতে ওই page-গুলো নেই। নিজে থেকে ভরে যায় এমন একটা বানাতে:

1. Development build-এ **Library index** খুলে **Write snapshot** চাপুন।
   এটা library-কে একটা file-এ লেখে (৫,৭৭,০০০ video-র জন্য ৭৭ MB); আপনি কী
   দেখেছেন, আপনার list বা আপনার key তাতে যায় না।
2. File-টা এমন জায়গায় রাখুন যেখান থেকে install করা app নামাতে পারে।
   Google Drive-এ: upload করে "anyone with the link" share করুন আর link
   copy করুন। নতুন snapshot একই link-এর নিচে যায় "Manage versions" দিয়ে।
3. সেই link দিয়ে installer বানান; app পরে যা খুঁজে পায় তার poster
   দেখাতে চাইলে সাথে একটা TMDB key দিন:

   ```powershell
   pwsh tool/package.ps1 -SnapshotUrl "<link>" -TmdbKeyFile D:\keys\dhara-tmdb.txt
   ```

   Key-র file-এ শুধু key-টাই থাকবে, আর file-টা এই repository-র বাইরে
   থাকতে হবে। Key program-এর অংশ হয়ে যায়, তাই installer যার কাছে যায়
   সে-ই key বের করে নিতে পারে: installer শুধু তাদেরই দিন যাদের key দিতে
   রাজি। `-SnapshotFile <file>` snapshot-টা installer-এর ভেতরেই রাখে
   (installer তখন প্রায় ৭৭ MB বড় হয়), যে PC link-এ পৌঁছাতে পারে না তার
   জন্য।

Snapshot-কে অবিশ্বাস করে পড়া হয়: app-এর নিজের তালিকার server-এ থাকা video
ছাড়া তা থেকে কিছু নেওয়া হয় না।

Install করা copy যেন Google Drive দিয়ে sync করতে পারে, তার জন্য একটা Google
client লাগে: এটা Google-কে বলে কোন app চাইছে। নিজের একটা Google Cloud
project-এ একবার বানিয়ে নিন (বিনা খরচে; Google মাঝে মাঝে এই পাতাগুলোর নাম
বদলায়):

1. [console.cloud.google.com](https://console.cloud.google.com)-এ একটা
   project বানান।
2. **APIs & Services**, **Library**: **Google Drive API** খুঁজে enable করুন।
3. **Google Auth Platform**: **Branding** পূরণ করুন (একটা নাম আর আপনার
   e-mail), আর **Audience**-এ "External" বেছে নিন। Project "Testing"
   অবস্থায় থাকলে শুধু সেখানে test user হিসেবে লেখা Google account-গুলোই
   sign in করতে পারে, আর তাদের sign-in সাত দিন পরে শেষ হয়; **Publish app**
   চাপলে যেকোনো Google account পারে, আর ওই সীমা থাকে না।
4. **Data Access**, "Add or remove scopes":
   `https://www.googleapis.com/auth/drive.file` যোগ করুন, আর কিছু নয়।
5. **Clients**, "Create client", application type **TVs and Limited Input
   devices**। তার JSON download করুন, অথবা client ID আর client secret
   দুই লাইনের একটা text file-এ রাখুন, আগে ID। File-টা এই repository-র
   বাইরে রাখুন।
6. অন্য option-গুলোর সাথে সেটা দিয়ে installer বানান:

   ```powershell
   pwsh tool/package.ps1 -SnapshotUrl "<link>" -TmdbKeyFile D:\keys\dhara-tmdb.txt -GoogleClientFile D:\keys\dhara-google.json
   ```

Client ID আর secret program-এর অংশ হয়ে যায়, TMDB key-র মতোই; installer
যার কাছে আছে সে বের করে নিতে পারে। এ দুটো বলে কোন app চাইছে, user কে তা
নয়: কেউ নিজে Google-এর পাতায় রাজি না হলে এগুলো দিয়ে তার Drive-এ পৌঁছানো
যায় না। অপব্যবহার বলতে আপনার project-এর নামে Google-কে জিজ্ঞেস করা যায়;
তাই installer বিশ্বস্ত মানুষকেই দিন, আর secret বাইরে চলে গেলে Google
Cloud-এ নতুন secret বানিয়ে আবার build করুন। Development build script থেকে
কোনো client নেয় না: সেখানে দুটোই sign-in dialog-এ লিখতে হয়, আর সেগুলো
Windows Credential Manager-এ থাকে (`Dhara/google-client-id`,
`Dhara/google-client-secret`)।

Install করা app যেন নিজেই পরের version-এর কথা জানাতে পারে, তার জন্য তাকে
দুটো জিনিস দিতে হয়: জিজ্ঞেস করার একটা ঠিকানা, আর উত্তর যাচাই করার একটা key।
একবারের কাজ:

1. বিশ্বাস করা যায় এমন PC-তে, এই repository-র বাইরে, key জোড়া বানান:

   ```powershell
   pwsh tool/sign-update.ps1 -NewKey D:\keys\dhara-update
   ```

   `dhara-update.private.pem` দিয়ে update sign করা হয়: এটা যার হাতে থাকে সে
   এমন installer বানাতে পারে যা install করা সব copy মেনে নেবে। তাই এটা
   কখনো repository, installer বা কোনো message-এ যাবে না, আর এর একটা copy
   নিরাপদ জায়গায় রাখুন (এটা হারালে ভেতর থেকে আর কোনো copy update করা যাবে
   না)। `dhara-update.public.txt` গোপন কিছু নয়।
2. `dhara-update.json` নামে একটা file (আপাতত ভেতরে যা-ই থাকুক) এমন জায়গায়
   রাখুন যেখান থেকে app নামাতে পারে, আর installer-গুলো যে host-এ থাকবে সেই
   host-এই। Google Drive-এ: upload করে "anyone with the link" share করুন
   আর link copy করুন।
3. দুটো দিয়েই installer বানান:

   ```powershell
   pwsh tool/package.ps1 -SnapshotUrl "<link>" -TmdbKeyFile D:\keys\dhara-tmdb.txt -UpdateUrl "<dhara-update.json-এর link>" -UpdateKeyFile D:\keys\dhara-update.public.txt
   ```

এরপর প্রতিটা নতুন version-এ (আগে `pubspec.yaml`-এর `version` আর
`lib/core/app_info.dart`-এর `dharaVersion` বাড়িয়ে নিন):

1. একই option দিয়ে তার installer বানান, আর একই host-এ আলাদা file হিসেবে
   রাখুন (Drive-এ: upload, share, link copy)।
2. Sign করুন, **installer-এর** link দিয়ে (notice-এর link নয়)। Script আগে
   ওই link-এ যা আছে তা নামিয়ে মিলিয়ে দেখে; সেটা এই installer না হলে কিছুই
   sign করে না। এতে `dist\dhara-update.json` লেখা হয়, সেটাই update notice:

   ```powershell
   pwsh tool/sign-update.ps1 -Installer dist\Dhara-Setup-<version>.exe -InstallerLink "<installer-এর link>" -KeyFile D:\keys\dhara-update.private.pem -Notes "কী নতুন।"
   ```

3. সেই notice-টা পুরোনোটার জায়গায়, একই link-এর নিচে রাখুন (Drive-এ:
   "Manage versions", "Upload new version")।

এক দিনের মধ্যে install করা প্রতিটা copy **Update** দেখাবে। একটা copy notice
মানে শুধু তখনই, যখন সেটা তার নিজের key দিয়ে sign করা; আর installer নেয় শুধু
তখনই, যখন সেটা হুবহু notice-এ বলা file। 1.2.0-এর আগের copy, বা এই দুটো
option ছাড়া বানানো copy কখনো জিজ্ঞেস করে না: তাদের নতুন version বসাতে
installer চালাতে হয়।

## মাপা সংখ্যা

যে PC-র জন্য app বানানো (Ryzen 5 5500U, integrated graphics, Windows 11),
২৩,৩৮৯টা video-র library:

| | লক্ষ্য | মাপ |
|---|---|---|
| Cold start | ২ s-এর কম | 0.85 থেকে 0.9 s |
| Search | ১০০ ms-এর কম | title দিয়ে 2 থেকে 7 ms |
| Playback শুরু | ২ s-এর কম | আসল BDIX server-এ 0.7 থেকে 1.8 s |
| Installer | বড়জোর ~80 MB | 48.3 MB (app-এর file-গুলো: 168 MB); snapshot ভেতরে থাকলে 120.9 MB |
| Install করা app-এর প্রথম start | | চালুর ১০০ সেকেন্ড পরে Home ভরা: ৫,৭৭,০০০ video নামানো (৭৭ MB) আর জায়গামতো বসানো |
| Idle memory | | Home-এ 196 থেকে 210 MB working set |

## যা এখনো পারে না

- তালিকার ৫২টা server-এর ১৬টা নিজস্ব ধরনের website। App এগুলো পরীক্ষা
  করতে পারে, কিন্তু পড়তে পারে না।
- Self-signed certificate-এর `https` server-এ app যুক্ত হয় না।
- App শুধু Windows-এ build আর পরীক্ষা করা হয়েছে।
- Google Drive দিয়ে sync-এর জন্য Google client দিয়ে বানানো copy লাগে;
  app-এর নিজের কোনো client নেই।
- Google Drive দিয়ে sync-এর জন্য Google client দিয়ে বানানো copy লাগে;
  app-এর নিজের কোনো client নেই।

## আরও পড়তে চাইলে

প্রথমটা বাদে নিচের file-গুলো English-এ লেখা।

- [docs/manual-test.bn.md](docs/manual-test.bn.md): নতুন installer বানানোর
  পরে নিজে যা পরীক্ষা করবেন
- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md): প্রতিটা অংশ কীভাবে কাজ করে,
  কী মাপা আর পরীক্ষা করা হয়েছে, আর কোন ফাঁক জানা আছে
- [docs/security-review.md](docs/security-review.md): security review
- [assets/sources/README.md](assets/sources/README.md): server তালিকার
  format
- [BRIEF.md](BRIEF.md): যে brief থেকে app বানানো হয়েছে

This product uses the TMDB API but is not endorsed or certified by TMDB.
