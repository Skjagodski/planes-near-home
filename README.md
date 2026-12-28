# Planes Near Home

See which aircraft are passing nearby on a Mac. Select a plane to see its direction and distance from home, altitude, speed and the age of its last reported position. The internet feed works without a radio.

**[Download Planes Near Home 1.20 for Mac](https://github.com/Skjagodski/planes-near-home/releases/download/v1.20/Planes-Near-Home-1.20.zip)** · English · macOS 13 Ventura or later · Apple silicon and Intel

<a href="screenshots/map.png"><img src="screenshots/map.png" width="1000" alt="DAL46 selected in yellow on a map of Schiphol, with flight details and nearby aircraft on the right"></a>

*In this recording, DAL46 was 2.8 km southwest of the orange home marker at Schiphol. Select any aircraft to see its distance, altitude, speed and direction.*

[Read how I use Planes Near Home with my Icom IC-R8600 on the Kostverlorenvaart blog](https://kostverlorenvaart.blogspot.com/2026/12/planes-near-home.html).

## Getting started

1. Unzip the download, drag **Planes Near Home** to Applications and open it.
2. This build has an ad hoc signature and lacks Apple notarization. If macOS blocks the first launch, check that you trust the download, then use **System Settings → Privacy & Security → Open Anyway**. [Apple’s instructions](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unidentified-developer-mh40616/mac)
3. Enter latitude first, then longitude in decimal degrees. For example, try 52.31 and 4.77 near Amsterdam Airport Schiphol. Use negative numbers for south and west. A nearby landmark works well. **Change home** lets you save another location and quit. Reopen the app to use it.
4. Click a plane or a row in the distance-sorted list. **Center on home** brings you back. **Flight info** looks up aircraft details, a possible route and a photo when available.

Internet mode requests a 35 nautical mile area from [adsb.lol](https://www.adsb.lol/) about every three minutes. Coverage varies and positions can be delayed. For hobby use only.

<a href="screenshots/location.png"><img src="screenshots/location.png" width="380" alt="Home location dialog with latitude 52.31 and longitude 4.77"></a>

*Choose a reference point for all distances. These example coordinates place the orange house at Schiphol Airport.*

## Using your own antenna

With an Icom IC-R8600 connected over USB, select ANT 1 in [SDR-Receiver](https://ham-radio-apps.com/sdr-receiver/) and enable ADS-B reception at 1090 MHz. Switch on RX and LOG. Save the CSV inside SDR-Receiver’s Documents folder so it can also create the UAT companion file. See the [SDR-Receiver manual](https://documents.roskosch.de/sdr-receiver/) for setup instructions.

    ~/Library/Containers/de.roskosch.sdr-receiver/Data/Documents/

Choose **My antenna**. The app remembers your source, looks for the newest compatible log on startup, skips UAT files and waits for new positions. Use **Choose another antenna log** to select a file manually.

**Passages** lists saved antenna observations. Click once to see a track or twice for flight information. A gap of ten minutes starts a new pass.

<a href="screenshots/passage.png"><img src="screenshots/passage.png" width="720" alt="Saved track of VLG54VK in turquoise, with a pink dot east of the orange home marker"></a>

*The turquoise line connects the positions received from VLG54VK. The pink dot marks its closest recorded position to the example home at Schiphol, 4,168 metres away at 11:13:31.*

## Optional voice receiver

Stop ADS-B reception on the receiver before switching to voice. Recall an airband memory in SDR-Receiver (AM, 6 kHz, fast AGC, squelch off). Enable the local Hamlib server with Read and tune permission, normally on port 4532. Open **Radio** and use **Test connection** to read the current settings.

Choose a Schiphol preset or enter a local airband channel, then click **Tune**. The app changes only frequency via localhost. ADS-B data does not identify the active voice channel. Audio and memory selection stay in SDR-Receiver.

## Data and privacy

Internet mode sends the chosen coordinates to adsb.lol. Maps use Apple Maps. Flight details use adsbdb and photo providers including Planespotters.net, which may receive the aircraft identifier or callsign. Settings are stored in macOS preferences. Each location has its own cache and passage history under ~/Library/Application Support/Planes Near Home/.

## Build from source

With Xcode Command Line Tools installed, run `./build.sh` from the repository directory. The universal app appears in `build/Planes Near Home.app`.
