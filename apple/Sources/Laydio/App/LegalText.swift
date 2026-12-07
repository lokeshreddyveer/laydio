import Foundation

/// The notices Laydio shows in Settings > About.
enum LegalText {
    static let licenses = #"""
# Open-Source Licenses and Sources

Laydio is built with software and data from other people. Thank you to everyone who made it.

## Where Laydio's code comes from

Laydio's Music and Podcasts engines (providers, playback, lyrics, the music and film graph, discovery, the library and their tests) were carried over from StreamSetu, an app by the same author, and adapted to run on their own. Laydio shares no code, package, data, settings or account with StreamSetu.

## On-device components

- **Chromaprint 1.6.2** makes the acoustic fingerprint used to recognise a song you choose. Its own code is MIT licensed; it includes parts of FFmpeg under the GNU Lesser General Public License 2.1, so as a whole it is LGPL 2.1. It is included unmodified, with its LICENSE file, and uses Apple's vDSP for the FFT. Source: https://github.com/acoustid/chromaprint
- **Spleeter** (Karaoke, off by default). The model that takes the vocals out of a song is Deezer's Spleeter two-stem separator, converted to Core ML and included in the app. It runs on your device and sends nothing anywhere. Copyright (c) 2019-present, Deezer SA. Released under the MIT licence: permission is granted, free of charge, to use, copy, modify, merge, publish, distribute, sublicense and sell copies of the software, provided the copyright notice and this permission notice are included in all copies or substantial portions of it. The software is provided "as is", without warranty of any kind, express or implied, including but not limited to the warranties of merchantability, fitness for a particular purpose and noninfringement; in no event shall the authors or copyright holders be liable for any claim, damages or other liability arising from, out of or in connection with the software or its use. https://github.com/deezer/spleeter

## Services and data

- **The Movie Database (TMDB).** This product uses the TMDB API but is not endorsed or certified by TMDB. https://www.themoviedb.org
- **MusicBrainz** metadata is used under CC0 and its tags and genres under CC BY-NC-SA. https://musicbrainz.org
- **Wikidata** data is released to the public domain under CC0. https://www.wikidata.org
- **Wikipedia** text is used under CC BY-SA, with a link to the article.
- **Discogs**, **Last.fm**, **ListenBrainz**, **AcoustID**, **setlist.fm**, **LRCLIB** and the **Apple iTunes Search API** are used under their own terms.
- **SponsorBlock** (optional, off by default). Segment times come from SponsorBlock, by Ajay Ramachandran and contributors (https://sponsor.ajay.app), whose database and API are licensed under CC BY-NC-SA 4.0. Laydio is free of charge and does not sell this data. The data is read only while you listen, is not changed, and is kept in memory only.
- **Service names and logos** are trademarks of their owners, shown only to identify the service.

"""#
}
