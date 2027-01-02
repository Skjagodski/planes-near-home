# Planes Near Home

<a href="screenshots/desk-setup.jpg"><img src="screenshots/desk-setup.jpg" width="800" alt="Planes Near Home on the large monitor, with SDR-Receiver on the laptop in front and the iCOM IC-R8600 on the right"></a>

*Planes Near Home now has a screen of its own. I can follow the aircraft on the map while I listen to Schiphol on the iCOM IC-R8600.*

See which aircraft are passing nearby on a Mac. Select a plane to see its direction and distance from home, altitude, speed and the age of its last reported position. The internet feed works without a radio.

## New Year over Amsterdam · ZXP24

[**Replay the helicopter flight**](https://kostverlorenvaart.nl/planes-near-home/zxp24.html#en) · [Nederlandse kaart](https://kostverlorenvaart.nl/planes-near-home/zxp24.html) · [Download the offline replay](https://github.com/Skjagodski/planes-near-home/releases/download/v1.38.1/ZXP24-Amsterdam.html) · [HTML source](docs/ZXP24-Amsterdam.html)

The SDRplay recorded 2,800 positions from Dutch police helicopter PH-PXX (AgustaWestland AW139) between 23:45:56 on 31 December 2026 and 00:12:35 on 1 January 2027, Amsterdam time. The slider opens at midnight. Press **|◀** and **Play** to watch the whole recording, or choose **Follow** for a closer view. Five gaps longer than five seconds are left open. The bilingual HTML file includes the track and [OpenStreetMap](https://www.openstreetmap.org/copyright) map data, so it also works offline.

**New in 1.38 · How high was the helicopter?**

Select an aircraft on the map or open a recorded flight in **Passages…**. Drag the slider or press **Play**. The second line shows the reported **altitude** in metres, **ground speed** in km/h and **track** in degrees at the selected time. Use **Pause** to inspect a point and **Live** to return to the current map.

![Replay bar with sample values of 305 m, 185 km/h and 118 degrees](screenshots/replay-138.png)

*Illustration with test values. The original KLM78W example predates 1.38.*

The app saves these readings with each new position when available. **Ground** replaces altitude while taxiing. A dash means no reading was recorded. Older tracks still play, but their missing measurements cannot be recovered.

**1.37 · [Favourite aircraft](#favourite-aircraft-in-137)**

To keep every recorded flight of the Dutch government aircraft, open **Passages… → Favourites…**, enter `PH-GOV 485920` on its own line and click **Save**. The [ICAO address 485920](https://www.planespotters.net/hex/485920) identifies the aircraft even if its callsign changes or is missing. A star marks each protected track, including earlier tracks still in the archive.

**1.36 · [Choose how long to keep tracks](#keeping-tracks-in-136)**

In **Passages…**, tracks are kept for one month by default. To save a special flight, search for **ZXP24**, select the New Year’s flight that crossed midnight and tick **Keep this track forever**. The star applies only to that passage. All 2,800 recorded positions stay available for replay.

**Schiphol ground traffic · 1.35**

Choose **SDRplay + Schiphol ground** and leave **Airborne only** unchecked. [adsb.fi](https://adsb.fi/) supplies ground positions by default for personal, non-commercial use. If it limits requests, stops responding or sends stale data, the app tries adsb.lol. Open **Help → Schiphol ground data · adsb.fi** to visit the provider. The sidebar names the active source. A countdown such as `adsb.fi limited · retry 00:59:30` shows when the app will try that source again. If both sources are unavailable, each has its own countdown. The SDRplay continues receiving aircraft throughout.

**Live test at Schiphol, 1 January 2027.** With [adsb.fi](https://adsb.fi/) as the first source, the map showed **16, 19 and 19 orange aircraft** at 15:22:40, 15:22:55 and 15:23:11 CET. Twelve aircraft moved more than 25 metres. The first and last positions of KLM1598 were 336 metres apart over 30 seconds. For KLM22H the difference was 387 metres over 28 seconds. We tested the switch to adsb.lol and the return to adsb.fi separately with simulated outages.

In the earlier test on 31 December 2026 at 18:41 CET we simulated a rate limit on adsb.lol and used live Schiphol positions from adsb.fi. Three samples showed **9, 11 and 12 orange aircraft symbols**. Eight aircraft moved more than 25 metres between their first and last reports. KLM44T moved 389 m in 29 seconds and KLM868 moved 292 m in 32 seconds. These are straight-line distances between reported positions.

**Replay a track in the app · 1.33**

![KLM78W with Play, the position slider and Live below the map](screenshots/replay-klm78w.png)

Select an aircraft on the map or in **Nearest aircraft**. The controls appear below the map. Drag the slider to a recorded position or press **Play** to start from the beginning. **Pause** holds the position. The clock shows the original local time. Playback is accelerated and skips long gaps. Reception and recording continue. Press **Live** to return to the current map.

The live window keeps up to an hour of positions from the current session. A new track needs two positions before playback starts. For older tracks, click a row in **Passages…**. Use **Example · KLM78W** there to replay the approach and taxi to the vicinity of A64 on 31 December 2026. This separate recording adds nothing to your archive. Its seven radio positions and 39 ground reports are bundled in the app. No website is needed.

**Clearing a selection · KLM808**

When I clicked the blue row for **KLM808** in **Nearest aircraft** a second time, nothing happened. I tried clicking the yellow plane on the map. The selection disappeared for a moment, then came straight back.

Since **1.27.1**, clicking the blue row again clears the selection. You can also click the yellow plane or helicopter again, click an empty spot on the map or press **Esc** in the main window. The yellow highlight, dashed line, pink dot and flight details disappear and stay off as new positions arrive. Reception and recording continue. To switch directly to another aircraft, just click it.

**[Latest Mac release on GitHub · 1.38.1](https://github.com/Skjagodski/planes-near-home/releases/latest)** · English · macOS 13 Ventura or later · Apple silicon and Intel

**[Download the English user guide (PDF, 15 pages)](https://raw.githubusercontent.com/Skjagodski/planes-near-home/main/docs/Planes-Near-Home-1.38.pdf)** · **[Download de Nederlandse opstartkaart (PDF, 15 pagina’s)](https://raw.githubusercontent.com/Skjagodski/planes-near-home/main/docs/Opstartkaart-1.38.pdf)**

Set up the SDRplay and iCOM, follow flights and troubleshoot reception.

<a href="screenshots/map.png"><img src="screenshots/map.png" width="1000" alt="DAL46 selected in yellow on a map of Schiphol, with flight details and nearby aircraft on the right"></a>

*In this recording, DAL46 was 2.8 km southwest of the orange home marker at Schiphol. Select any aircraft to see its distance, altitude, speed and direction.*

[Read how I use Planes Near Home with my SDRplay RSP1B and iCOM IC-R8600 on the Kostverlorenvaart blog](https://kostverlorenvaart.blogspot.com/2026/12/planes-near-home.html).

## Getting started

Open **Help** and choose **English User Guide (PDF)…** or **Nederlandse opstartkaart (PDF)…**. Version 1.38.1 includes both 15-page guides for 1.38 in EB Garamond. Page 15 uses PH-HLP to explain the replay bar, including altitude, speed, track and dashes for missing readings. Page 13 shows how to keep the New Year’s flight of ZXP24. Page 14 shows how to keep every recorded flight of PH-GOV using **Favourites…**. Pages 10 and 12 explain how the app uses adsb.fi first and keeps adsb.lol in reserve. Page 12 includes the live test at Schiphol on 1 January 2027, explains the countdown and links to the interactive ZXP24 replay over Amsterdam. Page 10 describes the browser demonstration. Page 11 shows how to replay KLM78W in the app. The playback bar now has its own space below the map so both zoom buttons stay visible. Page 3 uses KLM808 to show how to clear a selection on the map or in the list. Page 4 explains how to find PH-HLP and what to do if **Passages…** shows **Retrying save**. Page 5 explains the compass in **Flight info…** and why the difference for AFR23QF changed from 117° to 122°. Page 6 uses KLM1214 to show how the app finds missing aircraft details and routes, and which information it shares with each service. Page 7 shows how to search by registration and find all seven recorded passages of PH-AXL.

1. Under **Assets** on the release page, download the **Planes-Near-Home** ZIP. Unzip the download, drag **Planes Near Home** to Applications and open it.
2. This build has an ad hoc signature and lacks Apple notarization. If macOS blocks the first launch, check that you trust the download, then use **System Settings → Privacy & Security → Open Anyway**. [Apple’s instructions](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unidentified-developer-mh40616/mac)
3. Enter latitude first, then longitude in decimal degrees. For example, try 52.31 and 4.77 near Amsterdam Airport Schiphol. Use negative numbers for south and west. A nearby landmark works well. **Change home** lets you save another location and quit. Reopen the app to use it.
4. Click a plane or a row in the distance-sorted list. **Center on home** brings you back. **Flight info** looks up aircraft details, a possible route and a photo when available.

Internet mode requests a 35 nautical mile area from [adsb.lol](https://www.adsb.lol/) about every three minutes. Coverage varies and positions can be delayed. For hobby use only.

<a href="screenshots/location.png"><img src="screenshots/location.png" width="380" alt="Home location dialog with latitude 52.31 and longitude 4.77"></a>

*Choose a reference point for all distances. These example coordinates place the orange house at Schiphol Airport.*

## Helicopters in 1.22.1

<img src="screenshots/aircraft-symbols.png" width="240" alt="Selected helicopter in yellow, helicopter in cyan and a fixed-wing aircraft">

**New in 1.24.1.** If the Passages database is temporarily locked, the app keeps up to 20,000 incoming positions in memory and retries automatically. Leave the app open until the retry notice disappears from the **Passages…** window. Positions are saved in order with their original reception times. If the buffer fills, the window reports how many new positions were skipped.

A side-view helicopter symbol marks recognised helicopters. A small dot on the rim shows the direction of travel when available. Select a helicopter to highlight it in yellow. In **Passages…**, click a saved helicopter flight to see its track and last recorded position. The pink dot still marks the closest observation.

For example, **LIFELN1** is the callsign for Lifeliner 1. The aircraft with code **486A30** is **PH-HLP**, an Airbus H135 operated by ANWB Medical Air Assistance. Double-click the saved passage or select **Flight info…** for details and, when available, a photo. The callsign alone does not identify a particular airframe or the reason for a flight.

The SDRplay decoder recognises ADS-B rotorcraft category A7. Internet data can also supply a helicopter type code. Known Lifeliner callsigns and the PH-HLP identifier work with all sources, including CSV logs. With insufficient identification data, the standard aircraft symbol remains.

## From approach to parking at Schiphol

**[Replay KLM78W on the interactive Schiphol map](https://kostverlorenvaart.nl/planes-near-home/schiphol-1.32.html)** · [Download the offline map (HTML)](https://github.com/Skjagodski/planes-near-home/releases/download/v1.38.1/Schiphol-1.32.html)

On 31 December 2026 my SDRplay last heard **KLM78W** (PH-NXX, ICAO 486953) at 11:44:00 CET, at 1,675 ft. At 11:46:16 the same aircraft appeared on the ground in the adsb.lol feed. Its 39 ground positions traced about 7.5 km of taxiing. At 11:56:02 it reported zero knots near [stand A64](https://www.openstreetmap.org/way/1344170292). The map leaves the two-minute gap in reception open.

Drag the slider or step through the reports with the arrows. **Overzicht** shows the approach and **Inzoomen** shows the last few metres. Try **KLM706** near E3 and **KLM924** near D54 as well. The Dutch replay uses recorded positions and [OpenStreetMap](https://www.openstreetmap.org/copyright) stand locations. It cannot confirm an official gate assignment.

### Using the combined feed in 1.35

1. Choose **SDRplay + Schiphol ground**. This clears **Airborne only**. The SDRplay supplies the airborne positions and takes priority when local ground reports are available.
2. About every 15 seconds the app asks [adsb.fi](https://adsb.fi/) for traffic within five nautical miles of Schiphol. If the request fails or the data is stale, [adsb.lol](https://www.adsb.lol/) supplies the same area. The panel names the active feed and counts down to the next retry for each unavailable feed. The app returns to adsb.fi when it responds successfully. It uses only fresh ground positions and matches the ICAO address to keep one symbol per aircraft. The request uses the airport coordinates, keeping your home location private.
3. Ground symbols are orange. The orange track shows internet positions, while the turquoise track shows local reception. Click a supplemented aircraft in **Nearest aircraft** to zoom in. The selected aircraft keeps its yellow ring.
4. Check **Airborne only** to pause the supplement. Choose **SDRplay RSP1B** for local reception alone. The local decoder now also reads ADS-B surface messages (types 5–8). Coverage at ground level varies.

Supplemental positions fade after 20 seconds and disappear after 75 seconds without an update. Only local observations create entries in **Passages…**. From 1.33, matching internet ground positions are saved separately for replay without changing the closest observed distance. Older tracks retain only the positions originally recorded. If the internet feed fails, radio reception continues.

## How recent is a position?

**New in 1.30.** On the live map, aircraft and helicopter symbols gradually fade as their last reported position gets older. With a local receiver, fading starts after five seconds. A new position restores full brightness immediately. The yellow selection ring stays bright. Local symbols disappear after ten minutes as before. Internet mode allows three minutes for the next update before fading begins. Saved tracks in **Passages…** are unchanged.

On 31 December 2026 two arrivals from Istanbul appeared almost on top of each other near Schiphol. Their last recorded positions were about 113 metres apart, but the reports were 2 minutes 34 seconds apart. Replaying the timestamps in 1.30 shows the difference.

| Flight | Aircraft | Last position (CET) | Symbol opacity at 10:48:19 |
| --- | --- | --- | --- |
| Turkish Airlines THY8VH | Boeing 777, TC-JJP | 10:44:28 | 40% |
| Pegasus PGT1251 | Airbus A321neo, TC-RFE | 10:47:02 | 81% |

The distance between the symbols tells you where reception stopped for each aircraft. It does not tell you how close they flew to one another.

## Flight information and photos

**New in 1.29.** If the combined aircraft and route request returns no route, **Flight info…** can ask adsbdb for the callsign separately. If that still leaves the route blank, the app can now read the departure and arrival sections on map.flights even when the structured flight data is missing. It checks the callsign, the time of the observation and the registration when available.

For example, the combined request for **KLM1031** and **PH-AXM** (ICAO address `486898`) returned “unknown aircraft” on 31 December 2026. The [separate callsign lookup](https://api.adsbdb.com/v0/callsign/KLM1031) and the [map.flights page](https://map.flights/kl1031) independently identified **KL1031 from Amsterdam Schiphol (AMS) to Manchester (MAN)**.

**New in 1.28.** If the callsign is missing, **Flight info…** first looks for it in the same recorded passage. If that fails, it asks adsb.lol by registration and checks the ICAO address and reception time. The dialog credits the source. A dated map.flights result matching the recovered callsign and registration takes precedence over a generic schedule.

For example, on 31 December 2026 at 10:11 CET, **PH-BCB** appeared as `484F18`. Its recorded callsign **KLM75C** led to KL1313 from Amsterdam (AMS) to Warsaw (WAW). The same Boeing flew earlier as KLM92V. Searching by aircraft alone could mix up the two flights.

**New in 1.25.** If adsbdb lacks a registration or type, the app checks adsb.lol and then HexDB using the aircraft’s six-digit ICAO address. If the route is missing, it checks map.flights against the callsign, observation time and registration when available. This also works for a single saved position without a known direction. Old flights may no longer be listed.

For example, when I looked up KLM1214 on 30 December 2026 at 08:33 CET, Planespotters supplied a photo but adsbdb had no aircraft details. [HexDB](https://hexdb.io/api/v1/aircraft/486897) identified 486897 as PH-AXL, an Airbus A321neo. The matching [map.flights listing](https://map.flights/klm1214) showed KL1214 from Stockholm Arlanda to Amsterdam Schiphol.

Select a plane on the map or in **Nearest aircraft**, then click **Flight info…**. To look up a plane that has already gone by, open **Passages…** and double-click a saved flight.

<a href="screenshots/flight-info.png"><img src="screenshots/flight-info.png" width="1000" alt="Flight info for KLM1042 showing the KLM Embraer PH-NXO, its scheduled route and a photo by Shin Ko"></a>

*Here I selected KLM1042. The registration, PH-NXO, identifies the particular KLM Embraer in Shin Ko’s photograph. Click **Open photo page** to see it on Planespotters.net.*

In version 1.23, **Flight info…** compares the aircraft’s ground track with the direct bearing to the destination listed by adsbdb. If they differ by at least 75° and the airport is at least 50 km away, the app checks [map.flights](https://map.flights/) by callsign. For saved passages it uses the last minute of recorded movement. A warning stays visible even if no matching schedule is available. Turns and diversions can also cause a mismatch.

**New in 1.24.** When **Check route** appears, **Flight info…** now draws a compass for that flight. The solid green arrow shows the measured ground track. The dashed orange arrow points to the original destination listed by adsbdb, even when map.flights suggests another route. The angle between them appears under **Difference**. The compass works for live flights and saved **Passages…**, with or without a photo or a matching second route.

For example, on 29 December 2026, AFR23QF was tracking 201° over the Netherlands. The adsbdb listing showed Paris to Berlin, but Berlin was at 084°. **Check route** flagged the difference and [map.flights](https://map.flights/af1525) listed AF1525 from Rovaniemi to Paris for the same callsign and aircraft (F-GKXZ). The track supported the second route. It could not prove the destination on its own.

<a href="screenshots/afr23qf-compass.png"><img src="screenshots/afr23qf-compass.png" width="640" alt="AFR23QF tracked south-southwest at 201°. Berlin lay almost due east at 084°, a difference of 117°."></a>

*The green arrow shows the recorded ground track of AFR23QF. The orange arrow points towards Berlin.*

Why does **Passages…** show 122° for this flight? The diagram uses the position at 18:04:45, when the bearing to Berlin was 084°. The saved track ends at 18:09:27, when Berlin was at 079°. The aircraft was still tracking 201°, so the difference had grown from 117° to 122°.

The aircraft details and initial scheduled route come from adsbdb. In this example it lists KL1042 from Málaga to Amsterdam. The actual route may vary, and a route or photograph may be unavailable.

## Track aircraft and listen to air traffic at the same time

Version 1.21 adds **SDRplay RSP1B** as a separate source. The RSP1B receives aircraft positions while the iCOM IC-R8600 stays on the voice channel you choose. Both can run on the same Mac, each with its own antenna. This setup was tested on Apple silicon with SDRconnect 1.0.12.

1. Install [SDRconnect for Apple silicon](https://sdrplay.com/sdrconnect/) in **Applications**. Connect the RSP1B by USB and attach an antenna suitable for 1090 MHz. Close any other program using the RSP1B.
2. Select **SDRplay RSP1B** in Planes Near Home. It starts the included SDRconnect headless receiver, mutes its audio and tunes it to 1090 MHz at 6 MS/s. Allow a few seconds for startup. The source is remembered. Changing sources or quitting stops the helper.
3. Watch the ADS-B message counter. A plane appears after two matching airborne position messages arrive within ten seconds. The six-character aircraft address may appear before the callsign. A position can stay in the list for up to ten minutes. Check its age before interpreting the map.
4. Leave **SDRplay RSP1B** selected. Connect the iCOM to [SDR-Receiver](https://ham-radio-apps.com/sdr-receiver/) and recall an airband memory. The SDRplay keeps tracking aircraft while you listen to Schiphol on the iCOM.

In **SDRplay RSP1B** mode the receiver supplies positions directly over USB without an internet flight feed. The app uses a local encrypted WebSocket with a fresh certificate and password for each session. SDRconnect listens on a temporary TCP port on all network interfaces. Planes Near Home connects over loopback. The app decodes airborne and surface DF17 messages and stores passages locally. No Python installation is needed.

### Two receivers by the window

<a href="screenshots/sdrplay-rsp1b.jpg"><img src="screenshots/sdrplay-rsp1b.jpg" width="800" alt="SDRplay RSP1B with the antenna cable on the left and the USB cable on the right"></a>

*My SDRplay RSP1B, with the antenna cable on the left and the USB connection to my Mac on the right.*

I connected the Diamond D220R to the SDRplay and plugged both receivers into the same Mac. With the two antennas side by side at the window, I could hear the conversations at Schiphol clearly through the laptop speakers while the SDRplay picked up aircraft on 1090 MHz. In ten seconds we recorded 119 positions from 13 aircraft.

<a href="screenshots/antennas-by-the-window.jpg"><img src="screenshots/antennas-by-the-window.jpg" width="420" alt="Two antennas by the window, the taller silver one on the left and the smaller Diamond D220R on the right"></a>

*On the left, the antenna I use with the iCOM to listen to Schiphol. On the right, the Diamond D220R connected to the SDRplay RSP1B for ADS-B.*

<a href="screenshots/amsterdam-rsp1b.png"><img src="screenshots/amsterdam-rsp1b.png" width="1000" alt="Turquoise flight tracks around Amsterdam and Schiphol in Planes Near Home 1.21, with the home location hidden"></a>

*There’s so much more movement on the map now. Here the RSP1B has picked up 15,610 ADS-B messages and the app lists 30 aircraft. The turquoise lines connect the positions I’ve received from each plane.*

### Two receivers on one USB port

Both receivers worked well together on a single USB 2.0 hub powered entirely by my MacBook Air. I left the external drive connected directly to the Mac.

In a separate 20-second test, Planes Near Home recorded **207 new positions from 13 aircraft** via the SDRplay RSP1B. We queried the iCOM IC-R8600 every five seconds. All five readings showed **121.202 MHz in AM**. Neither receiver disconnected during the test. We also confirmed that SDR-Receiver’s audio output was active.

### Identifying the Diamond D220R

The antenna I use with the iCOM has no make or model number on it. The one on the right in the photograph below is the Diamond D220R. It works perfectly with my SDRplay.

<a href="screenshots/antennas.jpg"><img src="screenshots/antennas.jpg" width="1000" alt="The upright antenna on the right beside a large loop antenna"></a>

<a href="screenshots/diamond-d220r.jpg"><img src="screenshots/diamond-d220r.jpg" width="320" alt="Close-up of the Diamond D220R antenna label and the MR5A marking on its base"></a>

*The close-up shows the D220R model number on the antenna and the MR5A marking on its base.*

## Using the iCOM alone for ADS-B

Without an SDRplay, you can use the iCOM to receive aircraft positions. Its ADS-B decoder then occupies the entire receiver. To switch to two receivers, select **SDRplay RSP1B** in Planes Near Home, switch off **RX** in the iCOM’s ADS-B decoder and recall an airband memory.

With an iCOM IC-R8600 connected over USB, select ANT 1 in [SDR-Receiver](https://ham-radio-apps.com/sdr-receiver/) and enable ADS-B reception at 1090 MHz. Switch on RX and LOG. Save the CSV inside SDR-Receiver’s Documents folder so it can also create the UAT companion file. See the [SDR-Receiver manual](https://documents.roskosch.de/sdr-receiver/) for setup instructions.

    ~/Library/Containers/de.roskosch.sdr-receiver/Data/Documents/

Choose **My antenna**. The app remembers your source, looks for the newest compatible log on startup, skips UAT files and waits for new positions. Use **Choose another antenna log** to select a file manually.

## Reviewing tracks from either antenna source

**Passages** lists saved antenna observations. Click once to see a track or twice for flight information. A gap of ten minutes starts a new pass.

### Favourite aircraft in 1.37

Open **Passages… → Favourites…**. Enter one registration per line and click **Save**. You can add a space and a six-digit ICAO address, for example `PH-GOV 485920`. With an address, the app uses that address regardless of the callsign. Without one it needs a matching registration in the local archive. Opening **Flight info…** can supply a missing registration.

A star marks every available track of a favourite aircraft, including older passages. Each home archive has its own list. Delete a line to return those tracks to normal retention. Individual stars set separately remain in effect. Deleted positions cannot be restored.

### Keeping tracks in 1.36

In **Passages…**, choose **Keep tracks for**. Each home archive remembers its own setting. The default is **1 month**. You can also choose **1 week**, **3 months** or **Unlimited**. Cleanup starts about a minute after launch and normally runs hourly. It removes entire unprotected tracks once the last position, including any ground replay, is older than the chosen period.

To keep a particular flight, search for its callsign (for example **ZXP24**), select the dated passage and tick **Keep this track forever**. A star marks that passage. Other flights with the same callsign follow the usual schedule. Mark favourites before shortening the period.

The passage, closest recorded distance, time and known registration stay searchable. Once the track expires you cannot replay it, check its recorded direction or recalculate its distance from a different home location. Extending the period cannot restore deleted positions. SQLite reuses the space for new tracks, so the file may stay the same size.

Type a callsign or ICAO address in the search field. For PH-HLP, try `PH-HLP`, `PHHLP` or `486A30` even for older passes. Search for `helicopter` to see all recognised helicopters.

**New in 1.26 · Find the same aircraft on different flights**

Passages remembers registrations found by **Flight info…** or supplied by the internet feed. Search for `PH-AXL` or `PHAXL` to see every saved passage with ICAO address `486897`, including flights with other callsigns. In my history this found seven passages, including KLM1214 on 30 December. The previous day’s KLM1214 used a different aircraft (486740), so it stayed out of the results. The app already knows PH-AXL for existing histories.

For another aircraft, double-click a passage to look it up. A successful lookup fills in earlier and future rows with the same ICAO address, even after restarting the app. The latest known registration is a local reference and may differ from the one used at the time of an older flight. No bulk lookups are needed. Clear the field to see all passes again.

<a href="screenshots/passage.png"><img src="screenshots/passage.png" width="720" alt="Saved track of VLG54VK in turquoise, with a pink dot east of the orange home marker"></a>

*The turquoise line connects the positions received from VLG54VK. The pink dot marks its closest recorded position to the example home at Schiphol, 4,168 metres away at 11:13:31.*

## Listen to Schiphol while the SDRplay tracks aircraft

<a href="screenshots/icom-ic-r8600.jpg"><img src="screenshots/icom-ic-r8600.jpg" width="800" alt="iCOM IC-R8600 between two Realistic speakers, with USB mode on the display"></a>

*The iCOM IC-R8600 receives the radio traffic. In this setup I listen through the laptop speakers. I bought the two Realistic speakers at Tandy in the 1980s and use them when I take the audio directly from the iCOM. The display shows USB in this photo. To listen to the pilots and controllers at Schiphol, I recall an AM memory in SDR-Receiver while the SDRplay keeps tracking aircraft.*

With the SDRplay taking care of ADS-B reception, the iCOM is free to listen to air traffic continuously. Recall an airband memory in SDR-Receiver (AM, 6 kHz, fast AGC, squelch off). Enable the local Hamlib server with **Read and tune** permission, normally on port 4532. In Planes Near Home, open **Radio…** and click **Test connection (read only)**.

Choose a Schiphol preset or enter a local airband channel, then click **Tune**. Only the iCOM’s frequency changes. The SDRplay keeps receiving positions and the aircraft keep moving across the map. Audio and memory selection stay in SDR-Receiver.

You still have to work out which channel to listen to. The aeroplane tells you where it is but keeps that little detail to itself.

## Data and privacy

Internet mode sends the chosen coordinates to adsb.lol. Maps use Apple Maps. Route lookups send only the callsign to map.flights. Missing callsigns may prompt a registration lookup at adsb.lol. Aircraft lookups may send the ICAO address to adsb.lol and HexDB, including when using a local receiver. Flight details use adsbdb and photo providers including Planespotters.net, which may receive the aircraft identifier, registration or callsign. Settings are stored in macOS preferences. Each location has its own cache and passage history under ~/Library/Application Support/Planes Near Home/.

## Build from source

With Xcode Command Line Tools installed, run `./build.sh` from the repository directory. The universal app appears in `build/Planes Near Home.app`.
