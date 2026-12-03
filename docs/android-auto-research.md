# Android Auto

Aura declares an Android Auto media app. Its exported browser accepts the app's own process and Android Auto callers whose package, UID and signing certificate match. The browser shares the private `audio_service` session, so transport commands go to the same player used on the phone.

The car catalog reads music indexed on the phone and honors Aura's selected source folders. It offers localized **Tracks** and **Favorites** categories, bounded pages and opaque media IDs. Selecting a track resolves the ID against the current catalog and starts that track in Aura's existing player. This first version covers local music. Navidrome streams, Navidrome downloads, and voice search are outside this catalog.

The app's Android media permission is required to read the library. On startup from a car, the service uses the same app-level storage as the phone UI. Bringing up the phone UI preserves a queue that is already playing.

## Desktop Head Unit connection check

On 2026-12-03, Desktop Head Unit 2.0 for Windows connected to a OnePlus 8T running Android Auto 18.1 over the existing wireless ADB connection. The phone's head unit server was forwarded from a temporary local TCP port to port 5277. The simulator and phone negotiated protocol version 1.7 and established TLS. Android Auto then displayed its first-run permission screen. The check ended before granting permissions or browsing and playing media from Aura.

After first-run setup on the phone, a second check succeeded with the isolated APK. Aura appeared in the Android Auto launcher. Both **Piese** and **Favorite** showed the synthetic WAV. Selecting it opened the player and advanced its position. The projected pause and resume controls paused at 0:32 and resumed from there. This check used the Windows simulator and the OnePlus over wireless ADB.

To repeat the check, enable Android Auto developer mode, start its head unit server, forward an available local TCP port to 5277 with ADB, and run Desktop Head Unit with `--adb=127.0.0.1:<port>`. Complete the first-run setup on the phone if you want to proceed beyond the connection check. When finished, stop the head unit server and remove the temporary port forwarding. See the [official Desktop Head Unit testing guide](https://developer.android.com/training/cars/testing/dhu).

## Aura service check

An isolated APK on OnePlus 8T was tested with an Android media browser and a synthetic WAV file. The probe connected with the phone UI closed, verified that the catalog honored the selected folders and showed the favorite, then selected the track by its opaque ID and verified playing and paused session states. The host validator accepted the Android Auto signing certificate on the phone and rejected a mismatched caller UID.

References: [Android for Cars media overview](https://developer.android.com/training/cars/media), [manifest configuration](https://developer.android.com/training/cars/media/configure-manifest), [content hierarchy](https://developer.android.com/training/cars/media/create-media-browser/content-hierarchy), and [Android Automotive OS support](https://developer.android.com/training/cars/media/automotive-os).
