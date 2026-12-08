import Foundation

// Podcast shows in the app-wide search (the top search box, Cmd+K). Like Music, they appear only once the app connects the search to Podcasts, and never for a Kids
// profile or a locked app: the connection checks `allowed` on every search. The words go to Apple's public podcast directory, the same call the Podcasts search box makes.
