# Open-Source Licences

Last updated: 25 December 2026

Laydio's own code and artwork are © 2026 Lokesh Reddy Veerabhadra, all rights reserved (see [LICENSE](../LICENSE)). It includes software from other authors, each under its own licence. The complete list, with versions, copyright holders and the full licence texts, is in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md). The same file is packaged with the app as `THIRD_PARTY_NOTICES.txt`.

| Software | Use | Licence |
|---|---|---|
| Chromaprint 1.6.2 (acoustid.org/chromaprint) | Audio fingerprint for recognising files (Mac, iPhone, iPad) | MIT, with parts of FFmpeg under LGPL 2.1, so LGPL 2.1 as a whole. Source: github.com/acoustid/chromaprint. Vendored in `apple/Sources/CChromaprint` with its `LICENSE.md`. |
| Sparkle 2.10.0 | Updates for the downloadable Mac app | MIT, with bsdiff, sais-lite and other parts under their own permissive licences. |
| Spleeter two-stem model (Deezer) | Karaoke vocal removal, on device | MIT, © 2019-present Deezer SA. Converted to Core ML without retraining. |
| SQLite, swift-crypto (BoringSSL), swift-asn1 | The shared engine on Android and Windows | Public domain; Apache-2.0. |
| Swift runtime and Foundation, ICU, libcurl, libxml2, BoringSSL, libc++ | Inside the Android app | Apache-2.0 with the Runtime Library Exception; Unicode v3; curl; MIT; Apache-2.0; Apache-2.0 with LLVM Exceptions. |
| AndroidX and Jetpack Compose, Media3, Kotlin, Coil, OkHttp, Okio, Guava | The Android app | Apache-2.0. |
| Windows App SDK, .NET runtime | The Windows app | Microsoft Software License Terms; MIT. |

Names and logos of services mentioned in the app and these pages belong to their owners and are used only to say what Laydio works with.

## Chromaprint and the GNU LGPL 2.1

Laydio for Mac, iPhone and iPad is linked with Chromaprint 1.6.2, which includes parts of FFmpeg (`avresample/resample2.c` and `avcodec.h`) licensed under the GNU Lesser General Public License, version 2.1 or later. The library and its use in Laydio are covered by that licence. The licence text is in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md), Part 3.2, and is packaged with each copy of the app. The Android and Windows apps do not contain it.

- **Source:** https://github.com/acoustid/chromaprint (tag v1.6.2). Laydio's copy is the unchanged upstream source plus one build-configuration file, `config.h`.
- **Your rights:** you may modify Laydio for your own use to replace or update Chromaprint, and reverse engineer it to the extent needed to debug such changes (see [LICENSE](../LICENSE)).
- **Written offer:** for at least three years after you received a copy, you may ask for the Chromaprint source as used in your version and for the object files and link commands of Laydio's own code needed to relink it with a modified Chromaprint, for no more than the cost of delivery. Write to contact@reddyapps.app with the version number shown in the app. Laydio's own source code is not part of this offer.
