# LinkUp — plan it. split it. dump it.

A Gen Z app for friend groups, built step by step to learn networking, servers, cloud and DevOps.

**What it does:**
1. **Accounts & profiles** – sign up / log in, profiles, follow, posts, likes, comments, search, download my data, delete account
2. **Squads** – friend groups, invite codes, QR codes and links, colours, admins, mute, leave
3. **Plans & polls** – polls with deadlines, RSVP, who's-bringing-what, nudge, calendar, reminders, weekly repeats
4. **Money** – equal / exact / % / shares, balances, "simplify debts", UPI, Excel report
5. **Photo dump** – shared album per plan, self-playing videos, recap reel, save offline
6. **Chat** – live chat, photos, replies, reactions that float up the screen, pins, @mentions, typing, seen-by
7. **Notifications** – inbox, live banners, choose what you get, Sunday summary
8. **Fun** – week streaks, badges, leaderboard, "who's most likely to…", Squad Wrapped, On this day
9. **Explore** – cafés, food, movies, parks near any area (OpenStreetMap), plan there in one tap, deals
10. **Safety** – block, report, two-step login, live location only during a plan, privacy policy and terms
11. **Owner tools** – `/admin`: reports, suspend, usage, feature switches, deals, feedback, errors; LinkUp+ through Razorpay
12. **Everywhere** – Android, web/iPhone, dark mode, 5 accent colours, English and Hindi, works offline with saved copies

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
│   └── tests/               54 automated tests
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
pytest -v                           # should say: 54 passed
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

## Owner tools and settings

**Make yourself admin** (after signing up in the app), then open `/admin`:
```powershell
python -m app.make_admin yourusername                                  # on your PC, inside backend
sudo docker compose exec api python -m app.make_admin yourusername     # on AWS, inside /opt/linkup
```

**Settings** go in environment variables (on AWS: `/opt/linkup/linkup.env`), never in Git:

| Name | What for |
|---|---|
| `SECRET_KEY` | Signs logins. The Docker image refuses to start without a strong one |
| `CONTACT_EMAIL` | Shown on the privacy page |
| `RAZORPAY_KEY_ID`, `RAZORPAY_KEY_SECRET`, `RAZORPAY_WEBHOOK_SECRET` | Switch on LinkUp+ payments. Empty = every Plus extra is free |
| `PLUS_PRICE_PAISE` | Price for 30 days, 4900 = ₹49 |

## How accounts are protected

- Passwords are hashed (PBKDF2, 200,000 rounds). Common ones are refused. 5 wrong tries lock an account for 15 minutes.
- Two-step login with an authenticator app. Codes work once; recovery codes are stored as hashes.
- Changing the password, or "Log out on other devices", ends every other login at once.
- The login is kept in the phone's encrypted storage and is never put in a web address, so it can't end up in logs.
- Uploads are checked by content, not by name. Photos are re-made on the server and video metadata is blanked, so GPS and phone details are removed.
- A test goes through every address of the API and fails if any answers without a login.
- **Still to do:** HTTPS. Until the server has a domain and a certificate, use it only for testing with made-up passwords.

## How smoothness works (`lib/motion/`)

- The Android app asks for the screen's fastest mode (90/120/144 Hz). `Motion` then reads the real rate and
  follows it if it changes, e.g. in battery saver.
- It picks a tier: **ultra** (120 Hz), **high** (90 Hz), **normal** (60 Hz) or **low**. Low (no blur, confetti or
  parallax) is used only if more than 1 in 4 frames are late for three rounds of 240 frames in a row.
- The app also looks at memory, battery saver, heat and Data Saver (`core/device.dart`,
  `android_src/MainActivity.kt`). Phones with little memory skip blur and keep fewer photos open; battery saver or
  heat rests the effects; Data Saver stops videos playing by themselves. None of this leaves the phone.
- `test/phones_test.dart` opens 17 screens at 7 sizes (small phone to tablet), in 2 languages and 2 text sizes, and
  fails if anything runs over the edge.
- Videos keep the quality and frame rate they were filmed in. The server moves the file's index to the front so they
  start at once. The app plays one feed video at a time, unloads it off screen, and draws it on its own layer.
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
| App sections 1–12 | ✅ built |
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
