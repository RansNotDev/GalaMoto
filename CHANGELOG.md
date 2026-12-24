# GalaMoto for Android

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
