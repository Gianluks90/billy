//
//  BackupExport.swift
//  billy
//

import CoreTransferable
import UniformTypeIdentifiers

/// Bytes ready to be saved by the system "save file" dialog. The same bytes can go out as JSON or as CSV:
/// the dialog picks the representation that matches the content type we ask for.
nonisolated struct BackupExport: Transferable, Sendable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { $0.data }
        DataRepresentation(exportedContentType: .commaSeparatedText) { $0.data }
    }
}
