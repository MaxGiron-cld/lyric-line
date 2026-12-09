# Lyric Line: setup

An iPhone app that shows synced lyrics for whatever's playing on Spotify:
- in the app,
- as a **Live Activity** on the CarPlay dashboard and Lock Screen (iOS 26+),
- as a **widget** (Home Screen, and CarPlay's widget screen on iOS 26+).

Lyrics come from LRCLIB (lrclib.net), a free community library, so some songs won't have any.

Please don't read lyrics while you're driving.

---

## 1. Build the app on GitHub (no Mac needed)

1. Make a free account at github.com if you don't have one.
2. Create a new repository (the **+** at top right → *New repository*). Call it `lyric-line`.
   Private is fine. Don't add a README.
3. On the empty repo's page, click **uploading an existing file**.
4. Open this `lyric-line-ios` folder on your PC, select **everything inside it**
   (`.github`, `LyricLine`, `LyricWidget`, `Shared`, `project.yml`, `SETUP.md`)
   and drag it all onto the upload page. Click **Commit changes**.
5. Check that the repo now shows a `.github` folder. If it doesn't, the upload skipped it:
   click **Add file → Create new file**, type `.github/workflows/build.yml` as the name,
   paste in the contents of that file from this folder, and commit.
6. Open the **Actions** tab. A "Build iPhone app" run should start (if not, pick it on the left
   and press **Run workflow**). It takes about 5–10 minutes.
7. When it has a green tick, open the run and download **LyricLine-ipa** at the bottom.
   Unzip it to get `LyricLine.ipa`.

If the run fails, open it, copy the red error text, and paste it to Claude.

GitHub's free plan includes enough Mac build time for a couple of dozen builds a month on a private repo,
and unlimited on a public one.

## 2. Install it on your iPhone from Windows

1. Install **Sideloadly** from sideloadly.io. It asks you to install iTunes and iCloud;
   use the versions from Apple's website, not the Microsoft Store.
2. Plug your iPhone into the PC with a cable and tap **Trust** on the phone.
3. In Sideloadly, drag in `LyricLine.ipa`, type your Apple ID, and click **Start**.
   You'll type your Apple ID password and any code into Sideloadly yourself.
4. On the iPhone:
   - **Settings → Privacy & Security → Developer Mode** → turn it on (the phone restarts).
   - **Settings → General → VPN & Device Management** → tap your Apple ID → **Trust**.

With a **free** Apple ID the app stops opening after 7 days; plug in and press Start in Sideloadly
again to renew it. A paid Apple developer account ($99/year) makes it last a year.

## 3. Connect Spotify

1. Go to developer.spotify.com/dashboard and log in with your Spotify account.
2. **Create app**. Any name and description. Under "Which API/SDKs", tick **Web API**.
3. Redirect URI: `lyricline://callback` (exactly that). Save.
4. Open the app's **Settings** and copy the **Client ID**.
5. Open Lyric Line on your iPhone, paste the Client ID, tap **Connect Spotify**, and log in.

If the app later says "Spotify said no (403)", go to your app in the Spotify dashboard →
**User Management** and add the email of your Spotify account.

## 4. Use it in the car

- Open Lyric Line once before you drive. iOS only lets an app start a Live Activity while it's open.
- Play music in Spotify like normal. The lyrics follow along on:
  - **CarPlay dashboard** (Live Activity, iOS 26+)
  - **CarPlay widgets screen** (iOS 26+): add the "Lyrics" widget. On the iPhone, look under
    Settings → General → CarPlay → your car for widget options.
  - **Lock Screen / Dynamic Island**
- Gear menu in the app:
  - **Show on CarPlay & Lock Screen**: the Live Activity on/off.
  - **Keep running in background**: keeps the app alive (by playing silence mixed under Spotify)
    so it notices song changes while the phone is locked. Without it, the lyrics only stay in step
    while the app is open.
- If lyrics are early or late, use **−** / **+** at the bottom. Tap the "Sync" label to reset.

## Known limits

- **Live Activities are the most reliable** CarPlay view, because the app updates them every line.
- **The widget** steps through a song on its own, but iOS decides exactly when to redraw widgets,
  so it can lag a second or two. It also needs the App Group to survive Sideloadly's re-signing;
  if the widget always says "Play something on Spotify", that didn't work. The Live Activity doesn't need it.
- Live Activities end on their own after about 8 hours. Open the app to start a new one.
- Spotify's play position comes in every few seconds, so after a skip or seek the lyrics can take
  a couple of seconds to catch up.
