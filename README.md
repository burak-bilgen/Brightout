# Brightout

<img src="docs/icon.png" width="96" alt="Brightout icon">

An iOS weather app that answers the question you actually open a weather app for: should I go out, and when?

[App Store](https://apps.apple.com/app/id6768601251) · [Support](https://burak-bilgen.github.io/Brightout/) · [Privacy](https://burak-bilgen.github.io/Brightout/privacy/)

Brightout reads the WeatherKit forecast and turns it into a call for the day (go now, wait, or stay in), the hours that work for the things you do, and what to wear.

## Features

- **Today's call.** Go, wait or skip, with the good window spelled out. Every hour of the next day is scored and shown as a dot ribbon you can scrub.
- **The next hour.** "Rain in 14 min, about 27 min of it", from WeatherKit's minute forecast where it's available. Plus how today compares with yesterday.
- **What to wear**, based on how it will feel rather than the raw temperature.
- **Your activities.** The best hour for running, cycling, a picnic and so on.
- **Learns you.** A one-tap "too hot / too cold" answer shifts future advice.
- **The air.** Dew point, pressure trend, gusts, visibility, cloud cover, daylight and moon phase.
- **Journeys.** Weather along an Apple Maps route, sampled by distance at the time you'd pass each point. Hazards (storm, ice, heavy rain, wind, fog, heat, darkness) depend on how you travel.
- **Widgets** for the Home and Lock Screen, a morning notification, Siri shortcuts.
- English and Turkish.

### Brightout Plus

An optional subscription adds the features below. It is monthly or yearly, with a free trial (1 week on monthly, 2 weeks on yearly) and no lifetime plan.

- **When to leave:** the next six hours of departure times, compared
- **Trips on the Lock Screen** as a Live Activity
- **Daily commute** between home and work, on the Today page and in the morning notification

Everything else is free.

## Structure

The app was called ForeWiz before it shipped as Brightout. The bundle IDs, the app group, stored keys (`com.forewiz.*`, `forewiz.*`), subscription product IDs, background task IDs, the widget kind and the `forewiz://` URL scheme keep the old name on purpose: changing them would make updates lose users' settings, widgets, subscriptions and saved links.

| Path | Contents |
|---|---|
| `Brightout/` | App: domain logic, data layer, SwiftUI presentation |
| `Brightout/Core/DesignSystem/Pulse` | Design system: palette, type, motion, components |
| `Packages/WizPathKit` | Journey engine: route sampling, hazard scoring, departure advice |
| `BrightoutWidgets/`, `BrightoutLiveActivity/` | Extensions |
| `BrightoutTests/`, `Packages/WizPathKit/Tests` | Tests |
| `Configuration/Brightout.storekit` | Local StoreKit configuration for testing Plus |
| `site/` | Support and privacy pages, published by `scripts/publish-site.sh` |

Scoring lives outside the UI and is tested directly. The journey engine has no UI and no networking of its own: routing and weather are passed in, so the tests run without either.

## Running it

Needs Xcode 26 or later, iOS 17 or later, and an Apple Developer account with the WeatherKit capability. Open `Brightout.xcodeproj`, set your team, and run. The simulator uses built-in sample weather.

To test Plus, run from Xcode: the scheme uses `Configuration/Brightout.storekit`.

```bash
xcodebuild test -project Brightout.xcodeproj -scheme Brightout -destination 'platform=iOS Simulator,name=iPhone 17'
```

## Privacy

No ads, no analytics, no accounts. See [PRIVACY.md](PRIVACY.md).

## License

[MIT](LICENSE)
