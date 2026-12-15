# YTPlusExtras

Small tweak for YouTube 21.50 together with YouTube Plus, built by `mine.yml` and always injected.

- **Search button back on Home.** YouTube 21.50 hides the magnifier in the top bar; this shows it again (`YTRightNavigationButtons`).
- **Shorts are not added to the watch history.** YouTube puts a video into the history when the app sends its playback ping (`/api/stats/playback`); for Shorts that ping carries `el=shortspage` and is dropped (`YTVSS2Controller`, `YTVSS2PlaybackPingController`). Tested on 21.50.4: a fresh Short with the ping dropped did not show up in History, one without did. Side effect: your view of a Short is not counted for the creator. Watchtime pings are still sent.
- **Shorts already in the history are hidden.** Removes the Shorts shelves and Shorts entries from History. Each History day is one section (day header, Shorts shelf, videos), so only the Shorts items are removed and the header, search box and chips keep working. Idea from YouMod's "Hide Shorts in History" (Tonwalter888/YouMod PR #231), implemented separately here.

All are on by default. Each one has a switch in YouTube's settings, section **YTPlusExtras** (under "Tweaks" when YouGroupSettings is injected); the texts are German when the iPad's language is German. Changes apply at once or, at the latest, after restarting the app. Behind the switches are the preferences `YTXSearchButton`, `YTXShortsPingBlock` (`0` off, `1` on, `2` also drops the watchtime pings of Shorts, only settable by hand) and `YTXHideHistoryShorts`.

Build locally with Theos: `make package FINALPACKAGE=1` (debug log to `Library/Caches/ytx.log`: `make EXTRA_CFLAGS=-DYTX_DEBUG`).
