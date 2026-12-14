# App Store metadata

Name, subtitle and keywords are the only fields Apple indexes for search. A word that is already in the name or subtitle is wasted in the keyword field, so each field below avoids the others' words.

The Türkiye storefront indexes both `tr` and `en-GB`. The US storefront indexes `en-US`.

## Live in 1.2

| Locale | Name | Subtitle |
|---|---|---|
| en-US | Brightout: Hourly Weather | Best time to run, walk & cycle |
| en-GB | Brightout: Weather Planner | Know when to head outside |
| tr | Brightout: Saatlik Hava Durumu | Koşu, yürüyüş için en iyi saat |

Keywords:

- en-US: `forecast,rain,alert,outdoor,outfit,wear,commute,route,umbrella,hike,bike,widget,storm,wind,planner`
- en-GB: `forecast,rain,hourly,outdoor,clothes,commute,route,brolly,uv,walking,running,cycling,hike,widget`
- tr: `yağmur,tahmin,meteoroloji,bisiklet,ne giysem,kıyafet,rota,işe gidiş,şemsiye,uv,dışarı,rüzgar,fırtına`

Categories: Weather, then Health & Fitness.

The Turkish description leaves out minute-by-minute rain, because Apple Weather has no minute data for Türkiye.

The promotional text can change at any time without a new version. Everything else waits for the next version once one is in review.

## After 1.2 goes live

App Privacy still says precise location is "used for tracking". App Store Connect refuses to publish "No" while the live 1.1 binary still has `NSUserTrackingUsageDescription` (left from the old ads integration). Builds 10–13 don't have the key, so once 1.2 is live, change App Privacy › Precise Location › tracking to **No** and publish.
