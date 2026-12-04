# ❄️ SnowDesk

*Yılbaşı Karı — masaüstüne kar yağdıran macOS uygulaması · a desktop snow app for macOS*

**🇹🇷 Türkçe** · [🇬🇧 English](#-english)

SnowDesk (Yılbaşı Karı), Mac masaüstüne kar yağdıran, menü çubuğunda yaşayan küçük bir yılbaşı uygulaması. **Sadece macOS içindir** (macOS 14 Sonoma ve üzeri).

![SnowDesk ön izleme](docs/preview.jpg)

## Neler yapıyor?

- **Kar her şeyin üstüne yağar**: tanelerin boyu ve hızı farklıdır, hafifçe sallanarak düşerler. Kar, tıklamaları arkasındaki pencerelere geçirir, çalışmanı engellemez.
- **Kar birikir**: açık pencerelerin üst kenarında ve ekranın altında yavaş yavaş birikir. Pencereyi taşıyınca üstündeki kar da onunla gelir, pencereyi kapatınca kar aşağı düşer.
- **Pencereyi sallayınca kar dökülür**: bir pencereyi hızlıca sağa sola sallarsan üstündeki kar parça parça dökülür.
- **Mor atkılı kardan adam**: sağ alt köşede durur, arada göz kırpar. Başında kar birikince silkelenip karı döker.
- **Buzdan geri sayım saati**: 1 Ocak 2027 00:00'a gün, saat, dakika ve saniye olarak geri sayar.
- **Yeni yıl kutlaması**: sayaç sıfırlanınca ekranın tamamında havai fişekler patlar ve ortada "Mutlu Yıllar 2027" yazar.
- **Sürüklenebilir parçalar**: kardan adamı ve saati istediğin yere sürükleyebilirsin, uygulama yerlerini hatırlar.
- **Menü çubuğunda yaşar**: Dock'ta görünmez, yönetimi menü çubuğundaki ❄️ simgesinden yapılır.
- **Hafiftir**: kar tek bir 30 fps döngüyle hesaplanır, havai fişekler ekran kartında çizilir. Kar kapalıyken ya da ekran uykudayken animasyon tamamen durur.

## Kurulum

### Seçenek 1: Hazır uygulama (Apple Silicon, M1/M2/M3/M4)

1. [Releases](../../releases) sayfasından `SnowDesk-1.0-AppleSilicon.zip` dosyasını indir ve aç.
2. `YilbasiKar.app` dosyasını **Uygulamalar** (Applications) klasörüne taşı.
3. İlk açılışta macOS "Apple bu uygulamayı doğrulayamadı" diyebilir, çünkü uygulama Apple'a kayıtlı bir geliştirici sertifikasıyla imzalanmadı:
   - Uygulamaya **sağ tıkla → Aç → Aç**, ya da
   - **Sistem Ayarları → Gizlilik ve Güvenlik** sayfasında en alttaki **"Yine de Aç"** düğmesine bas.
   - Terminal'i tercih edersen şu komut da işe yarar:
     ```bash
     xattr -dr com.apple.quarantine /Applications/YilbasiKar.app
     ```

### Seçenek 2: Kaynaktan derle (Apple Silicon ve Intel)

Gereken tek şey Xcode Komut Satırı Araçları:

```bash
xcode-select --install          # yüklü değilse
git clone https://github.com/nisaefendioglu/SnowDesk.git
cd SnowDesk
./build.sh run                  # derler, ~/Applications'a kurar ve açar
```

Terminal kullanmak istemezsen klasördeki **`Derle ve Calistir.command`** dosyasına çift tıklaman yeterli. Sadece derlemek için `./build.sh` çalıştır; uygulama `build/YilbasiKar.app` olarak çıkar.

## Kullanım

Menü çubuğundaki ❄️ simgesine tıkla:

| Menü | Ne yapar |
|---|---|
| **Kar Yağsın** | Karı açar, kapatır |
| **Yoğunluk** | Az · Orta · Çok |
| **Biriken Karı Temizle** | Pencerelerdeki ve ekranın altındaki karı siler |
| **Kutlamayı Önizle** | 15 saniyelik havai fişek gösterisi |
| **Çıkış** | Uygulamayı kapatır (⌘Q) |

- **Kardan adamı ve saati** tutup sürükleyebilirsin.
- **Bilgisayar açılınca kendiliğinden başlasın** istersen: *Sistem Ayarları → Genel → Giriş Öğeleri* bölümüne `YilbasiKar` uygulamasını ekle.

## Bilmen gerekenler

- Normal kullanım için **hiçbir izin gerekmez**: pencerelerin konumu, ekran kaydı izni istemeyen sistem bilgisiyle okunur.
- Kar şimdilik sadece **ana ekranda**, yani menü çubuğunun olduğu ekranda yağar.
- **Tam ekran** pencerelerin üstünde kar birikmez.
- Küçültülen ya da başka bir masaüstüne taşınan pencerenin karı saklanır. Pencere geri gelince kar yine yerinde durur.

## Kaldırma

Menüden **Çıkış**'a bas, `YilbasiKar.app` dosyasını çöpe at. Kayıtlı ayarları da silmek istersen:

```bash
defaults delete com.nisaefendioglu.YilbasiKar
```

## Proje yapısı

```
Sources/
  App.swift        menü çubuğu, pencereler, ayarlar
  SnowScene.swift  kar yağışı, birikme, pencere takibi, sallama algılama
  Pile.swift       bir yüzeyde biriken kar
  Snowman.swift    kardan adam (göz kırpma, silkelenme)
  IceClock.swift   buzdan geri sayım saati
  Fireworks.swift  havai fişek ve "Mutlu Yıllar 2027"
  Util.swift       ortak yardımcılar ve görseller
  Demo.swift       tanıtım videosu kaydı için demo kipi
build.sh           swiftc ile derleme betiği
```

Swift, AppKit ve Core Animation ile yazıldı; Xcode projesi gerekmez. Uygulama [Claude](https://claude.ai) ile geliştirildi.

---

## 🇬🇧 English

SnowDesk (Turkish name: *Yılbaşı Karı*, "New Year snow") is a tiny New Year app that lives in your menu bar and makes it snow on your Mac desktop. **macOS only** (macOS 14 Sonoma or later).

![SnowDesk preview](docs/preview.jpg)

## Features

- **Snow falls over everything**: flakes come in different sizes and speeds and sway gently as they fall. Clicks pass straight through to the windows underneath, so it never gets in your way.
- **Snow piles up**: it slowly builds up on the top edge of open windows and along the bottom of the screen. Move a window and its snow moves with it; close the window and the snow falls down.
- **Shake a window to knock the snow off**: shake a window quickly left and right and the snow falls off in clumps.
- **Snowman with a purple scarf**: stands in the bottom-right corner and blinks now and then. When snow piles up on his head, he shakes it off.
- **Ice countdown clock**: counts down to January 1, 2027 00:00 in days, hours, minutes and seconds.
- **New Year celebration**: when the countdown hits zero, fireworks burst across the whole screen with "Mutlu Yıllar 2027" (Happy New Year 2027) in the middle.
- **Draggable**: drag the snowman and the clock anywhere; the app remembers where you put them.
- **Lives in the menu bar**: no Dock icon; everything is controlled from the ❄️ menu bar icon.
- **Lightweight**: the snow runs in a single 30 fps loop and the fireworks are drawn on the GPU. When the snow is off or the display is asleep, the animation stops completely.

## Installation

### Option 1: Prebuilt app (Apple Silicon, M1/M2/M3/M4)

1. Download `SnowDesk-1.0-AppleSilicon.zip` from the [Releases](../../releases) page and unzip it.
2. Move `YilbasiKar.app` to your **Applications** folder.
3. On first launch macOS may say it can't verify the app, because it isn't signed with an Apple developer certificate:
   - **Right-click the app → Open → Open**, or
   - Go to **System Settings → Privacy & Security** and click **"Open Anyway"** at the bottom.
   - Or, from Terminal:
     ```bash
     xattr -dr com.apple.quarantine /Applications/YilbasiKar.app
     ```

### Option 2: Build from source (Apple Silicon and Intel)

All you need is the Xcode Command Line Tools:

```bash
xcode-select --install          # if not installed yet
git clone https://github.com/nisaefendioglu/SnowDesk.git
cd SnowDesk
./build.sh run                  # builds, installs to ~/Applications and launches
```

Prefer not to use Terminal? Double-click **`Derle ve Calistir.command`** ("build and run") in the folder. To only build, run `./build.sh`; the app ends up at `build/YilbasiKar.app`.

## Usage

Click the ❄️ icon in the menu bar:

| Menu item | What it does |
|---|---|
| **Kar Yağsın** | Turn the snow on or off |
| **Yoğunluk** | Density: Az (light) · Orta (medium) · Çok (heavy) |
| **Biriken Karı Temizle** | Clear the snow piled on windows and the screen bottom |
| **Kutlamayı Önizle** | Preview the 15-second fireworks show |
| **Çıkış** | Quit (⌘Q) |

- **Drag the snowman and the clock** anywhere you like.
- **Start at login**: add `YilbasiKar` under *System Settings → General → Login Items*.

## Good to know

- Normal use needs **no permissions**: window positions come from system information that doesn't require screen recording access.
- For now the snow only falls on the **main display** (the one with the menu bar).
- Snow doesn't pile up on **full-screen** windows.
- Snow on a window you minimize or move to another desktop is kept and comes back with the window.

## Uninstall

Choose **Çıkış** (Quit) from the menu and move `YilbasiKar.app` to the Trash. To remove saved settings too:

```bash
defaults delete com.nisaefendioglu.YilbasiKar
```

## Project layout

```
Sources/
  App.swift        menu bar, windows, settings
  SnowScene.swift  snowfall, piling, window tracking, shake detection
  Pile.swift       snow piled on one surface
  Snowman.swift    the snowman (blinking, shaking)
  IceClock.swift   the ice countdown clock
  Fireworks.swift  fireworks and "Mutlu Yıllar 2027"
  Util.swift       shared helpers and images
  Demo.swift       demo mode used to record the promo video
build.sh           build script using swiftc
```

Written in Swift with AppKit and Core Animation; no Xcode project needed. Built with [Claude](https://claude.ai).
