# Installing FrameMind on a Mac and iPhone

## 1. Check your Mac and iPhone first

- **iPhone:** needs **iOS 18.0 or newer**.
- **Mac:** needs **Xcode 16 or newer**, which requires a recent macOS.
  - Xcode 16.0 requires at least **macOS Sonoma 14.5**.
  - Newer Xcode releases (16.4, Xcode 26, Xcode 27) require newer macOS releases.
  - Open **Apple menu → About This Mac** and note the model, chip, and macOS version. Install the newest macOS your Mac supports via **System Settings → General → Software Update**.
- **Older Touch Bar MacBook Pro note:** 2016/2017 Intel models stop at macOS Ventura officially and cannot install Xcode 16 through normal means. If yours is one of those, you have two options:
  1. Use OpenCore Legacy Patcher to install a newer macOS, or
  2. Build on a cloud Mac (the included GitHub Actions workflow) and install via TestFlight or a signed IPA.

Check what Xcode your macOS supports in the App Store, or run after installing Xcode:

```bash
xcodebuild -version
sw_vers
```

---

## 2. Get the project onto the Mac

Pick whichever is easiest:

### Option A — USB drive
1. Copy `FrameMind-iOS.zip` (from `F:\Projects\FrameMind-iOS.zip` on the Windows PC) to a USB drive.
2. Plug it into the Mac and unzip into your home folder, e.g. `~/Projects/FrameMind-iOS`.
3. Do **not** double-click files inside the zip; move the whole unzipped `FrameMind-iOS` folder.

### Option B — Cloud drive
Upload `FrameMind-iOS.zip` to iCloud Drive / Google Drive / OneDrive on Windows, download it on the Mac, and unzip it into `~/Projects`.

### Option C — GitHub
On the Windows PC, from `F:\Projects\FrameMind-iOS`:

```powershell
git init
git add .
git commit -m "Initial FrameMind project"
# create an empty repository on GitHub, then:
git remote add origin https://github.com/<you>/FrameMind-iOS.git
git branch -M main
git push -u origin main
```

On the Mac:

```bash
mkdir -p ~/Projects
cd ~/Projects
git clone https://github.com/<you>/FrameMind-iOS.git
```

> `FrameMind.xcodeproj` is not in the zip/repo on purpose. It is generated from `project.yml` by XcodeGen.

---

## 3. Install the tools on the Mac

### Xcode
1. Open the **App Store** and install **Xcode** (16 or newer).
2. Launch Xcode once and accept the license / install additional components when prompted.
3. Make sure an iOS platform/SDK is installed:
   - **Xcode → Settings → Platforms** (or **Components** in older Xcode), install the current iOS Simulator/platform if listed.

### Homebrew and XcodeGen
If Homebrew is not installed:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

Then install XcodeGen:

```bash
brew install xcodegen
```

If `brew` is not found on an Apple Silicon Mac, run:

```bash
eval "$(/opt/homebrew/bin/brew shellenv)"
```

(Add that line to `~/.zprofile` so it is available in new terminal windows.)

### Generate the Xcode project

```bash
cd ~/Projects/FrameMind-iOS
xcodegen generate
open FrameMind.xcodeproj
```

---

## 4. Set up signing

1. In Xcode, open **Xcode → Settings → Accounts**, click **+**, and sign in with your Apple ID.
   - A **free Apple ID** works for testing on your own iPhone. The app expires after **7 days** and must be re-run from Xcode to re-sign.
   - A paid **Apple Developer Program** membership gives longer-lived development signing and enables TestFlight.
2. In the project navigator, select the **FrameMind** project → **FrameMind** target → **Signing & Capabilities**.
3. Tick **Automatically manage signing** and choose your **Team** (for example, “Your Name (Personal Team)”).
4. Make the bundle identifier unique to you. The default is `com.framemind.app`, which may collide with someone else’s registered ID.
   - Easiest: edit `project.yml`, change `PRODUCT_BUNDLE_IDENTIFIER: com.framemind.app` to something like `com.yourname.framemind`, then run `xcodegen generate` again.
   - Or change **Bundle Identifier** directly in Xcode’s Signing & Capabilities screen. Note that regenerating the project resets Xcode-only changes.
5. If you regenerate the project, re-select your team if needed. You can also put your Team ID in `project.yml`:

```yaml
DEVELOPMENT_TEAM: "YOURTEAMID"
```

---

## 5. Connect and prepare the iPhone

1. Connect the iPhone to the Mac with a USB cable. Use a data-capable cable; some cheap cables are charge-only.
2. On the iPhone, tap **Trust This Computer** and enter the passcode.
3. On the iPhone, enable **Developer Mode**:
   - **Settings → Privacy & Security → Developer Mode → On**
   - Restart the iPhone and confirm when prompted.
   - If “Developer Mode” does not appear yet, keep the iPhone connected, open Xcode, and try selecting it as the run destination once; then check Settings again.
4. Keep the iPhone unlocked while installing.

---

## 6. Build and run on the iPhone

1. In Xcode’s toolbar, open the run destination menu (next to the **FrameMind** scheme) and select your connected **iPhone**.
2. Press **⌘R** (Run).
3. The first build takes a few minutes. If Xcode asks for your Mac password or for permission to access a connected device, allow it.
4. When the app launches:
   - Tap **Enable Camera** and allow camera access.
   - Motion access lets the horizon line work.
   - Take a photo; allow Photos access when prompted so it can save to the **FrameMind** album.
5. If the iPhone shows *“Untrusted Developer”* when opening the app:
   - **Settings → General → VPN & Device Management → Developer App → [your Apple ID] → Trust**.

---

## 7. Quick troubleshooting

| Symptom | Fix |
|---|---|
| `xcodegen: command not found` | Run `eval "$(/opt/homebrew/bin/brew shellenv)"`, then `brew install xcodegen`. |
| Xcode says the project requires a newer macOS | Update macOS as far as your Mac supports, or use the cloud CI route. |
| Xcode cannot find an iOS SDK/platform | **Xcode → Settings → Platforms** / **Components**, install the iOS platform. |
| Signing error: bundle ID already in use | Change `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` to a unique reverse-DNS ID and rerun `xcodegen generate`. |
| “Developer Mode disabled” on iPhone | Enable it in **Settings → Privacy & Security → Developer Mode**, restart, and reconnect. |
| App opens but says no camera is available | You are running on the Simulator. Choose the physical iPhone as the run destination. |
| App stops opening after about a week | Free Apple ID provisioning expired. Reconnect to the Mac and press ⌘R again, or use a paid developer account. |
| Camera preview shows but overlays are unavailable | Give the app a moment to analyze the first frames. If running on a physical iPhone with iOS 18+, overlays should appear once a subject/scene is detected. |

---

## 8. Running the tests on the Mac

```bash
cd ~/Projects/FrameMind-iOS
xcodegen generate
xcodebuild -project FrameMind.xcodeproj -scheme FrameMind \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  CODE_SIGNING_ALLOWED=NO test
```

Use any installed iPhone Simulator name if `iPhone 16 Pro` is not available (`xcrun simctl list devices available`).

---

## 9. Going further: TestFlight / cloud builds

If you have a paid Apple Developer account, you can avoid needing the Mac for every install:

1. Create an App Store Connect app record for your bundle ID.
2. Add your distribution certificate and provisioning profile (or App Store Connect API key) as GitHub Actions secrets.
3. Extend `.github/workflows/ios-build.yml` to archive and export an IPA after tests pass.
4. Upload the IPA to TestFlight and install through the TestFlight app on your iPhone.

For a free Apple ID, local Xcode builds are the simplest path.
