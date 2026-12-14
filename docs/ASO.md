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

- en-US: `forecast,rain,outdoor,outfit,wear,commute,route,umbrella,uv,hike,jog,bike,widget,storm,wind,planner`
- en-GB: `forecast,rain,hourly,outdoor,clothes,commute,route,brolly,uv,walking,running,cycling,hike,widget`
- tr: `yağmur,tahmin,bisiklet,ne giysem,kıyafet,rota,işe gidiş,şemsiye,uv,dışarı,rüzgar,fırtına,piknik`

Categories: Weather, then Health & Fitness.

## Apply in the next version

These fields lock while a version is in review, so these wait for the next version.

- en-US keywords: `forecast,rain,alert,outdoor,outfit,wear,commute,route,umbrella,hike,bike,widget,storm,wind,planner`
  - Adds `alert`, for "rain alert" and "weather alert".
  - Drops `jog`, which `run` in the subtitle already covers, and `uv`, which gets little search volume.
- tr keywords: `yağmur,tahmin,meteoroloji,bisiklet,ne giysem,kıyafet,rota,işe gidiş,şemsiye,uv,dışarı,rüzgar,fırtına`
  - Adds `meteoroloji`, one of the most searched weather terms in Türkiye.
  - Drops `piknik`.
- tr description:
  - Cut the "ÖNÜMÜZDEKİ SAAT" section. Apple has no minute-by-minute rain data for Türkiye, so Turkish users never see that feature.
  - In the Plus section, change "havadan kaçanı gösterilir" to "havaya yakalanmayacağın saat gösterilir".
