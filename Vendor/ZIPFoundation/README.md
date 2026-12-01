# ZIPFoundation 0.9.20

Swift sources under `Sources/` come from [ZIPFoundation 0.9.20](https://github.com/weichsel/ZIPFoundation/releases/tag/0.9.20), commit `22787ff`. The library is statically linked using macOS Compression and is covered by the accompanying [MIT license](LICENSE).

`Archive.swift` limits its end-record search to the ZIP comment range and requires the comment to end at EOF. `CheckedEntries.swift` validates entry bounds, encryption flags and metadata before the app uses the library to modify a staged archive.
