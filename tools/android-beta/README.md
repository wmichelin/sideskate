# Android beta signup

The static site at [slashfm.michelindigitalmedia.com](https://slashfm.michelindigitalmedia.com/) walks testers through Google Group membership, Play test enrollment and installation. It has no form, script, cookies or analytics. The three links are ordinary HTTPS links so people can come back to this page after each step.

Serve only `public/`. Preview locally with `python3 -m http.server --directory public --bind 127.0.0.1 8080`. The QR code points to the canonical HTTPS address above. Google Play enables the installation links after approving and publishing the closed test. The group and the Play track must stay connected.

Nginx serves the site from `/var/www/slashfm.michelindigitalmedia.com/current` on the Michelin Digital Media web host. Upload just the static files to a new directory under `releases/`, check their hashes and switch the relative `current` symlink atomically. Point it back to the preceding verified directory to roll back. Check the phone and desktop layouts, all three links, keyboard navigation, the help disclosure, and the QR code after changing the address or signup sequence.

The art comes from the game’s title screen, Play feature graphic and bolt icon. The included Anton font is a web subset of the game font. Its SIL Open Font License is in `public/Anton-LICENSE.txt`.
