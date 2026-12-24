# GalaMoto · Android test build

This is a local development preview for a stationary rider. Live navigation stays locked until valid, reviewed road, turn and vehicle data are available.

## Windows setup

Use Flutter 3.50.4, Dart 3.14.4, Android SDK 36 and NDK 28.2.13676358. Open C:\Projects\GalaMoto in VS Code. Run these separately in PowerShell.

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

The sample contains no complete turn restrictions or signed road reviews. Street search uses approximate points. The 1,334 m test checks graph connectivity only. No route has been certified. A profile build with a local garage is for UI testing. Keep the app open during foreground GPS tests.


## Brand and model lookup

Adding a bike requires only brand and model. Reference values in lib/lookup.dart come from Honda Philippines and Suzuki Philippines. The source URLs are beside the catalog entries. The app may search the public English Wikipedia Action API when a catalog entry is incomplete. Disable online motorcycle lookup under Settings to use offline records only. Requests contain the model and brand. Online results require an exact normalized title and unambiguous metric infobox values. These reference estimates do not grant expressway access.

Missing fields remain unknown. Use Check for specs in Garage to retry. A full refuel sets the remaining level only if capacity is known. Efficiency can be learned between two full refuels including all partial fills. Without a known tank, level, and efficiency, the app omits range estimates.
