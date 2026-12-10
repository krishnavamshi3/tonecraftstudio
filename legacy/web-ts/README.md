# ToneCraft

Automated YouTube nursery rhyme AI video studio with private invite-only Google login, Firebase Firestore project & character storage (Global Vault + per-project casts), per-project credit budget limits, interactive audio-synced waveform timeline, and FFmpeg 16:9 & 9:16 Shorts rendering.

---

## 1. Download Full Project Code

From **Google AI Studio Build**:
1. Click the **Export / Download** button (or **GitHub** icon) in the top-right toolbar of the AI Studio editor.
2. Choose **Download ZIP** to save the complete source code to your local machine, or **Push to GitHub** to create a private repository directly.
3. All project files—including `server.ts`, `src/`, `firestore.rules`, `firebase-applet-config.json`, `apphosting.yaml`, and this `README.md`—are included.

---

## 2. Run Locally

### Prerequisites
1. **Node.js 20+** (`node -v`)
2. **FFmpeg & FFprobe** installed and on your system `PATH`:
   - **macOS (Homebrew):** `brew install ffmpeg`
   - **Windows (Winget):** `winget install Gyan.FFmpeg`
   - **Ubuntu / Debian:** `sudo apt update && sudo apt install ffmpeg`
3. **Gemini API Key** from [Google AI Studio](https://aistudio.google.com/apikey) (only needed when running live AI audio analysis, character generation, or video generation).

### Setup & Launch
1. Install dependencies:
   ```bash
   npm install
   ```
2. Create your local `.env` file:
   ```bash
   cp .env.example .env
   ```
   Add your key inside `.env`:
   ```env
   GEMINI_API_KEY="your-real-api-key"
   PORT=3000
   APP_URL="http://localhost:3000"
   ```
3. Start the development server:
   ```bash
   npm run dev
   ```
4. Open [http://localhost:3000](http://localhost:3000) and sign in with your Admin Google account (`vamshidude77@gmail.com`).

### Local Production Preview
```bash
npm run build
NODE_ENV=production npm start
```

---

## 3. Host Privately in Firebase Console ("Host a web app")

Your Firebase project is already on the **Blaze plan**, which unlocks **Firebase App Hosting**—Firebase's built-in full-stack hosting for Node.js/Express apps backed by Cloud Run.

### Step-by-Step Deployment
1. **Push ToneCraft to a Private GitHub Repository**:
   ```bash
   git init
   git add .
   git commit -m "Initial commit: ToneCraft"
   git branch -M main
   git remote add origin https://github.com/<your-username>/tonecraft.git
   git push -u origin main
   ```
   *(Your `.gitignore` already excludes `.env`, `node_modules/`, `dist/`, and runtime files in `studio-data/`.)*

2. **Open Firebase Console → Host a web app (App Hosting)**:
   - In **Firebase Console** (`Default Gemini Project`), click **Host a web app** (or navigate to **Build → App Hosting**).
   - Click **Get started**, connect your GitHub account, and select your private `tonecraft` repository and `main` branch.
   - Firebase App Hosting automatically detects `apphosting.yaml` and runs `npm run build` followed by `npm start`.

3. **Store Your `GEMINI_API_KEY` Securely in Firebase Secret Manager**:
   - Install Firebase CLI if needed (`npm install -g firebase-tools`) and sign in (`firebase login`).
   - Run:
     ```bash
     firebase apphosting:secrets:set GEMINI_API_KEY
     ```
   - Grant your App Hosting backend access when prompted. Never commit your API key to GitHub.

4. **Authorize Your Hosted Domain for Google Login**:
   - After App Hosting finishes deploying, copy your live URL (e.g., `https://tonecraft--<project-id>.us-central1.hosted.app`).
   - Go to **Firebase Console → Authentication → Settings → Authorized domains → Add domain** and add that hostname.

5. **FFmpeg Support Note**:
   - Local machines use your installed `ffmpeg` binary. On Cloud Run / App Hosting, if `ffmpeg` is not preinstalled in the default Node buildpack image, either install `ffmpeg-static` or deploy via Cloud Run with a lightweight Debian + `ffmpeg` `Dockerfile`.

---

## 4. Private Invite-Only Google Login & Admin Permissions

Because AI video generation incurs real API costs, **ToneCraft** is locked down at **two layers**:
1. **App Login Gate (`AuthGateView`)**: Immediately verifies the signed-in Google account against the Admin identity and `/allowedUsers/{email}` in Firestore. Any unapproved Google account is blocked from entering the studio.
2. **Firestore Security Rules (`firestore.rules`)**: Every database read/write checks `isApprovedUser()`, so unauthorized users cannot query or modify projects, scenes, characters, or credit logs even if they call Firestore directly.

### Managing Approved Accounts
- Sign in as the permanent Studio Admin (`vamshidude77@gmail.com`).
- Open **Admin Access** in the left sidebar.
- Add any trusted collaborator's **Google email address** (`creator` or `viewer` role), copy your private share link, and **Pause** or **Revoke** their access anytime.
- **Security Tip**: Before sharing your hosted URL, always review `firestore.rules` and deploy any edits with `firebase deploy --only firestore:rules`.
