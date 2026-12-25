# Building and checking GalaMoto

## Personal release

Build with `flutter build apk --release --target-platform android-arm64 --dart-define=PERSONAL=true`. Keep the same local signing key and install over the previous app to retain the garage and downloads. This private build uses the legacy .test application ID and debug certificate. Do not distribute it publicly.

The garage stays on this device. Google sign-in is pending. Online searches and downloads use data when enabled. Live navigation stays locked until valid, reviewed road, turn and vehicle data are available. GPS tracking alone does not verify a route.

## Windows setup

Use Flutter 3.50.4, Dart 3.14.4, Android SDK 36 and NDK 28.2.13676358. Open the cloned project folder in VS Code. Run these separately in PowerShell.

    flutter pub get
    flutter analyze
    flutter test
    flutter build apk --profile --target-platform android-arm64 --dart-define=LOCAL_TEST=true
    adb -d install -r build\app\outputs\flutter-apk\app-profile.apk

The test flag is disabled in release builds. Test data uses a local identity separate from Google accounts. Cloud project and Android OAuth registration are pending. Keep keys, credentials, service configurations, photos and exports out of Git.

## Code map

Flutter widgets serve a similar role to React components. Dashboard uses setState to schedule a redraw. FutureBuilder waits for the bundled data and the location stream supplies ride updates. Profile builds run optimized code. Debug builds support hot reload.

- lib/main.dart contains sign-in, the dashboard and the five tabs.
- lib/account.dart handles Firebase and the local device lock.
- lib/garage.dart keeps rider data in the app support directory. Each owner has a JSON state file and private photos named by memory ID. The active ID selects a motorcycle. Trips, fuel logs, plans and memories reference bikes.
- lib/backup.dart exports selected sections and photos. Password protection uses PBKDF2 and AES-GCM. Exports without a password are readable and editable. Import trusted files only. The initial codec processes photos in memory, so start with a small selection.
- lib/area.dart renders an offline street snapshot. lib/routing.dart requires reviewed directed road segments and turn decisions before guidance.
- lib/fuel.dart defines fuel remaining, reserve conversions and learning from full refuels.

## First checks

1. Open the test garage. Add Honda as the brand and Winner X as the model. Expect 149 cc, 4.5 L tank and 52.3 km/L. No initial level is assumed.
2. In Garage, choose Fuel level & reserve. Set 3 L with a 20% reserve. Expect 109 km. Reopen the garage and check persistence.
3. Search for two streets in Plan, reorder, save and reopen. Check the guidance warning.
4. While stopped, test camera access with a non-sensitive photo. Try a note and a backup with a password. Import twice and check that the memory is still present once.
5. Test disabled location and denied camera permissions. Record the app version, screen, expected and actual result without including personal locations.

## Data

The bundled streets around Rizal Park were obtained from OpenStreetMap via Overpass on 2026-12-24. © OpenStreetMap contributors, ODbL 1.0. https://www.openstreetmap.org/copyright

The street packages contain no complete turn restrictions or signed road reviews. Street search uses approximate points. The 1,334 m test checks graph connectivity only. No route has been certified. A profile build with a local garage is for UI testing. Keep the app open during foreground GPS tests.


## Brand and model lookup

Adding a bike requires only brand and model. Reference values in lib/lookup.dart come from Honda Philippines and Suzuki Philippines. The source URLs are beside the catalog entries. The app may search the public English Wikipedia Action API when a catalog entry is incomplete. Disable online motorcycle lookup under Settings to use offline records only. Requests contain the model and brand. Online results require an exact normalized title and unambiguous metric infobox values. These reference estimates do not grant expressway access.

Missing fields remain unknown. Use Check for specs in Garage to retry. A full refuel sets the remaining level only if capacity is known. Efficiency can be learned between two full refuels including all partial fills. Without a known tank, level, and efficiency, the app omits range estimates.


## 0.2.0 ride and offline tests

- Use Plan → Test offline navigation while parked. Check the distance, street name, arrow, ETA and route line. Miss turn runs a fresh search on the fictional grid. Exit demo returns to Plan without requesting location or saving a ride.
- Start ride uses foreground GPS and the local display map. Stay on the app. The marker follows a usable GPS fix. A weak or stale fix pauses distance updates. Verify north-up, the night palette, zoom, speed and End ride while stationary.
- Offline coverage extends from 120.90 to 121.24 east and 14.32 to 14.88 north, with gaps where no street data exists. The source snapshot is 2026-12-23. Fuel locations show straight-line proximity only. No hours, fuel availability, route reachability or legal road access can be inferred.
- The test package has no signed restriction manifest. Offline routing is demonstrated only on synthetic streets. Never use demonstration directions to ride.

### Preparing the Metro street package

Data © OpenStreetMap contributors, available under ODbL 1.0 via Geofabrik. The derived metro.bin is also distributed under ODbL 1.0. See https://www.openstreetmap.org/copyright and https://opendatacommons.org/licenses/odbl/1-0/.

