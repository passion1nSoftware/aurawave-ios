# How to Build & Install the Native AuraWave App on Your iPhone X (From Windows)

Because Apple requires macOS/Xcode to compile native `.ipa` iPhone apps, this project includes a **free cloud build workflow** via GitHub Actions so you never need to own a Mac.

---

## Step 1: Upload Project to GitHub (Free)
1. Create a free account at **https://github.com** and click **New repository** (name it `aurawave-ios`, keep it Public or Private).
2. On the new repository page, click **"uploading an existing file"**.
3. Drag and drop the **`ios`** folder and the **`.github`** folder from your workspace into GitHub, then click **Commit changes**.
   - *(Tip: Make sure `.github/workflows/build-ios.yml` is included—on Windows, hidden folders starting with `.` are visible if you turn on "Hidden items" in File Explorer → View → Show → Hidden items.)*

## Step 2: Build `AuraWave.ipa` in the Cloud (Free)
1. In your GitHub repository, click the **Actions** tab at the top.
2. Click **"Build iOS App (AuraWave.ipa)"** → click **Run workflow** (or wait 2–3 minutes if it already started automatically).
3. When it turns green, click into the finished run and download **`AuraWave-IPA`** (unzip it to get **`AuraWave.ipa`**).

## Step 3: Install on Your iPhone X from Windows
1. Download **Sideloadly** (free) on your Windows PC from **https://sideloadly.io** (also make sure iTunes/Apple Devices is installed so Windows detects your iPhone USB).
2. Connect your **iPhone X** to your Windows PC with a Lightning USB cable and tap **Trust** on your iPhone.
3. Open **Sideloadly**, drag **`AuraWave.ipa`** into it, enter your Apple ID email, and click **Start**.
4. Once installed on your iPhone X:
   - Go to **Settings → General → VPN & Device Management** → tap your Apple ID → **Trust**.
   - *(Note: On iOS 16+, also enable **Settings → Privacy & Security → Developer Mode** if prompted.)*
5. Open **AuraWave** on your iPhone X!
   - *(With a free Apple ID, Sideloadly refreshes the app every 7 days over Wi-Fi/USB—or permanently for 1 year with an Apple Developer account.)*
