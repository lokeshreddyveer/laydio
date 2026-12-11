import Foundation

/// The equalizer for the Android and Windows apps: the iPhone's seven bands, presets, curve and preamp. The app's player only runs the filters.
extension LaydioEngine {
    struct EqualizerPreset: Encodable, Sendable { var id: String, title: String, detail: String, gains: [Double] }
    struct EqualizerSection: Encodable, Sendable { var kind: String, hz: Double, gainDB: Double, q: Double }
    struct EqualizerAnswer: Encodable, Sendable {
        var centres: [Double], presets: [EqualizerPreset], bands: [Double]
        var preset: String?
        var preampDB: Double
        /// Only the filters that change the sound; empty when the equalizer is off or flat.
        var sections: [EqualizerSection]
    }

    struct EqualizerImportAnswer: Encodable, Sendable { var bands: [Double], filters: Int, approximated: Bool }

    /// A preset file in the common parametric text format (AutoEQ and others), fitted to the seven bands as on iPhone. `query` is the file's text.
    func equalizerImportCall(_ a: Arguments) throws -> any Encodable & Sendable {
        let result = try MusicEqualizerImport.fit(try need(a.query))
        return EqualizerImportAnswer(bands: result.bands, filters: result.filterCount, approximated: result.approximated)
    }

    func equalizerCall(_ a: Arguments) -> any Encodable & Sendable {
        var s = MusicEqualizerSettings()
        s.enabled = a.flag ?? false
        if let bands = a.bands, bands.count == s.bands.count { s.bands = bands.map { $0.isFinite ? min(12, max(-12, $0)) : 0 } }
        if let pad = a.pad, pad.count == 2, pad.allSatisfy(\.isFinite) { s.padBass = min(1, max(-1, pad[0])); s.padTreble = min(1, max(-1, pad[1])) }
        let sections = MusicEqualizerMath.sections(s).filter { abs($0.gainDB) > 0.0001 }
        return EqualizerAnswer(
            centres: MusicEqualizerMath.bandCentres,
            presets: MusicEqualizerPresets.all.map { EqualizerPreset(id: $0.id, title: $0.title, detail: $0.detail, gains: $0.gains) },
            bands: s.bands, preset: s.presetID,
            preampDB: sections.isEmpty ? 0 : MusicEqualizerMath.makeupGainDB(s),
            sections: sections.map { EqualizerSection(kind: String(describing: $0.kind), hz: $0.hz, gainDB: $0.gainDB, q: $0.q) })
    }
}