Download the Philippines GeoPackage from https://download.geofabrik.de/asia/philippines.html and extract philippines.gpkg. In the project, run the following using Python 3 with SQLite.

    python tool/metro.py path/to/philippines.gpkg assets/metro.bin

The converter creates a length-prefixed JSON index and compressed cells of 0.01 degrees. A street name maps to one approximate point. Only the nearby cells are decompressed by the ride view. lib/trip_router.dart checks each journey across all legs. lib/ride_view.dart keeps synthetic simulation coordinates separate from GPS.

## Regional offline maps (0.2.1)

Open Plan or Settings and select Offline maps. Metro Manila is bundled. Install Bulacan and CALABARZON separately. To import, copy a .gmap into Android Downloads and choose Import file on the corresponding card. To download from Windows over authorized USB debugging, run the following in the project and leave it running while downloading.

    python tool/serve_maps.py "C:\path\to\folder-containing-gmap-files"

Press Ctrl+C to disconnect. The helper binds only to loopback and forwards port 18745 over adb. No public server or billing account is needed. File size and SHA-256 must match the catalog pinned in the installed app. Replacements require an updated app catalog. Removal preserves personal data. Maps are public geographic data shared across accounts on the device.

The regional packs are rectangular road extracts with overlapping edges. Coverage depends on OpenStreetMap. Street pins are samples, and some names repeat. Home and Plan use the downloaded maps. Without a GPS fix or destination, the labelled preview defaults to Trece Martires, Cavite. These files do not certify turn or expressway access.

Source for both .gmap files is the 23 December 2026 Philippines extract from Geofabrik. Both are derived databases under ODbL 1.0 with the same attribution and licence links as metro.bin. Rebuild using the extracted GeoPackage.

    python tool/metro.py philippines.gpkg bulacan.gmap bulacan
    python tool/metro.py philippines.gpkg calabarzon.gmap calabarzon

Set GALAMOTO_PACKS to the folder containing both .gmap files to include regional coverage and integrity tests in flutter test.

## Where to? (0.2.2)

Tap Your location to request GPS. With permission already granted, the dashboard tries automatically. A blue dot shows a recent fix and expires after one minute. Tap the crosshair to refresh. The map supports pinch zoom and panning.

Use Where to? for street names, mapped fuel stations or decimal latitude and longitude. Hold a spot to drop a pin. Search replaces the final destination. Plan > Add stop appends another stop. Tap the destination to recenter. Straight-line distance is for orientation only. The ride view shows the destination when in view and offers no directions. Typing searches locally. In 0.2.3 Search online sends the confirmed query to Photon over HTTPS, without attaching GPS, profile or trip data. The service sees the network address. For personal tests only, observe https://github.com/komoot/photon#demo-server. Online results are approximate OpenStreetMap pins. Road guidance remains blocked.

## Trece Martires and nearby sections (0.2.5)

Trece Martires center (C3) is bundled. Offline maps > Select Cavite coverage shows major roads and selectable sections roughly 9 km across. Pinch to zoom, tap the desired sections and download from the Windows USB helper. The map includes surrounding towns and is not a municipal boundary. The whole CALABARZON pack already includes these areas. Coverage is for viewing, search and ride tracking. Street proximity is approximate. No road or turn is approved by this map.

Generate the sections from the pinned CALABARZON pack using python tool/cavite.py followed by the pack folder. This also regenerates the built-in map, overview and hash catalog. The same ODbL terms and OpenStreetMap attribution apply. Run tool/serve_maps.py with that folder as before. Online search now includes the fixed Trece town center as a ranking hint, never the rider's GPS coordinates.

## Direct maps and guidance (0.2.6)

Open Offline maps > Select Cavite coverage > Internet. Tap C3 for Trece center or select adjacent sections, then Download to phone. Wi-Fi or mobile data is used only after tapping download. The server receives tile coordinates for the area. Each selection uses a single sequential connection and under 3,000 tiles and 50 MB. If interrupted, completed sections stay installed. Removing a phone layer restores the built-in or imported fallback. Whole regional imports are separate.

OpenFreeMap https://openfreemap.org/ provides vector data © OpenMapTiles https://openmaptiles.org/ and © OpenStreetMap contributors https://www.openstreetmap.org/copyright. Downloaded tiles are display data only. HTTPS authenticates the source and local checksums detect file damage. No public service uptime is assumed.

Actual turn guidance stays disabled until a reviewed Trece package exists. assets/trece_reviews.json intentionally has no approved roads. The build accepts only the app-bundled network, never a downloaded display map as route authority. A future owner-reviewed build requires explicit directed ordinary road permissions, independently approved turns and a UTC validity window of at most 30 days. Review current traffic orders, motorcycle access, ramp exclusions, intersections and geometry before release. The current GPS matcher is experimental, handles one destination, and has only been exercised on synthetic roads. It must be field validated before relying on it. No real-world access claims are made.

Run flutter test with LIVE_MAP=1 to exercise the real C3 download. The standard suite uses no public map service.
