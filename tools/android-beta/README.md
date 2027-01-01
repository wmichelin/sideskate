# Mobile beta signup

Share [slashfm.michelindigitalmedia.com](https://slashfm.michelindigitalmedia.com/) for both platforms. The static page has no form, script, cookies or analytics. Its QR code opens the same address.

- [iPhone and iPad](https://slashfm.michelindigitalmedia.com/#ios) use Apple's TestFlight app and the public invitation for the existing SideSkate Beta group. Keep the external group linked to an active build. Check the public invitation title when renaming the app in App Store Connect.
- [Android](https://slashfm.michelindigitalmedia.com/#android) uses Google Groups, the Google Play opt-in page and the store listing. Keep the tester group connected to the closed track. The 14-day request applies to Google Play testers only.

Serve only `public/`. Preview locally with `python3 -m http.server --directory public --bind 127.0.0.1 8080`. Check both direct links, the five installation links, keyboard navigation, help disclosures and QR code on phone, tablet and desktop layouts.

Nginx serves the site from `/var/www/slashfm.michelindigitalmedia.com/current` on the Michelin Digital Media web host. Upload just the static files to a new directory under `releases/`, check their hashes and switch the relative `current` symlink atomically. Point it back to the preceding verified directory to roll back.

The art comes from the game’s title screen, Play feature graphic and bolt icon. The included Anton font is a web subset of the game font. Its SIL Open Font License is in `public/Anton-LICENSE.txt`.
