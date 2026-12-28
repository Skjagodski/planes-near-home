# Planes Near Home

See which aircraft are passing nearby on a Mac. Select a plane to see its direction and distance from home, altitude, speed and the age of its last reported position. The internet feed works without a radio.

**[Download Planes Near Home 1.20 for Mac](https://github.com/Skjagodski/planes-near-home/releases/download/v1.20/Planes-Near-Home-1.20.zip)** · English · macOS 13 Ventura or later · Apple silicon and Intel

## Getting started

1. Unzip the download, drag **Planes Near Home** to Applications and open it.
2. This build has an ad hoc signature and lacks Apple notarization. If macOS blocks the first launch, check that you trust the download, then use **System Settings → Privacy & Security → Open Anyway**. [Apple’s instructions](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unidentified-developer-mh40616/mac)
3. Enter latitude first, then longitude in decimal degrees. For example, try 52.31 and 4.77 near Amsterdam Airport Schiphol. Use negative numbers for south and west. A nearby landmark works well. **Change home** lets you save another location and quit. Reopen the app to use it.
4. Click a plane or a row in the distance-sorted list. **Center on home** brings you back. **Flight info** looks up aircraft details, a possible route and a photo when available.

Internet mode requests a 35 nautical mile area from [adsb.lol](https://www.adsb.lol/) about every three minutes. Coverage varies and positions can be delayed. For hobby use only.

## Using your own antenna

With an Icom IC-R8600 connected over USB, select ANT 1 in SDR-Receiver and enable ADS-B reception at 1090 MHz. Switch on RX and LOG. Save the CSV inside SDR-Receiver’s Documents folder so it can also create the UAT companion file.

    ~/Library/Containers/de.roskosch.sdr-receiver/Data/Documents/

Choose **My antenna**. The app remembers your source, looks for the newest compatible log on startup, skips UAT files and waits for new positions. Use **Choose another antenna log** to select a file manually.

The turquoise line shows received positions. The pink dot marks the closest measured approach with its time. **Passages** lists saved antenna observations. Click once to see a track or twice for flight information. A gap of ten minutes starts a new pass.

## Optional voice receiver

Stop ADS-B reception on the receiver before switching to voice. Recall an airband memory in SDR-Receiver (AM, 6 kHz, fast AGC, squelch off). Enable the local Hamlib server with Read and tune permission, normally on port 4532. Open **Radio** and use **Test connection** to read the current settings.

Choose a Schiphol preset or enter a local airband channel, then click **Tune**. The app changes only frequency via localhost. ADS-B data does not identify the active voice channel. Audio and memory selection stay in SDR-Receiver.

## Data and privacy

Internet mode sends the chosen coordinates to adsb.lol. Maps use Apple Maps. Flight details use adsbdb and photo providers including Planespotters.net, which may receive the aircraft identifier or callsign. Settings are stored in macOS preferences. Each location has its own cache and passage history under ~/Library/Application Support/Planes Near Home/.

## Build from source

With Xcode Command Line Tools installed, run `./build.sh` from the repository directory. The universal app appears in `build/Planes Near Home.app`.
