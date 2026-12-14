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

## App Privacy

1.2 went live on 2026-12-14. On 2026-12-15 App Privacy › Precise Location was changed to tracking **No** and published. The label now reads only "Data Not Linked to You: Location (App Functionality)". The old "used for tracking" answer came from the 1.1 ads integration (`NSUserTrackingUsageDescription`), which builds 10 and later no longer have.

## Store availability

- **EU storefronts (27 countries) are blocked**: App Store Connect reports `TRADER_STATUS_NOT_PROVIDED` for every EU territory (found 2026-12-15). The account holder must declare trader status under the Digital Services Act in App Store Connect › Business. A paid app with subscriptions most likely counts as a trader, and then the address, phone and email are shown on the EU product page.
- **TR storefront caching**: on 2026-12-15 the TR storefront still served 1.1 ("ForeWiz", the old May screenshots) to requests with no language, while `lang=tr_tr` and `lang=en_us` already returned 1.2. App Store Connect holds the correct 1.2 screenshots for tr, en-US and en-GB. This is Apple's cache catching up after the rename, not something to re-upload.
