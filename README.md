<p align="center"><img src="assets/galamoto.jpeg" width="132" alt="GalaMoto motorcycle and winding road logo"></p>

# GalaMoto

**An offline-first Android travel companion for motorcycle riders in the Philippines.** Plan stops, check fuel range, follow your GPS position and keep a private photo journal. Current coverage focuses on Trece Martires, Cavite and Metro Manila.

[Build guide](DEVELOPMENT.md) | [Change history](CHANGELOG.md) | [Roadmap](#roadmap) | [Report an issue](https://github.com/RansNotDev/GalaMoto/issues)

> **1.0.1 personal build** | Live turn instructions and rerouting are disabled. The bundled street maps lack verified road and turn permissions. The navigation demo uses fictional streets. Never follow it on the road.

## New in 1.0.1

- **Home map** - Double-tap a spot to zoom in. Pinch to change scale while keeping the same location under your fingers.
- **Ride camera** - The view widens gradually as speed rises from 40 to 80 km/h and narrows as you slow down. This removes the sudden zoom change when crossing 60 km/h.

### Performance on the realme C75x

We repeated one map pan and two dashboard scrolls on each Android build.

| Measurement | 1.0.0 | 1.0.1 |
| --- | ---: | ---: |
| Frame intervals sampled | 331 | 348 |
| Median interval for each gesture | 8.32 ms | 8.32 ms |
| Intervals over 33.4 ms | 0 | 0 |
| Cold launch (one run) | 1.87 s | 2.38 s |

Rendering stayed comparable in these short checks. The single cold launch was slower on 1.0.1. Repeated launches and on-road testing are still needed to assess startup and ride performance.

## What works today

| Area | Features |
| --- | --- |
| Dashboard | Pan and zoom the map, recenter on a recent GPS fix and check the active bike and fuel level. |
| Destination and stops | Search offline by street, fuel station or coordinates, long-press to drop a pin, reorder stops and save itineraries. Online place search is optional. |
| Ride view | Select a destination and obtain a fresh GPS fix to start. Track speed, elapsed time and distance in the foreground. Weak or stale GPS pauses distance updates. |
| Offline maps | Metro Manila and central Trece are bundled. Select nearby Cavite sections for direct phone download. Larger Bulacan and CALABARZON packs require separate files. |
| Garage | Add multiple motorcycles by brand and model. Look up specifications and keep separate fuel and ride records. Unknown specifications stay blank. |
| Fuel | Set remaining fuel and reserve, record refuels and learn efficiency between full fills. Range is an estimate. Nearby stations use straight-line distance and may be unreachable by road. |
| Memories and backups | Save private photos with notes, time and location. Export selected data or a full backup with optional password protection. |

### Try it while parked

1. Open the garage and add a motorcycle. Set a known fuel level and reserve.
2. Open **Offline maps** and choose a Cavite section if you need extra coverage.
3. Tap **Where to?**, select a destination and allow location access. Keep the app open for GPS tracking.
4. For a simulation, choose **Plan > Test offline navigation**. The demo does not use your actual location.

## Privacy and data use

The personal build runs without a cloud account or paid API key. Garage records and photos live in app storage. Google sign-in is pending. The device lock is optional. Keep backups private, especially unencrypted exports.

Typing searches local data. Confirming online place search sends the query and a fixed Trece ranking hint to Photon. Optional Wikipedia lookup sends bike brand and model. Direct map downloads request area tiles from OpenFreeMap. These providers can see the network address. Mobile data charges may apply. Public endpoints have no guaranteed availability.

## Tech stack

| Layer | Implementation |
| --- | --- |
| Mobile | Flutter, Dart, Android, Kotlin and Gradle |
| Maps | Flutter custom painting, MapLibre GL, vector tiles, compressed geographic cells and background decoding |
| Location and device | Geolocator, flutter_tts, wakelock_plus, image_picker and local_auth |
| Local storage | JSON, private photo files, path_provider, archive and file_picker |
| Backup encryption | PBKDF2 and AES-GCM via cryptography |
| Data preparation | Python, SQLite and Geofabrik extracts |
| Quality checks | Flutter tests and Dart static analysis |

## Build from source

Use Flutter 3.50.4 with Dart 3.14.4, Android SDK 36, NDK 28.2.13676358 and an Android device. From PowerShell with Git and Flutter on PATH, run each line separately.

```powershell
git clone https://github.com/RansNotDev/GalaMoto.git
cd GalaMoto
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=PERSONAL=true
```

The personal variant uses a local garage, the legacy Android application ID ending in `.test` and a local debug signing certificate. Updating an existing installation requires its original signing key. Back up first. Uninstalling deletes private app data. See [development notes](DEVELOPMENT.md) for the optimized ARM64 build, regional map generation and optional integration checks.

## Roadmap

These are planned improvements without release dates.

- **Performance** - Repeat cold starts and measure sustained map performance during longer rides on midrange Android hardware. Validate slow-speed distance recording and interrupted backup recovery.
- **Verified navigation** - Review a Trece corridor, validate directed road segments and turns, then field-check voice guidance and rerouting. Keep unknown routes blocked. Require verified model eligibility for expressway access and exclude sub-400 cc motorcycles.
- **Coverage** - Extend direct downloads, show map freshness and warn about missing sections before departure.
- **Fuel planning** - Compare route alternatives, detours and estimated consumption. Warn before the last reachable fuel stop.
- **Accounts and distribution** - Configure Google sign-in, verify account separation and prepare independent production signing.
- **Later** - Expand language support and add motorcycle maintenance tracking.

## Feedback

[Open an issue](https://github.com/RansNotDev/GalaMoto/issues/new) with the app version, Android version, device model, steps, expected behavior and what happened. For lag, specify whether it occurred during map loading, panning, searching or dashboard scrolling. Remove GPS coordinates, addresses, faces, credentials and personal records before posting. Never troubleshoot while riding.

## Data and attribution

Map data &copy; [OpenStreetMap contributors](https://www.openstreetmap.org/copyright). Derived street databases are provided under [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Sources include [Geofabrik](https://download.geofabrik.de/asia/philippines.html), [OpenFreeMap](https://openfreemap.org/) and [OpenMapTiles](https://openmaptiles.org/). See [data preparation and service notes](DEVELOPMENT.md) for attribution, limits and reproduction steps.

The source is public for inspection. No separate reuse license has been granted for the app code or branding.
