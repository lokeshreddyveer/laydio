// Off Apple platforms URLSession and friends live in FoundationNetworking; exporting it once saves a guard in every shared file.
#if canImport(FoundationNetworking)
@_exported import FoundationNetworking
#endif
#if canImport(FoundationXML)
@_exported import FoundationXML
#endif
