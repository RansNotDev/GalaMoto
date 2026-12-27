# GalaMoto for Android

## 1.0.1 - Map gestures and ride camera (Android build 12)

### Added

- Double-tap the Home map to zoom in on the tapped location.
- Added regression tests for zoom anchoring and camera scale near 60 km/h.

### Changed

- Pinch zoom now keeps the selected map point under your fingers as you pan and zoom.
- Ride camera scale adjusts gradually from 40 to 80 km/h, removing the abrupt switch at 60 km/h.

### Verification

- Static analysis passed and all 30 automated tests passed.
- On a realme C75x, one map pan and two dashboard scrolls produced 348 frame intervals, all under 17 ms. Median frame times were similar to 1.0.0. One cold launch took 2.38 seconds, up from 1.87 seconds. See the [comparison](README.md#performance-on-the-realme-c75x).
- Road testing remains pending. Live guidance and rerouting stay disabled without verified road and turn permissions.

## 1.0.0 · Personal Android build

- Open the existing local garage with its device lock preferences.
- Decode road tiles in the background, reuse search indexes and avoid repeated street lookups while stationary.
- Restrict the cleartext map helper exception to loopback explicitly.

## 0.2.7 · Destination first

- Select a destination using Where to? or a long press. The phone supplies the starting point.
- Show Use GPS if location is unavailable. Check for a new GPS fix at start and keep turn guidance locked without reviews.
- Clear the active destination after a ride ends. Saved itineraries are unchanged.

## 0.2.6 · Direct Cavite downloads

- Download selected areas on the phone via OpenFreeMap, with USB as an option.
- Add GPS matching, voice cues, rerouting tests and a free-ride warning. Real turns remain locked pending owner-reviewed road and turn data.

## 0.2.5 · Trece Martires

- Bundle the Trece center and prioritize nearby search results.
- Add a black and red dashboard, heading-up ride view, nearby street and destination labels.
- Select individual Cavite map sections on the road overview for USB downloads.

## 0.2.4 · Branding

- Use the supplied rider logo for Android and Flutter.

## 0.2.3 · Rider dashboard

- Add active bike, mileage, fuel and estimated range with a high-contrast ride control.
- Offer confirmed online Philippine place search with offline fallback.

## 0.2.2 · Where to?

- Search offline on Home and Plan, or hold the map to drop a pin.
- Recenter on a recent GPS fix or the destination. Show straight-line distance on the dashboard and during free rides.
- Keep routing blocked for unverified roads and turns.

## 0.2.1 · Regional maps

- Open Offline maps from Plan or Settings to download from a USB-connected PC, import or remove Bulacan and CALABARZON packs.
- Verify each file before installation and on restart. Show region names in search and share coverage across the ride view and fuel station previews.

## 0.2.0 · Offline ride test

- Start ride opens a full-screen heading-up view with an optional north-up compass, ride timer, estimated range, speed, recent trail, zoom and GPS warnings. Foreground only.
- Bundled a Metro Manila street index and mapped fuel stops. The home preview still shows Rizal Park. Use the location button or Plan to see other areas.
- Plan → Test offline navigation runs a fictional offline course. Miss turn calculates a replacement path locally. The simulation does not affect your motorcycle.
- Unverified streets remain blocked for live guidance. Street names can repeat and search returns a representative location.
- Added map coverage, turn restrictions, simulated navigation and small-screen checks. All 14 tests passed.

## 0.1.1 · Local test build

- Simplified adding and editing motorcycles to Brand and Model.
- Added local manufacturer data and optional online specification lookup with offline fallback.
- Moved remaining fuel and reserve settings into Garage. Enabled fuel logs, mileage and backups with incomplete specifications.
- Added five garage and lookup tests. Static analysis and all 11 tests passed.

## 0.1.0 · In development

- Created the Android project and copied the Rizal Park street sample from Map Lab.
- Added directed offline pathfinding and a separate turn and segment review gate. Unverified routes stay blocked.
- Tested a 1,334 m connectivity sample. It is not cleared for riding.
- Added reserve calculations, partial refuels and full-tank learning.
- Added private Google-account storage and excluded automatic backup and device migration.

## Test log

Record the app version, motorcycle, nearest public landmark, GPS quality, expected behavior and observed behavior. Keep exact home coordinates, credentials and private images off the issue tracker.


## Local test build 0.1.0+1

- Added the Home, Plan, Garage, Memories and Settings screens. Includes manual bike profiles, partial and full refuel logs, saved street stops, foreground ride tracking, private photos and optional backup encryption.
- Isolated the local profile package as ph.galamoto.galamoto.test. Cloud setup is deferred.
- Corrected keyboard padding, backup preview text and fresh garage initialization. Added account isolation regression coverage.
- Verified on RMX5020 through the motorcycle form. Six automated tests passed. Flutter analysis passed.
- Pending validation includes real-device backups, GPS ride behavior and camera recovery. Navigation remains blocked. Planned features include signed coverage updates, area downloads, verified routing, fuel stops, full language support, the Windows companion and authentication setup.
