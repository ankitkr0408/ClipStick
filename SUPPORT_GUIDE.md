# ClipStick Support & Troubleshooting Guide 🛠️

A complete reference guide covering every common scenario for both **non-technical users** and **developers**.

---

## 🧭 Quick Links

- [Scenario 1: macOS Security Warning ("ClipStick Not Opened" / "Cannot verify developer")](#scenario-1-macos-security-warning-clipstick-not-opened--cannot-verify-developer)
- [Scenario 2: "Where is the app? I can't find a window open!"](#scenario-2-where-is-the-app-i-cant-find-a-window-open)
- [Scenario 3: "No developer tools found" / Xcode Compilation Error](#scenario-3-no-developer-tools-found--xcode-compilation-error)
- [Scenario 4: "Couldn't start recording" / Screen Recording Permission Keeps Failing (Even When ON)](#scenario-4-couldnt-start-recording--screen-recording-permission-keeps-failing-even-when-on)
- [Scenario 5: Screenshots are not auto-importing](#scenario-5-screenshots-are-not-auto-importing)
- [Scenario 6: Apple Silicon (M1/M2/M3/M4) vs Intel Macs](#scenario-6-apple-silicon-m1m2m3m4-vs-intel-macs)
- [Scenario 7: Launch Automatically on Mac Startup](#scenario-7-launch-automatically-on-mac-startup)
- [Scenario 8: How to Clear Data or Completely Uninstall](#scenario-8-how-to-clear-data-or-completely-uninstall)

---

### Scenario 1: macOS Security Warning ("ClipStick Not Opened" / "Cannot verify developer")

<p align="center">
  <img src="assets/gatekeeper-warning.jpg" alt="macOS Gatekeeper Warning Dialog" width="420" style="border-radius: 12px; box-shadow: 0 4px 16px rgba(0,0,0,0.25);">
</p>

#### 🛡️ Is this safe? Why does macOS show this?
- **This is 100% normal on macOS.**
- Apple displays this standard Gatekeeper alert for **any** open-source software, script, or application downloaded from GitHub or the web that does not carry an Apple Developer Enterprise Notarization ticket ($99/year fee).
- **Your privacy is completely protected:** ClipStick is **100% offline, local-only, and open-source**. It never connects to any external server, has zero analytics, and never uploads your clipboard or screenshots anywhere. You can audit every line of code directly on GitHub.

#### 🚀 How to Open It (Choose any 1 method):

##### 👉 Option A: The 2-Second Right-Click Trick (Recommended — No Terminal needed)
1. In Finder, locate **`Install.command`** (or **`ClipStick.app`** in Applications).
2. **Right-Click** (or hold the `Control` key and click, or tap with two fingers on your trackpad).
3. Click **"Open"** from the top of the right-click menu.
4. macOS will now present a modified prompt that includes an **"Open"** button.
5. Click **"Open"**! It will immediately run and install. *(You only ever have to do this once)*.

##### 👉 Option B: System Settings ("Open Anyway")
1. Open **System Settings** (Apple menu  in the top-left corner → *System Settings*).
2. Select **Privacy & Security** from the left sidebar.
3. Scroll down to the **Security** section.
4. You will see a notification: *`"Install.command" was blocked to protect your Mac`*.
5. Click the **"Open Anyway"** button next to it and enter your Mac password or Touch ID.

##### 👉 Option C: Terminal One-Liner (Power Users)
If you prefer the command line, remove the quarantine flag in one command:
```bash
xattr -cr ~/Downloads/ClipStick-main && ~/Downloads/ClipStick-main/Install.command
```

---

### Scenario 2: "Where is the app? I can't find a window open!"

#### Explanation:
ClipStick is designed as a **lightweight, distraction-free menu bar utility** (like Spotlight or Raycast). It runs quietly in your background without keeping a persistent window open on your screen.

#### How to access and use it:
1. **Global Shortcut**: Press **`Option + Space`** (`⌥ Space`) anywhere on your Mac to toggle the floating clipboard HUD.
2. **Menu Bar Icon**: Look at the top-right menu bar near your Wi-Fi, Clock, and Battery icons for the **ClipStick clipboard icon**. Click it to toggle OCR, pause capturing, or view history.

---

### Scenario 3: "No developer tools found" / Xcode Compilation Error

<p align="center">
  <img src="assets/terminal-xcode-error.jpg" alt="No developer tools error in Terminal" width="600" style="border-radius: 8px; box-shadow: 0 4px 12px rgba(0,0,0,0.15);">
</p>

#### Error text in Terminal:
```
SwiftPM unavailable — compiling with swiftc
xcode-select: note: No developer tools were found, requesting install.
No usable macOS SDK found
```

#### Why this happens:
This happens when someone runs the build-from-source script on a Mac that doesn't have Apple's Command Line Developer Tools or Xcode installed.

#### Solution:
**You do not need to install Xcode or any developer tools!**
We provide a universal pre-compiled binary that runs directly on any Mac:
1. Download the pre-compiled Mac installer directly:  
   👉 **[Download ClipStick.dmg (Universal Binary)](https://raw.githubusercontent.com/ankitkr0408/ClipStick/main/downloads/ClipStick.dmg)**
2. Open **`ClipStick.dmg`** and drag **`ClipStick.app`** onto the **`Applications`** folder shortcut inside.
3. Open it using **Right-Click → Open** on first launch. That's it!

---

### Scenario 4: "Couldn't start recording" / Screen Recording Permission Keeps Failing (Even When ON)

#### Why this happens:
1. **Quit & Reopen required:** macOS does not apply Screen Recording permission to an already-running app until it is quit and reopened.
2. **Stale TCC permission cache (after updating or rebuilding from source):** Open-source Mac apps without a paid Apple Developer certificate use ad-hoc code signing. Every new build has a different internal signature (`CDHash`), so macOS may keep showing ClipStick toggled **ON** in Settings while silently blocking capture for the new binary.
3. **macOS Sequoia (15+) confirmation prompt:** Newer macOS versions also show a system prompt (*"Screen Recording..."* with *Open System Settings* / *Deny*). If *Deny* was clicked or the prompt appeared behind another window, capture is blocked.

#### Solution (Settings — No Terminal):
1. Open **System Settings → Privacy & Security → Screen & System Audio Recording**.
2. If **ClipStick** is already in the list (even if toggled ON), select it and click the **`−` (minus)** button at the bottom to remove the old entry (do the same in *System Audio Recording Only* if listed).
3. Quit ClipStick completely (`Cmd + Q` or **Menu Bar → Quit ClipStick**), reopen ClipStick from `/Applications`, and re-enable the toggle when prompted.

#### Terminal Solution (Fastest for Developers):
Reset macOS's Screen Recording entry for ClipStick cleanly, then relaunch:
```bash
tccutil reset ScreenCapture dev.clipstick.app
```
> **Note for Developers rebuilding locally:** Set a consistent signing identity when running `./scripts/build.sh` if you have one (`CODESIGN_IDENTITY="Apple Development: Your Name" ./scripts/build.sh`), and always run ClipStick from `/Applications/ClipStick.app` rather than `build/ClipStick.app`.

---

### Scenario 5: Screenshots are not auto-importing

#### How to check:
1. Click the ClipStick icon in your top menu bar.
2. Ensure **"Import Screenshots from Folder"** has a checkmark (`✓`).
3. If macOS displays a permission pop-up asking for access to your *Desktop* or *Documents* folder, click **Allow**.

> ClipStick checks the default macOS screenshot location (`~/Desktop` or custom save folder) and automatically captures newly saved screenshots in real time.

---

### Scenario 6: Apple Silicon (M1/M2/M3/M4) vs Intel Macs

#### Native Universal Binary:
ClipStick is compiled as a **Universal Mach-O 64-bit Binary** supporting both:
- **`arm64`**: Apple Silicon (M1, M2, M3, M4, Pro, Max, Ultra)
- **`x86_64`**: Intel-based Macs

It runs at native speed on both architectures with zero emulation required.

---

### Scenario 7: Launch Automatically on Mac Startup

1. Click the ClipStick icon in your top menu bar.
2. Click **"Launch at Login"** so a checkmark (`✓`) appears.
3. ClipStick will now quietly start in the background every time you turn on or restart your Mac.

---

### Scenario 8: How to Clear Data or Completely Uninstall

#### Clear History & Data:
- Click the ClipStick menu bar icon → **Clear History…**
- Or click **Open Data Folder** to view local files (`~/Library/Application Support/ClipStick/`).

#### Uninstall:
1. Quit ClipStick: Click the menu bar icon → **Quit ClipStick** (`Cmd + Q`).
2. Drag `ClipStick.app` from your `/Applications` folder to the **Trash**.
3. *(Optional)* Delete user data folder:
   ```bash
   rm -rf ~/Library/Application\ Support/ClipStick
   ```

---

## Need More Help?

If you encounter any edge cases or bugs:
- Open an issue on GitHub: **[github.com/ankitkr0408/ClipStick/issues](https://github.com/ankitkr0408/ClipStick/issues)**
- Contributions, feedback, and pull requests are warmly welcomed!
