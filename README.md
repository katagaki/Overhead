# Overhead

A real-time Kanto train journey tracker for iOS with Live Activities and Dynamic Island support.

## On-device operator status

An active journey view reads the current leg's operator rules from the downloaded catalog. The app uses a shared ephemeral HTTPS client, coalesces requests for identical URLs and polls each source at its configured interval. Requests do not send the journey, GPS position or passenger details. A line-specific URL can reveal the route to the source provider. Some lines use Yahoo! JAPAN regional pages, which request the entire region and extract only a status category locally. Manual rules and older catalogs make no automatic website requests.

A recognized disruption appears as a link beneath the LCD. Third-party notices identify and link to the provider. Published maintenance windows are labeled scheduled closures and expire at their specified end time. Compatible JR East and Rinkai information screens also use these observations. Company-wide notices retain the company name. The app never changes an individual train's ETA based on these reports. An unrecognized response produces no notice. On a transport failure the last observation expires ten minutes after retrieval. This limit measures observation age, not the publication time of undated pages.

The existing configured network feeds take priority on their respective screens. Their own validity timestamps continue to govern expiry.

## Ginza LCD service information

The single-monitor Ginza display can show [Tokyo Metro train status from ODPT](https://ckan.odpt.org/en/dataset/r_train_status-tokyometro). The Ginza relay requires configuration. The app does not ship demonstration incidents.

For local development, set `ODPT_CONSUMER_KEY` in the running debug process environment. Keep credentials out of source control and shared schemes. A distributed build can instead specify an HTTPS relay in the `MetroServiceFeedURL` Info.plist key. The relay holds the operator credential and returns the Tokyo Metro `odpt:TrainInformation` JSON array, preserving `dc:date` and `dct:valid`. Optional `section`, `direction` and `cause` fields each accept a bilingual object with `ja` and `en` strings. Omit unavailable fields.

The active journey screen polls once per minute while visible. Picture in Picture uses the last snapshot until its validity ends. Newer normal reports clear older disruptions. Service messages without a structured status are shown only when the Japanese text explicitly reports a current delay or suspension. The LCD never adjusts a train’s timetable from a network-wide alert.

## Rinkai displays and service information

Choose `りんかい線` for numbered station cards or `りんかい線（駅番号なし）` for the older four-stop map. The older layout follows the 2021 [Nishi-Ōmiya](https://commons.wikimedia.org/wiki/File:TWR_70-000_information_LCD.jpg) and [Kawagoe](https://commons.wikimedia.org/wiki/File:Rinkai_Type70-000_Inside_Digital-Signage.jpg) photos. Its English headline keeps the map in Japanese. A red oval marks the station while stopped. The moving indicator and the timing of service notices are inferred. Active network reports alternate with the map, and a train suspension takes priority.

Set the optional `RinkaiServiceFeedURL` Info.plist key to an HTTPS relay returning an array of dated train information records in the format above. This feed accepts matching JR East and TWR Rinkai operator and railway identifiers. Include a bilingual `lineName` object for routes outside the local line catalog. The relay must supply current, authorized data. No relay URL or sample reports ship in the app.

The station card scrolls each active headline followed by any supplied Japanese and English text from `odpt:trainInformationText`. Reduce Motion presents the headline and details on separate pages. The app checks for updates once a minute during an active Rinkai or Keihin–Tōhoku display session and clears expired reports even when offline. Train-specific delays remain separate from network reports.

## Keihin–Tōhoku service information

Both display generations use JR East reports from the optional `RinkaiServiceFeedURL` relay. Each active line gets one page with its name, direction, status and cause. Supply `direction` and `cause` as bilingual objects when available. Missing details display as a dash. The board keeps the current train’s own delay or suspension on a separate page and continues rotating the route and transfer screens. Without a relay, the current journey’s compatible catalog sources can supply line notices.
