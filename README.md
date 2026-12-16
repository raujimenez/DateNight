<div align="center">
  <img src="DateNight/Assets.xcassets/AppIcon.appiconset/AppIcon.png" alt="DateNight App Icon" width="112" style="border-radius: 24px;" />
  <h1>DateNight</h1>
  <p><strong>A native iOS date &amp; AMC movie night planner built with SwiftUI, MapKit, and SwiftData.</strong></p>
  <p>Plan dinner + an event (or an AMC A-List movie) in a few taps — complete with automatic leave-by scheduling, along-the-way restaurant discovery, street-level parking scout, and shared partner food logs.</p>
</div>

---

## Walkthrough

<div align="center">
  <img src="docs/walkthrough.gif" alt="DateNight App Walkthrough" width="320" />
</div>

## Screenshots

<div align="center">
  <table>
    <tr>
      <td align="center">
        <img src="docs/screenshots/01-tonight-light.png" alt="Tonight Planner — Light Mode" width="210" /><br />
        <sub><strong>Tonight Planner</strong> (Light)</sub>
      </td>
      <td align="center">
        <img src="docs/screenshots/02-amc-movie.png" alt="AMC Movie Mode" width="210" /><br />
        <sub><strong>AMC A-List Movie Mode</strong></sub>
      </td>
      <td align="center">
        <img src="docs/screenshots/03-food-log.png" alt="Dual Food Log" width="210" /><br />
        <sub><strong>Couple Food Log</strong></sub>
      </td>
    </tr>
    <tr>
      <td align="center">
        <img src="docs/screenshots/04-couple-sync.png" alt="Couple & Sync Profile" width="210" /><br />
        <sub><strong>Couple Profile &amp; Sync</strong></sub>
      </td>
      <td align="center">
        <img src="docs/screenshots/05-tonight-dark.png" alt="Tonight Planner — Dark Mode" width="210" /><br />
        <sub><strong>Tonight Planner</strong> (Dark)</sub>
      </td>
      <td align="center">
        <sub><strong>Built for minimal taps</strong><br/>Editorial flat palette<br/>System, Light &amp; Dark themes<br/>Zero API keys required</sub>
      </td>
    </tr>
  </table>
</div>

---

## Key Features

- **Anchor-Time Auto-Scheduler (`DateNightCore`)** — Set when your show, reservation, or movie starts (or when you can leave). DateNight calculates live driving times via `MKDirections`, meal duration, and parking buffers so you always know the exact **Leave by** time. Flip between **Dinner → Event** and **Event → Dinner** in one tap.
- **Along-the-Way Corridor Dining & Event Finder** — Browse 18 curated event categories on a list or interactive map, then find local restaurants either **Near Event** or **Along the Way** using a 5-zone corridor search along your actual driving polyline.
- **One-Tap Dinner Randomizer & Budget for 2** — Spin for a fresh local spot right from the planner card (prioritizing unvisited local gems and automatically skipping spots you or your partner disliked), with estimated dinner-for-two pricing and one-tap **Google Maps** & **TikTok Reviews** deep links.
- **AMC A-List Movie Night Mode** — Dedicated quick-switch mode for AMC theaters with favorite theater pinning, one-tap **Open AMC App** & **Apple Wallet** launchers, quick-tap showtime slots, and optional live showtime parsing.
- **Route & Parking Scout** — Preview both stops on a hybrid satellite map, tap anywhere to drop a custom **(P) Parking Pin** on a specific garage or side street (recalculating your drive time automatically), open native **Apple Look Around** Street View with automatic Google Street View fallback, and launch a **2-stop route** directly into Apple Maps or Google Maps.
- **Dual Food Log & Partner Sync** — Log dishes and 5-star ratings for both you and your partner using SwiftData, then share or import your partner's ratings over AirDrop or iMessage JSON — no backend server required.
- **Saved Dates & Apple Calendar Export** — Save favorite itineraries locally and export your full multi-stop schedule directly into Apple Calendar via EventKit.

---

## Architecture

```text
DateNight/
├── DateNightCore/                       # Standalone Swift Package (pure logic + tests)
│   ├── Sources/DateNightCore/
│   │   ├── TimelineEngine.swift         # Bidirectional anchor-time & buffer math
│   │   ├── RouteProximityEngine.swift   # Haversine, corridor detour & segment math
│   │   └── RandomizerEngine.swift       # Weighted local-gem & dislike-aware picker
│   └── Tests/DateNightCoreTests/
├── DateNight/                           # Native iOS SwiftUI App (iOS 17+)
│   ├── Models/
│   │   ├── DateModels.swift             # SwiftData models (DatePlan, FoodReview, CoupleProfile, FavoriteTheater)
│   │   └── PlaceCandidate.swift         # MapKit/Google place model, categories, deep links & cost estimates
│   ├── Services/
│   │   ├── LocationManager.swift        # MainActor CoreLocation wrapper
│   │   ├── MapSearchService.swift       # MapKit POI/corridor search, MKDirections & optional Google Places
│   │   ├── CalendarService.swift        # EventKit calendar export
│   │   └── CoupleSyncService.swift      # Codable JSON export/import for AirDrop & iMessage
│   └── Views/
│       ├── MainTabView.swift            # 2-tab root & editorial color system
│       ├── Planner/
│       │   ├── DatePlannerView.swift    # Single-screen Tonight & AMC Movie planner
│       │   ├── PlacePickerSheet.swift   # List/Map picker, thumbnails, ratings & randomizer
│       │   └── RouteMapView.swift       # Interactive parking pin editor & Look Around Street View
│       ├── MovieMode/
│       │   └── AMCMovieDateView.swift   # AMC showtimes service & theater helpers
│       ├── Ratings/
│       │   ├── RatingsListView.swift    # Dual Food Log & Couple switcher
│       │   └── AddReviewSheet.swift     # Quick post-date dish & rating sheet
│       └── Couple/
│           └── CoupleProfileView.swift  # Taste profile, theme picker & optional API key settings
└── docs/                                # README screenshots & walkthrough GIF
```

---

## Getting Started

### Requirements
- **Xcode 16+** (Swift 6)
- **iOS 17.0+** simulator or physical iPhone

### Run in Xcode
1. Clone the repository and open `DateNight.xcodeproj` in Xcode:
   ```bash
   git clone https://github.com/raujimenez/DateNight.git
   open DateNight/DateNight.xcodeproj
   ```
2. Select the **DateNight** target → **Signing & Capabilities** and choose your Apple ID under **Team**.
3. Pick an iPhone Simulator or your connected iPhone and press **⌘R** to build and run.

### Optional API Keys (Not Required)
DateNight works out of the box using **Apple MapKit**, **Apple Look Around**, and **EventKit** with zero configuration. If you want live Google star ratings/food photos or in-app AMC movie showtimes, you can optionally paste keys inside the app under **Food & Us → Couple & Sync → Optional Integrations**:

- **Google Places API (New)** — enriches restaurant & event cards with live star ratings, review counts, price tiers, and venue photos.
- **SerpApi** — loads live movie titles, formats, and tappable showtimes for selected AMC theaters.

All optional keys are stored locally on-device in the iOS Keychain (this-device-only, migrated automatically from older `UserDefaults` storage) and are never checked into source control.
