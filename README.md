# LinkUp — plan it. split it. dump it.

A Gen Z app for friend groups, built step by step to learn networking, servers, cloud and DevOps.

**Features 1–7 (this version):**
1. **Accounts & profiles** – sign up / log in, Instagram-style profiles, follow, posts, likes, comments, search, edit profile, download my data, delete account
2. **Squads** – friend groups, 6-letter invite codes, admins, mute, leave
3. **Plans & polls** – polls with deadlines + automatic winner, RSVP, who's-bringing-what, nudge, add to calendar, reminders
4. **Money** – split equal / exact / % / shares, balances, "simplify debts", pay with UPI, mark paid
5. **Photo dump** – shared album per plan, videos, full-screen viewer, recap reel, save offline
6. **Chat** – live squad chat, photos, replies, reactions, pins, @mentions, typing dots, seen-by
7. **Notifications** – inbox, live in-app banners, unread counts, reminders

```
linkup/
├── backend/                 Python FastAPI server
│   ├── app/
│   │   ├── main.py            entry point
│   │   ├── config.py          settings from environment variables
│   │   ├── models.py          every database table
│   │   ├── security.py        password hashing + login tokens (JWT)
│   │   ├── storage.py         saving photos/videos + thumbnails
│   │   ├── realtime.py        WebSocket hub (live chat & notifications)
│   │   └── routers/           auth, users, posts, squads, plans, money, dump, chat, notifications
│   └── tests/               15 automated tests covering features 1–7
└── mobile/                  Flutter app (Android, iPhone, web, Windows, Mac)
    ├── lib/
    │   ├── core/              api, session, live socket, offline, theme, formatting
    │   ├── motion/            the animation system (adapts to 30/60/90/120 fps)
    │   ├── widgets/           shared pieces: nav bar, post card, avatars, buttons
    │   └── screens/           every screen
    └── test/                Flutter tests
```

---

## 1. Run the backend

In a terminal inside `backend`:

```powershell
python -m venv .venv
.venv\Scripts\Activate.ps1          # Mac/Linux: source .venv/bin/activate
pip install -r requirements.txt
pytest -v                           # should say: 15 passed
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```

Open **http://localhost:8000/docs** — every endpoint, clickable.

## 2. Run the app

In a second terminal inside `mobile`:

```powershell
flutter create . --project-name linkup --platforms android,ios,web,windows,macos
flutter pub get
flutter analyze          # checks the code — tell me about any red "error" lines
flutter test
flutter run -d chrome    # or: -d windows, or start an Android emulator and just: flutter run
```

`flutter create .` adds the platform folders and keeps our code and tests.

### One-time platform settings (after `flutter create`)

**Android** – `android/app/src/main/AndroidManifest.xml`, inside `<application ...>` add:
```xml
android:usesCleartextTraffic="true"
```
(lets the app talk to `http://` on your PC while developing; we switch to HTTPS on AWS).

**iPhone** – `ios/Runner/Info.plist`, inside `<dict>` add:
```xml
<key>NSPhotoLibraryUsageDescription</key><string>Pick photos to share with your squad</string>
<key>CADisableMinimumFrameDurationOnPhone</key><true/>
```
(the second line unlocks 120 Hz on ProMotion iPhones).

**Mac** – in both `macos/Runner/DebugProfile.entitlements` and `Release.entitlements` add:
```xml
<key>com.apple.security.network.client</key><true/>
<key>com.apple.security.files.user-selected.read-only</key><true/>
```

**Real phone on Wi-Fi:** find your PC's IP (`ipconfig`) and run
`flutter run --dart-define=API_URL=http://192.168.x.x:8000`. If it can't connect, allow Python through Windows Firewall.

## 3. Try it with two people

Run the app twice (e.g. Chrome + Edge, or phone + PC) with two accounts:
make a squad → copy the code → join from the other → chat, make a plan, vote, split a bill, add photos.
You'll see messages, votes and notifications appear live on both.

---

## How smoothness works (`lib/motion/`)

- At startup `Motion.init()` reads the screen's refresh rate and, on Android, asks for the fastest mode.
- It picks a tier: **ultra** (120 Hz), **high** (90 Hz), **normal** (60 Hz) or **low**.
- It also watches real frame times. If more than 1 in 4 frames are late, it quietly drops to **low**:
  no blur/confetti/parallax, shorter fades.
- The phone's "remove animations" accessibility setting turns motion off, and
  Edit profile → *Reduce effects* lets anyone switch to the light version.

Each section has its own motion: stories pop in, feed cards rise with a stagger, photos fan out,
double-tap hearts burst, poll bars spring, RSVP fires confetti, chat bubbles grow from the
sender's side, typing dots bounce, the photo dump drops photos into a masonry grid, the balance
card flips in and counts up, the profile cover has parallax, the nav pill stretches, + spins into ×.

---

## Roadmap
| Step | Status |
|---|---|
| Features 1–7 (this) | ✅ built |
| GitHub from scratch | next |
| 7. Production network: VPC, load balancer, auto-scaling | |
| 8. Terraform | |
| 9. Serverless: S3 → Lambda thumbnails, Glacier lifecycle | |
| 10. Security: IAM, KMS, GuardDuty | |
| 11. Monitoring: CloudWatch, CloudTrail, alerts, phone push (Firebase) | |
| 12. Office lab: Packet Tracer, Windows Server, SNMP | |
| Then: git push / pull / branches with this project | |

## Deploy to AWS

See [infra/aws/README.md](infra/aws/README.md): Terraform creates the AWS setup, and GitHub Actions deploys every push to `main` (Docker images to ECR, deploy over SSM).
