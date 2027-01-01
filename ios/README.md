# PenPadiOS — Native iPad App (Direct AWDL Peer-to-Peer, No Router, No Cable)

A native SwiftUI + UIKit companion app for **PenPad** that connects your iPad to your Mac directly over **Apple Wireless Direct Link (AWDL / Peer-to-Peer Wi-Fi + Bluetooth)** — **just like AirDrop**: no router, no shared Wi-Fi, no hotspot, and no USB-C cable required.

It uses the exact same low-latency WebSocket pipe protocol (`_penpad._tcp` with `includePeerToPeer = true`) as the macOS host (`v1.3.0+`), with **120 Hz ProMotion coalesced touches**, **Apple Pencil & capacitive stylus support**, **live Mac cursor ring**, **Smart Mouse/Tablet mode**, **Note-Taking Quick Bar**, and **Persian/English Scribble**.

---

## Option 1 — Easiest (NO Xcode Needed on Mac! Recommended if low on disk space)

GitHub Actions automatically builds **`PenPadiOS-unsigned.ipa`** on every release tag and push to `ios/`.

1. Download **`PenPadiOS-unsigned.ipa`** from the latest [GitHub Release](https://github.com/sara-sarsh/penpad/releases) (or the **iOS Build & IPA** workflow artifact).
2. Install it on your iPad using a free sideloader with your **free Apple ID**:
   - **SideStore (best — wireless auto-refresh!):** refreshes the 7-day free signature directly on your iPad without plugging into your Mac.
   - **AltStore** or **Sideloadly:** signs and installs using your Mac/PC and refreshes every 7 days.
3. On iPad go to **Settings → General → VPN & Device Management** → **Trust** your Apple ID certificate.
4. Enable **Settings → Privacy & Security → Developer Mode** if iPadOS prompts you.

## Option 2 — Build Locally with Free Xcode (7-day signing)

> **Disk space warning:** Full Xcode + iPadOS SDK requires **~25–35 GB free disk space**. If your Mac is low on storage, use **Option 1** instead!

1. Install **Xcode** from the Mac App Store, then run:
   ```bash
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   ```
2. Open `ios/PenPadiOS.xcodeproj` in Xcode.
3. Select the **`PenPadiOS`** target → **Signing & Capabilities** → check **Automatically manage signing**, choose your **Personal Team** (free Apple ID), and change Bundle Identifier if needed (e.g. `com.<yourname>.penpad.ios`).
4. Connect your iPad, select it as the run destination, and press **Run (`⌘R`)**.
5. Trust the developer certificate on iPad (**Settings → General → VPN & Device Management**).
6. Free Apple ID builds expire every **7 days** — press Run again in Xcode (or switch to SideStore/AltStore to auto-refresh).

## Connecting via AWDL (No Router / No Shared Network / No Cable)

1. Turn on **Wi-Fi** and **Bluetooth** on both Mac and iPad (they do **not** need to join the same Wi-Fi network!).
2. Open **PenPad** on Mac (`v1.4.0+` recommended for `NSBonjourServices`).
3. Open **PenPad** on iPad and allow **Local Network** permission when prompted.
4. PenPad automatically discovers your Mac via `_penpad._tcp` (`includePeerToPeer = true`) and connects — the badge on iPad shows **`AWDL P2P`** when running directly without a router!

---

<div dir="rtl" style="text-align: right;">

## راهنمای فارسی — اپ نیتیو آیپد (`PenPadiOS`) برای اتصال مستقیم شبیه AirDrop

این اپ نیتیو با **`Network.framework` (`includePeerToPeer = true`)** دقیقاً مثل **AirDrop** از طریق **AWDL (وای‌فای مستقیم اپل)** بدون نیاز به مودم، بدون نیاز به یک شبکه مشترک و بدون کابل به مک وصل می‌شود.

### روش ۱ — ساده‌ترین (بدون نیاز به نصب Xcode روی مک!)
1. فایل **`PenPadiOS-unsigned.ipa`** را از آخرین [Release گیت‌هاب](https://github.com/sara-sarsh/penpad/releases) یا بخش Artifacts اکشن **iOS Build & IPA** دانلود کنید.
2. با یکی از ابزارهای رایگان سایدلود و **Apple ID رایگان** روی آیپد نصب کنید:
   - **`SideStore` (پیشنهادی):** تمدید ۷ روزه امضا را خودکار و بی‌سیم روی خود آیپد انجام می‌دهد.
   - **`AltStore` یا `Sideloadly`:** امضا و نصب از طریق مک/ویندوز.
3. در آیپد از مسیر **Settings → General → VPN & Device Management** گواهی Apple ID خود را **Trust** کنید (و در صورت نیاز **Developer Mode** را روشن کنید).

### روش ۲ — نصب مستقیم با Xcode رایگان (امضای ۷ روزه)
> **هشدار فضای دیسک:** نصب Xcode کامل همراه با SDK آیپد به حدود **۲۵ تا ۳۵ گیگابایت فضای خالی** نیاز دارد. اگر حافظه مک پر است، از **روش ۱** استفاده کنید.

1. اپلیکیشن **Xcode** را از App Store نصب کنید و مسیر را تنظیم کنید: `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`
2. فایل `ios/PenPadiOS.xcodeproj` را باز کنید.
3. در بخش **Signing & Capabilities** گزینه **Personal Team** (اکانت رایگان اپل) را انتخاب کنید و در صورت تداخل، `Bundle Identifier` را تغییر دهید.
4. آیپد را متصل کنید و دکمه **Run (`⌘R`)** را بزنید (هر ۷ روز نیاز به تمدید دارد مگر با SideStore/AltStore).

### نحوه اتصال مستقیم شبیه AirDrop
- فقط **Wi-Fi و Bluetooth** هر دو دستگاه روشن باشد (لازم نیست به یک مودم یا هات‌اسپات وصل باشند).
- **PenPad** را روی مک و آیپد باز کنید و اجازه **Local Network** را بدهید.
- اپ به‌صورت خودکار مک را پیدا و وصل می‌شود و برچسب **`AWDL P2P`** روی آیپد نمایش داده می‌شود.

</div>
